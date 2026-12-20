#!/bin/zsh
set -euo pipefail

UID_NUM="$(id -u)"
PLIST="$HOME/Library/LaunchAgents/dev.corami.macchill.plist"

launchctl bootout "gui/$UID_NUM/dev.corami.macchill" 2>/dev/null || true
launchctl bootout "gui/$UID_NUM/dev.corami.macchill.app" 2>/dev/null || true
pkill -TERM -x MacChillApp 2>/dev/null || true
rm -f "$PLIST" "$HOME/Library/LaunchAgents/dev.corami.macchill.app.plist" "$HOME/.local/bin/macchill" "$HOME/.local/libexec/macchilld"
rm -rf /Applications/MacChill.app
rm -f "$HOME/Library/Application Support/macchill/control.sock"

echo "Removed user-space macchill LaunchAgent and binaries."
echo "To also remove privileged components, run:"
echo "  sudo rm -f /usr/local/libexec/macchill-power /etc/sudoers.d/macchill /Library/LaunchDaemons/dev.corami.macchill-boot-reset.plist /usr/local/bin/macchill && sudo pmset -a disablesleep 0"
