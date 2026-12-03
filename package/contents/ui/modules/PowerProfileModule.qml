import QtQuick
import org.kde.plasma.private.batterymonitor as PowerDevil

BaseModule {
    moduleId: "power"
    PowerDevil.PowerProfilesControl { id: control }
    readonly property bool available: control.isPowerProfileDaemonInstalled && profiles.length > 0
    readonly property var profiles: control.profiles
    readonly property string currentProfile: control.activeProfile
    readonly property string error: control.profileError
    function setProfile(name) {
        if (available && profiles.includes(name)) control.setProfile(name)
    }
}
