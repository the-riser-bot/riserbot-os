# Persistent logs, IPC log, and 8080 admin-style console Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move all logs to `/data/log`, add a masked IPC log, keep 14 days, and serve them from a restyled 8080 page (System Info / Firmware Update / Logs).

**Architecture:** riserbotd gets a small `rblog` module (dated append, size cap, secret masking) used for its own log and the frontend-socket IPC log. A busybox `logkeeper.sh` loop on the OS side dated-rotates the undated logs written by init scripts (frontend, riserbotd stderr), deletes files older than 14 days, and writes `index.json`. swupdate's static web root exposes `/data/log` through a symlink; the page is plain HTML/JS.

**Tech Stack:** C11 + Mongoose + CTest/Python tests (riserbot-backend); busybox `sh` + Buildroot overlay (riserbot-os); vanilla HTML/CSS/JS served by swupdate's mongoose on :8080.

**Spec:** `riserbot-os/docs/superpowers/specs/2026-12-19-persistent-logs-and-web-console-design.md`

**Repos:** `riserbot-backend`, `riserbot-os` and `riserbot-frontend` are three separate git repos. Tasks 1-2 commit in riserbot-backend, Tasks 3-5 in riserbot-os. riserbot-os pins riserbotd by tag (`RISERBOTD_VERSION`/`RISERBOTD_COMMIT` in `external/package/riserbotd/riserbotd.mk`), so Task 5 tags the backend first. The frontend repo is not touched.

## Global Constraints

- Log root: `/data/log` (env `RISERBOT_LOG_DIR` overrides for riserbotd). If `/data` is not mounted (old image) use `/var/log`.
- File names: `riserbotd-YYYY-MM-DD.log`, `frontend-YYYY-MM-DD.log`, `ipc-YYYY-MM-DD.log` (plus `riserbotd-stderr-YYYY-MM-DD.log` from stderr rotation).
- Retention: files whose date is older than 14 days are deleted at boot and then daily (keeper runs every 60 s, so effectively continuous).
- Per-file cap: 20 MiB per day; after that append one line `[log truncated: 20 MiB cap]` once and drop the rest of that day.
- Masked JSON keys (case-insensitive substring of the key): `token`, `password`, `psk`, `secret`, `apikey`. Value replaced by `"***"`.
- IPC line format: `<ISO local time> <-|-> <raw JSON line, masked>`; `<-` = frontend to backend, `->` = backend to frontend.
- Web: left sidebar, three entries only (System Info, Firmware Update, Logs), no WordPress-style title bar; white sidebar, blue (`#409eff`) active item, light-gray (`#f0f2f5`) content with white cards. Existing `app.js` element ids and upload behavior unchanged.
- `index.json` format: `{"generated":<epoch>,"files":[{"name":"ipc-2026-12-19.log","size":123,"day":"2026-12-19"}]}`, newest first.

## Review Focus

- Secret split across a key with different case (`"Wifi_Password"`, `"PSK"`) must still be masked.
- A masked value that contains an escaped quote (`"tok\"en"`) must not leak the tail.
- Midnight rollover while the daemon runs: writes after 00:00 go to the new day's file.
- `/data/log` missing or unwritable: riserbotd keeps running and logs to stderr, no crash.
- Empty log directory / `index.json` absent: Logs page shows "No logs" instead of an error.

---

### Task 1: rblog module (backend)

**Files:**
- Create: `riserbot-backend/src/rblog.h`, `riserbot-backend/src/rblog.c`, `riserbot-backend/tests/test_rblog.c`
- Modify: `riserbot-backend/CMakeLists.txt` (add `src/rblog.c` to `rbcore`; add `test_rblog` target + `add_test(NAME rblog ...)` following the `test_config` pattern)

**Interfaces:**
- Produces:
  - `size_t rblog_mask(const char *in, char *out, size_t cap)`: copies `in` to `out` (NUL-terminated, truncated to `cap-1`), replacing the string value of every masked key with `"***"`; returns bytes written excluding NUL.
  - `void rblog_init(const char *dir)`: remembers the directory (NULL/empty -> `/data/log`); tries `mkdir -p`; if not writable, falls back to `/var/log`; never fails.
  - `void rblog_write(const char *stream, const char *line)`: appends `<line>\n` to `<dir>/<stream>-YYYY-MM-DD.log` (local date computed per call), opens with `O_APPEND|O_CREAT`, mode 0640, enforces the 20 MiB cap, silently ignores errors.
  - `void rblog_set_clock(time_t (*fn)(void))`: test hook; NULL restores `time(NULL)`.

