// Virtual Notch hover detector.
// The notch overlay ignores the mouse (so tabs underneath stay clickable); this script
// watches the cursor and tells the widget only when the hover *zone* changes:
//   0 = away
//   1 = approaching / on the notch  -> notch slides away so the browser tabs under it show
//   3 = pushed against the top screen edge above the notch -> (after a dwell) opens the card
//   2 = over the expanded card area (keeps it open)
const NOTCH_W = 260, NOTCH_H = 34;
const NEAR_X = 30, NEAR_Y = 14;   // extra margin so it moves away just before you reach it
const EDGE = 2;                   // top-edge hot zone height (px)
const DWELL_TOLERANCE = 10;       // vertical hysteresis while dwelling so minor jitter won't cancel dwell
const EXPANDED_MARGIN_X = 16;     // cushion around expanded card so edge moves don't flap
const EXPANDED_MARGIN_Y = 16;
// Expanded card hot zone: covers standard stats/media/controls card (390px)
// as well as the wallpaper gallery and custom configured widths.
const CARD_W = 580, CARD_H = 560;
let level = 0;
let overlay = null;
function allWindows() {
    return workspace.windowList ? workspace.windowList() : workspace.stackingOrder;
}
function isNotchOverlayWindow(window) {
    if (!window) return false;
    if (window.caption === "Virtual Notch Capsule" || String(window.resourceName) === "virtual-notch") {
        return true;
    }
    // Plasma 6 wlr-layer-shell windows report empty caption and resourceName === "plasmashell"
    if (String(window.resourceName) !== "plasmashell") return false;
    if (window.dock || window.desktopWindow || window.specialWindow || window.appletPopup ||
        window.popupWindow || window.notification || window.criticalNotification ||
        window.onScreenDisplay || window.dialog || window.menu || window.tooltip) {
        return false;
    }
    if (!window.skipTaskbar || !window.skipPager || !window.output || !window.frameGeometry) return false;
    const g = window.frameGeometry;
    const out = window.output.geometry;
    const centerDx = Math.abs((g.x + g.width / 2) - (out.x + out.width / 2));
    return Math.abs(g.y - out.y) <= 6 && g.width > 40 && g.width < out.width * 0.85 && centerDx <= 60;
}
function identify(window) {
    if (isNotchOverlayWindow(window)) {
        overlay = window;
    }
}
allWindows().forEach(identify);
workspace.windowAdded.connect(identify);
workspace.windowRemoved.connect(function(window) {
    if (overlay === window) overlay = null;
});

function send(v) {
    callDBus("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript",
        "var c=panels().concat(desktops());" +
        "for(var i=0;i<c.length;i++){var w=c[i].widgets('io.github.wnibraj.virtualnotch');" +
        "for(var j=0;j<w.length;j++){w[j].currentConfigGroup=['General'];" +
        "if(Number(w[j].readConfig('hover',0))!==" + v + "){w[j].writeConfig('hover'," + v + ");w[j].reloadConfig();}}}");
}

function computeHoverLevel(p, g, bounds, currentLevel) {
    const centerX = bounds ? (bounds.x + bounds.width / 2) : (g.x + g.width / 2);
    const topY = bounds ? bounds.y : g.y;
    const dx = Math.abs(p.x - centerX);
    const dy = p.y - topY;
    const halfWidth = bounds ? bounds.width / 2 : NOTCH_W / 2;
    const cardHeight = bounds ? bounds.height : CARD_H;
    const isExpanded = !!bounds && bounds.height > (NOTCH_H + NEAR_Y + 20);

    if (isExpanded) {
        const cardHalfW = bounds ? halfWidth : CARD_W / 2;
        if (dy >= -2 && dy <= cardHeight + EXPANDED_MARGIN_Y && dx <= cardHalfW + EXPANDED_MARGIN_X) {
            return currentLevel === 3 ? 3 : 2;
        }
        return 0;
    }

    if (dy >= -2 && dx <= halfWidth) {
        if (dy <= EDGE || (currentLevel === 3 && dy <= DWELL_TOLERANCE)) {
            return 3;
        }
    }
    if (dy >= -2 && dy <= NOTCH_H + NEAR_Y && dx <= halfWidth + NEAR_X) {
        return 1;
    }
    return 0;
}

function check() {
    if (!overlay) {
        allWindows().forEach(identify);
    }
    const p = workspace.cursorPos;
    const out = overlay ? overlay.output : workspace.activeScreen;
    if (!out) return;
    const bounds = overlay ? overlay.frameGeometry : null;
    const now = computeHoverLevel(p, out.geometry, bounds, level);
    if (now !== level) { level = now; send(now); }
}

workspace.cursorPosChanged.connect(check);
