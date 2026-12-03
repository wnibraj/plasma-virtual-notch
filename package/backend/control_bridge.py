#!/usr/bin/env python3
"""
Dynamic Island Full Two-Way Control Bridge (Hardened Production Architecture)
Connects KDE Plasma QML safely and bidirectionally to:
- net.hadess.PowerProfiles (get/set profile: power-saver, balanced, performance)
- Solid BrightnessControl (get/set brightness via D-Bus)
- Klipper (on-demand opt-in history, set clipboard item, clear all history)
- NetworkManager (read real status)
- BlueZ (read real status across adapters)
- Wallpapers (list safe directory, get current, set via script with strict validation)
- Plasmoid toggle (open/close island directly to Wallpapers tab)

Security Properties:
- Bound strictly to 127.0.0.1
- Zero CORS headers (eliminates cross-origin browser access)
- Owner-only (0600) session token in XDG_RUNTIME_DIR (no unauthenticated HTTP token endpoint)
- Host, Origin, Referer, and Sec-Fetch header validation against DNS rebinding and browsers
- Strict route table with 404/405 error enforcement
- Content-Length validation with 16 KiB maximum body cap
- Content-Type enforcement (application/json)
- Strict path canonicalization preventing directory traversal & symlink escapes
- Kernel-held flock instance lock (no PID-based signaling) and bounded graceful shutdown
- Structured logging to journald/stderr (never logs secrets)
"""

import fcntl
import json
import logging
import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import threading
import urllib.parse
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

# ----------------- Version & Constants -----------------
VERSION = "2.0.0"
DEFAULT_PORT = 19842
MAX_BODY_BYTES = 16384  # 16 KiB maximum payload
ALLOWED_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".jxl", ".avif", ".bmp"}
BLOCKED_DIR_PREFIXES = ("/proc", "/sys", "/dev")

logger = logging.getLogger("DynamicIslandBridge")

# Check dbus-python availability without opening any bus connection at import time
DBUS_AVAILABLE = False
try:
    import dbus  # type: ignore
    DBUS_AVAILABLE = True
except ImportError:
    dbus = None


class BridgeAlreadyRunningError(RuntimeError):
    """Raised when another bridge instance already holds the kernel instance lock."""


@dataclass
class BridgeConfig:
    """Isolated runtime configuration for the control bridge (no import-time side effects)."""

    port: int = DEFAULT_PORT
    wallpaper_dir: str = field(
        default_factory=lambda: os.path.expanduser(
            os.environ.get("VIRTUALNOTCH_WALLPAPER_DIR", "~/Pictures/Wallpapers")
        )
    )
    set_wallpaper_script: str = field(
        default_factory=lambda: os.path.expanduser(
            os.environ.get("VIRTUALNOTCH_WALLPAPER_SCRIPT", "~/bin/set-dynamic-wallpaper.sh")
        )
    )
    plasma_config: str = field(
        default_factory=lambda: os.path.join(
            os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
            "plasma-org.kde.plasma.desktop-appletsrc",
        )
    )
    runtime_dir: str | None = None
    settings_file: str | None = None
    _lock: threading.RLock = field(default_factory=threading.RLock, init=False, repr=False, compare=False)

    def get_wallpaper_dir(self):
        with self._lock:
            return self.wallpaper_dir

    def set_wallpaper_dir(self, path):
        with self._lock:
            self.wallpaper_dir = path


class DefaultBusProvider:
    """Thread-safe D-Bus provider that initializes GLib/libdbus threading lazily on demand."""

    def __init__(self):
        self._dbus_available = DBUS_AVAILABLE
        self._init_lock = threading.Lock()
        self._threads_initialized = False
        self._session_lock = threading.RLock()
        self._system_lock = threading.RLock()

    @property
    def dbus_available(self):
        return self._dbus_available

    @property
    def session_lock(self):
        return self._session_lock

    @property
    def system_lock(self):
        return self._system_lock

    def _ensure_threads_init(self):
        if self._threads_initialized or not self._dbus_available or dbus is None:
            return
        with self._init_lock:
            if self._threads_initialized:
                return
            try:
                from dbus.mainloop.glib import threads_init as dbus_threads_init  # type: ignore
                dbus_threads_init()
            except Exception as e:
                logger.debug(f"dbus.mainloop.glib.threads_init skipped: {e}")
            self._threads_initialized = True

    def get_session_bus(self):
        if not self._dbus_available or dbus is None:
            return None
        self._ensure_threads_init()
        with self._session_lock:
            try:
                return dbus.SessionBus()
            except Exception as e:
                logger.debug(f"Session bus unavailable: {e}")
                return None

    def get_system_bus(self):
        if not self._dbus_available or dbus is None:
            return None
        self._ensure_threads_init()
        with self._system_lock:
            try:
                return dbus.SystemBus()
            except Exception as e:
                logger.debug(f"System bus unavailable: {e}")
                return None

    def make_interface(self, obj, iface_name):
        return dbus.Interface(obj, iface_name)


def _bus_lock(bus_provider, kind):
    attr = "session_lock" if kind == "session" else "system_lock"
    lock = getattr(bus_provider, attr, None)
    return lock if lock is not None else nullcontext()


