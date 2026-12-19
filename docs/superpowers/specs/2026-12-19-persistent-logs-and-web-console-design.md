# Persistent logs, IPC log, and 8080 admin-style web console

## Intent
Logs currently live on the small rootfs (`/var/log/*.log`, no rotation, lost on OTA). Move them to the large persistent `/data` partition, add an IPC (backend <-> frontend) log, keep 14 days, and let users browse/download them from the 8080 page. Restyle the 8080 page as a left-sidebar admin console.

## Goals
- All logs under `/data/log/`, split by day: `riserbotd-YYYY-MM-DD.log`, `frontend-YYYY-MM-DD.log`, `ipc-YYYY-MM-DD.log`.
- Only the last 14 days are kept (cleanup at boot and daily).
- IPC log records every line in both directions with timestamp and direction, **sensitive fields masked** (agent token, Wi-Fi password/psk, any `token`/`password`/`psk`/`secret` JSON key).
- 8080 page: three sections only: System Info, Firmware Update (existing behaviour unchanged), Logs (list by file, size, date; download; view tail).

## Non-goals
- No login/auth on 8080 (hence masking). No new daemon, no swupdate changes. No WordPress title bar. No frontend (Slint) code change for IPC logging.

## Constraints
- 8080 is swupdate's built-in mongoose: static files only (`-r /var/www/swupdate`).
- `/data` may be absent on old images: fall back to `/var/log`.
- Logs must not grow without bound within a day (size cap per file, e.g. 20 MB, then stop/rotate).

## Approaches
1. **Static (chosen):** symlink `/var/www/swupdate/logs -> /data/log`, a small shell script regenerates `logs/index.json` (names, sizes, mtimes); the page's JS reads it and links files. Tail view via HTTP Range request. No new process.
2. New HTTP endpoint in riserbotd on another port: needs port != 8080, breaks "one page".
3. Replace swupdate's web server with own: large, risks OTA.

## How
- Backend: small log module in riserbotd that appends to the dated files (path from `RISERBOT_LOG_DIR`, default `/data/log`); `ipc_frontend.c` `send_line`/`on_line` call it with masking. Daemon stdout (mongoose log) goes to `riserbotd-DATE.log`.
- Init scripts: S95/S96 write via a date-aware append (or the daemon itself rolls over at midnight); S02datapart creates `/data/log`; a cron-like loop or boot-time + daily cleanup `find -mtime +14 -delete` and index regeneration.
- Web: sidebar layout (white sidebar, blue active item, light-gray content with white cards), hash-routed sections; existing `app.js` upgrade logic reused unchanged.

## Left to the builder
Exact masking key list, the daily-rollover mechanism, size cap value, and pagination of the log tail view.
