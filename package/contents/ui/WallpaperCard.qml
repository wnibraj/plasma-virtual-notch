import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Effects
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: panel
    required property var n
    readonly property var bridge: n.backendBridge
    readonly property bool online: !!bridge && bridge.available
    readonly property var all: bridge ? bridge.filteredWallpapers : []
    readonly property var favorites: n.wallpaperFavorites || []
    readonly property var recent: n.recentWallpapers || []
    readonly property var items: {
        if (filter.currentIndex === 1) return all.filter(entry => favorites.indexOf(entry.path) >= 0)
        if (filter.currentIndex === 2) return recent.map(path => all.find(entry => entry.path === path)).filter(Boolean)
        return all
    }
    property bool browsing: false
    property string _stickyPath: ""
    readonly property var selection: items[gallery.currentIndex] || null
    readonly property var modes: ["circle", "slide", "dissolve", "parallax", "zoom", "random"]
    spacing: n.compactLayout ? 8 : 12

    function refresh() { if (online && !bridge.isLoadingWallpapers) bridge.loadWallpapers() }
    Component.onCompleted: refresh()
    Connections {
        target: panel.bridge || null
        function onAvailableChanged() { if (panel.online) panel.refresh() }
    }
    onItemsChanged: {
        let index = _stickyPath ? items.findIndex(entry => entry.path === _stickyPath) : -1
        if (index < 0 && bridge && bridge.currentWallpaper)
            index = items.findIndex(entry => entry.path === bridge.currentWallpaper)
        gallery.currentIndex = Math.max(0, index)
        _stickyPath = items[gallery.currentIndex] ? items[gallery.currentIndex].path : ""
    }
    function goBack() {
        if (!browsing) return false
        browsing = false
        return true
    }

    component IslandButton: Controls.AbstractButton {
        id: btn
        property string glyph: ""
        property bool accentFill: false
        property bool iconOnly: false
        implicitHeight: 34
        implicitWidth: iconOnly ? 34 : contentItem.implicitWidth + 20
        leftPadding: iconOnly ? 0 : 10
        rightPadding: iconOnly ? 0 : 10
        hoverEnabled: true
        Accessible.name: text
        opacity: enabled ? 1.0 : 0.48
        scale: down ? 0.97 : 1.0
        Behavior on opacity { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
        background: Rectangle {
            radius: 9
            color: btn.accentFill
                   ? (btn.down ? Qt.darker(panel.n.cAccent, 1.15) : btn.hovered ? Qt.lighter(panel.n.cAccent, 1.08) : panel.n.cAccent)
                   : (btn.down || btn.hovered || btn.visualFocus ? panel.n.cRaised : panel.n.cSurface)
            Behavior on color { ColorAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
            border.width: btn.visualFocus ? 2 : 0
            border.color: btn.accentFill ? panel.n.cText : panel.n.cAccent
        }
        contentItem: RowLayout {
            spacing: 6
            Kirigami.Icon {
                Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
                visible: !!btn.glyph
                source: btn.glyph
                isMask: true
                color: btn.accentFill
                       ? (Kirigami.ColorUtils.brightnessForColor(panel.n.cAccent) === Kirigami.ColorUtils.Dark ? "white" : "black")
                       : (btn.checked ? panel.n.cAccent : panel.n.cText)
                Layout.preferredWidth: 16
                Layout.preferredHeight: 16
            }
            Text {
                visible: !btn.iconOnly && btn.text.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: btn.text
                textFormat: Text.PlainText
                font.pixelSize: 13
                font.weight: btn.accentFill ? Font.DemiBold : Font.Medium
                color: btn.accentFill
                       ? (Kirigami.ColorUtils.brightnessForColor(panel.n.cAccent) === Kirigami.ColorUtils.Dark ? "white" : "black")
                       : panel.n.cText
            }
        }
    }

    component IslandField: Controls.TextField {
        id: field
        implicitHeight: 34
        leftPadding: 10
        rightPadding: 10
        color: panel.n.cText
        placeholderTextColor: panel.n.cDim
        selectionColor: panel.n.cAccent
        selectedTextColor: panel.n.cBg
        font.pixelSize: 13
        background: Rectangle {
            radius: 9
            color: panel.n.cSurface
            border.width: field.activeFocus ? 1.5 : 1
            border.color: field.activeFocus ? panel.n.cAccent : panel.n.cRaised
            Behavior on border.color { ColorAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
        }
    }

    component IslandCombo: Controls.ComboBox {
        id: combo
        implicitHeight: 34
        leftPadding: 10
        rightPadding: 26
        opacity: enabled ? 1.0 : 0.48
        contentItem: Text {
            text: combo.displayText
            textFormat: Text.PlainText
            font.pixelSize: 13
            color: panel.n.cText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            function positionToRectangle() { return Qt.rect(0, 0, 0, height) }
        }
        indicator: Kirigami.Icon {
            x: combo.width - width - 8
            y: (combo.height - height) / 2
            width: 14
            height: 14
            source: Qt.resolvedUrl("icons/arrow-down-symbolic.svg")
            isMask: true
            color: panel.n.cDim
        }
        background: Rectangle {
            radius: 9
            color: combo.down || combo.hovered || combo.visualFocus ? panel.n.cRaised : panel.n.cSurface
            Behavior on color { ColorAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
            border.width: combo.visualFocus ? 2 : 0
            border.color: panel.n.cAccent
        }
        delegate: Controls.ItemDelegate {
            required property var modelData
            required property int index
            width: ListView.view ? ListView.view.width : Math.max(combo.width - 8, 124)
            highlighted: combo.highlightedIndex === index
            contentItem: Text {
                text: modelData
                textFormat: Text.PlainText
                font.pixelSize: 13
                font.weight: combo.currentIndex === index ? Font.DemiBold : Font.Normal
                color: combo.currentIndex === index ? panel.n.cAccent : panel.n.cText
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 6
                color: highlighted ? panel.n.cRaised : "transparent"
            }
        }
        popup: Controls.Popup {
            y: combo.height + 4
            width: Math.max(combo.width, 132)
            padding: 4
            contentItem: ListView {
                clip: true
                implicitHeight: contentHeight
                model: combo.popup.visible ? combo.delegateModel : null
                currentIndex: combo.highlightedIndex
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
        spacing: 6
        IslandField {
            Layout.fillWidth: true
            enabled: panel.online
            visible: !panel.browsing
            placeholderText: "Find a wallpaper"
            Accessible.name: placeholderText
            text: panel.bridge ? panel.bridge.wallpaperSearch : ""
            onTextEdited: panel.bridge.wallpaperSearch = text
        }
        IslandCombo {
            id: filter
            visible: !panel.browsing
            enabled: panel.online
            implicitWidth: 118
            model: ["All images", "Favorites", "Recent"]
            Accessible.name: "Wallpaper collection"
        }
        IslandButton {
            text: panel.browsing ? "Back to gallery" : "Folder"
            glyph: panel.browsing ? "go-previous-symbolic" : "folder-symbolic"
            enabled: panel.online
            onClicked: {
                panel.browsing = !panel.browsing
                if (panel.browsing) panel.bridge.listDirs(panel.bridge.wallpaperDir || "~")
            }
        }
    }

    ColumnLayout {
        visible: panel.browsing
        Layout.fillWidth: true
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            IslandButton {
                text: "Parent folder"
                glyph: "go-up-symbolic"
                iconOnly: true
                enabled: !!panel.bridge && !!panel.bridge.dirBrowserParent
                Controls.ToolTip.visible: hovered
                Controls.ToolTip.text: text
                onClicked: panel.bridge.listDirs(panel.bridge.dirBrowserParent)
            }
            IslandField {
                id: pathInput
                Layout.fillWidth: true
                text: panel.bridge ? panel.bridge.dirBrowserPath : ""
                Accessible.name: "Folder path"
                onAccepted: panel.bridge.listDirs(text)
            }
            IslandButton {
                text: "Use folder"
                accentFill: true
                enabled: panel.online && !!pathInput.text.trim() && !panel.bridge.isLoadingDirs
                onClicked: {
                    panel.bridge.setWallpaperDir(pathInput.text.trim())
                    panel.bridge.wallpaperSearch = ""
                    panel.browsing = false
                }
            }
        }
        ListView {
            id: folders
            Layout.fillWidth: true
            Layout.preferredHeight: 152
            clip: true
            spacing: 2
            model: panel.browsing && panel.bridge ? panel.bridge.dirBrowserList : []
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            delegate: IslandButton {
                required property var modelData
                width: folders.width
                text: modelData.name
                glyph: "folder-symbolic"
                onClicked: panel.bridge.listDirs(modelData.path)
            }
            Text {
                anchors.centerIn: parent
                visible: !folders.count
                text: panel.bridge && panel.bridge.dirBrowserError ? panel.bridge.dirBrowserError : panel.bridge && panel.bridge.isLoadingDirs ? "Loading folders…" : "No subfolders"
                color: panel.n.cDim
                font.pixelSize: 13
            }
        }
    }

    Item {
        id: galleryContainer
        visible: !panel.browsing
        Layout.fillWidth: true
        Layout.preferredHeight: panel.items.length ? Math.min(192, Math.max(120, panel.width * 0.40)) : 86
        HoverHandler { id: galleryHover }
        ListView {
            id: gallery
            anchors.fill: parent
            orientation: ListView.Horizontal
            spacing: 8
            model: panel.items
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            snapMode: ListView.SnapToItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            preferredHighlightBegin: 0
            preferredHighlightEnd: 0
            highlightMoveDuration: panel.n.reducedMotion ? 0 : 220
            highlightMoveVelocity: -1
            cacheBuffer: Math.max(0, width * 2)
            onCurrentIndexChanged: {
                if (panel.items[currentIndex]) panel._stickyPath = panel.items[currentIndex].path
            }
            WheelHandler {
                property real deltaAccum: 0
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    if (gallery.count <= 1) return
                    const raw = Math.abs(event.angleDelta.y) >= Math.abs(event.angleDelta.x)
                        ? event.angleDelta.y : event.angleDelta.x
                    if (raw === 0) return
                    event.accepted = true
                    if ((raw > 0 && deltaAccum < 0) || (raw < 0 && deltaAccum > 0)) deltaAccum = 0
                    deltaAccum += raw
                    if (Math.abs(deltaAccum) >= 60) {
                        if (deltaAccum < 0) {
                            gallery.currentIndex = Math.min(gallery.count - 1, gallery.currentIndex + 1)
                        } else {
                            gallery.currentIndex = Math.max(0, gallery.currentIndex - 1)
                        }
                        deltaAccum = 0
                    }
                }
            }
            delegate: Controls.AbstractButton {
                id: preview
                required property var modelData
                required property int index
                height: gallery.height
                width: gallery.width - (gallery.count > 1 ? 36 : 0)
                text: modelData.name
                Accessible.name: "Preview " + text
                opacity: ListView.isCurrentItem ? 1.0 : 0.72
                scale: pressed ? 0.985 : 1.0
                Behavior on opacity { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: panel.n.motionFast; easing.type: Easing.OutCubic } }
                background: Rectangle { color: panel.n.cSurface; radius: 10 }
                contentItem: Item {
                    Image {
                        id: previewImg
                        anchors.fill: parent
                        source: preview.modelData.url
                        sourceSize: Qt.size(720, 400)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        layer.enabled: status === Image.Ready
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: previewMask }
                    }
                    Rectangle {
                        id: previewMask
                        anchors.fill: parent
                        radius: 10
                        visible: false
                        layer.enabled: previewImg.status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: previewImg.status === Image.Error
                        text: "Preview unavailable"
                        color: panel.n.cDim
                        font.pixelSize: 13
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    radius: 10
                    border.width: preview.visualFocus ? 2 : 0
                    border.color: panel.n.cAccent
                }
                onClicked: gallery.currentIndex = index
            }
        }
        IslandButton {
            id: prevWallBtn
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 28
            implicitHeight: 28
            iconOnly: true
            glyph: "go-previous-symbolic"
            text: "Previous wallpaper"
            visible: gallery.count > 1 && gallery.currentIndex > 0 && (galleryHover.hovered || visualFocus)
            onClicked: gallery.currentIndex = Math.max(0, gallery.currentIndex - 1)
        }
        IslandButton {
            id: nextWallBtn
            anchors.right: parent.right
            anchors.rightMargin: gallery.count > 1 ? 42 : 6
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 28
            implicitHeight: 28
            iconOnly: true
            glyph: "go-next-symbolic"
            text: "Next wallpaper"
            visible: gallery.count > 1 && gallery.currentIndex < gallery.count - 1 && (galleryHover.hovered || visualFocus)
            onClicked: gallery.currentIndex = Math.min(gallery.count - 1, gallery.currentIndex + 1)
        }
        Text {
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: !gallery.count
            text: !panel.online ? "Wallpaper service unavailable" : panel.bridge.isLoadingWallpapers ? "Loading wallpapers…"
                : panel.bridge.wallpaperSearch ? "No matching wallpapers" : filter.currentIndex === 1 ? "No favorites in this folder"
                : filter.currentIndex === 2 ? "No recently applied images in this folder" : "Choose a folder containing desktop images."
            font.pixelSize: 14
            color: panel.n.cDim
            wrapMode: Text.Wrap
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: !panel.browsing && !!panel.selection
        spacing: 6
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Text {
                Layout.fillWidth: true
                text: panel.selection ? panel.selection.name : ""
                color: panel.n.cText
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }
            Text {
                text: panel.selection && panel.bridge && panel.selection.path === panel.bridge.currentWallpaper ? "Current wallpaper" : (gallery.currentIndex + 1) + " of " + gallery.count
                color: panel.n.cDim
                font.pixelSize: 12
            }
        }
        IslandButton {
            readonly property bool saved: !!panel.selection && panel.favorites.indexOf(panel.selection.path) >= 0
            iconOnly: true
            checkable: true
            checked: saved
            glyph: Qt.resolvedUrl(saved ? "icons/favorite-favorited-symbolic.svg" : "icons/favorite-symbolic.svg")
            text: saved ? "Remove from favorites" : "Add to favorites"
            Accessible.role: Accessible.CheckBox
            Accessible.checkable: true
            Accessible.checked: saved
            Controls.ToolTip.visible: hovered
            Controls.ToolTip.text: text
            onClicked: panel.n.toggleWallpaperFavorite(panel.selection.path)
        }
        IslandCombo {
            visible: !panel.n.reducedMotion
            implicitWidth: 106
            Accessible.name: "Wallpaper transition"
            model: ["Iris", "Slide", "Dissolve", "Parallax", "Zoom", "Random"]
            currentIndex: Math.max(0, panel.modes.indexOf(panel.n.wallpaperTransition))
            onActivated: index => panel.n.setWallpaperTransition(panel.modes[index])
        }
        IslandButton {
            text: "Apply"
            accentFill: true
            enabled: panel.online && !panel.n.wallpaperBusy && !!panel.selection && panel.selection.path !== panel.bridge.currentWallpaper && !panel.n.wallpaperTransitionOverlay?.isRunning
            onClicked: panel.n.triggerWallpaperChange(panel.selection.path)
        }
    }
    Text {
        Layout.fillWidth: true
        visible: panel.online && text.length > 0
        text: panel.bridge ? panel.bridge.lastError : ""
        color: panel.n.cWarn
        wrapMode: Text.Wrap
        font.pixelSize: 12
    }
}
