#!/usr/bin/env bash
# Installs Keymaster's root helper and its Kanata service. Run scripts/build-app.sh first.
#
# An existing dev.kanata.kanata service is replaced: Keymaster takes over its config, and
# uninstall-helper.sh puts it back.
set -euo pipefail

if [[ "$(id -u)" -ne 0 || -z "${SUDO_UID:-}" ]]; then
    echo "Please run from your own account with sudo: sudo $0" >&2
    exit 1
fi

HELPER_LABEL="dev.keymaster.helper"
KANATA_LABEL="dev.keymaster.kanata"
DAEMONS="/Library/LaunchDaemons"
BUILT="$(cd "$(dirname "$0")/.." && pwd)/build/keymaster-helper"
HELPER="/Library/PrivilegedHelperTools/$HELPER_LABEL"
SOCKET="/var/run/keymaster.sock"
OLD_PLIST="$DAEMONS/dev.kanata.kanata.plist"
OLD_PLIST_BACKUP="/Library/Application Support/Keymaster/dev.kanata.kanata.plist"

write_plist() { # label, content
    cat > "$DAEMONS/$1.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$1</string>
$2
</dict>
</plist>
EOF
    chown root:wheel "$DAEMONS/$1.plist"
    chmod 644 "$DAEMONS/$1.plist"
}

argument() { /usr/libexec/PlistBuddy -c "Print :ProgramArguments:$1" "$OLD_PLIST"; }

# Waits for the service to be gone, since launchd refuses to load it again before that.
unload() {
    launchctl bootout "system/$1" 2>/dev/null || true
    for _ in {1..50}; do launchctl print "system/$1" >/dev/null 2>&1 || return 0; sleep 0.1; done
}

# The Kanata service. After the first install, only the helper changes it.
if [[ ! -f "$DAEMONS/$KANATA_LABEL.plist" ]]; then
    ARGUMENTS="		<string>$(command -v kanata || echo /opt/homebrew/bin/kanata)</string>"
    if [[ -f "$OLD_PLIST" ]]; then
        ARGUMENTS="		<string>$(argument 0)</string>
		<string>--cfg</string>
		<string>$(argument 2)</string>"
    fi
    write_plist "$KANATA_LABEL" "	<key>ProgramArguments</key>
	<array>
$ARGUMENTS
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>SuccessfulExit</key>
		<false/>
	</dict>
	<key>StandardErrorPath</key>
	<string>/var/log/keymaster-kanata.log</string>
	<key>StandardOutPath</key>
	<string>/dev/null</string>"
    if [[ -f "$OLD_PLIST" ]]; then
        unload dev.kanata.kanata
        mkdir -p "$(dirname "$OLD_PLIST_BACKUP")"
        mv "$OLD_PLIST" "$OLD_PLIST_BACKUP"
        launchctl enable "system/$KANATA_LABEL"
        launchctl bootstrap system "$DAEMONS/$KANATA_LABEL.plist"
        echo "Took over your Kanata service. The old one is in $OLD_PLIST_BACKUP"
    else
        launchctl disable "system/$KANATA_LABEL" # Off until you choose a config.
    fi
fi

# Root-owned, so that nothing running as you can replace what root runs.
unload "$HELPER_LABEL"
rm -f "$SOCKET" # launchd does not replace a leftover socket file.
install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
install -o root -g wheel -m 755 "$BUILT" "$HELPER"

# launchd owns the socket, lets only you connect (384 = 0600), and starts one helper per connection.
write_plist "$HELPER_LABEL" "	<key>ProgramArguments</key>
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
	</dict>"
launchctl bootstrap system "$DAEMONS/$HELPER_LABEL.plist"

echo "Installed $HELPER"
echo "Add it to both Input Monitoring and Accessibility in System Settings > Privacy & Security."
