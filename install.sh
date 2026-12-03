#!/usr/bin/env bash
# Virtual Notch installer for KDE Plasma 6 (Wayland).
# Installs for the current user only (no sudo). Safe to re-run: updates in place.
# Stages in a temp directory (never mutates the source tree) and rolls back on failure.
set -euo pipefail

ID="io.github.wnibraj.virtualnotch"
KWIN_ID="virtualnotch"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Options:  --city "Name"   show weather for this city on the notch ("" = turn weather off)
#           --inject-failure <stage>  (testing) inject failure at: applet|kwin|service|verify
CITY=""; CITY_SET=0
INJECT_FAILURE="${VIRTUALNOTCH_TEST_INJECT_FAILURE:-}"
while [ $# -gt 0 ]; do
    case "$1" in
        --city)   [ $# -ge 2 ] || { echo "--city needs a value" >&2; exit 1; }; CITY="$2"; CITY_SET=1; shift 2 ;;
        --city=*) CITY="${1#--city=}"; CITY_SET=1; shift ;;
        --inject-failure) [ $# -ge 2 ] || { echo "--inject-failure needs a stage" >&2; exit 1; }; INJECT_FAILURE="$2"; shift 2 ;;
        -h|--help) echo "Usage: ./install.sh [--city \"Your City\"]"; exit 0 ;;
        *) echo "Unknown option: $1 (try --help)" >&2; exit 1 ;;
    esac
done
CITY="$(printf '%s' "$CITY" | tr -d "'\\\"\n")"

say()  { printf '\033[1;35m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m xx\033[0m %s\n' "$*" >&2; exit 1; }

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
VIRTUALNOTCH_BIN_DIR="$DATA_HOME/virtualnotch"
PLASMOID_DIR="$DATA_HOME/plasma/plasmoids/$ID"
KWIN_SCRIPT_DIR="$DATA_HOME/kwin/scripts/$KWIN_ID"
SYSTEMD_USER_DIR="$CONFIG_HOME/systemd/user"
SERVICE_FILE="$SYSTEMD_USER_DIR/virtualnotch-bridge.service"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/virtualnotch-stage.XXXXXX")"
BACKUP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/virtualnotch-backup.XXXXXX")"
DEPLOYMENT_STARTED=0
ROLLBACK_DONE=0

cleanup_temp() {
    rm -rf "$STAGE_DIR" "$BACKUP_DIR"
}

on_exit() {
    local exit_code=$?
    if [ "$exit_code" -ne 0 ] && [ "$DEPLOYMENT_STARTED" -eq 1 ] && [ "$ROLLBACK_DONE" -eq 0 ]; then
        rollback "$exit_code"
    else
        cleanup_temp
    fi
}

rollback() {
    local exit_code="${1:-1}"
    ROLLBACK_DONE=1
    warn "Installation failed (exit $exit_code). Rolling back to previous working state..."

    # Restore or remove bridge binary
    if [ -f "$BACKUP_DIR/control_bridge.py" ]; then
        mkdir -p "$VIRTUALNOTCH_BIN_DIR"
        cp -f "$BACKUP_DIR/control_bridge.py" "$VIRTUALNOTCH_BIN_DIR/control_bridge.py"
        chmod +x "$VIRTUALNOTCH_BIN_DIR/control_bridge.py"
    else
        rm -f "$VIRTUALNOTCH_BIN_DIR/control_bridge.py"
    fi

    # Restore or remove systemd unit
    if [ -f "$BACKUP_DIR/virtualnotch-bridge.service" ]; then
        mkdir -p "$SYSTEMD_USER_DIR"
        cp -f "$BACKUP_DIR/virtualnotch-bridge.service" "$SERVICE_FILE"
        systemctl --user daemon-reload >/dev/null 2>&1 || true
        systemctl --user restart virtualnotch-bridge.service >/dev/null 2>&1 || true
    else
        systemctl --user disable --now virtualnotch-bridge.service >/dev/null 2>&1 || true
        rm -f "$SERVICE_FILE"
        systemctl --user daemon-reload >/dev/null 2>&1 || true
    fi

    # Restore or remove Plasma Applet
    rm -rf "$PLASMOID_DIR"
    if [ -d "$BACKUP_DIR/plasmoid" ]; then
        mkdir -p "$(dirname "$PLASMOID_DIR")"
        cp -a "$BACKUP_DIR/plasmoid" "$PLASMOID_DIR"
    fi

    # Restore or remove KWin Script
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s "$KWIN_ID" >/dev/null 2>&1 || true
    rm -rf "$KWIN_SCRIPT_DIR"
    if [ -d "$BACKUP_DIR/kwin-script" ]; then
        mkdir -p "$(dirname "$KWIN_SCRIPT_DIR")"
        cp -a "$BACKUP_DIR/kwin-script" "$KWIN_SCRIPT_DIR"
        busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
    else
        kwriteconfig6 --file kwinrc --group Plugins --key "${KWIN_ID}Enabled" --delete >/dev/null 2>&1 || true
        busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
    fi

    cleanup_temp
    warn "ROLLBACK_COMPLETE: previous state restored."
    return "$exit_code"
}