- [ ] **Step 1: Write `tests/test_rblog.c`** (assert-based like `test_config.c`, `-UNDEBUG`). Tests:
  - `rblog_mask("{\"type\":\"config.set\",\"values\":{\"agent.token\":\"abc123\",\"locale\":\"en\"}}")` contains `"agent.token":"***"` and `"locale":"en"`, not `abc123`.
  - keys `"Wifi_Password"`, `"PSK"`, `"weather.apiKey"`, `"clientSecret"` masked.
  - value with escaped quote `"agent.token":"ab\"cd"` -> output has no `cd`.
  - non-string values (`"password":null`, `"tokenSet":true`) are left untouched (flags such as `tokenSet` must NOT be masked: only string values are replaced).
  - output never exceeds `cap` and is NUL-terminated for `cap` = 8.
  - `rblog_write` with a temp dir and a fake clock: two calls on 2026-12-19 land in `ipc-2026-12-19.log`; after advancing the clock past local midnight the next call creates `ipc-2026-12-20.log`.
  - cap: `rblog.c` defines `RBLOG_CAP_BYTES` (default `20 * 1024 * 1024`, overridable with `-D`); the `test_rblog` target compiles with `-DRBLOG_CAP_BYTES=1024`. After writing more than 1 KiB the day's file ends with exactly one line starting `[log truncated:` and further writes add nothing.
  - `rblog_init("/proc/nonexistent/x")` then `rblog_write` does not crash.
