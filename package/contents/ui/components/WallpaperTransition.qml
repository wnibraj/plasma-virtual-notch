import QtQuick
import QtQuick.Window
import QtQuick.Effects
import org.kde.layershell as LayerShell

Window {
    id: overlay
    property var host
    property string oldWallpaperUrl: ""
    property string newWallpaperUrl: ""
    property string currentType: "dissolve"
    property bool isRunning: false
    property var finishCallback: null
    property real progress: 0

    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    color: "transparent"
    visible: isRunning && incoming.status === Image.Ready && outgoing.status === Image.Ready
    LayerShell.Window.layer: LayerShell.Window.LayerBottom
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom |
                               LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.scope: "virtualnotch-wallpaper-transition"

    function localUrl(path) {
        return path.startsWith("file:") ? path : "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    function startTransition(oldPath, newPath, type, onReady) {
        release.stop();
        progress = 0;
        currentType = type;
        finishCallback = onReady;
        oldWallpaperUrl = localUrl(oldPath);
        newWallpaperUrl = localUrl(newPath);
        isRunning = true;
        preloadTimeout.restart();
        checkImages();
    }
    function checkImages() {
        if (!isRunning || !finishCallback || animation.running) return;
        if (incoming.status === Image.Error || outgoing.status === Image.Error) finishTransition();
        else if (incoming.status === Image.Ready && outgoing.status === Image.Ready) {
            preloadTimeout.stop();
            animation.start();
        }
    }
    function finishTransition() {
        preloadTimeout.stop();
        const apply = finishCallback;
        finishCallback = null;
        if (apply) apply();
    }
    function markWallpaperApplied() {
        if (isRunning) release.restart();
    }
    Timer { id: preloadTimeout; interval: 800; onTriggered: overlay.finishTransition() }
    Timer {
        id: release
        interval: 200
        onTriggered: {
            overlay.isRunning = false;
            overlay.oldWallpaperUrl = "";
            overlay.newWallpaperUrl = "";
        }
    }
    NumberAnimation {
        id: animation
        target: overlay; property: "progress"
        from: 0; to: 1
        duration: overlay.host ? overlay.host.motionMorph : 300
        easing.type: Easing.InOutCubic
        onFinished: overlay.finishTransition()
    }
    Image {
        id: outgoing
        width: parent.width; height: parent.height
        source: overlay.oldWallpaperUrl
        sourceSize.width: Math.max(1, Screen.width * Screen.devicePixelRatio)
        asynchronous: true; cache: false
        fillMode: Image.PreserveAspectCrop
        x: overlay.currentType === "parallax" ? -width * 0.18 * overlay.progress : 0
        onStatusChanged: Qt.callLater(overlay.checkImages)
    }
    Image {
        id: incoming
        width: parent.width; height: parent.height
        source: overlay.newWallpaperUrl
        sourceSize.width: outgoing.sourceSize.width
        asynchronous: true; cache: false
        fillMode: Image.PreserveAspectCrop
        onStatusChanged: Qt.callLater(overlay.checkImages)
        x: overlay.currentType === "slide" || overlay.currentType === "parallax" ? width * (1 - overlay.progress) : 0
        opacity: overlay.currentType === "dissolve" || overlay.currentType === "zoom" ? overlay.progress : 1
        scale: overlay.currentType === "zoom" ? 1 + 0.06 * (1 - overlay.progress) : 1
        layer.enabled: overlay.isRunning && overlay.currentType === "circle"
        layer.effect: MultiEffect { maskEnabled: true; maskSource: aperture }
    }
    Item {
        id: aperture
        anchors.fill: parent
        visible: false
        layer.enabled: incoming.layer.enabled
        Rectangle {
            anchors.centerIn: parent
            width: Math.hypot(aperture.width, aperture.height) * overlay.progress
            height: width
            radius: width / 2
        }
    }
}
