#!/bin/sh
# Checks the pure helpers of logs.js (formatSize, parseDay, tailText) with node. Usage: sh test_logs_js.sh
HERE=$(cd "$(dirname "$0")" && pwd)
node -e '
const fs = require("fs");
const src = fs.readFileSync(process.argv[1], "utf8").split("/* DOM */")[0];
const f = new Function(src + "; return {formatSize, parseDay, tailText};")();
const eq = (a, b) => { if (a !== b) { console.error("FAIL", JSON.stringify(a), "!==", JSON.stringify(b)); process.exit(1); } };
eq(f.formatSize(0), "0 B"); eq(f.formatSize(1536), "1.5 KB"); eq(f.formatSize(3 * 1024 * 1024), "3.0 MB");
eq(f.parseDay("ipc-2026-12-19.log"), "2026-12-19"); eq(f.parseDay("frontend.log"), null);
eq(f.tailText("abc", 10), "abc"); eq(f.tailText("0123456789", 4), "6789");
console.log("logs.js ok");
' "$HERE/../rootfs-overlay/var/www/swupdate/logs.js"
