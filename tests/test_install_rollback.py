#!/usr/bin/env python3
"""
Disposable-environment tests for install.sh and uninstall.sh (VN-06):
- Custom XDG_DATA_HOME service ExecStart resolution
- Zero mutations to the source tree
- Injected failure rollback restores previous deployment
- Idempotent double-run of uninstall.sh removes all owned token/runtime/state/config/data dirs
"""

from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
import stat
import subprocess
import tempfile
import threading
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def _write_exe(path, content):
    with open(path, "w", encoding="utf-8") as fp:
        fp.write(content)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


class TestInstallAndRollback(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.bin_dir = os.path.join(self.tmpdir.name, "bin")
        self.home_dir = os.path.join(self.tmpdir.name, "home")
        self.data_home = os.path.join(self.tmpdir.name, "custom_data")
        self.config_home = os.path.join(self.tmpdir.name, "custom_config")
        self.state_home = os.path.join(self.tmpdir.name, "custom_state")
        self.runtime_dir = os.path.join(self.tmpdir.name, "custom_runtime")
        for d in (
            self.bin_dir,
            self.home_dir,
            self.data_home,
            self.config_home,
            self.state_home,
            self.runtime_dir,
        ):
            os.makedirs(d, mode=0o700, exist_ok=True)

        self._create_shims()

    def tearDown(self):
        self.tmpdir.cleanup()

    def _create_shims(self):
        _write_exe(
            os.path.join(self.bin_dir, "kpackagetool6"),
            """#!/usr/bin/env bash
set -e
if [ "$2" = "Plasma/Applet" ]; then
    BASE="${XDG_DATA_HOME}/plasma/plasmoids"
    ID="io.github.wnibraj.virtualnotch"
elif [ "$2" = "KWin/Script" ]; then
    BASE="${XDG_DATA_HOME}/kwin/scripts"
    ID="virtualnotch"
fi
case "$3" in
    -i|-u)
        mkdir -p "$BASE"
        rm -rf "$BASE/$ID"
        cp -a "$4" "$BASE/$ID"
        ;;
    -s)
        [ -d "$BASE/$4" ] || exit 1
        echo "$BASE/$4"
        ;;
    -r)
        rm -rf "$BASE/$4"
        ;;
esac
""",
        )
        _write_exe(os.path.join(self.bin_dir, "kwriteconfig6"), "#!/usr/bin/env bash\nexit 0\n")
        _write_exe(
            os.path.join(self.bin_dir, "busctl"),
            """#!/usr/bin/env bash
if [[ "$*" == *"evaluateScript"* ]]; then
    if [[ "$*" == *"WIDGETS_ARE_UNLOCKED"* ]]; then
        echo 's "WIDGETS_ARE_UNLOCKED"'
    else
        echo 's "CONFIG_OK 1"'
    fi
elif [[ "$*" == *"isScriptLoaded"* ]]; then
    echo 'b true'
fi
exit 0
""",
        )
        _write_exe(
            os.path.join(self.bin_dir, "systemctl"),
            """#!/usr/bin/env bash
exit 0
""",
        )

    def _env(self):
        return {
            "PATH": f"{self.bin_dir}:{os.environ.get('PATH', '/usr/bin:/bin')}",
            "HOME": self.home_dir,
            "XDG_DATA_HOME": self.data_home,
            "XDG_CONFIG_HOME": self.config_home,
            "XDG_STATE_HOME": self.state_home,
            "XDG_RUNTIME_DIR": self.runtime_dir,
            "XDG_SESSION_TYPE": "wayland",
        }

    def test_fresh_install_resolves_custom_xdg_execstart_and_preserves_source_tree(self):
        """Fresh install writes custom XDG_DATA_HOME ExecStart without mutating the source tree (VN-06)."""
        before_bridge = open(os.path.join(REPO_ROOT, "backend", "control_bridge.py"), "rb").read()

        class _HealthHandler(BaseHTTPRequestHandler):
            def do_GET(self):
                body = json.dumps({"status": "healthy"}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_args):
                pass

        srv = HTTPServer(("127.0.0.1", 0), _HealthHandler)
        port = srv.server_address[1]
        srv_thread = threading.Thread(target=srv.serve_forever, daemon=True)
        srv_thread.start()

        try:
            env = {**self._env(), "VIRTUALNOTCH_BRIDGE_PORT": str(port)}
            res = subprocess.run(
                ["bash", os.path.join(REPO_ROOT, "install.sh")],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stderr + res.stdout)

            unit_file = os.path.join(self.config_home, "systemd", "user", "virtualnotch-bridge.service")
            self.assertTrue(os.path.isfile(unit_file))
            with open(unit_file, "r", encoding="utf-8") as fp:
                unit_text = fp.read()
            expected_exec = f"ExecStart={self.data_home}/virtualnotch/control_bridge.py --daemon"
            self.assertIn(expected_exec, unit_text)

            after_bridge = open(os.path.join(REPO_ROOT, "backend", "control_bridge.py"), "rb").read()
            self.assertEqual(before_bridge, after_bridge)
            self.assertFalse(os.path.exists(os.path.join(REPO_ROOT, "package", "backend", "control_bridge.py.bak")))
        finally:
            if srv is not None:
                srv.shutdown()
                srv.server_close()
                srv_thread.join(timeout=2)

    def test_injected_failure_rolls_back_previous_installation(self):
        """Injected failure during install restores previous files and emits ROLLBACK_COMPLETE (VN-06)."""
        prev_bin_dir = os.path.join(self.data_home, "virtualnotch")
        prev_unit_dir = os.path.join(self.config_home, "systemd", "user")
        prev_plasmoid = os.path.join(self.data_home, "plasma", "plasmoids", "io.github.wnibraj.virtualnotch")
        os.makedirs(prev_bin_dir, exist_ok=True)
        os.makedirs(prev_unit_dir, exist_ok=True)
        os.makedirs(prev_plasmoid, exist_ok=True)

        with open(os.path.join(prev_bin_dir, "control_bridge.py"), "w", encoding="utf-8") as fp:
            fp.write("# PREVIOUS_BRIDGE_SENTINEL\n")
        with open(os.path.join(prev_unit_dir, "virtualnotch-bridge.service"), "w", encoding="utf-8") as fp:
            fp.write("[Service]\nExecStart=/previous/sentinel\n")
        with open(os.path.join(prev_plasmoid, "sentinel.txt"), "w", encoding="utf-8") as fp:
            fp.write("PREVIOUS_PLASMOID\n")

        res = subprocess.run(
            ["bash", os.path.join(REPO_ROOT, "install.sh"), "--inject-failure", "verify"],
            env=self._env(),
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("ROLLBACK_COMPLETE", res.stderr + res.stdout)

        # Previous artifacts must be restored
        with open(os.path.join(prev_bin_dir, "control_bridge.py"), "r", encoding="utf-8") as fp:
            self.assertIn("PREVIOUS_BRIDGE_SENTINEL", fp.read())
        with open(os.path.join(prev_unit_dir, "virtualnotch-bridge.service"), "r", encoding="utf-8") as fp:
            self.assertIn("/previous/sentinel", fp.read())
        self.assertTrue(os.path.isfile(os.path.join(prev_plasmoid, "sentinel.txt")))

    def test_uninstall_is_idempotent_and_cleans_all_owned_dirs(self):
        """Running uninstall.sh twice succeeds and removes all owned token/runtime/state/config/data dirs (VN-06)."""
        owned_dirs = [
            os.path.join(self.runtime_dir, "virtualnotch"),
            os.path.join(self.state_home, "virtualnotch"),
            os.path.join(self.config_home, "virtualnotch"),
            os.path.join(self.data_home, "virtualnotch"),
        ]
        for d in owned_dirs:
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "bridge.token"), "w", encoding="utf-8") as fp:
                fp.write("secret-token")

        for _ in range(2):
            res = subprocess.run(
                ["bash", os.path.join(REPO_ROOT, "uninstall.sh")],
                env=self._env(),
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stderr)

        for d in owned_dirs:
            self.assertFalse(os.path.exists(d), f"Expected {d} to be removed")


if __name__ == "__main__":
    unittest.main()
