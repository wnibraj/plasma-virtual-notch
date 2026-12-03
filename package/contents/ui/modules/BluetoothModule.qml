import QtQuick
import org.kde.bluezqt as BluezQt

/*
 * BluetoothModule.qml
 * Bluetooth adapter state and safely derived connected devices (BUG-028).
 */
BaseModule {
    id: btMod
    moduleId: "bluetooth"
    priority: 1
    preferredAccentColor: host ? host.cCyan : "#5cf2ff"

    readonly property bool isOperational: BluezQt.Manager ? BluezQt.Manager.bluetoothOperational : false
    readonly property bool isBluetoothBlocked: BluezQt.Manager ? BluezQt.Manager.bluetoothBlocked : false

    readonly property bool available: !!BluezQt.Manager && BluezQt.Manager.operational && BluezQt.Manager.adapters.length > 0
    readonly property var connectedDevices: (BluezQt.Manager && BluezQt.Manager.connectedDevices) ? BluezQt.Manager.connectedDevices : []
    readonly property var pairedDevices: (BluezQt.Manager && BluezQt.Manager.devices) ? Array.from(BluezQt.Manager.devices).filter(device => device && device.paired) : []
    property var previousAddresses: []
    property bool ready: false
    Timer { interval: 1500; running: true; onTriggered: btMod.ready = true }
    onConnectedDevicesChanged: {
        const devices = Array.from(connectedDevices || []).filter(Boolean)
        const added = devices.find(device => !previousAddresses.includes(device.address))
        previousAddresses = devices.map(device => device.address)
        if (added && ready && moduleEnabled && host && !host.open && host.eventQueue)
            host.eventQueue.postEvent("bluetooth", (added.name || added.address || "Device") + " connected", 1, 2200, host.cAccent)
    }

    readonly property bool hasConnectedDevices: connectedDevices.length > 0
    readonly property int deviceCount: connectedDevices.length

    readonly property string statusText: {
        if (!isOperational || isBluetoothBlocked) return "Bluetooth Off";
        if (hasConnectedDevices) {
            var first = connectedDevices[0];
            var devName = (first && first.name) ? first.name : "Device";
            return deviceCount > 1 ? devName + " (+" + (deviceCount - 1) + ")" : devName;
        }
        return "Bluetooth On";
    }

    function toggleBluetooth() {
        if (!BluezQt.Manager) return;
        BluezQt.Manager.bluetoothBlocked = !BluezQt.Manager.bluetoothBlocked;
    }
}
