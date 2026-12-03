#!/usr/bin/env python3
"""
Unit and Integration Tests for Virtual Notch Control Bridge (VN-01 through VN-06)
All tests run in complete isolation using temporary directories and synthetic D-Bus providers.
"""

import json
import os
import stat
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.parse
import urllib.request
from unittest import mock

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "backend"))
import control_bridge  # noqa: E402


class FakeInterface:
    def __init__(self, target):
        self._target = target

    def __getattr__(self, name):
        return getattr(self._target, name)


class FakeKlipper:
    def __init__(self, entries=None):
        self.entries = list(entries or [])
        self.history_calls = 0
        self.clear_calls = 0
        self.copied = []

    def getClipboardHistoryMenu(self):
        self.history_calls += 1
        return list(self.entries)

    def setClipboardContents(self, text):
        self.copied.append(text)
        self.entries.insert(0, text)

    def clearClipboardHistory(self):
        self.clear_calls += 1
        self.entries.clear()


class FakeBrightness:
    def __init__(self, current=50, maximum=100, available=True):
        self.current = current
        self.maximum = maximum
        self.available = available

    def brightness(self):
        return self.current

    def brightnessMax(self):
        return self.maximum

    def setBrightness(self, val):
        # Simulate hardware quantization
        self.current = max(1, min(self.maximum, int(val)))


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


class SyntheticBusProvider:
    def __init__(self, session_bus=None, system_bus=None, dbus_available=True):
        self._session_bus = session_bus
        self._system_bus = system_bus
        self.dbus_available = dbus_available

    def get_session_bus(self):
        return self._session_bus

    def get_system_bus(self):
        return self._system_bus

    def make_interface(self, obj, _iface_name):
        return FakeInterface(obj)