- [ ] **Step 2: Run** `cmake -S . -B build && cmake --build build --target test_rblog` -> FAIL (missing header).
- [ ] **Step 3: Implement** the four functions above in `src/rblog.c`. Masking approach: single forward scan for `"` key `"` `:` `"` value `"`; key match is case-insensitive substring; honor `\` escapes when finding the closing quote of the value.
- [ ] **Step 4: Run** `ctest --test-dir build -R rblog --output-on-failure` -> PASS.
- [ ] **Step 5: Commit** (riserbot-backend): `git add src/rblog.* tests/test_rblog.c CMakeLists.txt && git commit -m "add rblog: dated log files with secret masking"`

### Task 2: Wire rblog into riserbotd and the frontend IPC

**Files:**
- Modify: `riserbot-backend/src/main.c`, `riserbot-backend/src/ipc_frontend.c`, `riserbot-backend/tests/test_ipc.py`, `riserbot-backend/README.md` (+ `README.zh-TW.md`: document `RISERBOT_LOG_DIR` and the log files)

**Interfaces:**
- Consumes: `rblog_init`, `rblog_write`, `rblog_mask` from Task 1.
- Produces: with `RISERBOT_LOG_DIR=<d>`, riserbotd writes `<d>/riserbotd-DATE.log` (Mongoose log lines) and `<d>/ipc-DATE.log`.

- [ ] **Step 1: Extend `tests/test_ipc.py`**: start riserbotd with `RISERBOT_LOG_DIR` set to a temp dir (follow how the test already sets `RISERBOT_SOCK`/`RISERBOT_CONFIG`). After `hello` + `config.set {"agent.token":"SECRET-TOKEN-1"}` assert: `ipc-<today>.log` exists, has a `<-` line containing `"type":"hello"` and a `->` line containing `hello.ack`, contains `"agent.token":"***"`, and `SECRET-TOKEN-1` appears in no file under the dir. Also assert `riserbotd-<today>.log` is non-empty.
- [ ] **Step 2: Run** `ctest --test-dir build -R ipc --output-on-failure` -> FAIL.
- [ ] **Step 3: main.c:** call `rblog_init(getenv("RISERBOT_LOG_DIR"))` before `mg_log_set`; install `mg_log_set_fn` callback that buffers chars until `\n` and calls `rblog_write("riserbotd", line)` (Mongoose emits one char at a time via the callback `void (*)(char ch, void *param)`).
- [ ] **Step 4: ipc_frontend.c:** in `send_line` log `-> <json>` and in `on_line` log `<- <line>`, both through `rblog_mask` into a stack buffer sized `MAX_LINE + 64`, then `rblog_write("ipc", ...)` with the timestamp prefix built in a helper `static void ipc_log(const char *dir, const char *json)`.
- [ ] **Step 5: Run** full `ctest --test-dir build --output-on-failure` -> all PASS.
- [ ] **Step 6: Commit** (riserbot-backend): `git commit -am "log frontend IPC and daemon output to dated files"`

### Task 3: Log keeper, init scripts, /data/log and web symlink (OS)

**Files:**
- Create: `riserbot-os/external/board/rpi-universal/rootfs-overlay/usr/local/bin/logkeeper.sh`, `.../etc/init.d/S97logkeeper`, `riserbot-os/external/board/rpi-universal/tests/test_logkeeper.sh`
- Modify: `.../etc/init.d/S02datapart` (create `/data/log`, mode 0755), `.../etc/init.d/S95riserbotd`, `.../etc/init.d/S96riserbot-frontend`, `riserbot-os/external/board/rpi-universal/post-build.sh`

**Interfaces:**
- Produces (consumed by Task 4): `/var/www/swupdate/logs/index.json` in the format given in Global Constraints, refreshed every 60 s; `/var/www/swupdate/logs` is a symlink to `/data/log` (or `/var/log` fallback, decided at boot by the keeper).
- `logkeeper.sh [--once]`: env `LOG_DIR` (default: `/data/log` if mounted else `/var/log`), `WEB_DIR` (default `/var/www/swupdate`), `KEEP_DAYS` (default 14), `TODAY` (test override, `YYYY-MM-DD`). One pass = (1) for every undated `<name>.log` in `LOG_DIR` whose last-modified date is before `TODAY`: `cp` to `<name>-<mtime-date>.log` then truncate in place (writers use `>>`, so truncate is safe); (2) delete `*-YYYY-MM-DD.log` older than `KEEP_DAYS` by the date in the name (string compare against a computed cutoff, not mtime); (3) write `index.json` atomically (tmp + `mv`) listing dated files plus the current undated ones; (4) ensure `$WEB_DIR/logs` symlink. Without `--once` it loops with `sleep 60`.

- [ ] **Step 1: Write `tests/test_logkeeper.sh`** (POSIX sh, runs `logkeeper.sh --once` against `mktemp -d`; uses `touch -d` and `TODAY=2026-12-19`). Cases: (a) `frontend.log` with yesterday's mtime becomes `frontend-2026-12-18.log` and `frontend.log` is empty; (b) `ipc-2026-12-04.log` (15 days old) deleted, `ipc-2026-12-05.log` (14 days) kept; (c) `index.json` parses (`python3 -c json.load`), newest first, sizes match `wc -c`; (d) empty dir -> `{"generated":N,"files":[]}`; (e) symlink `$WEB_DIR/logs` points at `$LOG_DIR`; (f) a file named `weird name.log` or `../x` does not break the JSON (names are emitted only if they match `^[A-Za-z0-9._-]+\.log$`).
- [ ] **Step 2: Run** `sh tests/test_logkeeper.sh` -> FAIL (script missing).
- [ ] **Step 3: Implement `logkeeper.sh`** per the Interfaces block, busybox-only commands (`find`, `stat -c`, `date -d @`; check each exists in the Buildroot busybox config, otherwise use `ls -l`/`date` fallbacks).
- [ ] **Step 4: Run** the test -> PASS.
- [ ] **Step 5: Init scripts.** `S95riserbotd`: `LOGDIR=/data/log` if `/data` mounted else `/var/log`; `export RISERBOT_LOG_DIR=$LOGDIR`; redirect `>>$LOGDIR/riserbotd-stderr.log 2>&1` (daemon's own log now goes to the dated file); update header comment (`Log:` line). `S96riserbot-frontend`: `>>$LOGDIR/frontend.log 2>&1`. `S97logkeeper`: start/stop the loop with `start-stop-daemon -b -m -p /var/run/logkeeper.pid`, running one `--once` pass synchronously before backgrounding (boot-time cleanup). `S02datapart`: `mkdir -p /data/log`. `post-build.sh`: `chmod +x` the new files; leave the `logs` symlink to the keeper (target may not exist at build time).
- [ ] **Step 6: Commit** (riserbot-os): `git add -A external/board/rpi-universal && git commit -m "move logs to /data/log with 14-day dated rotation and index.json"`

### Task 4: Admin-style web console with Logs tab (OS)

**Files:**
- Modify: `riserbot-os/external/board/rpi-universal/rootfs-overlay/var/www/swupdate/index.html`
- Create: `.../var/www/swupdate/logs.js`
- Leave unchanged: `app.js`, `pure-min.css`

**Interfaces:**
- Consumes: `/logs/index.json` (Task 3 format), `/logs/<name>` static files.
- Produces: hash routes `#info`, `#update`, `#logs` (default `#info`); `logs.js` exports nothing (plain script) but defines `formatSize(bytes) -> string` ("1.2 MB") and `parseDay(name) -> "YYYY-MM-DD"|null`, kept as top-level functions so a node check can `eval` them.

