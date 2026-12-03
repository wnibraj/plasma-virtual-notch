import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: panel
    required property var n
    readonly property var media: n.mediaModule
    readonly property var player: media ? media.player : null
    readonly property bool hasTrack: !!player
    readonly property real lengthUs: player ? Math.max(0, player.length) : 0
    readonly property color viewAccent: {
        if (!n.artworkAccentEnabled || art.status !== Image.Ready || !colors.palette.length) return n.cPink
        const tinted = Qt.tint(colors.dominant, Qt.rgba(1, 1, 1, 0.45))
        return Kirigami.ColorUtils.brightnessForColor(tinted) === Kirigami.ColorUtils.Dark
            ? Qt.tint(tinted, Qt.rgba(1, 1, 1, 0.35)) : tinted
    }
    spacing: n.compactLayout ? 8 : 12
    function timeLabel(microseconds) {
        const seconds = Math.floor(Math.max(0, microseconds) / 1000000)
        return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0")
    }
    Kirigami.ImageColors { id: colors; source: panel.n.artworkAccentEnabled && art.status === Image.Ready ? art : null }
    function refreshPosition() { if (player && lengthUs > 0) player.updatePosition() }
    onPlayerChanged: Qt.callLater(refreshPosition)
    onLengthUsChanged: Qt.callLater(refreshPosition)
    Timer {
        running: panel.visible && panel.n.open && panel.n.playing && panel.lengthUs > 0 && !seek.pressed
        interval: 1000
        repeat: true
        onTriggered: panel.refreshPosition()
    }
    Controls.ComboBox {
        id: playerCombo
        objectName: "mediaPlayerSelector"
        Layout.fillWidth: true
        implicitHeight: 34
        leftPadding: 12
        rightPadding: 28
        visible: count > 2
        model: panel.media ? panel.media.players : null
        textRole: "identity"
        currentIndex: panel.media ? panel.media.players.currentIndex : -1
        Accessible.name: "Media player"
        onActivated: index => panel.media.players.currentIndex = index
        contentItem: Text {
            text: playerCombo.displayText || (panel.player && panel.player.identity ? panel.player.identity : "Active player")
            textFormat: Text.PlainText
            font.pixelSize: 13
            color: panel.n.cText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            function positionToRectangle() { return Qt.rect(0, 0, 0, height) }
        }
        indicator: Kirigami.Icon {
            x: playerCombo.width - width - 10
            y: (playerCombo.height - height) / 2
            width: 14
            height: 14
            source: Qt.resolvedUrl("icons/arrow-down-symbolic.svg")
            isMask: true
            color: panel.n.cDim
        }
        background: Rectangle {
            radius: 10
            color: playerCombo.down || playerCombo.hovered || playerCombo.visualFocus ? panel.n.cRaised : panel.n.cSurface
            Behavior on color { ColorAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
            border.width: playerCombo.visualFocus ? 2 : 1
            border.color: playerCombo.visualFocus ? panel.viewAccent : panel.n.cRaised
        }
        delegate: Controls.ItemDelegate {
            required property int index
            required property var model
            width: ListView.view ? ListView.view.width : Math.max(playerCombo.width - 8, 160)
            implicitHeight: 34
            leftPadding: 10
            rightPadding: 10
            highlighted: playerCombo.highlightedIndex === index
            contentItem: Text {
                readonly property string playerName: (model && model.identity) ? model.identity
                    : (model && model.desktopEntry) ? model.desktopEntry
                    : (model && model.isMultiplexer) ? "Automatic (Active player)" : "Media player"
                readonly property string trackHint: (model && !model.isMultiplexer && model.track) ? " · " + model.track : ""
                text: playerName + trackHint
                textFormat: Text.PlainText
                font.pixelSize: 13
                font.weight: playerCombo.currentIndex === index ? Font.DemiBold : Font.Normal
                color: playerCombo.currentIndex === index ? panel.viewAccent : panel.n.cText
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 6
                color: highlighted ? panel.n.cRaised : "transparent"
            }
        }
        popup: Controls.Popup {
            y: playerCombo.height + 4
            width: playerCombo.width
            padding: 4
            contentItem: ListView {
                clip: true
                implicitHeight: Math.min(contentHeight, 180)
                model: playerCombo.popup.visible ? playerCombo.delegateModel : null
                currentIndex: playerCombo.highlightedIndex
            }
            background: Rectangle {
                radius: 10
                color: panel.n.cSurface
                border.width: 1
                border.color: panel.n.cRaised
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 16
        Rectangle {
            Layout.preferredWidth: panel.hasTrack ? Math.min(panel.width * 0.30, 120) : 64
            Layout.preferredHeight: Layout.preferredWidth
            radius: 10
            color: Qt.tint(panel.n.cSurface, Qt.rgba(panel.viewAccent.r, panel.viewAccent.g, panel.viewAccent.b, 0.10))
            Image {
                id: art
                anchors.fill: parent
                layer.enabled: status === Image.Ready
                layer.effect: MultiEffect { maskEnabled: true; maskSource: artMask }
                source: panel.media ? panel.media.artUrl : ""
                sourceSize: Qt.size(256,256)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: panel.n.motionPanel } }
            }
            Rectangle {
                id: artMask
                anchors.fill: parent
                radius: parent.radius
                layer.enabled: art.status === Image.Ready
                visible: false
            }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: parent.width * 0.45
                height: width
                source: "media-optical-audio"
                isMask: true
                color: panel.viewAccent
                visible: art.status !== Image.Ready
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Text {
                Layout.fillWidth: true
                text: panel.hasTrack ? (panel.media.trackTitle || panel.player.identity || "Media player") : panel.n.enableMedia === false ? "Media is disabled" : "No active player"
                color: panel.n.cText
                font.weight: Font.DemiBold
                font.pixelSize: panel.hasTrack ? 21 : 18
                textFormat: Text.PlainText
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: panel.hasTrack ? panel.media.trackArtist : panel.n.enableMedia === false ? "" : "Open a media player to see playback here."
                visible: text.length > 0
                color: panel.n.cDim
                font.pixelSize: 14
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }
            Text {
                Layout.fillWidth: true
                text: panel.media ? panel.media.trackAlbum : ""
                visible: text.length > 0
                color: panel.n.cDim
                font.pixelSize: 12
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }
        }
    }
    RowLayout {
        visible: panel.lengthUs > 0
        Layout.fillWidth: true
        Text { text: panel.timeLabel(seek.value); color: panel.n.cDim; font.family: panel.n.monoFont; font.pixelSize: 12 }
        Controls.Slider {
            id: seek
            objectName: "mediaSeek"
            Layout.fillWidth: true
            enabled: panel.hasTrack && panel.player.canSeek && panel.player.canControl
            from: 0
            to: Math.max(1, panel.lengthUs)
            stepSize: Math.min(1000000, to)
            leftPadding: 6
            rightPadding: 6
            implicitHeight: 30
            background: Item {
                x: seek.leftPadding
                y: (seek.height - height) / 2
                width: seek.availableWidth
                height: 14
                Canvas {
                    id: waveCanvas
                    anchors.fill: parent
                    property real phase: 0
                    property real amp: (panel.n.playing && !panel.n.reducedMotion) ? 2.6 : 0.0
                    readonly property real playedRatio: seek.visualPosition
                    readonly property color activeColor: panel.viewAccent
                    readonly property color trackColor: panel.n.cRaised
                    Behavior on amp { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    onPlayedRatioChanged: requestPaint()
                    onAmpChanged: requestPaint()
                    onActiveColorChanged: requestPaint()
                    onTrackColorChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    Timer {
                        interval: 33
                        repeat: true
                        running: panel.visible && panel.n.open && !panel.n.reducedMotion && (panel.n.playing || waveCanvas.amp > 0.05)
                        onTriggered: {
                            waveCanvas.phase = (waveCanvas.phase + 0.22) % (Math.PI * 2)
                            waveCanvas.requestPaint()
                        }
                    }
                    onPaint: {
                        if (width <= 0 || height <= 0) return
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        const midY = height / 2
                        const playedX = Math.max(0, Math.min(width, width * playedRatio))

                        // Unplayed remainder track
                        if (playedX < width) {
                            ctx.beginPath()
                            ctx.strokeStyle = trackColor.toString()
                            ctx.lineWidth = 4
                            ctx.lineCap = "round"
                            ctx.moveTo(playedX, midY)
                            ctx.lineTo(width, midY)
                            ctx.stroke()
                        }

                        // Played portion (wavy while playing, smooth flat when paused/reduced-motion)
                        if (playedX > 1) {
                            ctx.beginPath()
                            ctx.strokeStyle = activeColor.toString()
                            ctx.lineWidth = 3.5
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            const a = amp
                            if (a <= 0.05) {
                                ctx.moveTo(0, midY)
                                ctx.lineTo(playedX, midY)
                            } else {
                                const wavelength = 18.0
                                const step = 2.0
                                ctx.moveTo(0, midY)
                                for (let x = step; x <= playedX; x += step) {
                                    const edgeFade = Math.min(1.0, x / 8.0, (playedX - x) / 6.0)
                                    const y = midY + Math.sin((x / wavelength) * Math.PI * 2 - phase) * a * Math.max(0, edgeFade)
                                    ctx.lineTo(x, y)
                                }
                                ctx.lineTo(playedX, midY)
                            }
                            ctx.stroke()
                        }
                    }
                }
            }
            handle: Rectangle {
                x: seek.leftPadding + seek.visualPosition * (seek.availableWidth - width)
                y: (seek.height - height) / 2
                width: seek.pressed || seek.visualFocus ? 14 : 10; height: width; radius: width / 2
                color: panel.n.cText
                border.width: seek.visualFocus ? 2 : 0
                border.color: panel.viewAccent
            }
            live: true
            Accessible.name: "Playback position"
            Binding { target: seek; property: "value"; value: panel.player ? panel.player.position : 0; when: !seek.pressed; restoreMode: Binding.RestoreNone }
            onMoved: if (enabled && !pressed && panel.player) panel.player.position = value
            onPressedChanged: if (!pressed && enabled && panel.player) panel.player.position = from + position * (to - from)
        }
        Text { text: panel.timeLabel(panel.lengthUs); color: panel.n.cDim; font.family: panel.n.monoFont; font.pixelSize: 12 }
    }
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        visible: panel.hasTrack
        spacing: 12
        component Transport: Controls.Button {
            id: button
            property bool primary: false
            property string symbol
            implicitWidth: primary ? 52 : 40
            implicitHeight: primary ? 46 : 40
            opacity: enabled ? 1 : 0.42
            scale: down ? 0.94 : 1.0
            Behavior on scale { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
            contentItem: Item {
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: button.primary ? 24 : 18
                    height: width
                    source: Qt.resolvedUrl("icons/" + button.symbol + ".svg")
                    isMask: true
                    color: button.primary ? (Kirigami.ColorUtils.brightnessForColor(panel.viewAccent) === Kirigami.ColorUtils.Dark ? "white" : "black") : panel.n.cText
                }
            }
            background: Rectangle {
                radius: height / 2
                color: button.primary ? panel.viewAccent : panel.n.cSurface
                opacity: button.down ? 0.65 : button.hovered ? 0.85 : 1
                Behavior on opacity { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: panel.n.motionPanel; easing.type: Easing.OutCubic } }
                border.width: button.visualFocus ? 2 : 0
                border.color: panel.n.cText
            }
            Controls.ToolTip.text: text
            Controls.ToolTip.visible: hovered
        }
        Transport { text: "Previous track"; symbol: "media-skip-backward-symbolic"; enabled: !!panel.media && panel.media.canGoPrevious; onClicked: panel.media.previousTrack() }
        Transport { text: panel.n.playing ? "Pause" : "Play"; primary: true; symbol: panel.n.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"; enabled: !!panel.media && (panel.n.playing ? panel.media.canPause : panel.media.canPlay); onClicked: panel.media.playPause() }
        Transport { text: "Next track"; symbol: "media-skip-forward-symbolic"; enabled: !!panel.media && panel.media.canGoNext; onClicked: panel.media.nextTrack() }
    }
}
