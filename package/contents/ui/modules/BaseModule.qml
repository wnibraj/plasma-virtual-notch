import QtQuick

/*
 * BaseModule.qml
 * Abstract interface contract for all Dynamic Island feature modules.
 * Ensures zero resource usage when disabled and standardized communication with
 * the Island state controller.
 */
Item {
    id: moduleRoot

    // The host context (root PlasmoidItem in main.qml)
    property var host: null

    // Module identifier
    property string moduleId: ""

    // Whether this module is activated in settings
    property bool moduleEnabled: true
    onModuleEnabledChanged: {
        if (!moduleEnabled && host && host.eventQueue && moduleId) {
            host.eventQueue.clearModuleEvents(moduleId);
        }
    }

    // Event priority: 0 = Ambient/Low, 1 = Normal/Info, 2 = Medium/Transient, 3 = High/Urgent
    property int priority: 0

    // Accent color suggestion when this module dominates the Island
    property color preferredAccentColor: host ? host.cAccent : "#c084fc"
}