trap on_exit EXIT

# ---------------------------------------------------------------- preflight checks
for c in kpackagetool6 kwriteconfig6 busctl python3 systemctl; do
    command -v "$c" >/dev/null || die "'$c' not found. Virtual Notch needs KDE Plasma 6, Python 3, and systemd."
done

python3 -c "import dbus" 2>/dev/null || warn "python3-dbus not installed (optional for basic UI, required for D-Bus hardware controls)."

busctl --user status org.kde.plasmashell >/dev/null 2>&1 \
    || die "Plasma isn't running. Run this from inside your Plasma session (not over SSH/TTY)."
[ "${XDG_SESSION_TYPE:-}" = "wayland" ] \
    || warn "This doesn't look like a Wayland session. The notch overlay only works on Plasma Wayland."

CHECK_LOCK_JS="print(locked ? 'WIDGETS_ARE_LOCKED' : 'WIDGETS_ARE_UNLOCKED');"
LOCK_STATUS="$(busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "$CHECK_LOCK_JS" 2>&1 || true)"
if [[ "$LOCK_STATUS" == *WIDGETS_ARE_LOCKED* ]]; then
    die "Your desktop widgets are locked. Unlock them (right-click desktop → Unlock Widgets) and re-run."
fi

# ---------------------------------------------------------------- stage & backup
say "Staging release artifacts in temporary directory"
cp -a "$HERE/package" "$STAGE_DIR/package"
mkdir -p "$STAGE_DIR/package/backend"
cp -f "$HERE/backend/control_bridge.py" "$STAGE_DIR/package/backend/control_bridge.py"
chmod +x "$STAGE_DIR/package/backend/control_bridge.py"
cp -a "$HERE/kwin-script" "$STAGE_DIR/kwin-script"

# Verify staged bridge script syntax & --health before touching live files
python3 -m py_compile "$STAGE_DIR/package/backend/control_bridge.py"
python3 "$STAGE_DIR/package/backend/control_bridge.py" --health >/dev/null

# Snapshot existing live deployment for rollback
[ -d "$PLASMOID_DIR" ] && cp -a "$PLASMOID_DIR" "$BACKUP_DIR/plasmoid"
[ -d "$KWIN_SCRIPT_DIR" ] && cp -a "$KWIN_SCRIPT_DIR" "$BACKUP_DIR/kwin-script"
[ -f "$VIRTUALNOTCH_BIN_DIR/control_bridge.py" ] && cp -f "$VIRTUALNOTCH_BIN_DIR/control_bridge.py" "$BACKUP_DIR/control_bridge.py"
[ -f "$SERVICE_FILE" ] && cp -f "$SERVICE_FILE" "$BACKUP_DIR/virtualnotch-bridge.service"

DEPLOYMENT_STARTED=1

