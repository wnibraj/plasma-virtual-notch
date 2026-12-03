import QtQuick
import org.kde.plasma.private.brightnesscontrolplugin as PowerDevil

BaseModule {
    id: root
    moduleId: "brightness"
    preferredAccentColor: host ? host.cAccent : "#c084fc"

    PowerDevil.ScreenBrightnessControl { id: control }
    readonly property alias displays: control.displays
    readonly property bool available: control.isBrightnessAvailable
    function setDisplayBrightness(name, value) {
        if (available) control.setBrightness(name, Math.round(value))
    }

    Instantiator {
        model: control.displays
        delegate: QtObject {
            required property int brightness
            required property int maxBrightness
            property bool ready: false
            Component.onCompleted: ready = true
            onBrightnessChanged: {
                if (ready && root.moduleEnabled && maxBrightness > 0 && root.host && !root.host.open && root.host.eventQueue)
                    root.host.eventQueue.postEvent("brightness", "Brightness " + Math.round(100 * brightness / maxBrightness) + "%", 2, 1600, root.preferredAccentColor)
            }
        }
    }
}
