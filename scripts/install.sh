#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SHADOW_MODE="${1:-}"

echo "==> Building macchill (release)..."
cd "$PROJECT_DIR"
swift build -c release

BIN_DIR="$HOME/.local/bin"
LIBEXEC_DIR="$HOME/.local/libexec"
LAUNCH_DIR="$HOME/Library/LaunchAgents"
PLIST="$LAUNCH_DIR/dev.corami.macchill.plist"
LOG_DIR="$HOME/Library/Logs"

mkdir -p "$BIN_DIR" "$LIBEXEC_DIR" "$LAUNCH_DIR" "$LOG_DIR"

cp -f "$PROJECT_DIR/.build/release/macchill" "$BIN_DIR/macchill"
cp -f "$PROJECT_DIR/.build/release/macchilld" "$LIBEXEC_DIR/macchilld"
chmod 755 "$BIN_DIR/macchill" "$LIBEXEC_DIR/macchilld"
for b in "$PROJECT_DIR"/.build/release/*.bundle(N); do
  rm -rf "$LIBEXEC_DIR/$(basename "$b")"
  cp -R "$b" "$LIBEXEC_DIR/"
done

EXTRA_ARGS=""
if [[ "$SHADOW_MODE" == "--shadow" ]]; then
  EXTRA_ARGS="    <string>--shadow</string>"
fi

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.corami.macchill</string>
  <key>ProgramArguments</key>
  <array>
    <string>$LIBEXEC_DIR/macchilld</string>
${EXTRA_ARGS}
  </array>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$LOG_DIR/macchill-launchd.out.log</string>
  <key>StandardErrorPath</key>
  <string>$LOG_DIR/macchill-launchd.err.log</string>
</dict>
</plist>
EOF

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/dev.corami.macchill" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if ! launchctl print "gui/$UID_NUM/dev.corami.macchill" >/dev/null 2>&1; then
    break
  fi
  sleep 0.3
done
launchctl bootstrap "gui/$UID_NUM" "$PLIST"
launchctl kickstart -k "gui/$UID_NUM/dev.corami.macchill"

echo "==> Installed macchill CLI at $BIN_DIR/macchill and LaunchAgent at $PLIST"
sleep 1
"$BIN_DIR/macchill" status