class TestBridgeSecurityAndMilestone1(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.runtime_dir = os.path.join(self.tmpdir.name, "runtime")
        self.wallpaper_dir = os.path.join(self.tmpdir.name, "wallpapers")
        os.makedirs(self.runtime_dir, mode=0o700, exist_ok=True)
        os.makedirs(self.wallpaper_dir, exist_ok=True)

        self.klipper = FakeKlipper(entries=[f"secret-item-{i}" for i in range(21)])
        self.brightness = FakeBrightness(current=60, maximum=100)
        self.power_profiles = FakePowerProfiles(active="balanced")

        session_bus = FakeBus(
            objects={
                ("org.kde.klipper", "/klipper"): self.klipper,
                (
                    "org.kde.Solid.PowerManagement",
                    "/org/kde/Solid/PowerManagement/Actions/BrightnessControl",
                ): self.brightness,
            },
            owned_names={"org.kde.klipper"},
        )
        system_bus = FakeBus(
            objects={
                ("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles"): self.power_profiles,
            }
        )
        self.bus_provider = SyntheticBusProvider(session_bus=session_bus, system_bus=system_bus)

        self.config = control_bridge.BridgeConfig(
            port=0,
            wallpaper_dir=self.wallpaper_dir,
            set_wallpaper_script=os.path.join(self.tmpdir.name, "missing-script.sh"),
            plasma_config=os.path.join(self.tmpdir.name, "missing-appletsrc"),
            runtime_dir=self.runtime_dir,
        )
        self.token, self.token_path = control_bridge.provision_token(self.runtime_dir)
        self.server = control_bridge.ThreadedHTTPServer(
            ("127.0.0.1", 0),
            control_bridge.HardenedBridgeHandler,
            config=self.config,
            session_token=self.token,
            bus_provider=self.bus_provider,
            runtime_dir=self.runtime_dir,
        )
        self.port = self.server.server_address[1]
        self.server_thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.server_thread.start()
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.server_thread.join(timeout=2)
        self.tmpdir.cleanup()

    def _request(self, method, path, data=None, headers=None):
        url = f"http://127.0.0.1:{self.port}{path}"
        req_headers = {"Host": f"127.0.0.1:{self.port}"}
        if headers:
            req_headers.update(headers)

        body = None
        if data is not None:
            if isinstance(data, (dict, list)):
                body = json.dumps(data).encode("utf-8")
                if "Content-Type" not in req_headers:
                    req_headers["Content-Type"] = "application/json"
            elif isinstance(data, str):
                body = data.encode("utf-8")
            elif isinstance(data, bytes):
                body = data

        req = urllib.request.Request(url, data=body, headers=req_headers, method=method)
        try:
            with self.opener.open(req, timeout=3) as resp:
                return resp.status, dict(resp.headers), resp.read().decode("utf-8")
        except urllib.error.HTTPError as e:
            return e.code, dict(e.headers), e.read().decode("utf-8")

    # ----------------- VN-01: Isolation & Manifests -----------------
    def test_import_has_zero_side_effects(self):
        """Importing control_bridge creates zero files and makes zero bus calls (VN-01)."""
        with tempfile.TemporaryDirectory() as isolated_home:
            env = {
                "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
                "HOME": isolated_home,
                "XDG_RUNTIME_DIR": os.path.join(isolated_home, "nonexistent-runtime"),
                "XDG_CONFIG_HOME": os.path.join(isolated_home, "config"),
                "XDG_DATA_HOME": os.path.join(isolated_home, "data"),
                "XDG_STATE_HOME": os.path.join(isolated_home, "state"),
            }
            cmd = [
                sys.executable,
                "-c",
                "import sys; sys.path.insert(0, sys.argv[1]); import control_bridge; print(control_bridge.VERSION)",
                os.path.join(REPO_ROOT, "backend"),
            ]
            res = subprocess.run(cmd, env=env, capture_output=True, text=True, check=True)
            self.assertEqual(res.stdout.strip(), control_bridge.VERSION)
            self.assertEqual(os.listdir(isolated_home), [])

    def test_manifest_versions_match(self):
        """Applet, KWin script, and both bridge copies match version 2.0.0 (VN-01)."""
        with open(os.path.join(REPO_ROOT, "package", "metadata.json"), "r", encoding="utf-8") as fp:
            applet_meta = json.load(fp)
        with open(os.path.join(REPO_ROOT, "kwin-script", "metadata.json"), "r", encoding="utf-8") as fp:
            kwin_meta = json.load(fp)
        self.assertEqual(applet_meta["KPlugin"]["Version"], control_bridge.VERSION)
        self.assertEqual(kwin_meta["KPlugin"]["Version"], control_bridge.VERSION)

        with open(os.path.join(REPO_ROOT, "backend", "control_bridge.py"), "rb") as f1, open(
            os.path.join(REPO_ROOT, "package", "backend", "control_bridge.py"), "rb"
        ) as f2:
            self.assertEqual(f1.read(), f2.read())

    # ----------------- VN-02: Kernel Lock, No PID Signaling -----------------
    def test_kernel_flock_prevents_second_instance_without_signals(self):
        """Two starts cannot both hold the lock, and stale PIDs are never signaled (VN-02)."""
        # Write an unrelated live PID (e.g. a sleeping child) into bridge.lock
        proc = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(5)"])
        try:
            lock_path = os.path.join(self.runtime_dir, "bridge.lock")
            with open(lock_path, "w", encoding="utf-8") as fp:
                fp.write(f"{proc.pid}\n")

            with mock.patch("os.kill") as kill_spy:
                fd, acquired_path = control_bridge.acquire_instance_lock(self.runtime_dir)
                try:
                    kill_spy.assert_not_called()
                    self.assertIsNone(proc.poll())
                    with self.assertRaises(control_bridge.BridgeAlreadyRunningError):
                        control_bridge.acquire_instance_lock(self.runtime_dir)
                finally:
                    control_bridge.release_instance_lock(fd, acquired_path)
        finally:
            proc.terminate()
            proc.wait(timeout=2)

    # ----------------- VN-03: Auth, File Modes & Rotation -----------------
    def test_token_endpoint_disabled(self):
        """Unauthenticated /api/auth/token handshake is permanently disabled (VN-03)."""
        status, _, body = self._request(
            "GET",
            "/api/auth/token",
            headers={"X-VirtualNotch-Client": "Plasma-DynamicIsland"},
        )
        self.assertEqual(status, 403)
        self.assertEqual(json.loads(body).get("error"), "token_endpoint_disabled")

    def test_owner_only_token_file_permissions(self):
        """Token file is created 0600 inside 0700 runtime directory (VN-03)."""
        mode = stat.S_IMODE(os.stat(self.token_path).st_mode)
        self.assertEqual(mode, 0o600)
        with open(self.token_path, "r", encoding="utf-8") as fp:
            self.assertEqual(fp.read().strip(), self.token)

    def test_token_rotation_invalidates_old_and_accepts_new(self):
        """Token rotation immediately rejects stale token and accepts new token (VN-03)."""
        old_token = self.token
        new_token = self.server.rotate_token()
        self.assertNotEqual(old_token, new_token)

        status_old, _, _ = self._request("GET", "/api/state", headers={"X-VirtualNotch-Token": old_token})
        self.assertEqual(status_old, 401)

        status_new, _, _ = self._request("GET", "/api/state", headers={"X-VirtualNotch-Token": new_token})
        self.assertEqual(status_new, 200)

    # ----------------- VN-04: Opt-In Clipboard -----------------
    def test_state_snapshot_never_fetches_or_returns_clipboard_history(self):
        """Routine /api/state snapshot never reads Klipper history or returns it (VN-04)."""
        status, _, body = self._request(
            "GET", "/api/state", headers={"X-VirtualNotch-Token": self.token}
        )
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertNotIn("clipboard_history", data)
        self.assertTrue(data["services_available"]["clipboard"])
        self.assertEqual(self.klipper.history_calls, 0)

    def test_clipboard_endpoint_requires_opt_in_header(self):
        """/api/clipboard requires X-VirtualNotch-Clipboard-OptIn: true (VN-04)."""
        status_denied, _, _ = self._request(
            "GET", "/api/clipboard", headers={"X-VirtualNotch-Token": self.token}
        )
        self.assertEqual(status_denied, 403)
        self.assertEqual(self.klipper.history_calls, 0)

        status_ok, _, body = self._request(
            "GET",
            "/api/clipboard",
            headers={
                "X-VirtualNotch-Token": self.token,
                "X-VirtualNotch-Clipboard-OptIn": "true",
            },
        )
        self.assertEqual(status_ok, 200)
        data = json.loads(body)
        self.assertEqual(len(data["clipboard_history"]), 15)
        self.assertEqual(self.klipper.history_calls, 1)

    # ----------------- VN-05: Truthful Snapshot & Readback -----------------
    def test_unavailable_hardware_reports_null_not_fabricated(self):
        """Missing D-Bus services report available=False and None values (VN-05)."""
        self.server.bus_provider = SyntheticBusProvider(
            session_bus=FakeBus(), system_bus=FakeBus(), dbus_available=True
        )
        status, _, body = self._request(
            "GET", "/api/state", headers={"X-VirtualNotch-Token": self.token}
        )
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertFalse(data["services_available"]["brightness"])
        self.assertFalse(data["services_available"]["power_profiles"])
        self.assertIsNone(data["brightness_pct"])
        self.assertIsNone(data["power_profile"])

    def test_set_brightness_reads_back_effective_value(self):
        """POST /api/set_brightness confirms effective hardware value (VN-05)."""
        status, _, body = self._request(
            "POST",
            "/api/set_brightness",
            data={"pct": 75},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertTrue(data["ok"])
        self.assertEqual(data["brightness_pct"], 75)

    # ----------------- Wallpaper Folder Switching -----------------
    def test_list_dirs_and_blocks_proc(self):
        """GET /api/list_dirs lists subdirectories and blocks /proc (folder picker)."""
        sub = os.path.join(self.wallpaper_dir, "Anime")
        os.makedirs(sub, exist_ok=True)
        status, _, body = self._request(
            "GET",
            f"/api/list_dirs?path={urllib.parse.quote(self.wallpaper_dir)}",
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertTrue(data["ok"])
        self.assertEqual([d["name"] for d in data["dirs"]], ["Anime"])

        status_proc, _, _ = self._request(
            "GET",
            "/api/list_dirs?path=/proc",
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status_proc, 403)

    def test_set_wallpaper_dir_updates_active_folder_and_persists(self):
        """POST /api/set_wallpaper_dir switches folder, lists its images, and persists."""
        alt_dir = os.path.join(self.tmpdir.name, "alt_wallpapers")
        os.makedirs(alt_dir, exist_ok=True)
        img_path = os.path.join(alt_dir, "mountain.png")
        with open(img_path, "wb") as fp:
            fp.write(b"fake-png")

        self.config.settings_file = os.path.join(self.tmpdir.name, "settings.json")
        status, _, body = self._request(
            "POST",
            "/api/set_wallpaper_dir",
            data={"path": alt_dir},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 200)
        data = json.loads(body)
        self.assertTrue(data["ok"])
        self.assertEqual(data["wallpaper_dir"], os.path.realpath(alt_dir))
        self.assertEqual([w["name"] for w in data["wallpapers"]], ["mountain"])

        with open(self.config.settings_file, "r", encoding="utf-8") as fp:
            self.assertEqual(json.load(fp)["wallpaper_dir"], os.path.realpath(alt_dir))

        status_bad, _, _ = self._request(
            "POST",
            "/api/set_wallpaper_dir",
            data={"path": "/nonexistent/folder/12345"},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status_bad, 400)

    # ----------------- Core Security Regression Tests -----------------
    def test_health_check_public(self):
        status, _, body = self._request("GET", "/api/health")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body).get("status"), "healthy")

    def test_no_cors_headers_and_options_rejected(self):
        status, headers, _ = self._request("OPTIONS", "/api/state")
        self.assertEqual(status, 405)
        self.assertNotIn("access-control-allow-origin", [k.lower() for k in headers.keys()])

    def test_unauthenticated_request_blocked(self):
        status, _, body = self._request("GET", "/api/state")
        self.assertEqual(status, 401)
        self.assertEqual(json.loads(body).get("error"), "unauthorized")

    def test_foreign_origin_blocked(self):
        status, _, _ = self._request(
            "GET", "/api/health", headers={"Origin": "https://attacker.example.com"}
        )
        self.assertEqual(status, 403)

    def test_invalid_host_header_blocked(self):
        status, _, _ = self._request(
            "GET", "/api/health", headers={"Host": "attacker.example.com"}
        )
        self.assertEqual(status, 403)

    def test_state_changing_get_rejected(self):
        status, _, _ = self._request(
            "GET", "/api/set_brightness", headers={"X-VirtualNotch-Token": self.token}
        )
        self.assertEqual(status, 405)

    def test_unknown_route_returns_404(self):
        status, _, _ = self._request(
            "POST",
            "/api/nonexistent_action",
            data={"x": 1},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 404)

    def test_directory_traversal_path_blocked(self):
        status, _, body = self._request(
            "POST",
            "/api/set_wallpaper",
            data={"path": "../../../etc/passwd"},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 403)
        self.assertEqual(json.loads(body).get("error"), "path_outside_allowed_directory")

    def test_non_image_extension_blocked(self):
        safe_non_image = os.path.join(self.wallpaper_dir, "malicious.sh")
        status, _, body = self._request(
            "POST",
            "/api/set_wallpaper",
            data={"path": safe_non_image},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body).get("error"), "unsupported_image_extension")

    def test_malformed_json_returns_400(self):
        status, _, body = self._request(
            "POST",
            "/api/set_brightness",
            data="{invalid_json}",
            headers={"X-VirtualNotch-Token": self.token, "Content-Type": "application/json"},
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body).get("error"), "malformed_json")

    def test_non_numeric_parameters_return_400(self):
        status, _, body = self._request(
            "POST",
            "/api/set_brightness",
            data={"pct": "abc"},
            headers={"X-VirtualNotch-Token": self.token},
        )
        self.assertEqual(status, 400)
        self.assertEqual(json.loads(body).get("error"), "pct_must_be_integer")

    def test_oversized_payload_returns_413(self):
        oversized = {"text": "A" * (20 * 1024)}
        status, _, _ = self._request(
            "POST",
            "/api/copy_clipboard",
            data=oversized,
            headers={
                "X-VirtualNotch-Token": self.token,
                "X-VirtualNotch-Clipboard-OptIn": "true",
            },
        )
        self.assertEqual(status, 413)


if __name__ == "__main__":
    unittest.main()
