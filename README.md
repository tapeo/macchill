# MacChill

Native macOS daemon, CLI, and menu bar utility for keeping an unattended Mac reachable over SSH while keeping battery and thermals under control.

## Features

- **Keep-Awake & Closed-Lid SSH Availability:** Holds `PreventUserIdleSystemSleep` and manages `pmset disablesleep` via a minimal scoped root helper (`macchill-power`), with battery-floor pause/resume, thermal stage-2 safety, Low Power Mode on battery, and a boot-time reset LaunchDaemon.
- **Idle Battery Cleaner:** Gracefully terminates configured battery-heavy apps (and runs stop hooks such as `orbctl stop`) after configurable idle time on battery, with `SIGCONT` safety for thermal-suspended apps and SSH policy support.
- **Thermal Protection & System Monitoring (`MacChillKit`):** Reads real Apple Silicon die temperature (°C), CPU, memory pressure, swap, disk free, orphan helpers, trends/leaks, history charts, weekly reports, cache cleanup, and automatically freezes (`SIGSTOP`) overheating apps while you are away.
- **Wi-Fi Hotspot Fallback:** Watches real connectivity via `NWPathMonitor` and connects to a configured hotspot SSID using credentials stored in macOS `System.keychain`.
- **Remote-Ready CLI (`macchill`):** Full control locally or over SSH (`macchill status [--json]`, `awake`, `lid`, `idle`, `hotspot`, `resume`, `unlock`, `lock`, `config reload`). `unlock` reads the login password from stdin, never stores it, and supports `--for <duration>` to re-lock automatically.
- **Menu Bar App (`MacChill.app`):** Native SwiftUI `LSUIElement` menu bar app with live status icon, quick toggles, History/Weekly Report, Cache Cleanup, and unified 8-tab Settings window.

## Build & Install (on macOS)

```zsh
# 1. Build and install daemon + CLI
./scripts/install.sh

# 2. One-time privileged helper (closed-lid disablesleep, lowpowermode, Keychain hotspot, /usr/local/bin/macchill)
sudo ./scripts/install-privileged.sh

# 3. Build and install /Applications/MacChill.app + login LaunchAgent
./scripts/install-app.sh
```

## Tests

```zsh
cd Packages/MacChillKit && swift test
```
