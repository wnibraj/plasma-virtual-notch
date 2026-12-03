#!/usr/bin/env bash
# Removes Virtual Notch (widget + KWin helper + background service + owned tokens) for current user.
# Idempotent: safe to run multiple times; reports real failures on owned artifacts.
set -euo pipefail

ID="io.github.wnibraj.virtualnotch"
KWIN_ID="virtualnotch"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
RUNTIME_HOME="${XDG_RUNTIME_DIR:-/tmp}"
SYSTEMD_USER_DIR="$CONFIG_HOME/systemd/user"
SERVICE_FILE="$SYSTEMD_USER_DIR/virtualnotch-bridge.service"

say()  { printf '\033[1;35m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m !!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m xx\033[0m %s\n' "$*" >&2; exit 1; }

say "Stopping and disabling background bridge service"
if systemctl --user list-unit-files virtualnotch-bridge.service >/dev/null 2>&1; then
    systemctl --user stop virtualnotch-bridge.service >/dev/null 2>&1 || true
    systemctl --user disable virtualnotch-bridge.service >/dev/null 2>&1 || true
fi
if [ -e "$SERVICE_FILE" ]; then
    rm -f "$SERVICE_FILE" || die "Failed to remove $SERVICE_FILE"
fi
systemctl --user daemon-reload >/dev/null 2>&1 || true

say "Removing the notch from your panels"
if busctl --user status org.kde.plasmashell >/dev/null 2>&1; then
    busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s \
      "var cs=panels().concat(desktops());for(var i=0;i<cs.length;i++){var w=cs[i].widgets('$ID');for(var j=0;j<w.length;j++)w[j].remove();}" \
      >/dev/null 2>&1 || warn "Could not remove widget instance from PlasmaShell (widgets may be locked)."
fi

say "Stopping the KWin hover helper"
if busctl --user status org.kde.KWin >/dev/null 2>&1; then
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s "$KWIN_ID" >/dev/null 2>&1 || true
    kwriteconfig6 --file kwinrc --group Plugins --key "${KWIN_ID}Enabled" --delete >/dev/null 2>&1 || true
    busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
fi

say "Uninstalling packages"
if kpackagetool6 -t Plasma/Applet -s "$ID" >/dev/null 2>&1; then
    kpackagetool6 -t Plasma/Applet -r "$ID" >/dev/null || die "Failed to uninstall Plasma applet $ID"
fi
if kpackagetool6 -t KWin/Script -s "$KWIN_ID" >/dev/null 2>&1; then
    kpackagetool6 -t KWin/Script -r "$KWIN_ID" >/dev/null || die "Failed to uninstall KWin script $KWIN_ID"
fi

say "Cleaning up owned runtime, state, config, and data files"
OWNED_DIRS=(
    "$RUNTIME_HOME/virtualnotch"
    "$STATE_HOME/virtualnotch"
    "$CONFIG_HOME/virtualnotch"
    "$DATA_HOME/virtualnotch"
    "/tmp/virtualnotch-$(id -u)"
)
for dir in "${OWNED_DIRS[@]}"; do
    if [ -e "$dir" ]; then
        rm -rf "$dir" || die "Failed to remove $dir"
    fi
done

say "Virtual Notch completely removed."
