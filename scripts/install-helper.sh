#!/usr/bin/env bash
# Installs the root helper. Run scripts/build-app.sh first.
set -euo pipefail

if [[ "$(id -u)" -ne 0 || -z "${SUDO_UID:-}" ]]; then
    echo "Please run from your own account with sudo: sudo $0" >&2
    exit 1
fi

LABEL="dev.kover.kanata-helper"
BUILT="$(cd "$(dirname "$0")/.." && pwd)/build/kover-helper"
HELPER="/Library/PrivilegedHelperTools/$LABEL"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
SOCKET="/var/run/kover-kanata-helper.sock"

launchctl bootout "system/$LABEL" 2>/dev/null || true
rm -f "$SOCKET" # launchd does not replace a leftover socket file.

# Root-owned, so that nothing running as you can replace what root runs.
install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
install -o root -g wheel -m 755 "$BUILT" "$HELPER"

# launchd owns the socket, lets only you connect (384 = 0600), and starts one helper per connection.
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$HELPER</string>
	</array>
	<key>inetdCompatibility</key>
	<dict>
		<key>Wait</key>
		<false/>
	</dict>
	<key>Sockets</key>
	<dict>
		<key>Listener</key>
		<dict>
			<key>SockPathName</key>
			<string>$SOCKET</string>
			<key>SockPathOwner</key>
			<integer>$SUDO_UID</integer>
			<key>SockPathMode</key>
			<integer>384</integer>
		</dict>
	</dict>
</dict>
</plist>
EOF
chown root:wheel "$PLIST"
chmod 644 "$PLIST"

launchctl bootstrap system "$PLIST"
echo "Installed $HELPER"
echo "Add it to both Input Monitoring and Accessibility in System Settings > Privacy & Security."
