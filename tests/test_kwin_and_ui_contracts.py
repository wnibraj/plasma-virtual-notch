#!/usr/bin/env python3
"""
Automated tests for KWin hover/dwell state machine (kwin-script/contents/code/main.js)
and QML UI/accessibility/schema contracts.
"""
import os
import shutil
import subprocess
import unittest
import xml.etree.ElementTree as ET

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
KWIN_JS = os.path.join(REPO_ROOT, "kwin-script", "contents", "code", "main.js")
UI_DIR = os.path.join(REPO_ROOT, "package", "contents", "ui")
MAIN_XML = os.path.join(REPO_ROOT, "package", "contents", "config", "main.xml")


class TestKWinHoverStateMachine(unittest.TestCase):
    def test_kwin_dwell_tolerance_expanded_hysteresis_and_multimonitor(self):
        """Execute main.js under Node.js to verify dwell jitter tolerance and reduced IPC churn."""
        node = shutil.which("node")
        if not node:
            self.skipTest("Node.js runtime not installed")

        harness = r"""
const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

const calls = [];
const sandbox = {
    workspace: {
        stackingOrder: [],
        activeScreen: { geometry: { x: 1920, y: 0, width: 1920, height: 1080 } },
        cursorPos: { x: 0, y: 500 },
        windowAdded: { connect() {} },
        windowRemoved: { connect(fn) { sandbox._onRemoved = fn; } },
        cursorPosChanged: { connect(fn) { sandbox._onMove = fn; } },
    },
    callDBus(svc, path, iface, method, script) {
        calls.push({ svc, path, iface, method, script });
    },
};
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[1], "utf8") + "\n; sandbox_state = () => ({ level, overlay });", sandbox);

const overlay = {
    caption: "Virtual Notch Capsule",
    resourceName: "virtual-notch",
    output: { geometry: { x: 1920, y: 0, width: 1920, height: 1080 } },
    frameGeometry: { x: 2780, y: 0, width: 200, height: 34 },
};
sandbox.identify(overlay);

// 1. Approach notch (dy=40): should enter level 1 (slide away)
sandbox.workspace.cursorPos = { x: 2880, y: 40 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 1);
assert.strictEqual(calls.length, 1);

// 2. Push to top edge (dy=1): should enter level 3 (starts dwell)
sandbox.workspace.cursorPos = { x: 2880, y: 1 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 3);
assert.strictEqual(calls.length, 2);

// 3. Hand jitter down 6px (dy=6 <= DWELL_TOLERANCE=10) while collapsed: MUST STAY 3 with 0 D-Bus calls
sandbox.workspace.cursorPos = { x: 2880, y: 6 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 3);
assert.strictEqual(calls.length, 2);

// 4. Expanded card opens (frameGeometry grows to 460x480): moving down into card (dy=120) stays 3 with 0 extra IPC calls!
overlay.frameGeometry = { x: 2650, y: 0, width: 460, height: 480 };
sandbox.workspace.cursorPos = { x: 2880, y: 120 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 3);
assert.strictEqual(calls.length, 2);

// 5. Brushing back to top edge (dy=0) while expanded MUST STAY 3 with 0 D-Bus/disk IPC writes!
sandbox.workspace.cursorPos = { x: 2880, y: 0 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 3);
assert.strictEqual(calls.length, 2);

// 6. Moving out of expanded card closes to 0
sandbox.workspace.cursorPos = { x: 2880, y: 520 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 0);
assert.strictEqual(calls.length, 3);

// 7. Shortcut-opened card (level=0, bounds height=480) entered at dy=150 transitions 0->2 (not 1!)
sandbox.workspace.cursorPos = { x: 2880, y: 150 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 2);
assert.strictEqual(calls.length, 4);

// 8. Check redundant-write guard inside generated evaluateScript
assert(calls[0].script.includes("readConfig('hover',0))!==1"));

// 9. windowRemoved clears overlay safely
sandbox._onRemoved(overlay);
assert.strictEqual(sandbox.sandbox_state().overlay, null);

// 10. Real Plasma 6 Wayland LayerShell window: empty caption + resourceName "plasmashell", NOT panels/docks
const topPanel = {
    caption: "", resourceName: "plasmashell", dock: true, desktopWindow: false, specialWindow: true,
    appletPopup: false, popupWindow: false, notification: false, criticalNotification: false,
    onScreenDisplay: false, dialog: false, menu: false, tooltip: false,
    skipTaskbar: true, skipPager: true,
    output: { geometry: { x: 0, y: 0, width: 1920, height: 1080 } },
    frameGeometry: { x: 0, y: 0, width: 1920, height: 38 },
};
const layerNotch = {
    caption: "", resourceName: "plasmashell", dock: false, desktopWindow: false, specialWindow: false,
    appletPopup: false, popupWindow: false, notification: false, criticalNotification: false,
    onScreenDisplay: false, dialog: false, menu: false, tooltip: false,
    skipTaskbar: true, skipPager: true,
    output: { geometry: { x: 0, y: 0, width: 1920, height: 1080 } },
    frameGeometry: { x: 739, y: 0, width: 442, height: 34 },
};
sandbox.workspace.stackingOrder = [topPanel, layerNotch];
sandbox.workspace.cursorPos = { x: 960, y: 1 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().overlay, layerNotch);
assert.strictEqual(sandbox.sandbox_state().level, 3);
// Expanded card opens; moving down onto Media / Controls / Wallpapers tab bar (dy=95) MUST keep level 3!
layerNotch.frameGeometry = { x: 739, y: 0, width: 442, height: 320 };
sandbox.workspace.cursorPos = { x: 1050, y: 95 };
sandbox._onMove();
assert.strictEqual(sandbox.sandbox_state().level, 3);
console.log("KWIN_JS_OK");
"""
        res = subprocess.run([node, "-e", harness, KWIN_JS], capture_output=True, text=True, check=True)
        self.assertIn("KWIN_JS_OK", res.stdout)


