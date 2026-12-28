#!/usr/bin/env bash
# Removes Keymaster's helper and Kanata service, and restores the Kanata service it replaced.
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Please run with sudo: sudo $0" >&2
    exit 1
fi

for LABEL in dev.keymaster.helper dev.keymaster.kanata; do
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    rm -f "/Library/LaunchDaemons/$LABEL.plist"
done
rm -f /Library/PrivilegedHelperTools/dev.keymaster.helper
rm -f /var/run/keymaster.sock /var/run/keymaster.lock /var/log/keymaster-kanata.log

OLD_PLIST="/Library/LaunchDaemons/dev.kanata.kanata.plist"
OLD_PLIST_BACKUP="/Library/Application Support/Keymaster/dev.kanata.kanata.plist"
if [[ -f "$OLD_PLIST_BACKUP" ]]; then
    mv "$OLD_PLIST_BACKUP" "$OLD_PLIST"
    rmdir "$(dirname "$OLD_PLIST_BACKUP")" 2>/dev/null || true
    launchctl bootstrap system "$OLD_PLIST"
    echo "Restored your previous Kanata service."
fi
echo "Uninstalled Keymaster's helper."
