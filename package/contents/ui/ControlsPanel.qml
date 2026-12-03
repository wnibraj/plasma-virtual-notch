import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import QtCore
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.private.volume as Volume
import org.kde.plasma.networkmanagement as NM

Item {
    id: panel
    required property var n
    implicitHeight: content.implicitHeight
    property string page: ""
    property bool confirming: false
    readonly property var net: n.networkModule
    readonly property var bt: n.bluetoothModule
    readonly property var audio: n.audioModule
    readonly property var power: n.powerModule
    readonly property var notices: n.notificationModule
    readonly property var brightness: n.brightnessModule
    readonly property var bridge: n.backendBridge
    readonly property color accent: n.cAccent

    function profileLabel(id) {
        if (id === "power-saver") return "Power Saver"
        if (id === "balanced") return "Balanced"
        if (id === "performance") return "Performance"
        return id || "Unavailable"
    }

    function goBack() {
        if (!page) return false
        page = ""
        return true
    }
    onPageChanged: {
        confirming = false
        if (page === "Clipboard" && n.enableClipboard) bridge.loadClipboardHistory()
        else bridge.clearCachedClipboard()
        if (page === "Wi-Fi" && net.wifiEnabled) net.actions.requestScan()
    }
    Component.onDestruction: if (bridge) bridge.clearCachedClipboard()

    component Caption: Text {
        textFormat: Text.PlainText
        font.pixelSize: 13
        color: panel.n.cDim
        wrapMode: Text.Wrap
    }

    component Command: QQC.AbstractButton {
        id: command
        property string glyph
        property string detail
        property bool selected: false
        property bool flat: false
        property bool wrap: false
        property bool checkableOption: false
        Layout.fillWidth: true
        implicitHeight: Math.max(detail ? 48 : 32, contentItem.implicitHeight + 10)
        leftPadding: 8
        rightPadding: 8
        hoverEnabled: true
        Accessible.role: checkableOption ? Accessible.CheckBox : Accessible.Button
        Accessible.checkable: checkableOption
        Accessible.checked: checkableOption && selected
        Accessible.name: text + (detail ? ", " + detail : "")
        opacity: enabled ? 1 : 0.55
        scale: down ? 0.98 : 1.0
        Behavior on opacity { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
        background: Rectangle {
            radius: 9
            color: command.down || command.hovered || command.visualFocus ? panel.n.cRaised
                   : command.flat ? "transparent" : panel.n.cSurface
            Behavior on color { ColorAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
            border.width: command.visualFocus ? 1 : 0
            border.color: panel.accent
        }
        contentItem: RowLayout {
            spacing: 7
            Kirigami.Icon {
                visible: !!command.glyph
                source: command.glyph
                isMask: true
                color: command.selected ? panel.accent : panel.n.cDim
                Layout.preferredWidth: 17
                Layout.preferredHeight: 17
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    id: titleText
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: command.text
                    elide: command.wrap ? Text.ElideNone : Text.ElideRight
                    wrapMode: command.wrap ? Text.WrapAnywhere : Text.NoWrap
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: command.selected ? panel.accent : panel.n.cText
                }
                Caption {
                    visible: !!command.detail
                    Layout.fillWidth: true
                    text: command.detail
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    wrapMode: command.wrap ? Text.WrapAnywhere : Text.NoWrap
                }
            }
        }
        QQC.ToolTip.visible: hovered && (detail.length > 0 || titleText.truncated)
        QQC.ToolTip.delay: 650
        QQC.ToolTip.text: detail.length > 0 ? detail : text
    }

    component Level: RowLayout {
        id: level
        property string label
        property string glyph
        property string buttonName: label
        property bool actionable: false
        property bool muted: false
        property bool available
        property int current
        property int maximum: 100
        signal adjust(int value)
        signal iconPressed()
        spacing: 6
        Layout.fillWidth: true
        Command {
            Layout.preferredWidth: 100
            Layout.fillWidth: false
            text: level.label
            glyph: level.glyph
            flat: true
            enabled: level.available && level.actionable
            opacity: level.available ? 1 : 0.58
            Accessible.name: level.buttonName
            onClicked: level.iconPressed()
        }
        QQC.Slider {
            id: slider
            Layout.fillWidth: true
            implicitHeight: 34
            from: 0
            to: level.maximum || 100
            stepSize: Math.max(1, Math.round(to / 100))
            enabled: level.available
            wheelEnabled: true
            Accessible.name: level.buttonName + " level"
            value: level.current
            leftPadding: 7
            rightPadding: 7
            onMoved: level.adjust(Math.round(value))
            background: Rectangle {
                x: slider.leftPadding
                y: (slider.height - height) / 2
                width: slider.availableWidth
                height: 5
                radius: 3
                color: panel.n.cRaised
                Rectangle {
                    width: slider.visualPosition * parent.width
                    height: parent.height
                    radius: parent.radius
                    color: level.muted ? panel.n.cDim : panel.accent
                    Behavior on width { NumberAnimation { duration: slider.pressed ? 0 : panel.n.motionFast; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
                }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: (slider.height - height) / 2
                width: slider.pressed || slider.visualFocus ? 15 : 12
                height: width
                radius: width / 2
                color: slider.enabled ? panel.n.cText : panel.n.cMuted
                border.width: slider.visualFocus ? 2 : 0
                border.color: panel.accent
                Behavior on x { NumberAnimation { duration: slider.pressed ? 0 : panel.n.motionFast; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
            }
        }
        Caption {
            Layout.preferredWidth: 43
            horizontalAlignment: Text.AlignRight
            font.family: panel.n.monoFont
            text: level.available ? Math.round(slider.value * 100 / slider.to) + "%" : "—"
        }
    }

    ColumnLayout {
        id: content
        width: panel.width
        spacing: panel.n.compactLayout ? 4 : 6
        Command {
            visible: !!panel.page
            text: panel.page
            glyph: "go-previous-symbolic"
            Accessible.name: "Back to controls from " + panel.page
            flat: true
            onClicked: panel.goBack()
        }
        Rectangle {
            visible: !!panel.page
            Layout.fillWidth: true
            implicitHeight: 1
            color: panel.n.cRaised
            Accessible.ignored: true
        }
        Loader {
            Layout.fillWidth: true
            sourceComponent: {
                switch (panel.page) {
                case "Wi-Fi": return wifi
                case "Bluetooth": return bluetooth
                case "Audio devices": return devices
                case "Power": return profiles
                case "Clipboard": return clipboard
                case "Notifications": return notifications
                default: return overview
                }
            }
        }
    }

    Component {
        id: overview
        ColumnLayout {
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Command {
                    visible: panel.n.enableNetwork
                    Layout.preferredWidth: 1
                    text: "Wi-Fi"
                    glyph: panel.net.iconName
                    detail: !panel.net.available ? "Unavailable" : panel.net.ssid || (panel.net.wifiEnabled ? "No connection" : "Off")
                    enabled: panel.net.available
                    selected: !!panel.net.ssid
                    onClicked: panel.page = "Wi-Fi"
                }
                Command {
                    visible: panel.n.enableBluetooth
                    Layout.preferredWidth: 1
                    text: "Bluetooth"
                    glyph: "preferences-system-bluetooth-symbolic"
                    detail: panel.bt.available ? panel.bt.statusText : "Unavailable"
                    enabled: panel.bt.available
                    selected: panel.bt.hasConnectedDevices
                    onClicked: panel.page = "Bluetooth"
                }
            }
            Level {
                visible: panel.n.enableAudio
                label: "Output"
                glyph: panel.audio.muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                buttonName: (panel.audio.muted ? "Unmute " : "Mute ") + panel.audio.sinkName
                actionable: true
                available: panel.audio.hasSink
                muted: panel.audio.muted
                current: panel.audio.volume
                onAdjust: value => panel.audio.setVolume(value)
                onIconPressed: panel.audio.toggleMute()
            }
            Level {
                visible: panel.n.enableAudio
                label: "Input"
                glyph: panel.audio.micMuted ? "microphone-sensitivity-muted-symbolic" : "audio-input-microphone-symbolic"
                buttonName: (panel.audio.micMuted ? "Unmute " : "Mute ") + panel.audio.sourceName
                actionable: true
                available: panel.audio.hasSource
                muted: panel.audio.micMuted
                current: panel.audio.micVolume
                onAdjust: value => panel.audio.setMicVolume(value)
                onIconPressed: panel.audio.toggleMicMute()
            }
            Repeater {
                model: panel.brightness.displays
                Level {
                    required property string displayName
                    required property var model
                    label: (panel.brightness.displays && panel.brightness.displays.length > 1) ? (model.label || displayName) : "Brightness"
                    buttonName: model.label + " brightness"
                    glyph: "video-display-brightness-symbolic"
                    current: model.brightness
                    maximum: model.maxBrightness
                    available: maximum > 0
                    onAdjust: value => panel.brightness.setDisplayBrightness(displayName, value)
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 6
                rowSpacing: 4
                Command {
                    visible: panel.n.enableAudio
                    text: "Audio devices"
                    glyph: "audio-card-symbolic"
                    enabled: panel.audio.hasSink || panel.audio.hasSource
                    onClicked: panel.page = "Audio devices"
                }
                Command {
                    text: panel.notices.inhibited ? "DND on" : "DND off"
                    detail: panel.notices.inhibited && !panel.notices.manualDnd ? "System inhibition" : ""
                    Accessible.name: "Do Not Disturb " + (panel.notices.inhibited ? "on" : "off")
                    checkableOption: true
                    glyph: "notifications-disabled-symbolic"
                    selected: panel.notices.inhibited
                    enabled: panel.notices.dndAvailable && (!panel.notices.inhibited || panel.notices.manualDnd)
                    onClicked: panel.notices.toggleDnd()
                }
                Command {
                    text: "Power"
                    glyph: "battery-profile-balanced-symbolic"
                    enabled: panel.power.available
                    detail: panel.power.available ? panel.profileLabel(panel.power.currentProfile) : "Unavailable"
                    onClicked: panel.page = "Power"
                }
                Command {
                    text: "Display settings"
                    glyph: "video-display-symbolic"
                    detail: "System Settings ↗"
                    enabled: StandardPaths.locate(StandardPaths.ApplicationsLocation, "kcm_kscreen.desktop").toString() !== ""
                    onClicked: KCM.KCMLauncher.openSystemSettings("kcm_kscreen")
                }
                Command {
                    visible: panel.n.enableNotifications
                    text: "Notifications"
                    detail: panel.notices.count > 0 ? panel.notices.count + " active" : ""
                    glyph: "notifications-symbolic"
                    flat: true
                    onClicked: panel.page = "Notifications"
                }
                Command {
                    visible: panel.n.enableClipboard
                    text: "Clipboard"
                    glyph: "edit-paste-symbolic"
                    flat: true
                    onClicked: panel.page = "Clipboard"
                }
            }
        }
    }

    Component {
        id: wifi
        ColumnLayout {
            Command {
                text: panel.net.wifiEnabled ? "Turn Wi-Fi off" : "Turn Wi-Fi on"
                enabled: panel.net.available
                checkableOption: true
                selected: panel.net.wifiEnabled
                glyph: "network-wireless-symbolic"
                onClicked: panel.net.toggleWifi()
            }
            Repeater {
                id: wifiRepeater
                model: NM.NetworkModel {}
                delegate: ColumnLayout {
                    id: network
                    required property var model
                    visible: panel.net.wifiEnabled && model.Type === NM.Enums.Wireless
                             && model.ItemType !== NM.NetworkModelItem.UnavailableConnection && !model.Duplicate
                    Layout.fillWidth: true
                    property bool enteringPassword: false
                    readonly property bool active: model.ConnectionState === NM.Enums.Activated
                    readonly property bool idle: model.ConnectionState === NM.Enums.Deactivated
                    readonly property bool personal: [NM.Enums.StaticWep, NM.Enums.WpaPsk, NM.Enums.Wpa2Psk, NM.Enums.SAE].includes(model.SecurityType)
                    readonly property bool inlineSetup: !!model.Uuid || personal || model.SecurityType === NM.Enums.NoneSecurity || model.SecurityType === NM.Enums.OWE
                    Command {
                        text: network.model.Ssid || network.model.Name
                        wrap: true
                        checkableOption: true
                        detail: network.active ? "Connected · Disconnect" : !network.inlineSetup ? "Configure in Network Settings" : network.idle ? "Connect" : "Connection changing…"
                        enabled: network.active || network.idle
                        selected: network.active
                        glyph: network.model.ConnectionIcon
                        onClicked: {
                            const m = network.model
                            if (network.active) panel.net.actions.deactivateConnection(m.ConnectionPath, m.DevicePath)
                            else if (!network.inlineSetup) KCM.KCMLauncher.openSystemSettings("kcm_networkmanagement")
                            else if (m.Uuid) panel.net.actions.activateConnection(m.ConnectionPath, m.DevicePath, m.SpecificPath)
                            else if (network.personal) network.enteringPassword = !network.enteringPassword
                            else panel.net.actions.addAndActivateConnection(m.DevicePath, m.SpecificPath)
                        }
                    }
                    RowLayout {
                        visible: network.enteringPassword
                        Layout.fillWidth: true
                        QQC.TextField {
                            id: passphrase
                            Layout.fillWidth: true
                            placeholderText: "Network password"
                            Accessible.name: "Network password"
                            echoMode: TextInput.Password
                            onAccepted: if (join.enabled) join.clicked()
                        }
                        Command {
                            id: join
                            Layout.fillWidth: false
                            implicitWidth: 70
                            text: "Join"
                            enabled: passphrase.length > 0 && network.idle
                            onClicked: {
                                panel.net.actions.addAndActivateConnection(network.model.DevicePath, network.model.SpecificPath, passphrase.text)
                                passphrase.clear()
                                network.enteringPassword = false
                            }
                        }
                    }
                }
            }
            Caption {
                visible: !panel.net.available || !panel.net.wifiEnabled
                text: !panel.net.available ? "Wireless hardware unavailable" : "Wi-Fi is turned off"
            }
        }
    }

    Component {
        id: bluetooth
        ColumnLayout {
            Command {
                text: panel.bt.isBluetoothBlocked ? "Turn Bluetooth on" : "Turn Bluetooth off"
                glyph: "preferences-system-bluetooth-symbolic"
                checkableOption: true
                selected: !panel.bt.isBluetoothBlocked
                enabled: panel.bt.available
                onClicked: panel.bt.toggleBluetooth()
            }
            Repeater {
                model: panel.bt.pairedDevices
                Command {
                    required property var modelData
                    text: modelData.name || modelData.address
                    detail: modelData.connected ? "Connected · Disconnect" : "Connect paired device"
                    enabled: panel.bt.isOperational && !panel.bt.isBluetoothBlocked
                    checkableOption: true
                    selected: modelData.connected
                    wrap: true
                    onClicked: modelData.connected ? modelData.disconnectFromDevice() : modelData.connectToDevice()
                }
            }
            Caption { visible: !panel.bt.pairedDevices.length; text: "No paired devices" }
        }
    }

    Component {
        id: devices
        ColumnLayout {
            component Device: Command {
                required property var model
                visible: model.PulseObject.name !== "auto_null"
                text: model.PulseObject.description || model.PulseObject.name
                checkableOption: true
                selected: model.PulseObject.default
                glyph: selected ? "emblem-default-symbolic" : ""
                wrap: true
                onClicked: model.PulseObject.default = true
            }
            Caption { text: "Output device" }
            Repeater {
                model: Volume.SinkModel {}
                Device {}
            }
            Caption { text: "Input device" }
            Repeater {
                model: Volume.SourceModel {}
                Device {}
            }
        }
    }

    Component {
        id: profiles
        ColumnLayout {
            Repeater {
                model: panel.power.profiles
                Command {
                    required property string modelData
                    text: panel.profileLabel(modelData)
                    checkableOption: true
                    selected: modelData === panel.power.currentProfile
                    glyph: selected ? "emblem-default-symbolic" : "battery-profile-balanced-symbolic"
                    onClicked: panel.power.setProfile(modelData)
                }
            }
            Caption { visible: !!panel.power.error; text: panel.power.error }
        }
    }

    Component {
        id: clipboard
        ColumnLayout {
            Caption { text: !panel.bridge.available || !panel.bridge.servicesAvailable.clipboard ? "Clipboard service unavailable" : "Clipboard is empty"; visible: !panel.bridge.clipboardHistory.length }
            Repeater {
                model: panel.bridge.clipboardHistory
                Command {
                    required property string modelData
                    text: modelData
                    Accessible.name: "Copy " + text
                    onClicked: panel.bridge.copyClipboard(modelData)
                }
            }
            Command {
                visible: panel.bridge.clipboardHistory.length > 0
                text: panel.confirming ? "Confirm clear history" : "Clear history"
                onClicked: {
                    if (panel.confirming) panel.bridge.clearClipboard()
                    panel.confirming = !panel.confirming
                }
            }
            Command { visible: panel.confirming; text: "Cancel"; onClicked: panel.confirming = false }
        }
    }

    Component {
        id: notifications
        ColumnLayout {
            Caption { visible: !panel.notices.count; text: "No recent notifications" }
            Repeater {
                model: panel.notices.notificationList
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Command {
                        text: parent.modelData.summary
                        detail: parent.modelData.app + (parent.modelData.body ? " · " + parent.modelData.body : "")
                        wrap: true
                        enabled: parent.modelData.actionable
                        onClicked: panel.notices.invokeDefault(parent.modelData.row)
                    }
                    Command {
                        visible: parent.modelData.closable
                        Layout.fillWidth: false
                        implicitWidth: 34
                        glyph: "window-close-symbolic"
                        Accessible.name: "Dismiss notification"
                        onClicked: panel.notices.dismiss(parent.modelData.row)
                    }
                }
            }
            Command { visible: panel.notices.hasExpired; text: "Clear expired"; onClicked: panel.notices.clearAll() }
        }
    }
}
