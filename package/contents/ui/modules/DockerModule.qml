import QtQuick

/*
 * DockerModule.qml
 * Detects Docker Desktop / Docker daemon status via BackendBridge.
 * Real system status, never fabricated (BUG-039 fix).
 */
BaseModule {
    id: dockerMod
    moduleId: "docker"
    priority: 1
    preferredAccentColor: host ? host.cCyan : "#5cf2ff"

    readonly property bool isRunning: (host && host.backendBridge) ? host.backendBridge.dockerRunning : false
    readonly property string statusText: (host && host.backendBridge) ? host.backendBridge.dockerStatus : "Docker Unavailable"
}
