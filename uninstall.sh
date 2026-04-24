#!/bin/bash
#
# Remove everything install.sh added. Does NOT revert pmset changes
# (those are harmless) or auto-login (set that manually if you want it off).
#

set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo"; exit 1; }

for svc in ollama warmup watchdog; do
  launchctl bootout system "/Library/LaunchDaemons/com.macstudio.$svc.plist" 2>/dev/null || true
  rm -f "/Library/LaunchDaemons/com.macstudio.$svc.plist"
done

rm -rf /usr/local/macstudio

echo "Removed LaunchDaemons and /usr/local/macstudio."
echo "pmset and auto-login settings left untouched."
echo "Logs left in /var/log/macstudio-*.log — delete manually if desired."
