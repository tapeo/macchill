#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="/Applications/MacChill.app"
LAUNCH_DIR="$HOME/Library/LaunchAgents"
APP_PLIST="$LAUNCH_DIR/dev.corami.macchill.app.plist"
LOG_DIR="$HOME/Library/Logs"

echo "==> Building MacChillApp (release)..."
cd "$PROJECT_DIR"
swift build -c release --product MacChillApp

echo "==> Packaging $APP_BUNDLE..."
pkill -TERM -x MacChillApp 2>/dev/null || true
sleep 0.5

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp -f "$PROJECT_DIR/.build/release/MacChillApp" "$APP_BUNDLE/Contents/MacOS/MacChillApp"
chmod 755 "$APP_BUNDLE/Contents/MacOS/MacChillApp"
for b in "$PROJECT_DIR"/.build/release/*.bundle(N); do
  cp -R "$b" "$APP_BUNDLE/Contents/Resources/"
done

cat > "$APP_BUNDLE/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>it</string>
  <key>CFBundleExecutable</key>
  <string>MacChillApp</string>
  <key>CFBundleIdentifier</key>
  <string>dev.corami.macchill.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>MacChill</string>
  <key>CFBundleDisplayName</key>
  <string>MacChill</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

# Ad-hoc sign the bundle
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

# Ensure dev.corami.macchill.app is in protectedApps in live config.json
CFG="$HOME/.config/macchill/config.json"
if [[ -f "$CFG" ]]; then
  python3 - "$CFG" <<'PY'
import json, sys
p = sys.argv[1]
with open(p, "r") as f:
    cfg = json.load(f)
prot = cfg.setdefault("idleCleaner", {}).setdefault("protectedApps", [])
if "dev.corami.macchill.app" not in prot:
    prot.append("dev.corami.macchill.app")
    with open(p, "w") as f:
        json.dump(cfg, f, indent=2, sort_keys=True)
        f.write("\n")
PY
  "$HOME/.local/bin/macchill" config reload >/dev/null 2>&1 || true
fi

# Register LaunchAgent so menu bar app starts automatically at login
mkdir -p "$LAUNCH_DIR" "$LOG_DIR"
cat > "$APP_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.corami.macchill.app</string>
  <key>ProgramArguments</key>
  <array>
    <string>$APP_BUNDLE/Contents/MacOS/MacChillApp</string>
  </array>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$LOG_DIR/macchill-app.out.log</string>
  <key>StandardErrorPath</key>
  <string>$LOG_DIR/macchill-app.err.log</string>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/dev.corami.macchill.app" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if ! launchctl print "gui/$UID_NUM/dev.corami.macchill.app" >/dev/null 2>&1; then
    break
  fi
  sleep 0.3
done
launchctl bootstrap "gui/$UID_NUM" "$APP_PLIST"
launchctl kickstart -k "gui/$UID_NUM/dev.corami.macchill.app"

sleep 1
echo "==> MacChill.app installed and running:"
pgrep -lf MacChillApp