# ----------------- Security: Token & Runtime Path -----------------
def resolve_runtime_dir(explicit_dir=None):
    """
    Resolve a single owner-only (0700) runtime directory for lock and token storage.
    Prefers XDG_RUNTIME_DIR/virtualnotch, falling back to XDG_STATE_HOME/virtualnotch.
    """
    if explicit_dir:
        os.makedirs(explicit_dir, mode=0o700, exist_ok=True)
        os.chmod(explicit_dir, 0o700)
        if os.stat(explicit_dir).st_uid != os.getuid():
            raise RuntimeError("Explicit runtime directory is not owned by current user")
        return explicit_dir

    uid = os.getuid()
    candidates = []
    xdg_runtime = os.environ.get("XDG_RUNTIME_DIR")
    if xdg_runtime and os.path.isdir(xdg_runtime):
        try:
            if os.stat(xdg_runtime).st_uid == uid:
                candidates.append(os.path.join(xdg_runtime, "virtualnotch"))
        except OSError:
            pass

    xdg_state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    candidates.append(os.path.join(xdg_state, "virtualnotch"))

    for target in candidates:
        try:
            os.makedirs(target, mode=0o700, exist_ok=True)
            os.chmod(target, 0o700)
            st = os.stat(target)
            if st.st_uid != uid:
                continue
            return target
        except OSError:
            continue

    raise RuntimeError("Could not create an owner-only runtime directory for Virtual Notch bridge")