class TestQmlUiAndSchemaContracts(unittest.TestCase):
    def _read_ui(self, rel):
        with open(os.path.join(UI_DIR, rel), "r", encoding="utf-8") as fp:
            return fp.read()

    def test_no_controls_basic_or_orphaned_statrow(self):
        """WallpaperCard no longer uses QtQuick.Controls.Basic and orphaned StatRow.qml is removed."""
        wall = self._read_ui("WallpaperCard.qml")
        self.assertNotIn("QtQuick.Controls.Basic", wall)
        self.assertNotIn("★", wall)
        self.assertIn("favorite-favorited-symbolic", wall)
        self.assertIn("MultiEffect", wall)
        self.assertFalse(os.path.exists(os.path.join(UI_DIR, "StatRow.qml")))

    def test_accessibility_and_keyboard_contracts(self):
        """StatsCard, Island, TelemetryPanel, ControlsPanel, and MediaPanel meet remediated a11y contracts."""
        stats = self._read_ui("StatsCard.qml")
        self.assertIn("closeIslandButton", stats)
        self.assertIn("Accessible.PageTabList", stats)
        self.assertIn("Qt.Key_Tab", stats)
        self.assertIn("targetContentWidth", stats)

        island = self._read_ui("Island.qml")
        self.assertIn("Accessible.Pane", island)
        self.assertIn("Easing.OutCubic", island)
        self.assertIn("preferences-desktop-wallpaper-symbolic", island)
        self.assertIn("cardHovered", island)
        self.assertIn("tabMorphActive", island)

        main_qml = self._read_ui("main.qml")
        self.assertIn("leaveCloseTimer", main_qml)
        self.assertIn("cardHovered", main_qml)
        self.assertIn("shrinkWindowTimer", main_qml)

        telemetry = self._read_ui("TelemetryPanel.qml")
        self.assertNotIn("(panel.width - 37) / 2", telemetry)
        self.assertIn("sleeping, low power", telemetry)
        self.assertIn("dockerModule", telemetry)

        controls = self._read_ui("ControlsPanel.qml")
        self.assertNotIn("Math.min(330", controls)
        self.assertIn("notifications-disabled-symbolic", controls)
        self.assertIn("Accessible.checkable", controls)
        self.assertIn("profileLabel(", controls)

        media = self._read_ui("MediaPanel.qml")
        self.assertIn("live: true", media)
        self.assertIn("if (width <= 0 || height <= 0) return", media)
        self.assertIn('textRole: "identity"', media)
        self.assertNotIn('textRole: "display"', media)

    def test_module_lifecycle_and_null_guards(self):
        """Modules honor null safety and clear queued events when disabled."""
        bt = self._read_ui("modules/BluetoothModule.qml")
        self.assertIn("!!BluezQt.Manager && BluezQt.Manager.operational", bt)

        notif = self._read_ui("modules/NotificationModule.qml")
        self.assertIn('typeof until.getTime !== "function"', notif)

        base = self._read_ui("modules/BaseModule.qml")
        self.assertIn("onModuleEnabledChanged", base)
        self.assertIn("clearModuleEvents", base)

    def test_config_schema_declares_toggle_command(self):
        """main.xml declares toggleCommand and configAppearance disables custom accent with systemAccent."""
        tree = ET.parse(MAIN_XML)
        names = {e.attrib.get("name") for e in tree.iter() if e.tag.endswith("entry")}
        self.assertIn("toggleCommand", names)
        self.assertIn("hover", names)
        self.assertIn("activeTab", names)

        app_cfg = self._read_ui("configAppearance.qml")
        self.assertIn("inputEnabled: !systemAccentCheck.checked", app_cfg)
        self.assertIn("RegularExpressionValidator", app_cfg)


if __name__ == "__main__":
    unittest.main()
