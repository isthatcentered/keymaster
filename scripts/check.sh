#!/usr/bin/env bash
# Live check of the installed helper. Turns Kanata and the built-in keyboard off for a few seconds.
# Leave both on in Keymaster before running this.
set -uo pipefail

SOCKET="/var/run/keymaster.sock"
KANATA="dev.keymaster.kanata"
HELPER="dev.keymaster.he" # How macOS shortens the helper's process name.
FAILED=0

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }

ask() { echo "$1" | nc -U -w 15 "$SOCKET"; }

config() { /usr/libexec/PlistBuddy -c "Print :ProgramArguments:2" "/Library/LaunchDaemons/$KANATA.plist"; }

# The process ID and config that Kanata is really running with.
running() { ps -axo pid=,user=,args= | awk '$2 == "root" && $3 ~ /\/kanata$/ { $2 = $3 = $4 = ""; print }' | xargs; }

# One line per keyboard: "builtin" or "external", then whichever of Keymaster and Kanata has it open.
keyboards() {
    ioreg -r -c IOHIDDevice -d 2 -l -w0 | awk -v helper="$HELPER" '
        function flush() { if (usage && page && name !~ /Karabiner|Sidecar/) print (builtin ? "builtin" : "external") holders }
        /^\+-o/ { flush(); builtin = usage = page = 0; name = holders = "" }
        /^  [| ]   "Built-In" = Yes/ { builtin = 1 }
        /^  [| ]   "PrimaryUsage" = 6$/ { usage = 1 }
        /^  [| ]   "PrimaryUsagePage" = 1$/ { page = 1 }
        /^  [| ]   "Product" = / { name = $0 }
        /IOUserClientCreator/ { gsub(/.*"pid [0-9]+, |".*/, ""); if ($0 == helper || $0 == "kanata") holders = holders " " $0 }
        END { flush() }' | sort -u
}

expect() { # description, holder of the built-in keyboard, holder of the others
    local deadline=$((SECONDS + 10)) wanted="builtin${2:+ $2}" actual
    if [[ -n "$HAS_EXTERNAL" ]]; then wanted+=$'\n'"external${3:+ $3}"; fi
    until actual="$(keyboards)"; [[ "$actual" == "$wanted" ]]; do
        if ((SECONDS > deadline)); then fail "$1: got $(echo $actual)"; return; fi
        sleep 0.3
    done
    pass "$1"
}

hold() {
    local reply=""
    coproc CLIENT { exec nc -U "$SOCKET"; }
    PID=$CLIENT_PID IN=${CLIENT[1]}
    echo hold >&"$IN"
    read -r -t 15 reply <&"${CLIENT[0]}"
    if [[ "$reply" != ok ]]; then fail "hold: helper said: $reply"; exit 1; fi
}

HAS_EXTERNAL="$(keyboards | grep ^external)"
if [[ -z "$HAS_EXTERNAL" ]]; then echo "NOTE  no external keyboard connected"; fi
CONFIG="$(config)"
expect "start: Kanata has every keyboard" kanata kanata

# A bad config must not disturb the running Kanata.
BAD="$(mktemp -d)/bad.kbd"
echo "(deflayer base @nope)" > "$BAD"
BEFORE="$(running)"
if [[ "$(ask "start $BAD")" == *ERROR* ]]; then pass "bad config: Kanata's error is reported"; else fail "bad config: no error"; fi
if [[ "$(running)" == "$BEFORE" && "$(config)" == "$CONFIG" ]]; then pass "bad config: nothing changed"; else fail "bad config: Kanata was disturbed"; fi
rm -r "$(dirname "$BAD")"

if [[ "$(ask stop)" == ok && -z "$(running)" ]]; then pass "stop: Kanata is gone"; else fail "stop: Kanata still runs"; fi
expect "stop: nobody has the keyboards" "" ""
if [[ "$(ask "start $CONFIG")" == ok ]]; then pass "start: accepted"; else fail "start: refused"; fi
expect "start: Kanata has every keyboard" kanata kanata
if [[ "$(running)" == *" $CONFIG" ]]; then pass "start: with the right config"; else fail "start: runs with $(running)"; fi

hold
expect "hold: Keymaster has the built-in keyboard, Kanata the others" "$HELPER" kanata
ask restart >/dev/null
expect "hold: still so after restarting Kanata" "$HELPER" kanata
exec {IN}>&-
expect "client closes: Kanata has every keyboard again" kanata kanata
wait "$PID" 2>/dev/null
hold
kill -KILL "$PID"
wait "$PID" 2>/dev/null
expect "client crashes: Kanata has every keyboard again" kanata kanata
exit $FAILED
