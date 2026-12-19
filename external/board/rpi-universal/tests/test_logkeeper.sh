#!/bin/sh
# Test logkeeper.sh --once against a temp tree. Usage: sh test_logkeeper.sh
HERE=$(cd "$(dirname "$0")" && pwd)
KEEPER="$HERE/../rootfs-overlay/usr/local/bin/logkeeper.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
LOG_DIR="$T/log"; WEB_DIR="$T/www"
mkdir -p "$LOG_DIR" "$WEB_DIR"
PID_DIR="$T/run"; mkdir -p "$PID_DIR"
DATA_DIR="$T"
export LOG_DIR WEB_DIR PID_DIR DATA_DIR TODAY=2026-12-19 KEEP_DAYS=14
fail() { echo "FAIL: $*"; exit 1; }
run() { sh "$KEEPER" --once || fail "keeper exited non-zero"; }

# (d) empty dir
run
python3 -c "import json,sys; d=json.load(open('$WEB_DIR/logs/index.json')); assert d['files']==[] and 'generated' in d" || fail "empty index"

# (a) undated log from yesterday is rotated; today's stays
# the keeper remembers the day of its previous pass in .last_day (no stat / date -d on the target busybox)
echo 2026-12-18 > "$LOG_DIR/.last_day"
echo "line1" > "$LOG_DIR/frontend.log"
# (b) retention (cutoff = TODAY - 14 days = 2026-12-05; month boundaries are computed too)
echo old > "$LOG_DIR/ipc-2026-12-04.log"
echo edge > "$LOG_DIR/ipc-2026-12-05.log"
# (f) hostile names
echo x > "$LOG_DIR/weird name.log"
echo "x" > "$LOG_DIR/ipc-2026-11-30.log"
run
[ ! -e "$LOG_DIR/ipc-2026-11-30.log" ] || fail "old file across a month boundary kept"
# today's undated log written after the rotation stays (same day, second pass)
echo "cur" > "$LOG_DIR/riserbotd-stderr.log"
run
[ -f "$LOG_DIR/frontend-2026-12-18.log" ] || fail "frontend not rotated"
grep -q line1 "$LOG_DIR/frontend-2026-12-18.log" || fail "rotated content"
[ ! -s "$LOG_DIR/frontend.log" ] || fail "frontend.log not truncated"
[ -s "$LOG_DIR/riserbotd-stderr.log" ] || fail "today's undated log must stay"
[ ! -e "$LOG_DIR/ipc-2026-12-04.log" ] || fail "15-day-old file kept"
[ -e "$LOG_DIR/ipc-2026-12-05.log" ] || fail "14-day-old file deleted"

# (c)+(f) index
python3 - "$WEB_DIR/logs/index.json" "$LOG_DIR" <<'PY' || fail "index content"
import json, os, sys
d = json.load(open(sys.argv[1])); names = [f["name"] for f in d["files"]]
assert "weird name.log" not in names, names
assert "frontend-2026-12-18.log" in names and "ipc-2026-12-05.log" in names and "ipc-2026-12-04.log" not in names, names
for f in d["files"]:
    assert f["size"] == os.path.getsize(os.path.join(sys.argv[2], f["name"])), f
days = [f["day"] for f in d["files"]]
assert days == sorted(days, reverse=True), "not newest first"
assert [f["day"] for f in d["files"] if f["name"] == "riserbotd-stderr.log"] == ["2026-12-19"], d
PY
# (e) symlink
[ "$(readlink "$WEB_DIR/logs")" = "$LOG_DIR" ] || fail "symlink target"
# status.json: live service state from the pid files (riserbotd alive, frontend pid dead)
echo $$ > "$PID_DIR/riserbotd.pid"; echo 999999 > "$PID_DIR/riserbot-frontend.pid"
run
python3 - "$WEB_DIR/status.json" <<'PY' || fail "status.json"
import json, sys
d = json.load(open(sys.argv[1]))
sv = d["services"]
assert sv["riserbotd"]["running"] is True and isinstance(sv["riserbotd"]["pid"], int), sv
assert sv["frontend"]["running"] is False, sv
assert d["uptime"] > 0 and isinstance(d["load"], str) and "total" in d["data"] and "used" in d["data"], d
PY
rm -f "$PID_DIR"/*.pid; run
python3 -c "import json; d=json.load(open('$WEB_DIR/status.json')); assert not d['services']['riserbotd']['running'] and not d['services']['frontend']['running']" || fail "missing pid files must read as stopped"

# unsynced clock (no RTC, before chrony): nothing is rotated or deleted
echo 2026-12-18 > "$LOG_DIR/.last_day"; echo "late" > "$LOG_DIR/frontend.log"; echo "e" > "$LOG_DIR/ipc-2026-01-01.log"
TODAY=1970-01-01 sh "$KEEPER" --once || fail "keeper exit (unsynced)"
[ -s "$LOG_DIR/frontend.log" ] && [ -e "$LOG_DIR/ipc-2026-01-01.log" ] || fail "unsynced clock must not rotate or delete"
[ "$(cat "$LOG_DIR/.last_day")" = "2026-12-18" ] || fail ".last_day touched on unsynced clock"
echo "logkeeper ok"
