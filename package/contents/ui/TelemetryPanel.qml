import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property var n
    spacing: n.compactLayout ? 8 : 12
    function available(value) { return typeof value === "number" && isFinite(value) && value >= 0 }
    function reading(value, unit) { return available(value) ? Math.round(value) + unit : "Unavailable" }
    function fanReading(value) {
        if (!available(value)) return "Unavailable"
        const rpm = Math.round(value)
        return rpm <= 0 ? "Off" : rpm + " rpm"
    }
    function uptime(value) {
        if (!available(value)) return "Unavailable"
        const minutes = Math.floor(value / 60)
        const hours = Math.floor(minutes / 60)
        return (hours >= 24 ? Math.floor(hours / 24) + "d " : "") + (hours % 24) + "h " + (minutes % 60) + "m"
    }
    component Caption: Text {
        color: panel.n.cDim
        font.pixelSize: 13
        textFormat: Text.PlainText
    }
    component Metric: Rectangle {
        id: metricCard
        required property string label
        required property var thermal
        required property var load
        property bool sleeping: false
        property string thermalState: ""
        readonly property bool hasLoad: !sleeping && panel.available(load)
        readonly property real loadFraction: hasLoad ? Math.max(0, Math.min(1, load / 100)) : 0
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: metricLayout.implicitHeight + 24
        radius: 12
        color: panel.n.cSurface
        Accessible.role: Accessible.StaticText
        Accessible.name: (sleeping ? label + " sleeping, low power"
                        : (!panel.available(thermal) || thermal <= 0) ? label + " temperature unavailable"
                        : label + " temperature " + Math.round(thermal) + " degrees Celsius")
                        + (hasLoad ? ", " + Math.round(load) + "% load" : "")
                        + (thermalState.length > 0 ? ", " + thermalState : "")
        ColumnLayout {
            id: metricLayout
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Caption { text: metricCard.label; Layout.fillWidth: true; Accessible.ignored: true }
                Text {
                    visible: metricCard.hasLoad
                    text: Math.round(metricCard.load) + "%"
                    color: panel.n.loadColor(metricCard.load)
                    font.family: panel.n.monoFont
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    textFormat: Text.PlainText
                    Accessible.ignored: true
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    text: metricCard.sleeping ? "Idle" : panel.available(metricCard.thermal) && metricCard.thermal > 0 ? Math.round(metricCard.thermal) + "°" : "—"
                    color: panel.n.cText
                    font.pixelSize: 36
                    font.weight: Font.Light
                    font.family: panel.n.monoFont
                    Accessible.ignored: true
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 5
                    Caption {
                        Layout.fillWidth: true
                        text: metricCard.sleeping ? "Low power"
                              : metricCard.thermalState.length > 0 ? metricCard.thermalState
                              : (!panel.available(metricCard.thermal) || metricCard.thermal <= 0) ? "No thermal"
                              : "Active"
                        color: metricCard.sleeping ? panel.n.cDim
                               : metricCard.thermalState === "Critical" ? panel.n.cHot
                               : metricCard.thermalState === "Elevated" ? panel.n.cWarn
                               : panel.n.cDim
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Accessible.ignored: true
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 6
                        radius: 3
                        visible: metricCard.hasLoad
                        color: panel.n.cRaised
                        Accessible.ignored: true
                        Rectangle {
                            width: Math.max(metricCard.loadFraction > 0 ? 6 : 0, parent.width * metricCard.loadFraction)
                            height: parent.height
                            radius: parent.radius
                            color: panel.n.loadColor(metricCard.load)
                            Behavior on width { NumberAnimation { duration: panel.n.motionPanel; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: panel.n.enableSystemMonitor !== false
        spacing: 10
        Metric { label: "CPU"; thermalState: panel.n.cpuThermalState || ""; thermal: panel.n.v_cpuTemp; load: panel.n.v_cpuUse }
        Metric { label: "GPU"; sleeping: !!panel.n.gpuSleeping; thermal: panel.n.hasGpu ? panel.n.v_gpuTemp : null; load: panel.n.hasGpu ? panel.n.v_gpuUse : null }
    }
    Caption { visible: panel.n.enableSystemMonitor === false; text: "System monitoring is disabled." }
    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: panel.n.cRaised; visible: panel.n.enableSystemMonitor !== false; Accessible.ignored: true }
    component Reading: RowLayout {
        property string label
        property string value
        property bool dimmed: false
        Layout.fillWidth: true
        Accessible.role: Accessible.StaticText
        Accessible.name: label + " " + value
        Caption { text: label; Layout.fillWidth: true; Accessible.ignored: true }
        Text { text: value; font.family: panel.n.monoFont; font.pixelSize: 14; color: dimmed ? panel.n.cDim : panel.n.cText; Accessible.ignored: true }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.n.enableSystemMonitor !== false
        spacing: 7
        Reading { label: "Memory"; value: panel.available(panel.n.v_ramUsed) ? (panel.n.v_ramUsed / 1073741824).toFixed(1) + " GiB" + (panel.available(panel.n.v_ramPct) ? " · " + Math.round(panel.n.v_ramPct) + "%" : "") : "Unavailable" }
        Reading { label: "Uptime"; value: panel.uptime(panel.n.v_uptime) }
        Reading { visible: panel.n.hasSsd; label: "SSD temperature"; value: panel.reading(panel.n.v_ssdTemp, " °C") }
        Reading { visible: panel.n.hasFan; label: "Fan speed"; value: panel.fanReading(panel.n.v_fan); dimmed: !panel.available(panel.n.v_fan) || Math.round(panel.n.v_fan) <= 0 }
        Reading { visible: panel.n.hasBattery && panel.n.enableBattery; label: "Battery"; value: panel.reading(panel.n.v_batPct, "%") }
        Reading { visible: !!panel.n.dockerModule && panel.n.dockerModule.isRunning; label: "Docker"; value: panel.n.dockerModule ? panel.n.dockerModule.statusText : "" }
    }
}