# ---------------------------------------------------------------- install bridge binary
say "Installing control bridge binary to $VIRTUALNOTCH_BIN_DIR"
mkdir -p "$VIRTUALNOTCH_BIN_DIR"
cp -f "$STAGE_DIR/package/backend/control_bridge.py" "$VIRTUALNOTCH_BIN_DIR/control_bridge.py"
chmod +x "$VIRTUALNOTCH_BIN_DIR/control_bridge.py"

mkdir -p "$DATA_HOME/plasma/plasmoids"
mkdir -p "$DATA_HOME/kwin/scripts"

# ---------------------------------------------------------------- install packages
say "Installing / upgrading the widget package"
[ "$INJECT_FAILURE" = "applet" ] && die "Injected failure at stage: applet"
kpackagetool6 -t Plasma/Applet -u "$STAGE_DIR/package" >/dev/null 2>&1 \
    || kpackagetool6 -t Plasma/Applet -i "$STAGE_DIR/package" >/dev/null \
    || die "Could not install the widget package."

say "Installing / upgrading the KWin hover helper"
[ "$INJECT_FAILURE" = "kwin" ] && die "Injected failure at stage: kwin"
kpackagetool6 -t KWin/Script -u "$STAGE_DIR/kwin-script" >/dev/null 2>&1 \
    || kpackagetool6 -t KWin/Script -i "$STAGE_DIR/kwin-script" >/dev/null \
    || die "Could not install the KWin script."

kwriteconfig6 --file kwinrc --group Plugins --key "${KWIN_ID}Enabled" true
busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s "$KWIN_ID" >/dev/null 2>&1 || true
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
sleep 1
if ! busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting isScriptLoaded s "$KWIN_ID" 2>/dev/null | grep -q true; then
    SCRIPT="$(kpackagetool6 -t KWin/Script -s "$KWIN_ID" 2>/dev/null | tail -n1)"
    [ -d "$SCRIPT" ] || SCRIPT="$KWIN_SCRIPT_DIR"
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss "$SCRIPT/contents/code/main.js" "$KWIN_ID" >/dev/null
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting start >/dev/null
fi

# ---------------------------------------------------------------- install bridge service
say "Configuring background bridge service"
[ "$INJECT_FAILURE" = "service" ] && die "Injected failure at stage: service"
mkdir -p "$SYSTEMD_USER_DIR"
systemctl --user disable --now dynamic-island-bridge.service >/dev/null 2>&1 || true
rm -f "$SYSTEMD_USER_DIR/dynamic-island-bridge.service"

# Render unit file with resolved XDG_DATA_HOME bridge path
sed "s|^ExecStart=.*|ExecStart=$VIRTUALNOTCH_BIN_DIR/control_bridge.py --daemon|" \
    "$HERE/backend/virtualnotch-bridge.service" > "$SERVICE_FILE"

systemctl --user daemon-reload
systemctl --user reset-failed virtualnotch-bridge.service 2>/dev/null || true
systemctl --user enable --now virtualnotch-bridge.service
systemctl --user restart virtualnotch-bridge.service

