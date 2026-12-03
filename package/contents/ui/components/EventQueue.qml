import QtQuick

QtObject {
    id: queue

    readonly property int priorityAmbient: 0
    readonly property int priorityNormal: 1
    readonly property int priorityMedium: 2
    readonly property int priorityUrgent: 3
    property int defaultDurationMs: 3500
    property color defaultAccent: "#c084fc"
    property bool userInteracting: false
    property var current: null
    property var pending: []
    readonly property int maxPendingQueueSize: 5
    readonly property bool hasActiveEvent: current !== null
    readonly property string activeModuleId: current ? current.moduleId : ""
    readonly property string activeReason: current ? current.reason : ""
    readonly property int currentPriority: current ? current.priority : priorityAmbient
    readonly property color activeAccentColor: current ? current.accent : defaultAccent

    property Timer expiry: Timer {
        onTriggered: queue.advance()
    }

    onUserInteractingChanged: {
        if (userInteracting) {
            expiry.stop();
            current = null;
            pending = [];
        }
    }

    function activate(event) {
        current = event;
        if (event) {
            expiry.interval = Math.max(1, event.until - Date.now());
            expiry.restart();
        } else {
            expiry.stop();
        }
    }

    function postEvent(moduleId, reason, priority, durationMs, accentColor) {
        if (userInteracting || !reason) return;
        const now = Date.now();
        const incoming = {
            moduleId: moduleId, reason: reason, accent: accentColor || defaultAccent,
            priority: priority === undefined ? priorityNormal : priority,
            until: now + (durationMs > 0 ? durationMs : defaultDurationMs)
        };
        const list = pending.filter(e => e.moduleId !== moduleId && e.until > now);
        if (!current || current.until <= now || current.moduleId === moduleId || incoming.priority > current.priority) {
            if (current && current.until > now && current.moduleId !== moduleId) list.push(current);
            activate(incoming);
        } else {
            list.push(incoming);
        }
        pending = list.sort((a, b) => b.priority - a.priority).slice(0, maxPendingQueueSize);
    }

    function advance() {
        const live = pending.filter(e => e.until > Date.now());
        activate(live.shift() || null);
        pending = live;
    }

    function clearModuleEvents(moduleId) {
        pending = pending.filter(e => e.moduleId !== moduleId);
        if (activeModuleId === moduleId) advance();
    }
}
