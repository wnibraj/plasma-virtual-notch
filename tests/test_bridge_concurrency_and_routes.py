#!/usr/bin/env python3
"""
Concurrency, routing, toggle-contract, and symlink/edge-case tests for control_bridge.py.
"""
from concurrent.futures import ThreadPoolExecutor
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock
import urllib.error
import urllib.request

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "backend"))
import control_bridge


class FakeInterface:
    def __init__(self, target):
        self._target = target

    def __getattr__(self, name):
        return getattr(self._target, name)


class FakePlasmaShell:
    def __init__(self):
        self.scripts = []

    def evaluateScript(self, script):
        self.scripts.append(script)


class FakeKlipper:
    def __init__(self):
        self.items = ["first", "second"]
        self.copied = []
        self.cleared = 0

    def getClipboardHistoryMenu(self):
        return list(self.items)

    def setClipboardContents(self, text):
        self.copied.append(text)

    def clearClipboardHistory(self):
        self.cleared += 1
        self.items = []


class FakeBrightness:
    def __init__(self, current=128, maximum=255):
        self.current = current
        self.maximum = maximum

    def brightness(self):
        return self.current

    def brightnessMax(self):
        return self.maximum

    def setBrightness(self, val):
        self.current = max(0, min(self.maximum, int(val)))


class FakePowerProfiles:
    def __init__(self, active="balanced"):
        self.active = active

    def Get(self, _iface, prop):
        if prop == "ActiveProfile":
            return self.active
        raise KeyError(prop)

    def Set(self, _iface, prop, val):
        if prop == "ActiveProfile":
            self.active = val


class FakeBus:
    def __init__(self, objects=None, owned_names=None):
        self._objects = objects or {}
        self._owned_names = set(owned_names or [])

    def name_has_owner(self, name):
        return name in self._owned_names

    def get_object(self, service, path):
        key = (service, path)
        if key not in self._objects:
            raise RuntimeError(f"Service {key} unavailable")
        return self._objects[key]


class LockingCheckBusProvider:
    """Test double verifying per-bus mutual exclusion across concurrent worker threads."""

    def __init__(self, session_bus=None, system_bus=None):
        self._session_bus = session_bus
        self._system_bus = system_bus
        self.dbus_available = True
        self.session_lock = threading.RLock()
        self.system_lock = threading.RLock()
        self._active_session = 0
        self._active_system = 0
        self._guard = threading.Lock()
        self.concurrency_violations = 0

    def get_session_bus(self):
        with self._guard:
            self._active_session += 1
            if self._active_session > 1:
                self.concurrency_violations += 1
        try:
            return self._session_bus
        finally:
            with self._guard:
                self._active_session -= 1

    def get_system_bus(self):
        with self._guard:
            self._active_system += 1
            if self._active_system > 1:
                self.concurrency_violations += 1
        try:
            return self._system_bus
        finally:
            with self._guard:
                self._active_system -= 1

    def make_interface(self, obj, _iface_name):
        return FakeInterface(obj)


