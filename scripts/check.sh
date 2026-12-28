#!/usr/bin/env bash
# Live check of the installed helper: turns the built-in keyboard off for a few seconds, twice.
# Leave the built-in keyboard on in Kover before running this.
set -uo pipefail

SOCKET="/var/run/kover-kanata-helper.sock"
KOVER="dev.kover.kanata" # How macOS shortens the helper's process name.
FAILED=0

# One line per keyboard: "builtin" or "external", then whichever of Kover and Kanata has it open.
keyboards() {
    ioreg -r -c IOHIDDevice -d 2 -l -w0 | awk -v kover="$KOVER" '
        function flush() { if (usage && page && name !~ /Karabiner|Sidecar/) print (builtin ? "builtin" : "external") holders }
        /^\+-o/ { flush(); builtin = usage = page = 0; name = holders = "" }
        /^  [| ]   "Built-In" = Yes/ { builtin = 1 }
        /^  [| ]   "PrimaryUsage" = 6$/ { usage = 1 }
        /^  [| ]   "PrimaryUsagePage" = 1$/ { page = 1 }
        /^  [| ]   "Product" = / { name = $0 }
        /IOUserClientCreator/ { gsub(/.*"pid [0-9]+, |".*/, ""); if ($0 == kover || $0 == "kanata") holders = holders " " $0 }
        END { flush() }' | sort -u
}

EXTERNAL=""
if keyboards | grep -q ^external; then EXTERNAL=$'\nexternal kanata'; else echo "NOTE  no external keyboard connected"; fi

expect() { # description, who must be the only one holding the built-in keyboard
    local deadline=$((SECONDS + 15)) actual # launchd restarts Kanata at most once every 10 seconds.
    until actual="$(keyboards)"; [[ "$actual" == "builtin $2$EXTERNAL" ]]; do
        if ((SECONDS > deadline)); then echo "FAIL  $1: got" $actual; FAILED=1; return; fi
        sleep 0.5
    done
    echo "PASS  $1"
}

turn_off() {
    local reply=""
    coproc CLIENT { exec nc -U "$SOCKET"; }
    PID=$CLIENT_PID IN=${CLIENT[1]}
    echo off >&"$IN"
    read -r -t 15 reply <&"${CLIENT[0]}"
    if [[ "$reply" != ok ]]; then echo "FAIL  helper said: $reply"; exit 1; fi
    expect "off: Kover holds the built-in keyboard, Kanata the others" "$KOVER"
}

expect "start: Kanata holds every keyboard" kanata
turn_off
exec {IN}>&-
expect "client closes: Kanata holds every keyboard again" kanata
wait "$PID" 2>/dev/null
turn_off
kill -KILL "$PID"
wait "$PID" 2>/dev/null
expect "client crashes: Kanata holds every keyboard again" kanata
exit $FAILED
