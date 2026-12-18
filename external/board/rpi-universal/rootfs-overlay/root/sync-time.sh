#!/bin/sh
# Manual time sync (NTP via chrony). Usage: /root/sync-time.sh [timeout-seconds]   (default 60)
#
#   chronyd running? --yes--> chronyc burst + makestep (step the clock now) --+
#        |no                                                                 +--> wait until synced or timeout
#        +--> chronyd -q (one-shot: set the clock once, then exit) ----------+
#
# Needs a network connection (Wi-Fi: set it up in Settings > Network first). Servers: /etc/chrony.conf
# Time zone is not changed here: Settings > System > Time zone (system.timezone).

TIMEOUT="${1:-60}"

echo "Before: $(date)"

if chronyc -n tracking >/dev/null 2>&1; then
    chronyc -n burst 4/4 >/dev/null 2>&1
    i=0
    while [ "$i" -lt "$TIMEOUT" ]; do
        # "Reference ID : 00000000" = no source selected yet
        if chronyc -n tracking 2>/dev/null | grep -q '^Reference ID' &&
           ! chronyc -n tracking 2>/dev/null | grep -q '^Reference ID *: 00000000'; then
            chronyc -n makestep >/dev/null 2>&1
            echo "Synced."
            chronyc -n tracking | grep -E 'Reference ID|System time|Last offset'
            echo "After:  $(date)"
            exit 0
        fi
        sleep 1
        i=$((i + 1))
    done
    echo "Timed out after ${TIMEOUT}s: no NTP server answered (is the network up? try: chronyc sources)" >&2
    exit 1
fi

# chronyd is not running: set the clock once and exit
echo "chronyd is not running, one-shot sync..."
if chronyd -q -t "$TIMEOUT" -f /etc/chrony.conf 2>&1; then
    echo "After:  $(date)"
    exit 0
fi
echo "One-shot sync failed (no network?)" >&2
exit 1
