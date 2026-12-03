import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

FocusScope {
    id: card
    required property var n
    palette.window: n.cBg
    palette.windowText: n.cText
    palette.base: n.cSurface
    palette.alternateBase: n.cRaised
    palette.text: n.cText
    palette.button: n.cRaised
    palette.buttonText: n.cText
    palette.placeholderText: n.cDim
    palette.highlight: n.cAccent
    palette.highlightedText: n.cBg
    palette.light: n.cRaised
    palette.mid: n.cRaised
    palette.dark: n.cSurface
    property int currentCardIndex: 0
    property int targetContentWidth: n.cardW
    readonly property var tabs: ["Stats", "Media", "Controls", "Wallpapers"]
    readonly property int inset: n.compactLayout ? 14 : 20
    readonly property color accent: currentCardIndex === 1 && page.item ? (page.item.viewAccent || n.cAccent) : n.cAccent
    implicitWidth: n.cardW
    implicitHeight: Math.min(Math.max(160, Screen.desktopAvailableHeight - 40), column.implicitHeight + inset * 2)
    focus: true
    property date now: new Date()
    onVisibleChanged: {
        if (visible) {
            now = new Date()
            if (n.open) Qt.callLater(function() {
                const activeTabBtn = tabRepeater.itemAt(card.currentCardIndex)
                if (activeTabBtn && !card.activeFocus) activeTabBtn.forceActiveFocus()
            })
        }
    }
    Timer {
        interval: Math.max(500, 60000 - card.now.getSeconds() * 1000 - card.now.getMilliseconds())
        running: card.visible && card.n.open
        repeat: true
        onTriggered: card.now = new Date()
    }
    function nextTab() { currentCardIndex = (currentCardIndex + 1) % tabs.length }
    function previousTab() { currentCardIndex = (currentCardIndex + tabs.length - 1) % tabs.length }
    function focusCurrentTab() {
        const item = tabRepeater.itemAt(card.currentCardIndex)
        if (item) item.forceActiveFocus()
    }
    Keys.priority: Keys.AfterItem
    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        if (event.key === Qt.Key_Escape) {
            if (!page.item || !page.item.goBack || !page.item.goBack())
                card.n.open = false
            else if (viewport)
                Qt.callLater(function() { if (page.item) page.item.forceActiveFocus() })
        } else if (ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_PageDown)) {
            card.nextTab()
        } else if (ctrl && (event.key === Qt.Key_Backtab || event.key === Qt.Key_PageUp)) {
            card.previousTab()
        } else return
        event.accepted = true
    }
    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: card.inset
        spacing: card.n.compactLayout ? 10 : 14
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Text {
                text: Qt.formatTime(card.now, Qt.locale().timeFormat(Locale.ShortFormat))
                font.family: card.n.monoFont
                font.pixelSize: 30
                font.weight: Font.Medium
                color: card.n.cText
            }
            Column {
                Layout.fillWidth: true
                Text { text: Qt.formatDate(card.now, "dddd"); color: card.n.cDim; font.pixelSize: 12 }
                Text { text: Qt.formatDate(card.now, "d MMMM"); color: card.n.cText; font.pixelSize: 13 }
            }
            Text {
                visible: card.n.micActive
                Layout.maximumWidth: card.width * 0.28
                text: "Mic · " + (card.n.micApps.join(", ") || "in use")
                color: card.n.cMic
                elide: Text.ElideRight
                font.pixelSize: 12
                Controls.ToolTip.visible: micHover.hovered
                Controls.ToolTip.text: text
                HoverHandler { id: micHover }
            }
            Controls.AbstractButton {
                id: closeButton
                objectName: "closeIslandButton"
                implicitWidth: 32
                implicitHeight: 32
                hoverEnabled: true
                Accessible.role: Accessible.Button
                Accessible.name: "Close Dynamic Island"
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.delay: 500
                Controls.ToolTip.text: "Close (Esc)"
                background: Rectangle {
                    radius: height / 2
                    color: closeButton.down ? Qt.rgba(card.n.cText.r, card.n.cText.g, card.n.cText.b, 0.14)
                           : closeButton.hovered || closeButton.visualFocus ? card.n.cRaised
                           : card.n.cSurface
                    Behavior on color { ColorAnimation { duration: card.n.motionFast; easing.type: Easing.OutCubic } }
                    border.width: closeButton.visualFocus ? 2 : 0
                    border.color: card.accent
                }
                contentItem: Item {
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        source: Qt.resolvedUrl("icons/window-close-symbolic.svg")
                        isMask: true
                        color: closeButton.hovered || closeButton.visualFocus ? card.n.cText : card.n.cDim
                    }
                }
                onClicked: card.n.open = false
            }
        }
        FocusScope {
            id: nav
            Layout.fillWidth: true
            implicitHeight: 36
            Accessible.role: Accessible.PageTabList
            Accessible.name: "Dynamic Island sections"
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Right) {
                    card.nextTab()
                    card.focusCurrentTab()
                } else if (event.key === Qt.Key_Left) {
                    card.previousTab()
                    card.focusCurrentTab()
                } else if (event.key === Qt.Key_Home) {
                    card.currentCardIndex = 0
                    card.focusCurrentTab()
                } else if (event.key === Qt.Key_End) {
                    card.currentCardIndex = card.tabs.length - 1
                    card.focusCurrentTab()
                } else return
                event.accepted = true
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: card.n.cSurface
                Rectangle {
                    x: 3 + card.currentCardIndex * width
                    y: 3
                    width: (parent.width - 6) / 4
                    height: parent.height - 6
                    radius: height / 2
                    color: card.n.cRaised
                    Behavior on x { NumberAnimation { duration: card.n.motionMorph; easing.type: Easing.OutCubic } }
                }
                Row {
                    anchors.fill: parent
                    anchors.margins: 3
                    Repeater {
                        id: tabRepeater
                        model: card.tabs
                        Controls.Button {
                            id: segment
                            required property int index
                            required property string modelData
                            focus: card.currentCardIndex === index
                            width: (nav.width - 6) / 4
                            height: nav.height - 6
                            text: modelData
                            padding: 0
                            checkable: true
                            checked: card.currentCardIndex === index
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData
                            background: Rectangle {
                                radius: height / 2
                                color: segment.down ? Qt.rgba(card.n.cText.r, card.n.cText.g, card.n.cText.b, 0.12)
                                       : segment.hovered ? Qt.rgba(card.n.cText.r, card.n.cText.g, card.n.cText.b, 0.06) : "transparent"
                                Behavior on color { ColorAnimation { duration: card.n.motionFast; easing.type: Easing.OutCubic } }
                                border.width: segment.visualFocus ? 2 : 0
                                border.color: card.accent
                            }
                            contentItem: Text {
                                text: segment.text
                                font.pixelSize: 12
                                font.weight: segment.checked ? Font.DemiBold : Font.Normal
                                color: segment.checked ? card.n.cText : card.n.cDim
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            onClicked: card.currentCardIndex = index
                        }
                    }
                }
            }
        }
        Flickable {
            id: viewport
            Layout.fillWidth: true
            Layout.preferredHeight: page.implicitHeight
            Layout.minimumHeight: 0
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: page.implicitHeight
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            Loader {
                id: page
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(200, card.targetContentWidth - card.inset * 2)
                active: card.n.open && card.visible
                sourceComponent: [statsComponent, mediaComponent, controlsComponent, wallsComponent][card.currentCardIndex]
                onLoaded: {
                    viewport.contentY = 0
                    if (card.n.motionPanel > 0) reveal.restart()
                }
                NumberAnimation { id: reveal; target: page; property: "opacity"; from: 0; to: 1; duration: card.n.motionPanel; easing.type: Easing.OutCubic }
            }
        }
    }
    Component { id: statsComponent; TelemetryPanel { n: card.n } }
    Component { id: mediaComponent; MediaPanel { n: card.n } }
    Component { id: controlsComponent; ControlsPanel { n: card.n; onPageChanged: viewport.contentY = 0 } }
    Component { id: wallsComponent; WallpaperCard { n: card.n } }
}
