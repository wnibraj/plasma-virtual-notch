import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support

/*
 * BackendBridge.qml
 * Full two-way execution bridge connecting QML to control_bridge.py:
 * - Owner-only 0600 runtime token file authentication (no HTTP token endpoint)
 * - Separated connectivity, authorization, and staleness state
 * - Request generation IDs, single-completion guards, and explicit timeout/abort handling
 * - Token rotation recovery on idempotent GETs without replaying non-idempotent POSTs
 * - Strictly opt-in, on-demand clipboard history fetching
 */
QtObject {
    id: bridge

    readonly property string apiBase: "http://127.0.0.1:19842"

    // Operational state (separated connectivity, auth, and staleness)
    property bool connected: false
    property bool authorized: false
    readonly property bool available: connected && authorized
    property bool stale: false
    property double lastSuccessMs: 0
    property string lastError: ""

    property string token: ""
    property bool tokenLoaded: false
    property bool _tokenLoading: false
    property int _tokenGeneration: 0
    property var _tokenWaiters: []

    // Opt-in clipboard state (bound from Plasmoid configuration)
    property bool clipboardEnabled: false
    onClipboardEnabledChanged: {
        if (!clipboardEnabled) {
            clipboardHistory = [];
        }
    }

    // Request generation IDs to prevent late responses from overwriting newer state
    property int _nextReqId: 0
    property int _latestStateReqId: 0
    property int _latestWallpaperReqId: 0
    property int _latestClipboardReqId: 0
    property int _latestDirReqId: 0

    // System values (null / empty when service unavailable)
    property var powerProfile: null
    property var brightnessPct: null
    property var clipboardHistory: []
    property var wifiEnabled: null
    property var btPowered: null
    property bool dockerRunning: false
    property string dockerStatus: "Docker Stopped"
    property var servicesAvailable: ({})

    // Wallpaper state
    property var wallpapers: []
    property string wallpaperDir: ""
    property string currentWallpaper: ""
    property string wallpaperSearch: ""
    property bool isLoadingWallpapers: false

    // In-card folder browser state
    property string dirBrowserPath: ""
    property string dirBrowserParent: ""
    property string dirBrowserHome: ""
    property var dirBrowserList: []
    property bool isLoadingDirs: false
    property string dirBrowserError: ""

    readonly property var filteredWallpapers: {
        if (!wallpapers || wallpapers.length === 0) return [];
        if (!wallpaperSearch || wallpaperSearch.trim() === "") return wallpapers;
        var query = wallpaperSearch.trim().toLowerCase();
        return wallpapers.filter(function(item) {
            return (item.name && item.name.toLowerCase().indexOf(query) !== -1) ||
                   (item.filename && item.filename.toLowerCase().indexOf(query) !== -1);
        });
    }

    readonly property string _tokenReadCmd: "cat \"${XDG_RUNTIME_DIR}/virtualnotch/bridge.token\" 2>/dev/null || cat \"${XDG_STATE_HOME:-$HOME/.local/state}/virtualnotch/bridge.token\" 2>/dev/null"
    property string _activeTokenCmd: ""

    property var _tokenSource: Plasma5Support.DataSource {
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            var out = (data && data["stdout"]) ? String(data["stdout"]).trim() : "";
            disconnectSource(sourceName);
            if (sourceName !== bridge._activeTokenCmd) return;
            bridge._finishTokenLoad(out);
        }
    }

    property var _tokenTimeout: Timer {
        interval: 2000
        repeat: false
        onTriggered: {
            if (bridge._tokenLoading) {
                if (bridge._activeTokenCmd) bridge._tokenSource.disconnectSource(bridge._activeTokenCmd);
                bridge._finishTokenLoad("");
            }
        }
    }

    function _finishTokenLoad(tok) {
        if (!_tokenLoading) return;
        _tokenLoading = false;
        _tokenTimeout.stop();
        if (tok && tok.length >= 32) {
            bridge.token = tok;
            bridge.tokenLoaded = true;
        } else {
            bridge.token = "";
            bridge.tokenLoaded = false;
            bridge.authorized = false;
            bridge.lastError = "Bridge token unavailable";
        }
        var waiters = bridge._tokenWaiters.slice();
        bridge._tokenWaiters = [];
        for (var i = 0; i < waiters.length; i++) {
            waiters[i](bridge.token);
        }
    }

    // Load session token from owner-only 0600 runtime file via Plasma executable DataSource
    function ensureToken(callback, forceReload) {
        if (!forceReload && token && token.length >= 32) {
            if (callback) callback(token);
            return;
        }

        if (callback) {
            _tokenWaiters.push(callback);
        }
        if (_tokenLoading && !forceReload) {
            return;
        }
        if (forceReload) {
            token = "";
            tokenLoaded = false;
        }
        ++_tokenGeneration;
        if (_activeTokenCmd) {
            _tokenSource.disconnectSource(_activeTokenCmd);
        }
        _activeTokenCmd = _tokenReadCmd + " # " + _tokenGeneration;
        _tokenLoading = true;
        _tokenTimeout.restart();
        _tokenSource.connectSource(_activeTokenCmd);
    }

    Component.onCompleted: Qt.callLater(loadState)

    function clearCachedClipboard() {
        bridge.clipboardHistory = [];
    }

    property bool panelActive: false
    property bool telemetryActive: false
    property var thermal: ({})
    property bool gpuSuspended: false
    property var syncTimer: Timer {
        interval: bridge.available ? 4000 : 8000
        repeat: true
        running: bridge.panelActive
        triggeredOnStart: true
        onTriggered: bridge.loadState()
    }
    function _applyDockerState(dockerObj) {
        if (dockerObj !== undefined && dockerObj) {
            bridge.dockerRunning = !!dockerObj.running;
            bridge.dockerStatus = dockerObj.status || (dockerObj.running ? "Docker Running" : "Docker Stopped");
        }
    }

    property var thermalTimer: Timer {
        interval: 5000
        repeat: true
        running: bridge.telemetryActive
        triggeredOnStart: true
        onTriggered: bridge.httpGet("/api/thermal", function(err, data) {
            if (!bridge.telemetryActive) return;
            bridge.thermal = !err && data ? data : {};
            bridge.gpuSuspended = bridge.thermal.gpu_suspended === true;
            if (!err && data) {
                bridge._applyDockerState(data.docker);
            }
        })
    }

    function _hasPreviousData() {
        return bridge.powerProfile !== null || bridge.brightnessPct !== null || bridge.lastSuccessMs > 0;
    }

    function httpGet(endpoint, callback, allowAuthRetry, forcedReqId) {
        var canRetry = (allowAuthRetry === undefined) ? true : !!allowAuthRetry;
        var reqId = (forcedReqId !== undefined && forcedReqId !== null) ? forcedReqId : ++bridge._nextReqId;

        ensureToken(function(authToken) {
            if (!authToken) {
                bridge.authorized = false;
                if (bridge._hasPreviousData()) bridge.stale = true;
                bridge.lastError = "Authentication token missing";
                if (callback) callback("Authentication token missing", null, reqId);
                return;
            }

            var done = false;
            function finish(err, res) {
                if (done) return;
                done = true;
                if (callback) callback(err, res, reqId);
            }

            var xhr = new XMLHttpRequest();
            xhr.open("GET", apiBase + endpoint, true);
            xhr.setRequestHeader("X-VirtualNotch-Token", authToken);
            if (endpoint === "/api/clipboard" && bridge.clipboardEnabled) {
                xhr.setRequestHeader("X-VirtualNotch-Clipboard-OptIn", "true");
            }
            xhr.timeout = 3000;
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE) {
                    if (xhr.status === 200) {
                        try {
                            var res = JSON.parse(xhr.responseText);
                            bridge.connected = true;
                            bridge.authorized = true;
                            bridge.stale = false;
                            bridge.lastError = "";
                            bridge.lastSuccessMs = Date.now();
                            finish(null, res);
                        } catch (e) {
                            bridge.connected = true;
                            if (bridge._hasPreviousData()) bridge.stale = true;
                            bridge.lastError = "JSON parse error";
                            finish(e, null);
                        }
                    } else if (xhr.status === 401 || xhr.status === 403) {
                        bridge.connected = true;
                        bridge.authorized = false;
                        bridge.token = "";
                        bridge.tokenLoaded = false;
                        if (bridge._hasPreviousData()) bridge.stale = true;
                        if (canRetry && xhr.status === 401) {
                            // One bounded token reload + retry for idempotent GET, preserving original reqId
                            bridge.ensureToken(function(newTok) {
                                if (newTok) {
                                    bridge.httpGet(endpoint, callback, false, reqId);
                                } else {
                                    bridge.lastError = "HTTP " + xhr.status;
                                    finish("HTTP " + xhr.status, null);
                                }
                            }, true);
                            done = true;
                            return;
                        }
                        bridge.lastError = "HTTP " + xhr.status;
                        finish("HTTP " + xhr.status, null);
                    } else if (xhr.status === 0) {
                        bridge.connected = false;
                        if (bridge._hasPreviousData()) bridge.stale = true;
                        bridge.lastError = "Connection refused";
                        finish("Network error", null);
                    } else {
                        bridge.connected = true;
                        if (bridge._hasPreviousData()) bridge.stale = true;
                        bridge.lastError = "HTTP " + xhr.status;
                        finish("HTTP " + xhr.status, null);
                    }
                }
            };
            xhr.onerror = function() {
                bridge.connected = false;
                if (bridge._hasPreviousData()) bridge.stale = true;
                bridge.lastError = "Connection refused";
                finish("Network error", null);
            };
            xhr.ontimeout = function() {
                bridge.connected = false;
                if (bridge._hasPreviousData()) bridge.stale = true;
                bridge.lastError = "Request timed out";
                finish("Timeout", null);
            };
            xhr.onabort = function() {
                finish("Aborted", null);
            };
            xhr.send();
        }, false);
    }

    function httpPost(endpoint, data, callback) {
        ensureToken(function(authToken) {
            if (!authToken) {
                bridge.authorized = false;
                bridge.lastError = "Authentication token missing";
                if (callback) callback("Authentication token missing", null);
                return;
            }

            var done = false;
            function finish(err, res) {
                if (done) return;
                done = true;
                if (callback) callback(err, res);
            }

            var xhr = new XMLHttpRequest();
            xhr.open("POST", apiBase + endpoint, true);
            xhr.setRequestHeader("Content-Type", "application/json");
            xhr.setRequestHeader("X-VirtualNotch-Token", authToken);
            if ((endpoint === "/api/copy_clipboard" || endpoint === "/api/clear_clipboard") && bridge.clipboardEnabled) {
                xhr.setRequestHeader("X-VirtualNotch-Clipboard-OptIn", "true");
            }
            xhr.timeout = endpoint === "/api/set_wallpaper" ? 18000 : 6000;
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE) {
                    if (xhr.status === 200) {
                        try {
                            var res = JSON.parse(xhr.responseText);
                            bridge.connected = true;
                            bridge.authorized = true;
                            bridge.stale = false;
                            bridge.lastError = "";
                            bridge.lastSuccessMs = Date.now();
                            finish(null, res);
                        } catch (e) {
                            bridge.lastError = "JSON parse error";
                            finish(e, null);
                        }
                    } else if (xhr.status === 401 || xhr.status === 403) {
                        // Never replay non-idempotent POST writes on auth failure; refresh token for future calls
                        bridge.connected = true;
                        bridge.authorized = false;
                        bridge.token = "";
                        bridge.tokenLoaded = false;
                        if (bridge._hasPreviousData()) bridge.stale = true;
                        bridge.lastError = "Authentication expired — please retry";
                        if (xhr.status === 401) {
                            bridge.ensureToken(null, true);
                        }
                        finish("HTTP " + xhr.status, null);
                    } else if (xhr.status === 0) {
                        bridge.connected = false;
                        if (bridge._hasPreviousData()) bridge.stale = true;
                        bridge.lastError = "Connection refused";
                        finish("Network error", null);
                    } else {
                        bridge.connected = true;
                        bridge.lastError = "HTTP " + xhr.status;
                        finish("HTTP " + xhr.status, null);
                    }
                }
            };
            xhr.onerror = function() {
                bridge.connected = false;
                if (bridge._hasPreviousData()) bridge.stale = true;
                bridge.lastError = "Connection refused";
                finish("Network error", null);
            };
            xhr.ontimeout = function() {
                bridge.connected = false;
                if (bridge._hasPreviousData()) bridge.stale = true;
                bridge.lastError = "Request timed out";
                finish("Timeout", null);
            };
            xhr.onabort = function() {
                finish("Aborted", null);
            };
            xhr.send(JSON.stringify(data || {}));
        }, false);
    }

    function loadState() {
        var targetReqId = bridge._nextReqId + 1;
        bridge._latestStateReqId = targetReqId;
        httpGet("/api/state", function(err, res, reqId) {
            if (reqId < bridge._latestStateReqId) return;
            if (!err && res) {
                if (res.services_available) bridge.servicesAvailable = res.services_available;
                if (res.power_profile !== undefined) bridge.powerProfile = res.power_profile;
                if (res.brightness_pct !== undefined) bridge.brightnessPct = res.brightness_pct;
                if (res.wifi_enabled !== undefined) bridge.wifiEnabled = res.wifi_enabled;
                if (res.bt_powered !== undefined) bridge.btPowered = res.bt_powered;
                bridge._applyDockerState(res.docker);
                if (res.current_wallpaper !== undefined) bridge.currentWallpaper = res.current_wallpaper;
            }
        });
    }

    function loadClipboardHistory() {
        if (!bridge.clipboardEnabled) {
            bridge.clipboardHistory = [];
            return;
        }
        var targetReqId = bridge._nextReqId + 1;
        bridge._latestClipboardReqId = targetReqId;
        httpGet("/api/clipboard", function(err, res, reqId) {
            if (reqId < bridge._latestClipboardReqId) return;
            if (!bridge.clipboardEnabled) {
                bridge.clipboardHistory = [];
                return;
            }
            if (!err && res && res.clipboard_history !== undefined) {
                bridge.clipboardHistory = res.clipboard_history;
            }
        });
    }

    function loadWallpapers() {
        isLoadingWallpapers = true;
        var targetReqId = bridge._nextReqId + 1;
        bridge._latestWallpaperReqId = targetReqId;
        httpGet("/api/wallpapers", function(err, res, reqId) {
            if (reqId < bridge._latestWallpaperReqId) return;
            isLoadingWallpapers = false;
            if (!err && res) {
                if (res.wallpaper_dir !== undefined) bridge.wallpaperDir = res.wallpaper_dir;
                if (res.wallpapers) bridge.wallpapers = res.wallpapers;
                if (res.current_wallpaper !== undefined) bridge.currentWallpaper = res.current_wallpaper;
            }
        });
    }

    function listDirs(dirPath) {
        isLoadingDirs = true;
        dirBrowserError = "";
        var targetReqId = bridge._nextReqId + 1;
        bridge._latestDirReqId = targetReqId;
        var q = (dirPath && dirPath.trim() !== "") ? ("?path=" + encodeURIComponent(dirPath.trim())) : "";
        httpGet("/api/list_dirs" + q, function(err, res, reqId) {
            if (reqId < bridge._latestDirReqId) return;
            isLoadingDirs = false;
            if (!err && res && res.ok) {
                bridge.dirBrowserPath = res.path || "";
                bridge.dirBrowserParent = res.parent || "";
                bridge.dirBrowserHome = res.home || "";
                bridge.dirBrowserList = res.dirs || [];
            } else {
                bridge.dirBrowserError = (res && res.error) ? res.error : (err || "Could not list folder");
            }
        });
    }

    function setWallpaperDir(dirPath) {
        if (!dirPath || !bridge.available) return;
        isLoadingWallpapers = true;
        var targetReqId = ++bridge._nextReqId;
        bridge._latestWallpaperReqId = targetReqId;
        httpPost("/api/set_wallpaper_dir", { path: dirPath }, function(err, res) {
            if (targetReqId < bridge._latestWallpaperReqId) return;
            isLoadingWallpapers = false;
            if (!err && res && res.ok === true) {
                if (res.wallpaper_dir !== undefined) bridge.wallpaperDir = res.wallpaper_dir;
                bridge.wallpapers = res.wallpapers || [];
                if (res.current_wallpaper !== undefined) bridge.currentWallpaper = res.current_wallpaper;
                bridge.lastError = "";
            } else {
                bridge.lastError = (res && res.error) ? res.error : "Failed switching wallpaper folder";
            }
        });
    }

    // Confirm-then-update protocol
    function setWallpaper(path, callback) {
        if (!path || !bridge.available) {
            if (callback) callback(false);
            return;
        }
        httpPost("/api/set_wallpaper", { path: path }, function(err, res) {
            var ok = !err && res && res.ok === true;
            if (ok) {
                bridge.currentWallpaper = res.path || path;
                bridge.loadState();
            } else {
                bridge.lastError = (res && res.error) ? res.error : "Failed setting wallpaper";
            }
            if (callback) callback(ok);
        });
    }

    function setBrightness(pct) {
        if (!bridge.available) return;
        var oldVal = brightnessPct;
        httpPost("/api/set_brightness", { pct: pct }, function(err, res) {
            if (!err && res && res.ok === true && res.brightness_pct !== undefined) {
                bridge.brightnessPct = res.brightness_pct;
            } else {
                bridge.brightnessPct = oldVal; // Rollback
                bridge.lastError = (res && res.error) ? res.error : "Failed setting brightness";
            }
        });
    }

    function setPowerProfile(profile) {
        if (!bridge.available) return;
        var oldVal = powerProfile;
        httpPost("/api/set_power_profile", { profile: profile }, function(err, res) {
            if (!err && res && res.ok === true && res.power_profile) {
                bridge.powerProfile = res.power_profile;
            } else {
                bridge.powerProfile = oldVal; // Rollback
                bridge.lastError = (res && res.error) ? res.error : "Failed setting power profile";
            }
        });
    }

    function copyClipboard(text) {
        if (!bridge.clipboardEnabled || !bridge.available) return;
        httpPost("/api/copy_clipboard", { text: text }, function(err, res) {
            if (!err && res && res.ok === true) {
                bridge.loadClipboardHistory();
            }
        });
    }

    function clearClipboard() {
        if (!bridge.clipboardEnabled || !bridge.available) return;
        httpPost("/api/clear_clipboard", {}, function(err, res) {
            if (!err && res && res.ok === true) {
                bridge.clipboardHistory = [];
            } else {
                bridge.lastError = (res && res.error) ? res.error : "Failed clearing clipboard";
            }
        });
    }
}