class TestBridgeConcurrencyAndRoutes(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.runtime_dir = os.path.join(self.tmpdir.name, "runtime")
        self.wallpaper_dir = os.path.join(self.tmpdir.name, "wallpapers")
        os.makedirs(self.runtime_dir, mode=0o700, exist_ok=True)
        os.makedirs(self.wallpaper_dir, mode=0o755, exist_ok=True)

        self.klipper = FakeKlipper()
        self.brightness = FakeBrightness()
        self.power = FakePowerProfiles()
        self.plasma = FakePlasmaShell()

        self.session_bus = FakeBus(
            objects={
                ("org.kde.klipper", "/klipper"): self.klipper,
                (
                    "org.kde.Solid.PowerManagement",
                    "/org/kde/Solid/PowerManagement/Actions/BrightnessControl",
                ): self.brightness,
                ("org.kde.plasmashell", "/PlasmaShell"): self.plasma,
            },
            owned_names={"org.kde.klipper"},
        )
        self.system_bus = FakeBus(
            objects={
                ("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles"): self.power,
            }
        )
        self.bus_provider = LockingCheckBusProvider(self.session_bus, self.system_bus)
        self.config = control_bridge.BridgeConfig(
            port=0,
            wallpaper_dir=self.wallpaper_dir,
            set_wallpaper_script=os.path.join(self.tmpdir.name, "missing_script.sh"),
            plasma_config=os.path.join(self.tmpdir.name, "appletsrc"),
            runtime_dir=self.runtime_dir,
            settings_file=os.path.join(self.tmpdir.name, "settings.json"),
        )
        self.token, _ = control_bridge.provision_token(self.runtime_dir)
        self.server = control_bridge.ThreadedHTTPServer(
            ("127.0.0.1", 0),
            control_bridge.HardenedBridgeHandler,
            config=self.config,
            session_token=self.token,
            bus_provider=self.bus_provider,
            runtime_dir=self.runtime_dir,
        )
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=2)
        self.tmpdir.cleanup()

    def _request(self, method, path, data=None, headers=None):
        url = f"http://127.0.0.1:{self.port}{path}"
        req_headers = dict(headers or {})
        body = None
        if data is not None:
            if isinstance(data, (dict, list)):
                body = json.dumps(data).encode("utf-8")
                req_headers.setdefault("Content-Type", "application/json")
            elif isinstance(data, str):
                body = data.encode("utf-8")
            else:
                body = data
        req = urllib.request.Request(url, data=body, headers=req_headers, method=method)
        try:
            with self.opener.open(req, timeout=4) as resp:
                return resp.status, dict(resp.headers), resp.read().decode("utf-8")
        except urllib.error.HTTPError as e:
            return e.code, dict(e.headers), e.read().decode("utf-8")

    def test_concurrent_dbus_requests_serialized_per_bus(self):
        """24 concurrent requests across endpoints complete cleanly without D-Bus lock races."""
        hdrs = {"X-VirtualNotch-Token": self.token}

        def worker(i):
            if i % 3 == 0:
                return self._request("GET", "/api/state", headers=hdrs)[0]
            if i % 3 == 1:
                return self._request("POST", "/api/set_brightness", data={"pct": 50}, headers=hdrs)[0]
            return self._request(
                "POST", "/api/set_power_profile", data={"profile": "performance"}, headers=hdrs
            )[0]

        with ThreadPoolExecutor(max_workers=12) as pool:
            statuses = list(pool.map(worker, range(24)))

        self.assertTrue(all(code == 200 for code in statuses), f"Unexpected codes: {statuses}")
        self.assertEqual(self.bus_provider.concurrency_violations, 0)
        self.assertEqual(control_bridge.HardenedBridgeHandler.timeout, 5.0)

    def test_post_route_normalization_and_405_and_content_validation(self):
        """do_POST normalizes query strings, rejects GET-only routes with 405, and checks Content-Type."""
        hdrs = {"X-VirtualNotch-Token": self.token}

        status_qs, _, body_qs = self._request(
            "POST", "/api/set_brightness?source=test", data={"pct": 60}, headers=hdrs
        )
        self.assertEqual(status_qs, 200)
        self.assertEqual(json.loads(body_qs)["brightness_pct"], 60)

        for readonly in ("/api/thermal", "/api/list_dirs", "/api/state", "/api/health"):
            st, _, _ = self._request("POST", readonly, data={}, headers=hdrs)
            self.assertEqual(st, 405, f"Expected 405 for POST {readonly}")

        st_415, _, _ = self._request(
            "POST",
            "/api/set_brightness",
            data='{"pct": 50}',
            headers={**hdrs, "Content-Type": "text/plain"},
        )
        self.assertEqual(st_415, 415)

        st_list, _, _ = self._request("POST", "/api/set_brightness", data=["bad"], headers=hdrs)
        self.assertEqual(st_list, 400)

    def test_bearer_auth_and_browser_headers_blocked(self):
        """Authorization: Bearer auth works while Referer/Sec-Fetch headers are blocked."""
        st_ok, _, _ = self._request(
            "GET", "/api/thermal", headers={"Authorization": f"Bearer {self.token}"}
        )
        self.assertEqual(st_ok, 200)

        for bad_hdr in (
            {"Referer": "https://evil.example/"},
            {"Sec-Fetch-Site": "cross-site"},
            {"Sec-Fetch-Mode": "cors"},
        ):
            st_bad, _, _ = self._request("GET", "/api/health", headers=bad_hdr)
            self.assertEqual(st_bad, 403)

    def test_toggle_island_validation_and_schema_contract(self):
        """POST /api/toggle_island validates 0..3 ints, rejects bools, and avoids undeclared 'open' key."""
        hdrs = {"X-VirtualNotch-Token": self.token}

        st_ok, _, body_ok = self._request("POST", "/api/toggle_island", data={"tab": 2}, headers=hdrs)
        self.assertEqual(st_ok, 200)
        self.assertEqual(json.loads(body_ok), {"ok": True, "tab": 2})
        self.assertEqual(len(self.plasma.scripts), 1)
        self.assertIn("writeConfig('toggleCommand', '2:", self.plasma.scripts[0])
        self.assertNotIn("writeConfig('open'", self.plasma.scripts[0])

        for bad_tab in (True, -1, 4, "bad"):
            st_bad, _, _ = self._request(
                "POST", "/api/toggle_island", data={"tab": bad_tab}, headers=hdrs
            )
            self.assertEqual(st_bad, 400, f"Expected 400 for tab={bad_tab!r}")

    def test_set_wallpaper_symlink_escape_prefix_collision_and_apply(self):
        """Symlink escapes and prefix-collision paths are blocked; valid apply executes safely."""
        hdrs = {"X-VirtualNotch-Token": self.token}

        outside_dir = os.path.join(self.tmpdir.name, "wallpapers_evil")
        os.makedirs(outside_dir, exist_ok=True)
        outside_img = os.path.join(outside_dir, "secret.png")
        with open(outside_img, "wb") as fp:
            fp.write(b"png")

        symlink_path = os.path.join(self.wallpaper_dir, "escape.png")
        os.symlink(outside_img, symlink_path)

        st_sym, _, body_sym = self._request(
            "POST", "/api/set_wallpaper", data={"path": symlink_path}, headers=hdrs
        )
        self.assertEqual(st_sym, 403)
        self.assertEqual(json.loads(body_sym)["error"], "path_outside_allowed_directory")

        st_prefix, _, _ = self._request(
            "POST", "/api/set_wallpaper", data={"path": outside_img}, headers=hdrs
        )
        self.assertEqual(st_prefix, 403)

        valid_img = os.path.join(self.wallpaper_dir, "valid.jpg")
        with open(valid_img, "wb") as fp:
            fp.write(b"jpg")

        with mock.patch("control_bridge.shutil.which", return_value="/usr/bin/plasma-apply-wallpaperimage"), \
             mock.patch("control_bridge.os.path.isfile", side_effect=lambda p: p != self.config.set_wallpaper_script), \
             mock.patch("control_bridge.subprocess.run") as run_mock:
            run_mock.return_value = subprocess.CompletedProcess([], 0, "", "")
            st_ok, _, body_ok = self._request(
                "POST", "/api/set_wallpaper", data={"path": valid_img}, headers=hdrs
            )
        self.assertEqual(st_ok, 200)
        self.assertTrue(json.loads(body_ok)["ok"])

        with mock.patch("control_bridge.shutil.which", return_value="/usr/bin/plasma-apply-wallpaperimage"), \
             mock.patch("control_bridge.os.path.isfile", side_effect=lambda p: p != self.config.set_wallpaper_script), \
             mock.patch("control_bridge.subprocess.run", side_effect=subprocess.TimeoutExpired(["x"], 10)):
            st_to, _, body_to = self._request(
                "POST", "/api/set_wallpaper", data={"path": valid_img}, headers=hdrs
            )
        self.assertEqual(st_to, 504)
        self.assertEqual(json.loads(body_to)["error"], "timeout")

    def test_clipboard_copy_clear_and_brightness_zero(self):
        """Clipboard copy/clear enforce opt-in and mutate Klipper; brightness 0 writes 0."""
        hdrs = {"X-VirtualNotch-Token": self.token}
        opt_hdrs = {**hdrs, "X-VirtualNotch-Clipboard-OptIn": "true"}

        self.assertEqual(
            self._request("POST", "/api/copy_clipboard", data={"text": "hi"}, headers=hdrs)[0], 403
        )
        self.assertEqual(
            self._request("POST", "/api/clear_clipboard", data={}, headers=hdrs)[0], 403
        )

        st_cp, _, _ = self._request(
            "POST", "/api/copy_clipboard", data={"text": "hello"}, headers=opt_hdrs
        )
        self.assertEqual(st_cp, 200)
        self.assertEqual(self.klipper.copied, ["hello"])

        st_clr, _, _ = self._request("POST", "/api/clear_clipboard", data={}, headers=opt_hdrs)
        self.assertEqual(st_clr, 200)
        self.assertEqual(self.klipper.cleared, 1)

        st_b0, _, body_b0 = self._request(
            "POST", "/api/set_brightness", data={"pct": 0}, headers=hdrs
        )
        self.assertEqual(st_b0, 200)
        self.assertEqual(json.loads(body_b0)["brightness_pct"], 0)

    def test_docker_status_only_running_when_desktop_or_containers_active(self):
        """Idle dockerd with 0 containers reports stopped; active containers or Desktop report running."""
        import socket as pysocket

        def _serve_once(sock_path, body_bytes):
            srv = pysocket.socket(pysocket.AF_UNIX, pysocket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(1)

            def _accept():
                conn, _ = srv.accept()
                try:
                    conn.recv(1024)
                    conn.sendall(
                        b"HTTP/1.0 200 OK\r\nContent-Type: application/json\r\n\r\n" + body_bytes
                    )
                finally:
                    conn.close()
                    srv.close()

            t = threading.Thread(target=_accept, daemon=True)
            t.start()
            return t

        idle_sock = os.path.join(self.tmpdir.name, "idle.sock")
        t1 = _serve_once(idle_sock, b"[]")
        res_idle = control_bridge.check_docker_status(runtime_sockets=[("daemon", idle_sock)])
        t1.join(timeout=2)
        self.assertFalse(res_idle["running"])
        self.assertEqual(res_idle["containers"], 0)

        busy_sock = os.path.join(self.tmpdir.name, "busy.sock")
        t2 = _serve_once(busy_sock, b'[{"Id":"abc"},{"Id":"def"}]')
        res_busy = control_bridge.check_docker_status(runtime_sockets=[("daemon", busy_sock)])
        t2.join(timeout=2)
        self.assertTrue(res_busy["running"])
        self.assertEqual(res_busy["containers"], 2)
        self.assertEqual(res_busy["status"], "2 containers")

        desk_sock = os.path.join(self.tmpdir.name, "desktop.sock")
        t3 = _serve_once(desk_sock, b"[]")
        res_desk = control_bridge.check_docker_status(runtime_sockets=[("desktop", desk_sock)])
        t3.join(timeout=2)
        self.assertTrue(res_desk["running"])
        self.assertEqual(res_desk["type"], "desktop")

        hdrs = {"X-VirtualNotch-Token": self.token}
        st_th, _, body_th = self._request("GET", "/api/thermal", headers=hdrs)
        self.assertEqual(st_th, 200)
        self.assertIn("docker", json.loads(body_th))


if __name__ == "__main__":
    unittest.main()
