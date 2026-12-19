#!/bin/sh
# Log keeper: runs every 60 s (or once with --once). Uses only what the target busybox has: no stat, no "date -d".
#  1. Day change: when the date differs from the one stored in $LOG_DIR/.last_day, the undated logs written by the init
#     scripts (frontend.log, riserbotd-stderr.log, ...) are appended to <name>-<previous day>.log and truncated
#     (the writers use >>, so truncating in place is safe).
#  2. Dated logs <name>-YYYY-MM-DD.log older than KEEP_DAYS (by the date in the name) are deleted.
#  3. $LOG_DIR/index.json lists the logs for the web page, newest day first:
#     {"generated":<epoch>,"files":[{"name":"ipc-2026-12-19.log","size":123,"day":"2026-12-19"}]}
#     (day = the date in the name; an undated, still-growing log counts as today)
#  4. $WEB_DIR/logs -> $LOG_DIR (swupdate's web root serves it on :8080).
# The Pi has no RTC: while the clock is unsynced (year < 2024) rotation and deletion are skipped.
#  5. Every 5 s: $WEB_DIR/status.json for the System Info page (served as /status.json):
#     {"generated":N,"uptime":S,"load":"0.10 0.05 0.01","data":{"used":KB,"total":KB},
#      "services":{"riserbotd":{"running":true,"pid":123},"frontend":{"running":false,"pid":0}}}
#     running = the pid file exists and that process is alive.
# Env (tests): LOG_DIR, WEB_DIR, PID_DIR (default /var/run), DATA_DIR (default /data), KEEP_DAYS (default 14), TODAY (YYYY-MM-DD)

if [ -z "$LOG_DIR" ]; then
    if grep -q " /data " /proc/mounts 2>/dev/null; then LOG_DIR=/data/log; else LOG_DIR=/var/log; fi
fi
WEB_DIR="${WEB_DIR:-/var/www/swupdate}"
KEEP_DAYS="${KEEP_DAYS:-14}"
PID_DIR="${PID_DIR:-/var/run}"
DATA_DIR="${DATA_DIR:-/data}"

