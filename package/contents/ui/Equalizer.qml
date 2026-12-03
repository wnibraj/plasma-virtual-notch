import QtQuick

// Small animated equalizer shown while music is playing. Only animates when `active`.
Row {
    id: eq
    property var n
    property bool active: false
    property int bars: 5
    property color accentColor: n ? n.cPink : "#edafc6"
    spacing: 3
    height: 16
    Accessible.ignored: true

    property var levels: [0.35, 0.65, 0.45, 0.80, 0.50]

    Timer {
        interval: 170
        repeat: true
        running: eq.active && eq.visible && !(eq.n && eq.n.reducedMotion)
        onTriggered: {
            const next = []
            for (let i = 0; i < eq.bars; i++) {
                next.push(0.2 + Math.random() * 0.8)
            }
            eq.levels = next
        }
        onRunningChanged: if (!running) eq.levels = [0.3, 0.3, 0.3, 0.3, 0.3]
    }

    Repeater {
        model: eq.bars
        Rectangle {
            required property int index
            readonly property real level: (eq.levels && index < eq.levels.length) ? eq.levels[index] : 0.3
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: eq.height
            radius: 1.5
            transformOrigin: Item.Center
            scale: Math.max(0.2, level)
            color: index % 2 === 0 ? eq.accentColor : Qt.lighter(eq.accentColor, 1.25)
            Behavior on scale { NumberAnimation { duration: (eq.n && eq.n.reducedMotion) ? 0 : 160; easing.type: Easing.OutQuad } }
        }
    }
}
