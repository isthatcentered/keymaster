#!/usr/bin/env bash
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Please run with sudo: sudo $0" >&2
    exit 1
fi

LABEL="dev.kover.kanata-helper"
launchctl bootout "system/$LABEL" 2>/dev/null || true
rm -f "/Library/LaunchDaemons/$LABEL.plist" "/Library/PrivilegedHelperTools/$LABEL"
rm -f /var/run/kover-kanata-helper.sock /var/log/kover-kanata-helper.log
echo "Uninstalled $LABEL"