def provision_token(runtime_dir, token=None):
    """
    Generate (or write provided) session token atomically to a single 0600 file
    inside the owner-only runtime directory. Never logs the token value.
    """
    if token is None:
        token = secrets.token_urlsafe(32)

    token_path = os.path.join(runtime_dir, "bridge.token")
    tmp_name = f".bridge.token.{os.getpid()}.{secrets.token_hex(6)}"
    tmp_path = os.path.join(runtime_dir, tmp_name)

    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL
    fd = os.open(tmp_path, flags, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fp:
            fp.write(token)
        os.chmod(tmp_path, 0o600)
        os.replace(tmp_path, token_path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise

    return token, token_path


# ----------------- Kernel-Held Instance Lock (No PID Signaling) -----------------
def acquire_instance_lock(runtime_dir):
    """
    Acquire a non-blocking exclusive kernel flock on bridge.lock.
    Never reads an existing PID to send signals.
    Returns (fd, lock_path) on success, raises BridgeAlreadyRunningError if locked.
    """
    lock_path = os.path.join(runtime_dir, "bridge.lock")
    flags = os.O_RDWR | os.O_CREAT
    fd = os.open(lock_path, flags, 0o600)
    try:
        os.chmod(lock_path, 0o600)
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except (BlockingIOError, OSError) as exc:
        os.close(fd)
        raise BridgeAlreadyRunningError(
            f"Another bridge instance already holds lock {lock_path}"
        ) from exc

    try:
        os.ftruncate(fd, 0)
        os.write(fd, f"{os.getpid()}\n".encode("ascii"))
    except OSError:
        pass
    return fd, lock_path


def release_instance_lock(fd, _lock_path=None):
    """Release only the kernel lock acquired by this process (preserve lock inode to avoid flock races)."""
    if fd is not None:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        try:
            os.close(fd)
        except OSError:
            pass


def _is_blocked_system_dir(canonical_path):
    for prefix in BLOCKED_DIR_PREFIXES:
        if canonical_path == prefix or canonical_path.startswith(prefix + os.sep):
            return True
    return False


def load_persisted_wallpaper_dir(config):
    if not config.settings_file or not os.path.isfile(config.settings_file):
        return
    try:
        with open(config.settings_file, "r", encoding="utf-8") as fp:
            data = json.load(fp)
        saved = data.get("wallpaper_dir")
        if isinstance(saved, str) and saved.strip():
            canonical = os.path.realpath(os.path.expanduser(saved))
            if os.path.isdir(canonical) and not _is_blocked_system_dir(canonical):
                config.set_wallpaper_dir(canonical)
    except Exception as e:
        logger.debug(f"Could not load persisted wallpaper_dir: {e}")


def save_persisted_wallpaper_dir(config):
    if not config.settings_file:
        return
    tmp_path = None
    try:
        with config._lock:
            wallpaper_dir = config.wallpaper_dir
            parent = os.path.dirname(config.settings_file)
            os.makedirs(parent, mode=0o700, exist_ok=True)
            tmp_path = os.path.join(parent, f".settings.{os.getpid()}.{secrets.token_hex(6)}.tmp")
            fd = os.open(tmp_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fp:
                json.dump({"wallpaper_dir": wallpaper_dir}, fp)
            os.chmod(tmp_path, 0o600)
            os.replace(tmp_path, config.settings_file)
            tmp_path = None
    except Exception as e:
        logger.warning(f"Could not persist wallpaper_dir: {e}")
        if tmp_path:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def list_directories(raw_path=""):
    target = os.path.expanduser(raw_path.strip()) if isinstance(raw_path, str) and raw_path.strip() else os.path.expanduser("~")
    try:
        canonical = os.path.realpath(target)
    except Exception:
        return {"ok": False, "error": "invalid_path"}, 400

    if _is_blocked_system_dir(canonical):
        return {"ok": False, "error": "forbidden_directory"}, 403
    if not os.path.isdir(canonical):
        return {"ok": False, "error": "directory_not_found"}, 404

    dirs = []
    try:
        with os.scandir(canonical) as it:
            for entry in it:
                if entry.name.startswith("."):
                    continue
                try:
                    if entry.is_dir(follow_symlinks=True):
                        entry_real = os.path.realpath(entry.path)
                        if not _is_blocked_system_dir(entry_real):
                            dirs.append({"name": entry.name, "path": entry_real})
                except OSError:
                    continue
    except PermissionError:
        return {"ok": False, "error": "permission_denied"}, 403
    except Exception as e:
        logger.error(f"Failed listing directories in {canonical}: {e}")
        return {"ok": False, "error": "directory_read_failed"}, 500

    dirs.sort(key=lambda d: d["name"].lower())
    parent = os.path.dirname(canonical)
    if parent == canonical:
        parent = ""
    return {
        "ok": True,
        "path": canonical,
        "parent": parent,
        "home": os.path.expanduser("~"),
        "dirs": dirs,
    }, 200


def set_wallpaper_directory(raw_path, config):
    if not raw_path or not isinstance(raw_path, str):
        return {"ok": False, "error": "missing_or_invalid_path"}, 400

    try:
        canonical = os.path.realpath(os.path.expanduser(raw_path.strip()))
    except Exception:
        return {"ok": False, "error": "invalid_path"}, 400

    if _is_blocked_system_dir(canonical):
        return {"ok": False, "error": "forbidden_directory"}, 403
    if not os.path.isdir(canonical):
        return {"ok": False, "error": "directory_not_found"}, 400

    config.set_wallpaper_dir(canonical)
    save_persisted_wallpaper_dir(config)
    logger.info(f"Wallpaper directory switched to {canonical}")
    return {
        "ok": True,
        "wallpaper_dir": canonical,
        "wallpapers": get_wallpapers(config),
        "current_wallpaper": get_current_wallpaper(config),
    }, 200


# ----------------- Real System State Operations -----------------
def get_wallpapers(config):
    wallpaper_dir = config.get_wallpaper_dir()
    if not os.path.isdir(wallpaper_dir):
        return []

    files = []
    try:
        with os.scandir(wallpaper_dir) as it:
            for entry in it:
                if entry.is_file():
                    ext = os.path.splitext(entry.name)[1].lower()
                    if ext in ALLOWED_EXTENSIONS:
                        files.append(entry.path)
                        if len(files) >= 5000:
                            break
    except Exception as e:
        logger.error(f"Failed scanning wallpapers in {wallpaper_dir}: {e}")
        return []

    def sort_key(f):
        base = os.path.splitext(os.path.basename(f))[0]
        return (0, int(base)) if base.isdigit() else (1, base.lower())

    files.sort(key=sort_key)
    return [
        {
            "name": os.path.splitext(os.path.basename(f))[0],
            "filename": os.path.basename(f),
            "path": f,
            "url": Path(f).as_uri(),
        }
        for f in files
    ]


def get_current_wallpaper(config):
    try:
        if os.path.isfile(config.plasma_config):
            with open(config.plasma_config, "r", encoding="utf-8", errors="ignore") as fp:
                for line in fp:
                    if line.startswith("Image=file://"):
                        raw_uri = line.strip().split("Image=", 1)[1]
                        parsed_path = urllib.parse.unquote(raw_uri.replace("file://", ""))
                        return parsed_path
    except Exception as e:
        logger.debug(f"Could not read current wallpaper from config: {e}")
    return ""


def set_wallpaper_image(image_path, config):
    if not image_path or not isinstance(image_path, str):
        return {"ok": False, "error": "invalid_path_parameter"}, 400

    try:
        allowed_base = os.path.realpath(config.get_wallpaper_dir())
        canonical_target = os.path.realpath(os.path.expanduser(image_path))

        common = os.path.commonpath([canonical_target, allowed_base])
        in_subtree = canonical_target != allowed_base and (
            allowed_base == os.sep or canonical_target.startswith(allowed_base + os.sep)
        )
        if common != allowed_base or not in_subtree:
            logger.warning(f"Forbidden wallpaper path access attempted: {image_path}")
            return {"ok": False, "error": "path_outside_allowed_directory"}, 403

        ext = os.path.splitext(canonical_target)[1].lower()
        if ext not in ALLOWED_EXTENSIONS:
            return {"ok": False, "error": "unsupported_image_extension"}, 400

        if not os.path.isfile(canonical_target):
            return {"ok": False, "error": "file_not_found"}, 404

        if not os.path.isfile(config.set_wallpaper_script):
            apply_bin = shutil.which("plasma-apply-wallpaperimage") or "/usr/bin/plasma-apply-wallpaperimage"
            if os.path.isfile(apply_bin):
                res = subprocess.run([apply_bin, canonical_target], timeout=10, capture_output=True, text=True)
                if res.returncode == 0:
                    return {"ok": True, "path": canonical_target, "method": "plasma-apply-wallpaperimage"}, 200
                return {"ok": False, "error": f"plasma_apply_failed: {res.stderr.strip()}"}, 500
            return {"ok": False, "error": "wallpaper_script_unavailable"}, 503

        proc = subprocess.run(
            ["/usr/bin/bash", config.set_wallpaper_script, canonical_target],
            timeout=15,
            capture_output=True,
            text=True,
        )
        if proc.returncode == 0:
            logger.info(f"Wallpaper successfully set to {canonical_target}")
            return {"ok": True, "path": canonical_target}, 200
        logger.error(f"Wallpaper script failed (code {proc.returncode}): {proc.stderr.strip()}")
        return {"ok": False, "error": "script_execution_failed"}, 500

    except subprocess.TimeoutExpired:
        logger.error("Wallpaper application timed out after 15s")
        return {"ok": False, "error": "timeout"}, 504
    except Exception:
        logger.exception("Unexpected error in set_wallpaper_image")
        return {"ok": False, "error": "internal_error"}, 500


def toggle_island_tab(bus_provider, tab_index=3):
    if isinstance(tab_index, bool) or not isinstance(tab_index, int) or not (0 <= tab_index <= 3):
        return {"ok": False, "error": "tab_must_be_integer_0_3"}, 400

    with _bus_lock(bus_provider, "session"):
        sbus = bus_provider.get_session_bus()
        if not sbus:
            return {"ok": False, "error": "session_bus_unavailable"}, 503

        try:
            ps = sbus.get_object("org.kde.plasmashell", "/PlasmaShell")
            iface = bus_provider.make_interface(ps, "org.kde.PlasmaShell")
            seq = secrets.token_hex(4)
            script = (
                "var c = panels().concat(desktops());"
                "for (var i = 0; i < c.length; i++) {"
                "var w = c[i].widgets('io.github.wnibraj.virtualnotch');"
                "for (var j = 0; j < w.length; j++) {"
                "w[j].currentConfigGroup = ['General'];"
                f"w[j].writeConfig('toggleCommand', '{tab_index}:{seq}');"
                "w[j].reloadConfig();"
                "}}"
            )
            iface.evaluateScript(script)
            return {"ok": True, "tab": tab_index}, 200
        except Exception as e:
            logger.error(f"toggle_island_tab failed: {e}")
            return {"ok": False, "error": "dbus_script_failed"}, 502


def _query_running_docker_containers(sock_path, timeout=0.4):
    """Query the Docker Engine HTTP API over a Unix socket for active containers."""
    if not sock_path or not os.path.exists(sock_path):
        return None
    s = None
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(timeout)
        s.connect(sock_path)
        s.sendall(b"GET /containers/json HTTP/1.0\r\nHost: localhost\r\n\r\n")
        chunks = []
        total = 0
        max_bytes = 512 * 1024
        while total < max_bytes:
            chunk = s.recv(4096)
            if not chunk:
                break
            chunks.append(chunk)
            total += len(chunk)
        raw = b"".join(chunks).decode("utf-8", "replace")
        head, sep, body = raw.partition("\r\n\r\n")
        if not sep:
            return None
        status_line = head.splitlines()[0] if head else ""
        if " 200 " not in status_line:
            return None
        parsed = json.loads(body)
        return len(parsed) if isinstance(parsed, list) else None
    except Exception:
        return None
    finally:
        if s is not None:
            try:
                s.close()
            except OSError:
                pass


def check_docker_status(user_home=None, runtime_sockets=None):
    """Report Docker running only when Docker Desktop is active or containers are running."""
    home = user_home or os.path.expanduser("~")
    candidates = runtime_sockets if runtime_sockets is not None else [
        ("desktop", os.path.join(home, ".docker/desktop/docker.sock")),
        ("daemon", os.path.join(home, ".docker/run/docker.sock")),
        ("daemon", "/var/run/docker.sock"),
    ]
    for kind, sock in candidates:
        count = _query_running_docker_containers(sock)
        if count is None:
            continue
        if kind == "desktop":
            status = f"Docker Desktop ({count} running)" if count > 0 else "Docker Desktop Running"
            return {"running": True, "type": "desktop", "containers": count, "status": status}
        if count > 0:
            label = "1 container" if count == 1 else f"{count} containers"
            return {"running": True, "type": "daemon", "containers": count, "status": label}
        return {"running": False, "type": "daemon", "containers": 0, "status": "Docker Stopped"}

    for proc_name in ("docker-desktop", "com.docker.back"):
        try:
            proc = subprocess.run(
                ["pgrep", "-x", proc_name],
                capture_output=True,
                timeout=1,
            )
            if proc.returncode == 0 and proc.stdout.strip():
                return {"running": True, "type": "desktop", "containers": 0, "status": "Docker Desktop Running"}
        except Exception:
            pass

    return {"running": False, "type": None, "containers": 0, "status": "Docker Stopped"}


def hardware_thermal_state(sys_root=Path("/sys")):
    """Use package-specific hwmon limits and unambiguous DRM runtime power state."""
    def read(path):
        try:
            return path.read_text().strip()
        except OSError:
            return ""

    limits = {"high": None, "critical": None}
    for hwmon in (sys_root / "class/hwmon").glob("hwmon*"):
        if read(hwmon / "name") != "coretemp":
            continue
        for label in hwmon.glob("temp*_label"):
            if not read(label).startswith("Package id "):
                continue
            stem = label.name.removesuffix("_label")
            for key, suffix in (("high", "max"), ("critical", "crit")):
                raw = read(hwmon / f"{stem}_{suffix}")
                if raw.isdecimal() and int(raw) > 0:
                    value = int(raw) / 1000
                    limits[key] = min(limits[key], value) if limits[key] is not None else value

    cards = [p for p in (sys_root / "class/drm").glob("card*") if p.name[4:].isdigit()]
    limits["gpu_suspended"] = len(cards) == 1 and read(cards[0] / "device/power/runtime_status") == "suspended"
    return limits


def get_system_state(config, bus_provider):
    """
    Returns confirmed, non-fabricated system state.
    Never collects or returns clipboard history in routine snapshots (VN-04).
    """
    res = {
        "services_available": {
            "dbus": bus_provider.dbus_available,
            "power_profiles": False,
            "brightness": False,
            "clipboard": False,
            "network_manager": False,
            "bluetooth": False,
        },
        "power_profile": None,
        "brightness_pct": None,
        "wifi_enabled": None,
        "bt_powered": None,
        "docker": check_docker_status(),
        "current_wallpaper": get_current_wallpaper(config),
    }

    with _bus_lock(bus_provider, "system"):
        sysbus = bus_provider.get_system_bus()
        # 1. Power Profile
        if sysbus:
            try:
                pp = sysbus.get_object("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles")
                props = bus_provider.make_interface(pp, "org.freedesktop.DBus.Properties")
                profile = str(props.Get("net.hadess.PowerProfiles", "ActiveProfile"))
                res["power_profile"] = profile
                res["services_available"]["power_profiles"] = True
            except Exception as e:
                logger.debug(f"PowerProfiles query: {e}")

            # 4. NetworkManager Wi-Fi Status
            try:
                nm = sysbus.get_object("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager")
                props = bus_provider.make_interface(nm, "org.freedesktop.DBus.Properties")
                res["wifi_enabled"] = bool(props.Get("org.freedesktop.NetworkManager", "WirelessEnabled"))
                res["services_available"]["network_manager"] = True
            except Exception as e:
                logger.debug(f"NetworkManager query: {e}")

            # 5. BlueZ Status
            try:
                manager = sysbus.get_object("org.bluez", "/")
                om = bus_provider.make_interface(manager, "org.freedesktop.DBus.ObjectManager")
                objects = om.GetManagedObjects()
                for _path, interfaces in objects.items():
                    if "org.bluez.Adapter1" in interfaces:
                        res["bt_powered"] = bool(interfaces["org.bluez.Adapter1"].get("Powered", False))
                        res["services_available"]["bluetooth"] = True
                        break
            except Exception as e:
                logger.debug(f"BlueZ query: {e}")

    with _bus_lock(bus_provider, "session"):
        sbus = bus_provider.get_session_bus()
        # 2. Brightness
        if sbus:
            try:
                solid = sbus.get_object(
                    "org.kde.Solid.PowerManagement",
                    "/org/kde/Solid/PowerManagement/Actions/BrightnessControl",
                )
                b_iface = bus_provider.make_interface(
                    solid, "org.kde.Solid.PowerManagement.Actions.BrightnessControl"
                )
                cur = int(b_iface.brightness())
                mx = int(b_iface.brightnessMax())
                if mx > 0:
                    res["brightness_pct"] = int(round((cur / mx) * 100))
                    res["services_available"]["brightness"] = True
            except Exception as e:
                logger.debug(f"Brightness query: {e}")

            # 3. Klipper availability check ONLY (never read clipboard history in snapshots!)
            try:
                has_owner = False
                if hasattr(sbus, "name_has_owner"):
                    has_owner = bool(sbus.name_has_owner("org.kde.klipper"))
                else:
                    sbus.get_object("org.kde.klipper", "/klipper")
                    has_owner = True
                res["services_available"]["clipboard"] = has_owner
            except Exception as e:
                logger.debug(f"Klipper availability query: {e}")

    return res, 200


def get_clipboard_history(bus_provider, limit=15):
    """On-demand opt-in clipboard history fetch from Klipper."""
    with _bus_lock(bus_provider, "session"):
        sbus = bus_provider.get_session_bus()
        if not sbus:
            return {"ok": False, "error": "session_bus_unavailable", "clipboard_history": []}, 503

        try:
            klipper = sbus.get_object("org.kde.klipper", "/klipper")
            k_iface = bus_provider.make_interface(klipper, "org.kde.klipper.klipper")
            hist = [str(item) for item in k_iface.getClipboardHistoryMenu()[:limit]]
            return {"ok": True, "clipboard_history": hist}, 200
        except Exception as e:
            logger.debug(f"Klipper history query failed: {e}")
            return {"ok": False, "error": "klipper_unavailable", "clipboard_history": []}, 503


def set_system_power_profile(bus_provider, profile):
    if profile not in ("power-saver", "balanced", "performance"):
        return {"ok": False, "error": "invalid_profile_name"}, 400

    with _bus_lock(bus_provider, "system"):
        sysbus = bus_provider.get_system_bus()
        if not sysbus:
            return {"ok": False, "error": "system_bus_unavailable"}, 503

        try:
            pp = sysbus.get_object("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles")
            props = bus_provider.make_interface(pp, "org.freedesktop.DBus.Properties")
            props.Set("net.hadess.PowerProfiles", "ActiveProfile", str(profile))
            effective = str(props.Get("net.hadess.PowerProfiles", "ActiveProfile"))
            logger.info(f"Power profile set to {effective}")
            return {"ok": True, "power_profile": effective}, 200
        except Exception as e:
            logger.error(f"Failed setting power profile to {profile}: {e}")
            return {"ok": False, "error": "failed_setting_profile"}, 502


def set_system_brightness(bus_provider, pct):
    if not isinstance(pct, int) or isinstance(pct, bool) or not (0 <= pct <= 100):
        return {"ok": False, "error": "pct_must_be_integer_0_100"}, 400

    with _bus_lock(bus_provider, "session"):
        sbus = bus_provider.get_session_bus()
        if not sbus:
            return {"ok": False, "error": "session_bus_unavailable"}, 503

        try:
            solid = sbus.get_object(
                "org.kde.Solid.PowerManagement",
                "/org/kde/Solid/PowerManagement/Actions/BrightnessControl",
            )
            b_iface = bus_provider.make_interface(
                solid, "org.kde.Solid.PowerManagement.Actions.BrightnessControl"
            )
            mx = int(b_iface.brightnessMax())
            if mx <= 0:
                return {"ok": False, "error": "brightness_unavailable"}, 503
            val = int(round((pct / 100.0) * mx))
            b_iface.setBrightness(val)
            cur = int(b_iface.brightness())
            effective_pct = int(round((cur / mx) * 100))
            logger.info(f"Display brightness set to {effective_pct}% (requested {pct}%, value {cur}/{mx})")
            return {"ok": True, "brightness_pct": effective_pct}, 200
        except Exception as e:
            logger.error(f"Failed setting brightness to {pct}: {e}")
            return {"ok": False, "error": "failed_setting_brightness"}, 502


def copy_to_clipboard(bus_provider, text):
    if not isinstance(text, str):
        return {"ok": False, "error": "text_must_be_string"}, 400

    with _bus_lock(bus_provider, "session"):
        sbus = bus_provider.get_session_bus()
        if not sbus:
            return {"ok": False, "error": "session_bus_unavailable"}, 503

        try:
            klipper = sbus.get_object("org.kde.klipper", "/klipper")
            k_iface = bus_provider.make_interface(klipper, "org.kde.klipper.klipper")
            k_iface.setClipboardContents(text)
            return {"ok": True, "length": len(text)}, 200
        except Exception as e:
            logger.error(f"Failed copying to clipboard: {e}")
            return {"ok": False, "error": "klipper_error"}, 502


def clear_system_clipboard(bus_provider):
    with _bus_lock(bus_provider, "session"):
        sbus = bus_provider.get_session_bus()
        if not sbus:
            return {"ok": False, "error": "session_bus_unavailable"}, 503

        try:
            klipper = sbus.get_object("org.kde.klipper", "/klipper")
            k_iface = bus_provider.make_interface(klipper, "org.kde.klipper.klipper")
            k_iface.clearClipboardHistory()
            logger.info("Clipboard history cleared via Klipper")
            return {"ok": True}, 200
        except Exception as e:
            logger.error(f"Failed clearing clipboard history: {e}")
            return {"ok": False, "error": "klipper_error"}, 502


# ----------------- HTTP Server & Handler -----------------
class ThreadedHTTPServer(HTTPServer):
    allow_reuse_address = True

    def __init__(
        self,
        server_address,
        RequestHandlerClass,
        config=None,
        session_token=None,
        bus_provider=None,
        runtime_dir=None,
        max_workers=16,
    ):
        self.bridge_config = config or BridgeConfig(port=server_address[1])
        self.bus_provider = bus_provider or DefaultBusProvider()
        self.runtime_dir = runtime_dir
        self._token_lock = threading.Lock()
        self.session_token = session_token
        self._executor = ThreadPoolExecutor(max_workers=max_workers, thread_name_prefix="bridge-http")
        super().__init__(server_address, RequestHandlerClass)

    def _process_request_thread(self, request, client_address):
        try:
            self.finish_request(request, client_address)
        except Exception:
            self.handle_error(request, client_address)
        finally:
            self.shutdown_request(request)

    def process_request(self, request, client_address):
        self._executor.submit(self._process_request_thread, request, client_address)

    def server_close(self):
        try:
            super().server_close()
        finally:
            self._executor.shutdown(wait=True, cancel_futures=False)

    def get_session_token(self):
        with self._token_lock:
            return self.session_token

    def rotate_token(self, new_token=None):
        with self._token_lock:
            if self.runtime_dir:
                tok, _ = provision_token(self.runtime_dir, token=new_token)
            else:
                tok = new_token or secrets.token_urlsafe(32)
            self.session_token = tok
            return tok


class HardenedBridgeHandler(BaseHTTPRequestHandler):
    server_version = f"VirtualNotchBridge/{VERSION}"
    timeout = 5.0

    def _send_json(self, status_code, data):
        self._response_started = True
        body = json.dumps(data).encode("utf-8")
        try:
            self.send_response(status_code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            # Strictly NO Access-Control-Allow-Origin headers
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError) as exc:
            logger.debug(f"Client disconnected before response completed: {exc}")

    def _validate_request(self):
        """
        Validates Host, browser-isolation headers, and owner-provisioned Session Token.
        Returns True if authorized, False otherwise (sends response).
        """
        host = self.headers.get("Host", "").lower()
        server_port = self.server.server_address[1]
        valid_hosts = (
            f"127.0.0.1:{server_port}",
            f"localhost:{server_port}",
            "127.0.0.1",
            "localhost",
        )
        if host not in valid_hosts:
            logger.warning(f"Rejected request with invalid Host: {host}")
            self._send_json(403, {"error": "forbidden_host"})
            return False

        # Block browser-originated requests unconditionally
        origin = self.headers.get("Origin")
        referer = self.headers.get("Referer")
        sec_site = self.headers.get("Sec-Fetch-Site")
        sec_mode = self.headers.get("Sec-Fetch-Mode")
        if origin or referer or sec_site or sec_mode:
            logger.warning("Rejected browser-context request")
            self._send_json(403, {"error": "forbidden_origin"})
            return False

        # Health endpoint is public on loopback (read-only status, no secrets/data)
        route_path = urllib.parse.urlsplit(self.path).path
        if route_path == "/api/health":
            return True

        # Unauthenticated HTTP token delivery is permanently disabled (VN-03)
        if route_path == "/api/auth/token":
            self._send_json(403, {"error": "token_endpoint_disabled"})
            return False

        # Validate owner-only session token
        token = self.headers.get("X-VirtualNotch-Token")
        if not token:
            auth_header = self.headers.get("Authorization", "")
            if auth_header.startswith("Bearer "):
                token = auth_header[7:].strip()

        expected_token = self.server.get_session_token()
        if not token or not expected_token or not secrets.compare_digest(token, expected_token):
            logger.warning("Rejected unauthenticated request missing valid X-VirtualNotch-Token")
            self._send_json(401, {"error": "unauthorized"})
            return False

        return True

    def do_OPTIONS(self):
        self.send_response(405)
        self.end_headers()

    def do_GET(self):
        self._response_started = False
        try:
            if not self._validate_request():
                return

            config = self.server.bridge_config
            bus_provider = self.server.bus_provider
            parsed = urllib.parse.urlsplit(self.path)
            route_path = parsed.path

            if route_path == "/api/health":
                self._send_json(
                    200,
                    {
                        "status": "healthy",
                        "version": VERSION,
                        "dbus_available": bus_provider.dbus_available,
                    },
                )
            elif route_path == "/api/thermal":
                thermal_payload = hardware_thermal_state()
                thermal_payload["docker"] = check_docker_status()
                self._send_json(200, thermal_payload)
            elif route_path == "/api/state":
                data, code = get_system_state(config, bus_provider)
                self._send_json(code, data)
            elif route_path == "/api/clipboard":
                if self.headers.get("X-VirtualNotch-Clipboard-OptIn", "").lower() != "true":
                    self._send_json(403, {"error": "clipboard_opt_in_required"})
                    return
                data, code = get_clipboard_history(bus_provider)
                self._send_json(code, data)
            elif route_path == "/api/wallpapers":
                data = {
                    "wallpaper_dir": config.get_wallpaper_dir(),
                    "wallpapers": get_wallpapers(config),
                    "current_wallpaper": get_current_wallpaper(config),
                }
                self._send_json(200, data)
            elif route_path == "/api/list_dirs":
                qs = urllib.parse.parse_qs(parsed.query)
                dir_param = qs.get("path", [""])[0]
                data, code = list_directories(dir_param)
                self._send_json(code, data)
            elif (
                route_path.startswith("/api/set_")
                or route_path == "/api/clear_clipboard"
                or route_path == "/api/copy_clipboard"
                or route_path == "/api/toggle_island"
            ):
                self._send_json(
                    405,
                    {
                        "error": "method_not_allowed",
                        "message": "State-changing actions require POST",
                    },
                )
            else:
                self._send_json(404, {"error": "not_found"})
        except Exception:
            logger.exception("Unexpected exception in do_GET")
            if not getattr(self, "_response_started", False):
                self._send_json(500, {"error": "internal_server_error"})

    def do_POST(self):
        self._response_started = False
        try:
            if not self._validate_request():
                return

            route_path = urllib.parse.urlsplit(self.path).path

            ct = self.headers.get("Content-Type", "").lower()
            if "application/json" not in ct:
                self._send_json(
                    415,
                    {"error": "unsupported_media_type", "expected": "application/json"},
                )
                return

            cl_header = self.headers.get("Content-Length")
            if not cl_header:
                self._send_json(400, {"error": "missing_content_length"})
                return

            try:
                content_length = int(cl_header)
            except ValueError:
                self._send_json(400, {"error": "invalid_content_length"})
                return

            if content_length < 0 or content_length > MAX_BODY_BYTES:
                self._send_json(
                    413, {"error": "payload_too_large", "max_bytes": MAX_BODY_BYTES}
                )
                return

            body = self.rfile.read(content_length) if content_length > 0 else b"{}"
            try:
                req_data = json.loads(body.decode("utf-8")) if body else {}
            except Exception:
                self._send_json(400, {"error": "malformed_json"})
                return

            if not isinstance(req_data, dict):
                self._send_json(400, {"error": "payload_must_be_json_object"})
                return

            config = self.server.bridge_config
            bus_provider = self.server.bus_provider

            if route_path == "/api/set_wallpaper":
                path = req_data.get("path")
                if not path or not isinstance(path, str):
                    self._send_json(400, {"error": "missing_or_invalid_path"})
                    return
                data, code = set_wallpaper_image(path, config)
                self._send_json(code, data)

            elif route_path == "/api/set_wallpaper_dir":
                path = req_data.get("path")
                if not path or not isinstance(path, str):
                    self._send_json(400, {"error": "missing_or_invalid_path"})
                    return
                data, code = set_wallpaper_directory(path, config)
                self._send_json(code, data)

            elif route_path == "/api/set_brightness":
                pct = req_data.get("pct")
                if pct is None:
                    self._send_json(400, {"error": "missing_pct"})
                    return
                if isinstance(pct, bool):
                    self._send_json(400, {"error": "pct_must_be_integer"})
                    return
                try:
                    pct_int = int(pct)
                except (ValueError, TypeError):
                    self._send_json(400, {"error": "pct_must_be_integer"})
                    return
                data, code = set_system_brightness(bus_provider, pct_int)
                self._send_json(code, data)

            elif route_path == "/api/set_power_profile":
                profile = req_data.get("profile")
                if not profile or not isinstance(profile, str):
                    self._send_json(400, {"error": "missing_or_invalid_profile"})
                    return
                data, code = set_system_power_profile(bus_provider, profile)
                self._send_json(code, data)

            elif route_path == "/api/copy_clipboard":
                if self.headers.get("X-VirtualNotch-Clipboard-OptIn", "").lower() != "true":
                    self._send_json(403, {"error": "clipboard_opt_in_required"})
                    return
                text = req_data.get("text")
                if text is None or not isinstance(text, str):
                    self._send_json(400, {"error": "missing_or_invalid_text"})
                    return
                data, code = copy_to_clipboard(bus_provider, text)
                self._send_json(code, data)

            elif route_path == "/api/clear_clipboard":
                if self.headers.get("X-VirtualNotch-Clipboard-OptIn", "").lower() != "true":
                    self._send_json(403, {"error": "clipboard_opt_in_required"})
                    return
                data, code = clear_system_clipboard(bus_provider)
                self._send_json(code, data)

            elif route_path == "/api/toggle_island":
                tab = req_data.get("tab", 3)
                if isinstance(tab, bool):
                    self._send_json(400, {"error": "tab_must_be_integer_0_3"})
                    return
                try:
                    tab_int = int(tab)
                except (ValueError, TypeError):
                    self._send_json(400, {"error": "tab_must_be_integer_0_3"})
                    return
                data, code = toggle_island_tab(bus_provider, tab_int)
                self._send_json(code, data)

            elif route_path in (
                "/api/state",
                "/api/wallpapers",
                "/api/health",
                "/api/clipboard",
                "/api/thermal",
                "/api/list_dirs",
            ):
                self._send_json(
                    405,
                    {
                        "error": "method_not_allowed",
                        "message": "Read-only endpoints require GET",
                    },
                )
            else:
                self._send_json(404, {"error": "not_found"})

        except Exception:
            logger.exception("Unexpected exception in do_POST")
            if not getattr(self, "_response_started", False):
                self._send_json(500, {"error": "internal_server_error"})

    def log_message(self, format, *args):
        logger.debug(f"{self.address_string()} - {format % args}")


# ----------------- Daemon Lifecycle -----------------
def configure_logging():
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s [%(levelname)s] [DynamicIslandBridge]: %(message)s",
    )


def run_server(port=DEFAULT_PORT, config=None):
    configure_logging()
    if not DBUS_AVAILABLE:
        logger.warning(
            "dbus-python is not installed. System D-Bus features will report unavailable. "
            "Install python3-dbus via package manager."
        )

    cfg = config or BridgeConfig(port=port)
    if not cfg.settings_file:
        xdg_state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
        cfg.settings_file = os.path.join(xdg_state, "virtualnotch", "settings.json")
    load_persisted_wallpaper_dir(cfg)
    runtime_dir = resolve_runtime_dir(cfg.runtime_dir)
    lock_fd, lock_path = acquire_instance_lock(runtime_dir)

    server = None
    try:
        token, _token_path = provision_token(runtime_dir)
        try:
            server = ThreadedHTTPServer(
                ("127.0.0.1", port),
                HardenedBridgeHandler,
                config=cfg,
                session_token=token,
                runtime_dir=runtime_dir,
            )
        except OSError as exc:
            logger.error(f"Could not bind control bridge on 127.0.0.1:{port}: {exc}")
            raise SystemExit(1) from exc

        stop_event = threading.Event()
        rotate_requested = threading.Event()

        def shutdown_signal_handler(signum, _frame):
            logger.info(f"Received termination signal ({signum}). Shutting down gracefully...")
            stop_event.set()

        def sighup_handler(_signum, _frame):
            rotate_requested.set()

        signal.signal(signal.SIGTERM, shutdown_signal_handler)
        signal.signal(signal.SIGINT, shutdown_signal_handler)
        if hasattr(signal, "SIGHUP"):
            signal.signal(signal.SIGHUP, sighup_handler)

        serve_thread = threading.Thread(
            target=server.serve_forever, kwargs={"poll_interval": 0.25}, daemon=True
        )
        serve_thread.start()
        logger.info(f"Virtual Notch Control Bridge v{VERSION} listening on http://127.0.0.1:{port}")

        while not stop_event.is_set():
            stop_event.wait(0.25)
            if rotate_requested.is_set():
                rotate_requested.clear()
                server.rotate_token()
                logger.info("Rotated bridge session token")

        server.shutdown()
        serve_thread.join(timeout=2.0)
    finally:
        if server is not None:
            try:
                server.server_close()
            except Exception:
                pass
        release_instance_lock(lock_fd, lock_path)


if __name__ == "__main__":
    if "--daemon" in sys.argv or len(sys.argv) == 1:
        try:
            run_server()
        except BridgeAlreadyRunningError as err:
            configure_logging()
            logger.error(str(err))
            sys.exit(1)
    elif len(sys.argv) > 1 and sys.argv[1] == "--health":
        print(json.dumps({"status": "installed", "version": VERSION}))
    else:
        print("Usage: control_bridge.py [--daemon | --health]")