- [ ] **Step 1: Restructure `index.html`:** a flex shell with a 220 px white sidebar (three links: System Info, Firmware Update, Logs, with simple inline-SVG icons; the active one blue `#409eff` background, white text, rounded) and a gray content area. Move the existing "Information" panel into the `#info` section, the "Upgrade" panel, restart row and Messages box into `#update`; keep every existing element id. Add `#logs` section: a card with a filter select (All / riserbotd / frontend / ipc), a table (File, Size, Modified, Download link with `download` attribute, View button), and a `<pre id="logview">` card showing the tail. Sections toggle via `hidden` from a `hashchange` handler; below 40 rem the sidebar collapses to a top bar. No title bar.
- [ ] **Step 2: `logs.js`:** fetch `/logs/index.json` on entering `#logs` and every 30 s while visible; empty list or fetch failure shows "No logs" in the table. View = `fetch('/logs/'+name, {headers:{Range:'bytes=-65536'}})` showing the response text; if the server answers 200 (Range ignored) and the file is larger than 1 MiB, show only the last 64 KiB of the text. Download = plain `<a href="/logs/NAME" download>`.
- [ ] **Step 3: Verify the pure helpers:** `node -e` with `formatSize(0)==="0 B"`, `formatSize(1536)==="1.5 KB"`, `parseDay("ipc-2026-12-19.log")==="2026-12-19"`, `parseDay("frontend.log")===null`.
- [ ] **Step 4: Visual check:** build a fake tree (`/tmp/.../www` copy of the overlay dir plus `logs/` with sample files and an `index.json`), run `python3 -m http.server` there, open it in a browser and check the three sections, the active-item highlight, download and view; screenshot for the user. (`/upload` and `/ws` will fail there; the Firmware Update section is checked on hardware in Task 5.)
- [ ] **Step 5: Commit** (riserbot-os): `git commit -am "8080: sidebar console with System Info, Firmware Update and Logs"`

### Task 5: Release wiring and on-device verification

**Files:**
- Modify: `riserbot-os/external/package/riserbotd/riserbotd.mk` (version + commit), `riserbot-os/README.md` + `README.zh-TW.md` (where logs live, 14 days, Logs tab), a new file under `riserbot-os/release-notes/` from `TEMPLATE.md`.

- [ ] **Step 1:** Tag the backend (`git tag vX.Y.Z` in riserbot-backend after Task 2 passes; version bump decided by the user) and set `RISERBOTD_VERSION` and the 6-char `RISERBOTD_COMMIT` in `riserbotd.mk`. Ask the user before pushing tags.
- [ ] **Step 2:** `./build.sh` in riserbot-os; confirm the image contains `usr/local/bin/logkeeper.sh`, `etc/init.d/S97logkeeper` and the new web files.
- [ ] **Step 3: On hardware (user flashes/OTA):** `ls /data/log` shows the three dated logs after a minute; `curl http://riserbot-os.local:8080/logs/index.json` lists them; open :8080 and check all three sections, OTA upload still works, a Wi-Fi password set from the UI appears as `"***"` in `ipc-*.log`, and download works. Specifically confirm swupdate's server follows the symlink and answers `Range`; if it does not follow symlinks, replace the symlink with a bind mount in `S02datapart`.
- [ ] **Step 4:** Reboot once and confirm logs persist; OTA once and confirm `/data/log` survives.
- [ ] **Step 5: Commit** (riserbot-os): `git commit -am "release: persistent logs and web console"`

## Amendment (2026-12-19, after on-device check)

The target busybox has no `stat` and `date -d @N` fails. `logkeeper.sh` was rewritten without them: sizes via `wc -c`, day change detected through `$LOG_DIR/.last_day`, retention cutoff by pure-shell date arithmetic, and `index.json` carries `"day":"YYYY-MM-DD"` instead of `mtime`. Rotation and deletion are skipped while the clock is unsynced (year < 2024).
