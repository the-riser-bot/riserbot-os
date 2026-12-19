#!/bin/sh
# Log keeper: runs every 60 s (or once with --once).
#  1. Undated logs written by the init scripts (frontend.log, riserbotd-stderr.log, ...) whose last write was before today
#     are copied to <name>-<that day>.log and truncated (the writers use >>, so truncating in place is safe).
#  2. Dated logs <name>-YYYY-MM-DD.log older than KEEP_DAYS (by the date in the name) are deleted.
#  3. $LOG_DIR/index.json lists the logs for the web page, newest first:
#     {"generated":<epoch>,"files":[{"name":"ipc-2026-12-19.log","size":123,"mtime":1766000000}]}
#  4. $WEB_DIR/logs -> $LOG_DIR (swupdate's web root serves it on :8080).
# Env (tests): LOG_DIR, WEB_DIR, KEEP_DAYS (default 14), TODAY (YYYY-MM-DD)

if [ -z "$LOG_DIR" ]; then
    if grep -q " /data " /proc/mounts 2>/dev/null; then LOG_DIR=/data/log; else LOG_DIR=/var/log; fi
fi
WEB_DIR="${WEB_DIR:-/var/www/swupdate}"
KEEP_DAYS="${KEEP_DAYS:-14}"

pass() {
    mkdir -p "$LOG_DIR"
    today="${TODAY:-$(date +%F)}"
    noon=$(date -d "$today 12:00:00" +%s)
    cutoff=$(date -d "@$((noon - KEEP_DAYS * 86400))" +%F)

    # 1. rotate undated logs
    for f in "$LOG_DIR"/*.log; do
        [ -f "$f" ] || continue
        base=${f##*/}
        case "$base" in *-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].log) continue ;; esac
        [ -s "$f" ] || continue
        day=$(date -d "@$(stat -c %Y "$f")" +%F)
        [ "$day" \< "$today" ] || continue
        cat "$f" >> "$LOG_DIR/${base%.log}-$day.log" && : > "$f"
    done

    # 2. retention
    for f in "$LOG_DIR"/*-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].log; do
        [ -f "$f" ] || continue
        base=${f##*/}
        day=${base%.log}
        day=${day#"${day%??????????}"}
        [ "$day" \< "$cutoff" ] && rm -f "$f"
    done

    # 3. index (names limited to a safe charset)
    tmp="$LOG_DIR/.index.json.tmp"
    list=$(for f in "$LOG_DIR"/*.log; do
        [ -f "$f" ] || continue
        base=${f##*/}
        case "$base" in *[!A-Za-z0-9._-]*) continue ;; esac
        echo "$(stat -c %Y "$f") $(stat -c %s "$f") $base"
    done | sort -rn)
    {
        printf '{"generated":%s,"files":[' "$(date +%s)"
        first=1
        echo "$list" | while read -r m s n; do
            [ -n "$n" ] || continue
            [ "$first" = 1 ] || printf ','
            first=0
            printf '{"name":"%s","size":%s,"mtime":%s}' "$n" "$s" "$m"
        done
        printf ']}\n'
    } > "$tmp" && mv "$tmp" "$LOG_DIR/index.json"
    chmod 0644 "$LOG_DIR/index.json"

    # 4. web link
    mkdir -p "$WEB_DIR"
    [ "$(readlink "$WEB_DIR/logs" 2>/dev/null)" = "$LOG_DIR" ] || ln -sfn "$LOG_DIR" "$WEB_DIR/logs"
}

pass
[ "$1" = "--once" ] && exit 0
while true; do
    sleep 60
    pass
done
