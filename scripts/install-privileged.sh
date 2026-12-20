#!/bin/sh
# One-time privileged installer for MacChill (must run via sudo).
# Installs:
#   1. /usr/local/libexec/macchill-power (root:wheel 0755)
#   2. /etc/sudoers.d/macchill (validated with visudo -cf)
#   3. /Library/LaunchDaemons/dev.corami.macchill-boot-reset.plist (boot safety reset)
#   4. /usr/local/bin/macchill symlink (so non-interactive SSH finds `macchill` in PATH)
set -eu

if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo: sudo $0 [username]" >&2
  exit 1
fi

TARGET_USER="${1:-${SUDO_USER:-matteo}}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

mkdir -p /usr/local/libexec /usr/local/bin /Library/LaunchDaemons

# 1. Power & hotspot micro-helper
cp -f "$SCRIPT_DIR/macchill-power" /usr/local/libexec/macchill-power
chown root:wheel /usr/local/libexec/macchill-power
chmod 0755 /usr/local/libexec/macchill-power

# 2. Scoped sudoers rule (NOPASSWD ONLY for /usr/local/libexec/macchill-power)
TMP_SUDOERS="$(mktemp /tmp/macchill-sudoers.XXXXXX)"
cat > "$TMP_SUDOERS" <<EOF
# Allow $TARGET_USER to invoke MacChill's scoped power/hotspot helper without password.
$TARGET_USER ALL=(root) NOPASSWD: /usr/local/libexec/macchill-power
EOF
chmod 0440 "$TMP_SUDOERS"
visudo -cf "$TMP_SUDOERS"
mv -f "$TMP_SUDOERS" /etc/sudoers.d/macchill
chown root:wheel /etc/sudoers.d/macchill
chmod 0440 /etc/sudoers.d/macchill

# 3. Boot-time safety reset LaunchDaemon (clears stale SleepDisabled=1 after crash/power-loss)
BOOT_PLIST="/Library/LaunchDaemons/dev.corami.macchill-boot-reset.plist"
cat > "$BOOT_PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.corami.macchill-boot-reset</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/pmset</string>
    <string>-a</string>
    <string>disablesleep</string>
    <string>0</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
EOF
chown root:wheel "$BOOT_PLIST"
chmod 0644 "$BOOT_PLIST"

# 4. Global CLI symlink so `ssh tapeo macchill ...` works without custom PATH
USER_HOME="$(dscl . -read "/Users/$TARGET_USER" NFSHomeDirectory | awk '{print $2}')"
ln -sf "$USER_HOME/.local/bin/macchill" /usr/local/bin/macchill

echo "Privileged components installed successfully for $TARGET_USER."
