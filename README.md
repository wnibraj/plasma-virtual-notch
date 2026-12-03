<h1 align="center">Virtual Notch — Dynamic Island for KDE Plasma</h1>

<p align="center">
  A native, adaptive Dynamic Island and system control center for KDE Plasma 6.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/KDE%20Plasma-6-1D99F3?style=flat-square&logo=kde&logoColor=white" alt="KDE Plasma 6">
  <img src="https://img.shields.io/badge/Wayland-Supported-FCC624?style=flat-square&logo=wayland&logoColor=black" alt="Wayland">
  <img src="https://img.shields.io/badge/Qt-6-41CD52?style=flat-square&logo=qt&logoColor=white" alt="Qt 6">
  <img src="https://img.shields.io/badge/Python-3-3776AB?style=flat-square&logo=python&logoColor=white" alt="Python">
  <img src="https://img.shields.io/badge/Version-2.0.0-blueviolet?style=flat-square" alt="Version">
  <img src="https://img.shields.io/badge/License-GPL--2.0%2B-blue?style=flat-square" alt="License">
</p>

<p align="center">
  <a href="#features">Features</a> •
  <a href="#installation">Installation</a> •
  <a href="#architecture">Architecture</a> •
  <a href="#customization">Customization</a> •
  <a href="#testing">Testing</a> •
  <a href="#contributors">Contributors</a>
</p>

## Overview

Virtual Notch is a native desktop enhancement for KDE Plasma 6 on Wayland, inspired by modern dynamic desktop interfaces.

It transforms a compact virtual notch into an adaptive desktop companion that provides system information, media playback, privacy indicators, notifications, system controls and wallpaper management through a unified interface.

The notch automatically adapts to system activity while remaining unobtrusive during everyday desktop use.

