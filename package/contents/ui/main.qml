/*
 * Virtual Notch — Modular Dynamic Island for Plasma 6 (Wayland).
 *
 * - Click-through layer-shell overlay: no panel, no border, never blocks browser tabs.
 * - 3 Morphing States:
 *     1. Compact State: Clock, camera lens, weather/equalizer/CPU fallback.
 *     2. Activity State (Dynamic Island Pulse): Ephemeral notifications, mic activation, volume, track change.
 *     3. Expanded State (Dashboard Card): Media controls, quick toggles, system stats.
 * - Modular feature loading: each module is an isolated component activated on demand.
 */
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.private.volume as Vol
import org.kde.plasma.private.mpris as Mpris
import org.kde.layershell as LayerShell
import "components" as Components
import "modules" as Modules

PlasmoidItem {
    id: root

    // ---------- Pluggable Feature Modules ----------
    readonly property Modules.MediaModule mediaModule: Modules.MediaModule { host: root; moduleEnabled: root.enableMedia }
    readonly property Modules.MicrophoneModule micModule: Modules.MicrophoneModule { host: root; moduleEnabled: root.enableMicrophone }
    readonly property Modules.NotificationModule notificationModule: Modules.NotificationModule { host: root; moduleEnabled: root.enableNotifications }
    readonly property Modules.AudioModule audioModule: Modules.AudioModule { host: root; moduleEnabled: root.enableAudio }
    readonly property Modules.NetworkModule networkModule: Modules.NetworkModule { host: root; moduleEnabled: root.enableNetwork }
    readonly property Modules.BluetoothModule bluetoothModule: Modules.BluetoothModule { host: root; moduleEnabled: root.enableBluetooth }
    readonly property Modules.BatteryModule batteryModule: Modules.BatteryModule { host: root; moduleEnabled: root.enableBattery }
    readonly property Modules.BrightnessModule brightnessModule: Modules.BrightnessModule { host: root; moduleEnabled: true }
    readonly property Modules.PowerProfileModule powerModule: Modules.PowerProfileModule { host: root; moduleEnabled: true }
    readonly property Components.BackendBridge backendBridge: Components.BackendBridge {
        clipboardEnabled: root.enableClipboard
        panelActive: root.open && root.activePage >= 2
        telemetryActive: root.wantStats
    }
    readonly property Modules.DockerModule dockerModule: Modules.DockerModule { host: root; moduleEnabled: true }
    readonly property Components.WallpaperTransition wallpaperTransitionOverlay: Components.WallpaperTransition { host: root }

    // ---------- Wallpaper Transitions (Circle Out, Slide, Dissolve, Shake) ----------
    property string wallpaperTransition: Plasmoid.configuration.wallpaperTransition || "circle"
    function setWallpaperTransition(type) {
        wallpaperTransition = type;
        Plasmoid.configuration.wallpaperTransition = type;
    }

    readonly property var wallpaperFavorites: Plasmoid.configuration.wallpaperFavorites || []
    readonly property var recentWallpapers: Plasmoid.configuration.recentWallpapers || []
    function toggleWallpaperFavorite(path) {
        const paths = Array.from(wallpaperFavorites);
        const index = paths.indexOf(path);
        if (index < 0) paths.unshift(path);
        else paths.splice(index, 1);
        Plasmoid.configuration.wallpaperFavorites = paths;
    }

    function triggerWallpaperChange(newPath, explicitType) {
        if (!newPath || !backendBridge.available || wallpaperBusy) return;
        wallpaperBusy = true;
        let trans = explicitType || wallpaperTransition;
        if (trans === "random") {
            const options = ["circle", "slide", "dissolve", "parallax", "zoom"];
            trans = options[Math.floor(Math.random() * options.length)];
        }
        function apply() {
            backendBridge.setWallpaper(newPath, function(ok) {
                wallpaperBusy = false;
                wallpaperTransitionOverlay.markWallpaperApplied();
                if (ok) {
                    const history = Array.from(recentWallpapers).filter(p => p !== newPath);
                    Plasmoid.configuration.recentWallpapers = [newPath].concat(history).slice(0, 12);
                    eventQueue.postEvent("wallpaper", newPath.split("/").pop(), 1, 2200, cAccent);
                }
            });
        }
        if (reducedMotion || trans === "none" || !backendBridge.currentWallpaper) apply();
        else wallpaperTransitionOverlay.startTransition(backendBridge.currentWallpaper, newPath, trans, apply);
    }
    property bool wallpaperBusy: false

    readonly property Components.EventQueue eventQueue: Components.EventQueue {
        defaultDurationMs: Plasmoid.configuration.activityDurationMs || 3500
        defaultAccent: root.cAccent
        userInteracting: root.open
    }

    readonly property color cBg: Plasmoid.configuration.backgroundColor || "#0b0c10"
    readonly property color cSurface: "#17191f"
    readonly property color cRaised: "#272a32"
    readonly property color cText: "#f5f5f7"
    readonly property color cDim: "#b9bbc4"
    readonly property color cMuted: "#999da9"
    readonly property color cAccent: Plasmoid.configuration.systemAccent ? Kirigami.Theme.highlightColor : Plasmoid.configuration.accentColor
    readonly property color cPink: Plasmoid.configuration.musicAccentColor
    readonly property color cCyan: cAccent
    readonly property color cMic: Plasmoid.configuration.micAccentColor
    readonly property color cGood: "#7edaa4"
    readonly property color cWarn: "#f5c767"
    readonly property color cHot: "#fb8092"
    readonly property string monoFont: Kirigami.Theme.fixedWidthFont.family
    readonly property bool rimGlowEnabled: Plasmoid.configuration.rimGlowEnabled
    readonly property real customBackgroundOpacity: Plasmoid.configuration.customBackgroundOpacity
    readonly property bool reducedMotion: Plasmoid.configuration.reducedMotion || Kirigami.Units.longDuration === 0
    readonly property bool artworkAccentEnabled: Plasmoid.configuration.artworkAccentEnabled
    readonly property bool compactLayout: Plasmoid.configuration.compactLayout
    readonly property int motionFast: reducedMotion ? 0 : Kirigami.Units.shortDuration
    readonly property int motionPanel: reducedMotion ? 0 : Kirigami.Units.longDuration
    readonly property int motionMorph: Math.round(motionPanel * 1.5)

    // ---------- Geometry (Configurable) (Fix BUG-032: Allow 0 value) ----------
    readonly property int notchW: Plasmoid.configuration.notchWidth !== undefined ? Plasmoid.configuration.notchWidth : 136
    readonly property int notchH: Plasmoid.configuration.notchHeight !== undefined ? Plasmoid.configuration.notchHeight : 32
    readonly property int cardW: Plasmoid.configuration.cardWidth !== undefined ? Plasmoid.configuration.cardWidth : 420
    readonly property int fillet: Plasmoid.configuration.filletRadius !== undefined ? Plasmoid.configuration.filletRadius : 10
    readonly property int notchCornerRadius: Plasmoid.configuration.notchCornerRadius !== undefined ? Plasmoid.configuration.notchCornerRadius : 14
    readonly property int cardCornerRadius: Plasmoid.configuration.cardCornerRadius !== undefined ? Plasmoid.configuration.cardCornerRadius : 26

    // ---------- Feature Switches ----------
    readonly property bool enableMedia: Plasmoid.configuration.enableMedia !== undefined ? Plasmoid.configuration.enableMedia : true
    readonly property bool enableMicrophone: Plasmoid.configuration.enableMicrophone !== undefined ? Plasmoid.configuration.enableMicrophone : true
    readonly property bool enableNotifications: Plasmoid.configuration.enableNotifications !== undefined ? Plasmoid.configuration.enableNotifications : true
    readonly property bool enableSystemMonitor: Plasmoid.configuration.enableSystemMonitor !== undefined ? Plasmoid.configuration.enableSystemMonitor : true
    readonly property bool enableAudio: Plasmoid.configuration.enableAudio !== undefined ? Plasmoid.configuration.enableAudio : true
    readonly property bool enableNetwork: Plasmoid.configuration.enableNetwork !== undefined ? Plasmoid.configuration.enableNetwork : true
    readonly property bool enableBluetooth: Plasmoid.configuration.enableBluetooth !== undefined ? Plasmoid.configuration.enableBluetooth : true
    readonly property bool enableBattery: Plasmoid.configuration.enableBattery !== undefined ? Plasmoid.configuration.enableBattery : true
    readonly property bool enableUsb: Plasmoid.configuration.enableUsb !== undefined ? Plasmoid.configuration.enableUsb : true
    readonly property bool enableClipboard: Plasmoid.configuration.enableClipboard !== undefined ? Plasmoid.configuration.enableClipboard : false
    readonly property bool enableWeather: Plasmoid.configuration.enableWeather !== undefined ? Plasmoid.configuration.enableWeather : true
    readonly property bool slideAwayEnabled: Plasmoid.configuration.slideAwayEnabled !== undefined ? Plasmoid.configuration.slideAwayEnabled : true

    // ---------- State (Delegated to specialized modules) ----------
    readonly property var micApps: micModule ? micModule.activeApps : []
    readonly property bool micActive: enableMicrophone && !!micModule && micModule.isMicInUse
    readonly property int hoverLevel: Plasmoid.configuration.hover
    property bool open: false
    property bool openedByCommand: false
    readonly property bool cardHovered: open && (islandWidget.cardHovered || hoverLevel === 2 || hoverLevel === 3)
    onOpenChanged: {
        if (!open) {
            openedByCommand = false;
            leaveCloseTimer.stop();
            if (backendBridge) {
                backendBridge.clearCachedClipboard();
            }
        } else {
            dwell.stop();
            if (!cardHovered && !openedByCommand) {
                leaveCloseTimer.restart();
            } else {
                leaveCloseTimer.stop();
            }
        }
    }
    onCardHoveredChanged: {
        if (cardHovered) {
            leaveCloseTimer.stop();
        } else if (open && !openedByCommand) {
            leaveCloseTimer.restart();
        }
    }
    readonly property int activePage: islandWidget.cardContent.currentCardIndex
    readonly property bool wantStats: open && activePage === 0 && enableSystemMonitor
    readonly property bool gpuSleeping: gpuBase === "gpu/gpu0" && backendBridge.gpuSuspended
    readonly property string cpuThermalState: {
        if (v_cpuTemp === null) return "";
        const h = backendBridge.thermal;
        if (h.critical != null && v_cpuTemp >= h.critical) return "Critical";
        if (h.high != null && v_cpuTemp >= h.high) return "Elevated";
        return h.high != null ? "Normal" : "";
    }

    // Media (MPRIS) delegated to MediaModule (BUG-021 fix: eliminate duplicate model & events)
    readonly property var player: mediaModule ? mediaModule.player : null
    readonly property bool playing: enableMedia && !!mediaModule && mediaModule.isPlaying
    readonly property string trackTitle: mediaModule ? mediaModule.trackTitle : ""
    readonly property string trackArtist: mediaModule ? mediaModule.trackArtist : ""

    // ---------- Hosting Applet (Invisible in panel) ----------
    preferredRepresentation: compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    compactRepresentation: Item {
        Layout.minimumWidth: 0; Layout.preferredWidth: 0; Layout.maximumWidth: 0
        Layout.minimumHeight: 0; Layout.preferredHeight: 0
    }
    fullRepresentation: Item {}
    toolTipMainText: ""
    toolTipSubText: ""

    // ---------- Hover Logic (KWin Script Bridge) ----------
    readonly property bool hidden: hoverLevel === 1 && !open
    Timer {
        id: leaveCloseTimer
        interval: 300
        onTriggered: if (root.open && !root.cardHovered && !root.openedByCommand) root.open = false
    }
    Timer { 
        id: dwell
        interval: Plasmoid.configuration.dwellTimeMs || 600
        onTriggered: if (root.hoverLevel === 3) {
            root.openedByCommand = false;
            root.open = true;
        }
    }
    onHoverLevelChanged: {
        if (hoverLevel === 3) {
            if (!open) dwell.restart();
        } else {
            dwell.stop();
        }
    }

    // ---------- Hardware Sensors (ksystemstats) ----------
    readonly property string gpuBase: Plasmoid.configuration.gpuSensor || ""
    readonly property string batBase: Plasmoid.configuration.batterySensor || ""
    readonly property bool hasGpu: gpuBase !== ""
    readonly property bool hasBattery: batBase !== "" || (!!batteryModule && batteryModule.hasBattery)
    readonly property string fanId: Plasmoid.configuration.fanSensor || ""
    readonly property string ssdId: Plasmoid.configuration.ssdSensor || ""
    readonly property bool hasFan: fanId !== ""
    readonly property bool hasSsd: ssdId !== ""

    Sensors.Sensor { id: cpuTemp;  sensorId: "cpu/all/averageTemperature"; updateRateLimit: 1500; enabled: root.wantStats }
    Sensors.Sensor { id: cpuUse;   sensorId: "cpu/all/usage"; updateRateLimit: 1500; enabled: root.wantStats }
    Sensors.Sensor { id: gpuTemp;  sensorId: root.gpuBase ? root.gpuBase + "/temperature" : ""; updateRateLimit: 1500; enabled: root.wantStats && root.hasGpu }
    Sensors.Sensor { id: gpuUse;   sensorId: root.gpuBase ? root.gpuBase + "/usage" : ""; updateRateLimit: 1500; enabled: root.wantStats && root.hasGpu }
    Sensors.Sensor { id: ramUsed;  sensorId: "memory/physical/used"; updateRateLimit: 1500; enabled: root.wantStats }
    Sensors.Sensor { id: ramPct;   sensorId: "memory/physical/usedPercent"; updateRateLimit: 1500; enabled: root.wantStats }
    // Fix BUG-023: Enable battery sensors whenever battery indicator or stats tab is requested
    Sensors.Sensor { id: batPct;   sensorId: root.batBase ? root.batBase + "/chargePercentage" : ""; updateRateLimit: 1500; enabled: root.batBase !== "" && root.wantStats }
    Sensors.Sensor { id: fan;      sensorId: root.fanId; updateRateLimit: 1500; enabled: root.wantStats && root.hasFan }
    Sensors.Sensor { id: ssdTemp;  sensorId: root.ssdId; updateRateLimit: 1500; enabled: root.wantStats && root.hasSsd }
    Sensors.Sensor { id: uptime;   sensorId: "os/system/uptime"; updateRateLimit: 1500; enabled: root.wantStats }

    // Fix BUG-031: Never fabricate 0 for missing or unreadable sensors; return null
    function num(s) {
        if (!s || !s.enabled || s.status !== Sensors.Sensor.Ready || s.value == null || s.value === "") return null;
        const v = Number(s.value);
        return Number.isFinite(v) ? v : null;
    }
    readonly property var v_cpuTemp: num(cpuTemp)
    readonly property var v_cpuUse: num(cpuUse)
    readonly property var v_gpuTemp: num(gpuTemp)
    readonly property var v_gpuUse: num(gpuUse)
    readonly property var v_ramUsed: num(ramUsed)
    readonly property var v_ramPct: num(ramPct)
    readonly property var v_batPct: (batteryModule && batteryModule.hasBattery && batteryModule.percent !== null) ? batteryModule.percent : num(batPct)
    readonly property var v_fan: num(fan)
    readonly property var v_ssdTemp: num(ssdTemp)
    readonly property var v_uptime: num(uptime)

    // ---------- Weather (Open-Meteo with Exponential Backoff BUG-041) ----------
    readonly property string weatherCity: Plasmoid.configuration.weatherCity || ""
    property real wLat: NaN
    property real wLon: NaN
    property real weatherTemp: NaN
    property int weatherCode: -1
    property bool weatherDay: true
    readonly property bool weatherOk: enableWeather && weatherCity !== "" && !isNaN(weatherTemp)
    readonly property string weatherIcon: weatherIconFor(weatherCode, weatherDay)
    property int weatherRetryMs: 60000
    property double lastWeatherSuccessTime: 0

    function weatherIconFor(c, day) {
        if (c < 0) return "";
        if (c === 0) return day ? "weather-clear" : "weather-clear-night";
        if (c === 1 || c === 2) return day ? "weather-few-clouds" : "weather-few-clouds-night";
        if (c === 3) return "weather-overcast";
        if (c === 45 || c === 48) return "weather-fog";
        if ((c >= 51 && c <= 57) || c === 61 || c === 80) return "weather-showers-scattered";
        if ((c >= 62 && c <= 67) || c === 81 || c === 82) return "weather-showers";
        if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "weather-snow";
        if (c >= 95) return "weather-storm";
        return "weather-clouds";
    }
    property bool weatherBusy: false
    function getJson(url, ok) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            weatherBusy = false;
            let data = null;
            if (x.status === 200) { try { data = JSON.parse(x.responseText); } catch (e) {} }
            if (data) {
                weatherRetryMs = 60000;
                lastWeatherSuccessTime = Date.now();
                ok(data);
            } else {
                scheduleWeatherRetry();
            }
        };
        x.timeout = 15000;
        x.open("GET", url);
        x.send();
    }
    function scheduleWeatherRetry() {
        weatherRetryMs = Math.min(weatherRetryMs * 2, 900000); // Backoff up to 15m
        weatherRetry.interval = weatherRetryMs;
        weatherRetry.restart();
    }
    function refreshWeather() {
        if (!enableWeather || weatherCity === "" || weatherBusy) return;
        weatherBusy = true;
        if (isNaN(wLat)) {
            getJson("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" + encodeURIComponent(weatherCity), function (d) {
                if (!d.results || !d.results.length) { console.warn("virtual-notch: city not found:", weatherCity); return; }
                wLat = d.results[0].latitude; wLon = d.results[0].longitude;
                refreshWeather();
            });
            return;
        }
        getJson("https://api.open-meteo.com/v1/forecast?current=temperature_2m,weather_code,is_day&latitude=" + wLat + "&longitude=" + wLon, function (d) {
            if (!d.current) { scheduleWeatherRetry(); return; }
            weatherTemp = d.current.temperature_2m;
            weatherCode = d.current.weather_code;
            weatherDay = d.current.is_day === 1;
            console.info("virtual-notch weather:", weatherCity, weatherTemp + "°C", "code", weatherCode, "->", weatherIcon);
        });
    }
    onWeatherCityChanged: { wLat = NaN; wLon = NaN; weatherTemp = NaN; weatherCode = -1; weatherRetryMs = 60000; Qt.callLater(refreshWeather); }
    Timer {
        interval: 15 * 60 * 1000; repeat: true; triggeredOnStart: true
        running: root.enableWeather && root.weatherCity !== ""
        onTriggered: Qt.callLater(root.refreshWeather)
    }
    Timer { id: weatherRetry; interval: 60000; onTriggered: root.refreshWeather() }

    function tempColor(t) { return t === null ? cMuted : cAccent; }
    function loadColor(p) { return (p !== null && p >= 85) ? cHot : (p !== null && p >= 60) ? cWarn : cAccent; }

    // =====================================================================
    //  LayerShell Overlay Window
    // =====================================================================
    readonly property int configActiveTab: Plasmoid.configuration.activeTab !== undefined ? Plasmoid.configuration.activeTab : -1
    onConfigActiveTabChanged: {
        if (configActiveTab >= 0 && configActiveTab < 4 && islandWidget && islandWidget.cardContent) {
            islandWidget.cardContent.currentCardIndex = configActiveTab;
        }
    }
    readonly property string configToggleCommand: Plasmoid.configuration.toggleCommand || ""
    property bool _toggleReady: false
    Component.onCompleted: Qt.callLater(function() { _toggleReady = true; })
    onConfigToggleCommandChanged: {
        if (!_toggleReady || !configToggleCommand) return;
        const parts = configToggleCommand.split(":");
        const tabIdx = parseInt(parts[0], 10);
        if (!Number.isInteger(tabIdx) || tabIdx < 0 || tabIdx > 3 || !islandWidget || !islandWidget.cardContent) return;
        if (root.open && root.activePage === tabIdx) {
            root.open = false;
        } else {
            islandWidget.cardContent.currentCardIndex = tabIdx;
            root.openedByCommand = true;
            root.open = true;
        }
    }

    Window {
        id: overlay
        title: "Virtual Notch Capsule"
        readonly property int neededWidth: Math.ceil(Math.max(islandWidget.width, islandWidget.targetWidth)) + 2 * root.fillet + 2
        readonly property int neededHeight: Math.ceil(Math.max(islandWidget.height, islandWidget.targetHeight)) + 2
        property int settledWidth: neededWidth
        property int settledHeight: neededHeight
        onNeededWidthChanged: {
            if (neededWidth > settledWidth) settledWidth = neededWidth;
            if (neededWidth !== settledWidth) shrinkWindowTimer.restart();
        }
        onNeededHeightChanged: {
            if (neededHeight > settledHeight) settledHeight = neededHeight;
            if (neededHeight !== settledHeight) shrinkWindowTimer.restart();
        }
        Timer {
            id: shrinkWindowTimer
            interval: Math.max(80, root.motionMorph + 60)
            onTriggered: {
                overlay.settledWidth = overlay.neededWidth;
                overlay.settledHeight = overlay.neededHeight;
            }
        }
        width: settledWidth
        height: settledHeight
        color: "transparent"
        flags: Qt.FramelessWindowHint | (root.open ? 0 : Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput)
        visible: true

        LayerShell.Window.layer: LayerShell.Window.LayerTop
        LayerShell.Window.anchors: LayerShell.Window.AnchorTop
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: root.open ? LayerShell.Window.KeyboardInteractivityOnDemand : LayerShell.Window.KeyboardInteractivityNone
        LayerShell.Window.activateOnShow: false
        LayerShell.Window.scope: "virtual-notch"

        onScreenChanged: reattach.restart()
        property bool _cycling: false
        onVisibleChanged: if (!visible && !_cycling) reattach.restart()
        Connections {
            target: Qt.application
            function onScreensChanged() { reattach.restart() }
        }
        Timer {
            id: reattach
            interval: 1500
            onTriggered: {
                overlay.screen = Qt.application.screens[0];
                overlay._cycling = true;
                overlay.visible = false;
                overlay.visible = true;
                overlay._cycling = false;
            }
        }

        Island {
            id: islandWidget
            n: root
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }
}
