import QtQuick
import org.kde.plasma.private.volume as Vol

/*
 * AudioModule.qml
 * Full PipeWire master volume & microphone controller using official Plasma-PA PreferredDevice singleton.
 * Fixes BUG-042: handles missing devices gracefully and prevents spurious startup volume pulses.
 */
BaseModule {
    id: audioMod
    moduleId: "volume"
    priority: 2
    preferredAccentColor: host ? host.cAccent : "#c77dff"

    readonly property var preferredSink: Vol.PreferredDevice.sink
    readonly property var preferredSource: Vol.PreferredDevice.source

    readonly property bool hasSink: preferredSink !== null && preferredSink !== undefined
    readonly property bool hasSource: preferredSource !== null && preferredSource !== undefined

    readonly property int volume: hasSink ? Math.round(preferredSink.volume / 655.36) : 0
    readonly property bool muted: hasSink ? preferredSink.muted : false
    readonly property string sinkName: hasSink ? (preferredSink.description || preferredSink.name || "Audio Output") : "No Output Device"

    readonly property int micVolume: hasSource ? Math.round(preferredSource.volume / 655.36) : 0
    readonly property bool micMuted: hasSource ? preferredSource.muted : false
    readonly property string sourceName: hasSource ? (preferredSource.description || preferredSource.name || "Microphone") : "No Microphone"

    // Guard against spurious initial volume pulse on startup
    property bool _initialized: false
    Timer {
        id: initGuard
        interval: 1500
        running: true
        onTriggered: audioMod._initialized = true
    }

    function toggleMute() {
        if (hasSink) preferredSink.muted = !preferredSink.muted;
    }

    function toggleMicMute() {
        if (hasSource) preferredSource.muted = !preferredSource.muted;
    }

    function setVolume(pct) {
        if (!hasSink) return;
        var clamped = Math.max(0, Math.min(100, pct));
        preferredSink.volume = Math.round(clamped * 655.36);
    }

    function setMicVolume(pct) {
        if (!hasSource) return;
        var clamped = Math.max(0, Math.min(100, pct));
        preferredSource.volume = Math.round(clamped * 655.36);
    }

    // Trigger Dynamic Island pulse on genuine volume changes
    onVolumeChanged: {
        if (_initialized && moduleEnabled && host && host.eventQueue && !host.open) {
            host.eventQueue.postEvent("volume", "Volume: " + volume + "%" + (muted ? " (Muted)" : ""), 2, 2000, preferredAccentColor);
        }
    }
}