Originally created by [@wnibraj](https://github.com/wnibraj), this extended implementation by [@GaneshNil](https://github.com/GaneshNil) focuses on transforming the original virtual notch into a modular Dynamic Island and native KDE system control center, with additional emphasis on security, accessibility, performance and maintainability.

This repository is an extended fork of the original Virtual Notch project, with all verified features and improvements consolidated on the `main` branch.

## Preview

### Compact Dynamic Island

| Idle state | Media playback | Microphone activity |
|---|---|---|
| ![Idle state](docs/screenshots/notch-idle.png) | ![Media playback](docs/screenshots/notch-music.png) | ![Microphone activity](docs/screenshots/notch-mic.png) |

### Expanded Dynamic Island

| System telemetry | Media player | Control center |
|---|---|---|
| ![System telemetry](docs/screenshots/notch-card.png) | ![Media player](docs/screenshots/notch-media.png) | ![Control center](docs/screenshots/notch-controls.png) |

<p align="center">
  <img src="docs/demo.gif" alt="Virtual Notch demonstration" width="720">
</p>

> Repository screenshots and demonstration assets may be rendered from QML using sample data. The demonstration GIF may represent an earlier version of the interface.

## Features

### Adaptive Dynamic Island

- Compact top-center desktop notch.
- Context-aware expansion and contraction.
- Animated capsule transitions.
- Click-through overlay behavior.
- Automatic slide-away behavior near the pointer.
- Configurable hover and dwell activation.
- Contextual activity indicators.
- Reduced-motion support.
- Customizable dimensions and appearance.

### System Monitoring

Monitor supported hardware and system metrics directly from the **Stats** panel:

- CPU temperature and utilization.
- GPU temperature and utilization.
- GPU thermal and sleep states.
- RAM usage.
- SSD temperature.
- Battery information.
- Fan speed.
- System uptime.
- Docker-related statistics where available.

Hardware information depends on sensors and services available on the host system.

### Media Experience

- Native MPRIS media player integration.
- Track and artist information.
- Album artwork.
- Artwork-adaptive accent colors.
- Play and pause controls.
- Previous and next track.
- Wavy playback progress indicator.
- Seeking where supported.
- Animated playback indicators.
- Integration with compatible desktop media players.

### Native System Control Center

Access supported KDE system controls from one interface.

| Category | Capabilities |
|---|---|
| Network | Wi-Fi state and network management |
| Bluetooth | Device connectivity and management |
| Audio | Output volume and device controls |
| Microphone | Input controls and activity indicators |
| Display | Screen brightness and supported display actions |
| Power | Battery information and power profiles |
| Notifications | Notification activity and Do Not Disturb |
| Clipboard | Optional clipboard integration |

Individual operations depend on the installed KDE services, permissions and hardware capabilities.

### Wallpaper Gallery

- Integrated wallpaper browsing.
- Image previews.
- Wallpaper folder selection.
- Favorite wallpapers.
- Recently used wallpapers.
- Wallpaper application.
- Configurable transition effects.
- Integration with KDE wallpaper management.

### Notifications and Privacy

- Microphone-in-use indicators.
- Application activity information.
- Notification integration.
- Contextual activity events.
- Opt-in clipboard functionality.
- Local-first system control architecture.

### Weather and Clock

- Current time.
- Local weather information.
- Weather condition icons.
- Configurable city.
- Open-Meteo integration without an API key.
- CPU temperature fallback when weather is not configured.

## Installation

### Requirements

| Requirement | Details |
|---|---|
| Desktop environment | KDE Plasma 6 |
| Display server | Wayland |
| Qt | Qt 6.7 or newer, as documented by the project |
| Backend | Python 3 |
| Service manager | `systemd` user services |
| Hardware controls | `python3-dbus` and supported system services |
| Package manager | `kpackagetool6` |
| Configuration utility | `kwriteconfig6` |
| D-Bus utility | `busctl` |

Required Plasma components include:

- `layer-shell-qt`
- `libksysguard`
- `ksystemstats`
- `plasma-pa`
- `plasma-workspace`

Additional KDE networking, Bluetooth, power management and notification components are required for their corresponding features.

Package names may vary between Linux distributions.

### Step 1 — Clone the repository

```bash
git clone https://github.com/GaneshNil/plasma-virtual-notch.git
cd plasma-virtual-notch
./install.sh
```

Or run Steps 2 and 3 below to verify your Wayland session before installing.

### Step 2 — Verify your desktop session

```bash
echo "$XDG_SESSION_TYPE"
```

Expected output:

```text
wayland
```

### Step 3 — Install the Dynamic Island

```bash
./install.sh
```

Run the installer from a terminal inside your active KDE Plasma session.

The installer:

- Installs the widget for the current user.
- Installs the KWin helper script.
- Checks required utilities.
- Detects available hardware sensors.
- Performs backend compilation and health checks.
- Configures the user-level backend service.
- Includes rollback mechanisms for installation failures.

The installation script does not require root privileges.

### Optional — Enable weather

```bash
./install.sh --city "Pune, India"
```

Replace the city with your preferred location.

To disable weather:

```bash
./install.sh --city ""
```

### Update

From the existing repository directory:

```bash
git pull --ff-only
./install.sh
```

Review the latest changes before updating.

## Usage

| Interaction | Behavior |
|---|---|
| Normal desktop usage | Displays the compact notch |
| Move the pointer near the notch | Slides away when enabled |
| Hold the pointer near the top activation edge | Expands the Dynamic Island |
| Select **Stats** | Opens system telemetry |
| Select **Media** | Opens media playback controls |
| Select **Controls** | Opens the native control center |
| Select **Wallpapers** | Opens the wallpaper gallery |
| Move outside the active area | Collapses according to the configured behavior |
| Microphone becomes active | Displays a privacy indicator |
| Media begins playing | Displays contextual playback information |

The default dwell duration is 600 milliseconds and can be configured.

## Architecture

Virtual Notch uses a native, modular architecture rather than Electron or a browser-based desktop interface.

```mermaid
flowchart TD
    A["KDE Plasma Desktop"] --> B["KWin Cursor Tracking"]
    B --> C["Dynamic Island State Controller"]
    C --> D["QML Island Interface"]
    D --> E["Stats Panel"]
    D --> F["Media Panel"]
    D --> G["Controls Panel"]
    D --> H["Wallpaper Gallery"]
    E --> I["KSystemStats"]
    F --> J["MPRIS"]
    G --> K["Backend Bridge"]
    H --> K
    K --> L["Python Control Service"]
    L --> M["Session and System D-Bus"]
    M --> N["Network and Bluetooth"]
    M --> O["Audio and Power Services"]
    M --> P["KDE System Services"]
```

### Core components

| Component | Responsibility |
|---|---|
| Qt Quick / QML | Native interface and component rendering |
| KDE Plasma | Desktop integration and system services |
| KWin JavaScript | Cursor tracking and hover interaction |
| LayerShell | Wayland overlay window |
| Python | Local backend control service |
| D-Bus | Communication with system services |
| MPRIS | Media player integration |
| KSystemStats | Hardware telemetry |
| `systemd` | User-level backend service management |
| `pytest` | Automated backend and regression testing |

### Project structure

```text
plasma-virtual-notch/
├── backend/
│   ├── control_bridge.py
│   └── virtualnotch-bridge.service
├── package/
│   ├── metadata.json
│   ├── backend/
│   │   └── control_bridge.py
│   └── contents/
│       ├── config/
│       │   └── main.xml
│       └── ui/
│           ├── main.qml
│           ├── Island.qml
│           ├── StatsCard.qml
│           ├── TelemetryPanel.qml
│           ├── MediaPanel.qml
│           ├── ControlsPanel.qml
│           ├── WallpaperCard.qml
│           ├── Equalizer.qml
│           ├── components/
│           ├── modules/
│           └── icons/
├── kwin-script/
│   ├── metadata.json
│   └── contents/code/
│       └── main.js
├── tests/
├── docs/
│   ├── screenshots/
│   └── demo.gif
├── tools/
├── install.sh
├── uninstall.sh
├── LICENSE
└── README.md
```

## Customization

Virtual Notch provides configurable appearance, behavior and feature modules.

### Appearance

- Island width and height.
- Expanded card width.
- Corner radius.
- Background color and opacity.
- Custom accent color.
- KDE system accent integration.
- Artwork-adaptive media accents.
- Rim glow.
- Compact layout.

### Interaction and motion

- Hover activation.
- Dwell duration.
- Activity display duration.
- Slide-away behavior.
- Reduced-motion mode.
- Wallpaper transitions.

### Feature modules

Available configuration options include:

- Media.
- Microphone.
- Notifications.
- System monitoring.
- Audio.
- Network.
- Bluetooth.
- Battery.
- USB.
- Clipboard.
- Weather.

The configuration schema is available in:

- `package/contents/config/main.xml`

### Default configuration

| Setting | Default |
|---|---|
| Notch width | `136` |
| Notch height | `32` |
| Expanded card width | `420` |
| Dwell duration | `600 ms` |
| Activity duration | `3500 ms` |
| Background | `#0B0C10` |
| Accent | `#C084FC` |
| Artwork accent | Enabled |
| Clipboard | Disabled |
| Reduced motion | Disabled |

## Performance

The application is designed to remain active throughout the desktop session while minimizing unnecessary resource consumption.

Optimization strategies include:

- Visibility-aware hardware monitoring.
- Conditional sensor updates.
- Native KDE integrations.
- Event-driven system activity where supported.
- Configurable animations.
- Reduced-motion support.
- Resource-aware component management.
- Avoidance of Electron and embedded browser runtimes.
- Hover-state and IPC optimization.

Actual CPU, GPU and memory consumption varies depending on hardware, enabled modules, compositor behavior and system configuration.

## Security and privacy

The extended implementation introduces additional security protections around the local control bridge.

Security measures include:

- Loopback-only backend binding at `127.0.0.1:19842`.
- Token-based authentication.
- Restricted runtime directory permissions.
- Protected authentication token files.
- HTTP request header validation.
- Host and origin validation.
- Restricted cross-origin access.
- Disabled token-discovery endpoint.
- Wallpaper filesystem containment checks.
- Kernel-level file locking.
- Controlled access to system services.
- Opt-in clipboard integration.

The backend is intended for local desktop integration, not remote network access.

When weather is enabled, Open-Meteo receives location information required for weather requests.

For suspected security issues, contact the maintainers privately rather than publishing credentials, authentication tokens or sensitive logs.

## Testing

The repository includes automated regression tests covering backend functionality, security, deployment and selected UI contracts.

| Test file | Coverage area |
|---|---|
| `test_bridge_concurrency_and_routes.py` | Concurrent requests and HTTP routing |
| `test_bridge_security.py` | Authentication and security boundaries |
| `test_install_rollback.py` | Installation and rollback |
| `test_kwin_and_ui_contracts.py` | KWin interaction and UI contracts |
| `test_thermal_state.py` | Hardware thermal state handling |

### Run automated tests

Install `pytest` in an appropriate Python development environment.

From the repository root:

```bash
python3 -m pytest -v
```

### Backend preflight

```bash
python3 backend/control_bridge.py --health
```

Automated tests complement real KDE runtime testing. Passing static and mocked tests alone does not guarantee that every hardware-dependent system operation works on every distribution.

## Troubleshooting

- **Dynamic Island does not appear.** Confirm that you are using Wayland (`echo "$XDG_SESSION_TYPE"`), inspect logs with `journalctl --user -b | grep -i virtualnotch`, and verify that the Virtual Notch KWin helper is enabled under KDE System Settings.
- **System controls are unavailable.** Check the backend service (`systemctl --user status virtualnotch-bridge.service`), inspect backend logs (`journalctl --user -u virtualnotch-bridge.service -b`), and verify that the relevant KDE services and Python D-Bus bindings are installed.
- **Hardware metrics are missing.** Check available system sensors (`busctl --user call org.kde.ksystemstats1 /org/kde/ksystemstats1 org.kde.ksystemstats1 allSensors`). Some hardware does not expose all temperature, fan or power sensors.
- **Hover activation is not working.** Check whether the KWin helper script is enabled and review the configured notch dimensions and activation behavior.
- **Weather is unavailable.** Check your internet connection and configured city name (`./install.sh --city "Pune, India"`).
- **Installation fails.** Review the installation output and backend logs. Do not manually remove unrelated KDE configuration files while troubleshooting.

## Uninstallation

From the repository directory:

```bash
./uninstall.sh
```

This removes the installed Virtual Notch components and associated backend service according to the uninstall script.

Review the script if you need to preserve existing widget preferences.

## Compatibility and limitations

- Designed for KDE Plasma 6 on Wayland.
- X11 is not a supported target.
- The original project is primarily designed for a single-screen environment.
- Multi-monitor behavior may vary.
- Some features depend on hardware-specific sensors.
- Media seeking depends on player capabilities.
- System controls require their corresponding KDE or system services.
- Distribution-specific dependency names may differ.
- Not all features have been independently runtime-verified on every supported environment.

## Contributors

### Original creator

- **[wnibraj](https://github.com/wnibraj) — Original creator**: Creator of the original Plasma Virtual Notch project, including the foundational Wayland overlay, virtual notch interaction, media indicators, microphone activity indicators and system monitoring experience.
- Original repository: [wnibraj/plasma-virtual-notch](https://github.com/wnibraj/plasma-virtual-notch)

### Extended implementation and open-source contributions

- **[Ganesh Nil (@GaneshNil)](https://github.com/GaneshNil) — Open-source contributor and extended implementation developer**: Contributed to the evolution of the original Virtual Notch into a modular Dynamic Island and native KDE system control center.

### Major contributions

| Area | Contribution |
|---|---|
| UI/UX redesign | Redesigned the expanded experience into Stats, Media, Controls and Wallpapers panels |
| Modular architecture | Introduced dedicated telemetry, media and control panel components |
| Media experience | Added adaptive artwork accents, refined playback controls and wavy progress visualization |
| Native system controls | Expanded KDE integrations for networking, Bluetooth, audio, brightness, power and notifications |
| Backend engineering | Extended and hardened the Python and D-Bus control bridge |
| Security | Improved local authentication, request validation, runtime permissions and filesystem containment |
| Wallpapers | Enhanced the gallery with favorites, previews, recent wallpapers and transition effects |
| Interaction | Improved hover handling, dwell behavior and island transitions |
| Accessibility | Worked on keyboard interactions, focus behavior, dismissal and reduced motion |
| Performance | Improved resource gating and investigated unnecessary polling and IPC overhead |
| Testing | Added automated backend, security, deployment, thermal-state and UI-contract tests |
| Deployment | Improved installation preflight, service management and rollback mechanisms |
| Documentation | Expanded project documentation and visual demonstration assets |

Permanent history and upstream comparison links:

- [Compare fork `main` against upstream `wnibraj:main`](https://github.com/wnibraj/plasma-virtual-notch/compare/main...GaneshNil:plasma-virtual-notch:main)
- Milestone commits: [`94675ad`](https://github.com/GaneshNil/plasma-virtual-notch/commit/94675ad) (Adaptive Liquid redesign & tests), [`54da2a2`](https://github.com/GaneshNil/plasma-virtual-notch/commit/54da2a2) (hover/Docker/morph fixes), [`f915e6e`](https://github.com/GaneshNil/plasma-virtual-notch/commit/f915e6e) (Stats layout), [`abcf224`](https://github.com/GaneshNil/plasma-virtual-notch/commit/abcf224) (README screenshots)

These contributions build on the original project and do not replace the original author's attribution.

## Development roadmap

Future improvements may include:

- Expanded native system tray functionality.
- Additional runtime integration tests.
- Further accessibility verification.
- Improved multi-monitor support.
- More advanced contextual activity handling.
- Additional performance optimization.
- Further visual and interaction refinements.
- Broader Linux distribution compatibility.

Roadmap items are proposed development directions, not guarantees of currently available functionality.

## Contributing

Contributions, bug reports, design suggestions and performance improvements are welcome.

To contribute:

1. Fork the repository.
2. Create a dedicated feature or bug-fix branch.
3. Make focused, maintainable changes.
4. Preserve existing functionality and security protections.
5. Run the relevant automated tests.
6. Verify affected features on KDE Plasma.
7. Include screenshots for visual changes.
8. Open a pull request describing your changes.

Example:

```bash
git checkout -b feature/your-improvement
git add .
git commit -m "feat: describe your improvement"
git push -u origin feature/your-improvement
```

When reporting an issue, include:

- Linux distribution.
- KDE Plasma version.
- Qt version.
- Wayland session information.
- Steps to reproduce.
- Expected and actual behavior.
- Relevant logs or screenshots.

Do not include authentication tokens or sensitive personal information.

## Acknowledgements

This project builds upon the original work of [@wnibraj](https://github.com/wnibraj) and the open-source Linux desktop ecosystem.

Special acknowledgement to:

- KDE and KDE Plasma developers.
- Qt and Qt Quick developers.
- KWin and Wayland contributors.
- MPRIS and D-Bus projects.
- Open-Meteo.
- The Linux open-source community.

## License

Distributed under the GNU General Public License, version 2 or later (`GPL-2.0-or-later`).

See [LICENSE](LICENSE) for the complete license terms.

Original copyright and license notices remain applicable to the respective contributions.

<p align="center">
  Built for KDE Plasma. Designed for everyday desktop experiences.
</p>

<p align="center">
  <a href="https://github.com/wnibraj/plasma-virtual-notch">Original Project</a> •
  <a href="https://github.com/GaneshNil/plasma-virtual-notch">Extended Project</a> •
  <a href="https://github.com/GaneshNil">Contributor Profile</a>
</p>
