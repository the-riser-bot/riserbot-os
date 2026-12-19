#!/bin/sh
# Test logkeeper.sh --once against a temp tree. Usage: sh test_logkeeper.sh
HERE=$(cd "$(dirname "$0")" && pwd)
KEEPER="$HERE/../rootfs-overlay/usr/local/bin/logkeeper.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
LOG_DIR="$T/log"; WEB_DIR="$T/www"
mkdir -p "$LOG_DIR" "$WEB_DIR"
export LOG_DIR WEB_DIR TODAY=2026-12-19 KEEP_DAYS=14
fail() { echo "FAIL: $*"; exit 1; }
run() { sh "$KEEPER" --once || fail "keeper exited non-zero"; }

# (d) empty dir
run
python3 -c "import json,sys; d=json.load(open('$WEB_DIR/logs/index.json')); assert d['files']==[] and 'generated' in d" || fail "empty index"

# (a) undated log from yesterday is rotated; today's stays
echo "line1" > "$LOG_DIR/frontend.log"; touch -d "2026-12-18 10:00:00" "$LOG_DIR/frontend.log"
echo "cur" > "$LOG_DIR/riserbotd-stderr.log"; touch -d "2026-12-19 08:00:00" "$LOG_DIR/riserbotd-stderr.log"
# (b) retention
echo old > "$LOG_DIR/ipc-2026-12-04.log"
echo edge > "$LOG_DIR/ipc-2026-12-05.log"
# (f) hostile names
echo x > "$LOG_DIR/weird name.log"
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
m = [f["mtime"] for f in d["files"]]
assert m == sorted(m, reverse=True), "not newest first"
PY
# (e) symlink
[ "$(readlink "$WEB_DIR/logs")" = "$LOG_DIR" ] || fail "symlink target"
echo "logkeeper ok"