# ---------------------------------------------------------------- detect sensors
say "Detecting hardware sensors"
SENSORS="$(busctl --user call org.kde.ksystemstats1 /org/kde/ksystemstats1 org.kde.ksystemstats1 allSensors 2>/dev/null \
           | grep -oE '"[^" ]+"' | tr -d '"' | sort -V || true)"
pick() { printf '%s\n' "$SENSORS" | grep -E "$1" | head -n1 || true; }
GPU="$(pick '^gpu/gpu[0-9]+/temperature$' | sed 's|/temperature$||')"
[ -n "$GPU" ] || GPU="$(pick '^gpu/gpu[0-9]+/usage$' | sed 's|/usage$||')"
BAT="$(pick '^power/[^/:]+/chargePercentage$' | sed 's|/chargePercentage$||')"
FAN="$(pick '^lmsensors/[^/]+/fan[0-9]+$')"
SSD="$(pick '^lmsensors/nvme[^/]*/temp[0-9]+$')"
printf '    GPU:     %s\n    Battery: %s\n    Fan:     %s\n    SSD:     %s\n' \
    "${GPU:-none}" "${BAT:-none}" "${FAN:-none}" "${SSD:-none}"

# ---------------------------------------------------------------- configure plasmoid
say "Configuring widget instance"
JS="var id='$ID', ws=[], ps=panels(), ds=desktops();
if (locked) { print('WIDGETS_ARE_LOCKED'); } else {
  var cs = ps.concat(ds);
  for (var i = 0; i < cs.length; i++) ws = ws.concat(cs[i].widgets(id));
  var creating = !ws.length;
  if (creating) { var host = ps.length ? ps[0] : ds[0]; ws = [host.addWidget(id)]; }
  for (var j = 0; j < ws.length; j++) {
    var w = ws[j]; w.currentConfigGroup = ['General'];
    if ((creating || w.readConfig('gpuSensor', '') === '') && '$GPU' !== '') w.writeConfig('gpuSensor', '$GPU');
    if ((creating || w.readConfig('batterySensor', '') === '' || w.readConfig('batterySensor', '').indexOf(':') !== -1) && '$BAT' !== '') w.writeConfig('batterySensor', '$BAT');
    if ((creating || w.readConfig('fanSensor', '') === '') && '$FAN' !== '') w.writeConfig('fanSensor', '$FAN');
    if ((creating || w.readConfig('ssdSensor', '') === '') && '$SSD' !== '') w.writeConfig('ssdSensor', '$SSD');
    w.writeConfig('bridgeToken', '');
    if ($CITY_SET) w.writeConfig('weatherCity', '$CITY');
    w.reloadConfig();
  }
  print('CONFIG_OK ' + ws.length);
}"
OUT="$(busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "$JS" 2>&1 || true)"
case "$OUT" in
    *WIDGETS_ARE_LOCKED*) die "Your widgets are locked. Unlock them (right-click desktop → Unlock Widgets) and re-run." ;;
    *CONFIG_OK*)          ;;
    *)                    die "Couldn't add the widget: $OUT" ;;
esac

# ---------------------------------------------------------------- post-install verification
say "Verifying deployment"
[ "$INJECT_FAILURE" = "verify" ] && die "Injected failure at stage: verify"
kpackagetool6 -t Plasma/Applet -s "$ID" >/dev/null || die "Verification failed: Plasma applet not registered."
busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting isScriptLoaded s "$KWIN_ID" 2>/dev/null | grep -q true \
    || die "Verification failed: KWin script '$KWIN_ID' is not loaded."
systemctl --user is-active --quiet virtualnotch-bridge.service \
    || die "Verification failed: virtualnotch-bridge.service is not active."

python3 -c '
import json, os, time, urllib.request
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
port = int(os.environ.get("VIRTUALNOTCH_BRIDGE_PORT", "19842"))
last_err = None
for _ in range(10):
    try:
        with opener.open(f"http://127.0.0.1:{port}/api/health", timeout=2) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            assert data.get("status") == "healthy", data
            raise SystemExit(0)
    except Exception as exc:
        last_err = exc
        time.sleep(0.5)
raise SystemExit(f"Bridge health check failed: {last_err}")
' || {
    journalctl --user -u virtualnotch-bridge.service -n 20 --no-pager >&2 || true
    die "Verification failed: bridge health endpoint did not return healthy."
}

DEPLOYMENT_STARTED=0
say "Virtual Notch Dynamic Island is active!"
echo "    • Push cursor to top screen edge above notch → expands to dashboard card"
echo "    • Right-click the widget in your panel for graphical settings"
echo "    • 4 Tabs: Stats, Media, Controls, Wallpapers"
echo "    • Media track changes, mic usage and notifications pulse the island automatically"
echo "    • Uninstall any time with ./uninstall.sh"
