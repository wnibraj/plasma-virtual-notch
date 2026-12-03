import QtQuick
import org.kde.plasma.private.battery as Battery

BaseModule {
    id: battery
    moduleId: "battery"
    priority: 2
    preferredAccentColor: host ? host.cGood : "#7edaa4"

    Battery.BatteryControlModel { id: model }
    readonly property bool hasBattery: model.hasInternalBatteries
    readonly property var percent: hasBattery ? model.percent : null
    readonly property string chargeState: !hasBattery ? "" :
        model.state === Battery.BatteryControlModel.Charging ? "Charging" :
        model.state === Battery.BatteryControlModel.Discharging ? "On battery" :
        model.state === Battery.BatteryControlModel.FullyCharged ? "Fully charged" : ""
    property string previousState: ""
    onChargeStateChanged: {
        if (previousState && chargeState && moduleEnabled && host && host.eventQueue && percent !== null)
            host.eventQueue.postEvent("battery", chargeState + " · " + percent + "%", priority, 3000, preferredAccentColor)
        previousState = chargeState
    }
}
