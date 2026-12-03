import QtQuick
import org.kde.notificationmanager as NotificationManager

/*
 * NotificationModule.qml
 * Full two-way KDE Plasma Notification integration.
 * Real system reactivity, dismiss & action support (BUG-034 fix).
 */
BaseModule {
    id: notifyMod
    moduleId: "notifications"
    priority: 3
    preferredAccentColor: host ? host.cCyan : "#5cf2ff"

    NotificationManager.Settings { id: settings; live: true }
    readonly property bool dndAvailable: NotificationManager.Server.valid
    readonly property bool inhibited: NotificationManager.Server.inhibited
    readonly property bool manualDnd: {
        const until = settings.notificationsInhibitedUntil;
        if (!until || typeof until.getTime !== "function") return false;
        const ts = until.getTime();
        return Number.isFinite(ts) && ts > Date.now();
    }
    function toggleDnd() {
        if (!dndAvailable || (inhibited && !manualDnd)) return
        if (manualDnd) {
            settings.notificationsInhibitedUntil = undefined
        } else {
            const until = new Date()
            until.setFullYear(until.getFullYear() + 1)
            settings.notificationsInhibitedUntil = until
        }
        settings.save()
    }

    NotificationManager.Notifications {
        id: notificationsModel
        showExpired: true
        showJobs: false
        showNotifications: true
    }

    readonly property bool hasExpired: notificationsModel.expiredNotificationsCount > 0
    readonly property int count: notificationsModel.count
    readonly property bool hasNotifications: count > 0
    property var notificationList: []

    function updateList() {
        var items = [];
        var maxItems = Math.min(notificationsModel.count, 6);
        for (var i = 0; i < maxItems; i++) {
            var idx = notificationsModel.index(i, 0);
            var summary = notificationsModel.data(idx, NotificationManager.Notifications.SummaryRole) || "Notification";
            var body = notificationsModel.data(idx, NotificationManager.Notifications.BodyRole) || "";
            var app = notificationsModel.data(idx, NotificationManager.Notifications.ApplicationNameRole) || "System";
            items.push({ row: i, summary: summary, body: body, app: app,
                actionable: !!notificationsModel.data(idx, NotificationManager.Notifications.HasDefaultActionRole),
                closable: !!notificationsModel.data(idx, NotificationManager.Notifications.ClosableRole) });
        }
        notificationList = items;
    }

    // Capture incoming notification event and react to model changes
    Connections {
        target: notificationsModel
        function onRowsInserted(parent, first, last) {
            notifyMod.updateList();
            if (!notifyMod.moduleEnabled || !host || !host.eventQueue) return;
            var idx = notificationsModel.index(first, 0);
            var summary = notificationsModel.data(idx, NotificationManager.Notifications.SummaryRole) || "Notification";
            var body = notificationsModel.data(idx, NotificationManager.Notifications.BodyRole) || "";
            var text = summary + (body ? ": " + body : "");
            host.eventQueue.postEvent("notifications", text, 3, 4500, notifyMod.preferredAccentColor);
        }
        function onRowsRemoved(parent, first, last) {
            notifyMod.updateList();
        }
        function onModelReset() {
            notifyMod.updateList();
        }
        function onDataChanged() {
            notifyMod.updateList();
        }
    }

    Component.onCompleted: updateList()

    function dismiss(row) {
        if (notificationsModel && row >= 0 && row < notificationsModel.count) {
            var idx = notificationsModel.index(row, 0);
            notificationsModel.close(idx);
        }
    }

    function invokeDefault(row) {
        if (notificationsModel && row >= 0 && row < notificationsModel.count) {
            var idx = notificationsModel.index(row, 0);
            notificationsModel.invokeDefaultAction(idx);
        }
    }

    function clearAll() {
        if (notificationsModel) {
            notificationsModel.clear(NotificationManager.Notifications.ClearExpired);
        }
    }
}
