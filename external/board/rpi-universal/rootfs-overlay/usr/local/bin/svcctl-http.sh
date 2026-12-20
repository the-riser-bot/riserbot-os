#!/bin/sh
# Minimal HTTP handler run by busybox inetd on port 8081 (see /etc/svcctl-inetd.conf, S98svcctl): one connection per run,
# request on stdin, response on stdout. Backs the Start / Stop / Restart buttons of the 8080 page:
#     POST /service?action=start|stop|restart  ->  runs  /root/riserbot.sh <action>  in the background (frontend + backend)
# 8080 is swupdate's static server and cannot run scripts, hence this separate port. The page calls it cross-origin.
# Guards: strict action whitelist; a browser request must come from this device's own :8080 page (Origin check, so another
# web page cannot trigger it); one command at a time (409 while one is running). There is no login, like the rest of :8080.
# Env (tests): RISERBOT_SH (default /root/riserbot.sh), LOCK_DIR (default /run/svcctl.lock), PAGE_PORT (default 8080),

RB="${RISERBOT_SH:-/root/riserbot.sh}"
LOCK_DIR="${LOCK_DIR:-/run/svcctl.lock}"
PAGE_PORT="${PAGE_PORT:-8080}"
cr=$(printf '\r')

reply() {  # reply CODE REASON BODY
    printf 'HTTP/1.0 %s %s\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nConnection: close\r\n' "$1" "$2"
    [ -n "$origin" ] && printf 'Access-Control-Allow-Origin: %s\r\nVary: Origin\r\n' "$origin"
    printf 'Content-Length: %s\r\n\r\n%s' "${#3}" "$3"
}

read -r method target _ || exit 0
host=; origin=
while read -r line; do
    line=${line%"$cr"}
    [ -z "$line" ] && break
    case "$line" in
        [Hh]ost:*) host=${line#*:}; host=${host# } ;;
        [Oo]rigin:*) origin=${line#*:}; origin=${origin# } ;;
    esac
done

# A browser always sends Origin on a cross-origin POST: it must be http://<this host>:8080. No Origin = not a browser (curl, scripts).
if [ -n "$origin" ] && [ "$origin" != "http://${host%:*}:$PAGE_PORT" ]; then
    origin=
    reply 403 Forbidden '{"ok":false,"error":"forbidden"}'
    exit 0
fi

path=${target%%\?*}
query=
case "$target" in *\?*) query=${target#*\?} ;; esac

if [ "$method" = OPTIONS ]; then
    printf 'HTTP/1.0 204 No Content\r\nAccess-Control-Allow-Origin: %s\r\nAccess-Control-Allow-Methods: POST, OPTIONS\r\nAccess-Control-Max-Age: 600\r\nConnection: close\r\n\r\n' "$origin"
    exit 0
fi
[ "$path" = /service ] || { reply 404 "Not Found" '{"ok":false,"error":"not_found"}'; exit 0; }
[ "$method" = POST ] || { reply 405 "Method Not Allowed" '{"ok":false,"error":"method"}'; exit 0; }

action=${query#action=}
case "$action" in
    start|stop|restart) ;;
    *) reply 400 "Bad Request" '{"ok":false,"error":"bad_action"}'; exit 0 ;;
esac

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    reply 409 Conflict '{"ok":false,"error":"busy"}'
    exit 0
fi
# Detach completely (own session, no inherited socket) so the connection closes now and the command survives stopping the services.
( setsid "$RB" "$action" </dev/null >/dev/null 2>&1; rmdir "$LOCK_DIR" ) </dev/null >/dev/null 2>&1 &
reply 202 Accepted "{\"ok\":true,\"action\":\"$action\"}"