# "2026-12-19" -> 20261219 (for -lt / -ge comparisons)
num() { rest=${1#*-}; echo "${1%%-*}${rest%-*}${rest#*-}"; }

# days since 1970-01-01 for Y M D (civil calendar arithmetic)
days_from_civil() {
    y=$1; m=${2#0}; d=${3#0}
    [ "$m" -le 2 ] && y=$((y - 1))
    era=$((y / 400)); yoe=$((y - era * 400))
    if [ "$m" -gt 2 ]; then mp=$((m - 3)); else mp=$((m + 9)); fi
    doy=$(((153 * mp + 2) / 5 + d - 1))
    doe=$((yoe * 365 + yoe / 4 - yoe / 100 + doy))
    echo $((era * 146097 + doe - 719468))
}

# inverse: days since epoch -> YYYY-MM-DD
civil_from_days() {
    z=$(($1 + 719468))
    era=$((z / 146097)); doe=$((z - era * 146097))
    yoe=$(((doe - doe / 1460 + doe / 36524 - doe / 146096) / 365))
    y=$((yoe + era * 400)); doy=$((doe - (365 * yoe + yoe / 4 - yoe / 100)))
    mp=$(((5 * doy + 2) / 153)); d=$((doy - (153 * mp + 2) / 5 + 1))
    if [ "$mp" -lt 10 ]; then m=$((mp + 3)); else m=$((mp - 9)); fi
    [ "$m" -le 2 ] && y=$((y + 1))
    printf '%04d-%02d-%02d\n' "$y" "$m" "$d"
}

pass() {
    mkdir -p "$LOG_DIR"
    today="${TODAY:-$(date +%F)}"
    synced=0
    [ "${today%%-*}" -ge 2024 ] && synced=1

    if [ "$synced" = 1 ]; then
        last=$(cat "$LOG_DIR/.last_day" 2>/dev/null)
        # 1. rotate on day change (first run ever: just remember the day)
        if [ -n "$last" ] && [ "$(num "$last")" -lt "$(num "$today")" ] && [ "${last%%-*}" -ge 2024 ]; then
            for f in "$LOG_DIR"/*.log; do
                [ -f "$f" ] || continue
                base=${f##*/}
                case "$base" in *-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].log) continue ;; esac
                [ -s "$f" ] || continue
                cat "$f" >> "$LOG_DIR/${base%.log}-$last.log" && : > "$f"
            done
        fi
        echo "$today" > "$LOG_DIR/.last_day"

        # 2. retention: cutoff = today - KEEP_DAYS
        rest=${today#*-}
        n=$(days_from_civil "${today%%-*}" "${rest%-*}" "${rest#*-}")
        cutoff=$(num "$(civil_from_days $((n - KEEP_DAYS)))")
        for f in "$LOG_DIR"/*-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].log; do
            [ -f "$f" ] || continue
            base=${f##*/}
            day=${base%.log}
            day=${day#"${day%??????????}"}
            [ "${day%%-*}" -ge 2024 ] || continue   # files dated by an unsynced clock stay (they hold early boot logs)
            [ "$(num "$day")" -lt "$cutoff" ] && rm -f "$f"
        done
    fi

    # 3. index (names limited to a safe charset)
    tmp="$LOG_DIR/.index.json.tmp"
    list=$(for f in "$LOG_DIR"/*.log; do
        [ -f "$f" ] || continue
        base=${f##*/}
        case "$base" in *[!A-Za-z0-9._-]*) continue ;; esac
        day=${base%.log}
        case "$base" in
            *-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].log) day=${day#"${day%??????????}"} ;;
            *) day=$today ;;
        esac
        echo "$day $(wc -c < "$f" | tr -d ' ') $base"
    done | sort -r)
    {
        printf '{"generated":%s,"files":[' "$(date +%s)"
        first=1
        echo "$list" | while read -r d s n; do
            [ -n "$n" ] || continue
            [ "$first" = 1 ] || printf ','
            first=0
            printf '{"name":"%s","size":%s,"day":"%s"}' "$n" "$s" "$d"
        done
        printf ']}\n'
    } > "$tmp" && mv "$tmp" "$LOG_DIR/index.json"
    chmod 0644 "$LOG_DIR/index.json"

    # 4. web link
    mkdir -p "$WEB_DIR"
    [ "$(readlink "$WEB_DIR/logs" 2>/dev/null)" = "$LOG_DIR" ] || ln -sfn "$LOG_DIR" "$WEB_DIR/logs"
}

# one service entry: name of the pid file -> {"running":bool,"pid":N}
svc() {
    pid=$(cat "$PID_DIR/$1.pid" 2>/dev/null)
    case "$pid" in ""|*[!0-9]*) pid=0 ;; esac
    if [ "$pid" -gt 0 ] && kill -0 "$pid" 2>/dev/null; then run=true; else run=false; pid=0; fi
    printf '{"running":%s,"pid":%s}' "$run" "$pid"
}

status() {
    up=$(cut -d' ' -f1 /proc/uptime 2>/dev/null); up=${up%%.*}
    load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)
    if [ "$DATA_DIR" = /data ] && ! grep -q " /data " /proc/mounts 2>/dev/null; then DATA_DIR=/; fi
    df_line=$( (df -Pk "$DATA_DIR" 2>/dev/null || df -k "$DATA_DIR" 2>/dev/null) | tail -n 1)
    set -- $df_line
    total=${2:-0}; used=${3:-0}
    mkdir -p "$WEB_DIR"
    tmp="$WEB_DIR/.status.json.tmp"
    printf '{"generated":%s,"uptime":%s,"load":"%s","data":{"used":%s,"total":%s},"services":{"riserbotd":%s,"frontend":%s}}\n' \
        "$(date +%s)" "${up:-0}" "$load" "$used" "$total" "$(svc riserbotd)" "$(svc riserbot-frontend)" > "$tmp" \
        && chmod 0644 "$tmp" && mv "$tmp" "$WEB_DIR/status.json"
}

pass
status
[ "$1" = "--once" ] && exit 0
n=0
while true; do
    sleep 5
    status
    n=$((n + 1))
    if [ "$n" -ge 12 ]; then n=0; pass; fi
done
