#!/bin/sh
# Test svcctl-http.sh (the inetd handler behind the 8080 page's Start/Stop/Restart buttons). Usage: sh test_svcctl.sh
HERE=$(cd "$(dirname "$0")" && pwd)
H="$HERE/../rootfs-overlay/usr/local/bin/svcctl-http.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/fake-riserbot.sh" <<EOS
#!/bin/sh
echo "\$1" >> "$T/calls"
sleep 0.3
EOS
chmod +x "$T/fake-riserbot.sh"
export RISERBOT_SH="$T/fake-riserbot.sh" LOCK_DIR="$T/lock"
fail() { echo "FAIL: $*"; exit 1; }
req() {  # req METHOD PATH [Origin]
    { printf '%s %s HTTP/1.1\r\nHost: riserbot-os.local:8081\r\n' "$1" "$2"
      [ -n "$3" ] && printf 'Origin: %s\r\n' "$3"
      printf '\r\n'; } | sh "$H"
}
O=http://riserbot-os.local:8080

r=$(req POST "/service?action=restart" $O)
echo "$r" | head -1 | grep -q " 202 " || fail "restart should be 202: $(echo "$r" | head -1)"
echo "$r" | grep -qi "^Access-Control-Allow-Origin: $O" || fail "CORS header"
echo "$r" | grep -q '"ok":true' || fail "body"
sleep 1
[ "$(cat "$T/calls")" = "restart" ] || fail "script not called with restart: $(cat "$T/calls" 2>/dev/null)"
[ ! -d "$LOCK_DIR" ] || fail "lock not released"

for a in start stop; do
    req POST "/service?action=$a" $O | head -1 | grep -q " 202 " || fail "$a"
    sleep 1
done
[ "$(tr '\n' ' ' < "$T/calls")" = "restart start stop " ] || fail "calls: $(cat "$T/calls")"

: > "$T/calls"
req POST "/service?action=reboot" $O | head -1 | grep -q " 400 " || fail "bad action must be 400"
req POST "/service?action=start;reboot" $O | head -1 | grep -q " 400 " || fail "injection must be 400"
req POST "/service?action=start" http://evil.example:8080 | head -1 | grep -q " 403 " || fail "foreign origin must be 403"
req POST "/service?action=start" http://riserbot-os.local:9999 | head -1 | grep -q " 403 " || fail "wrong origin port must be 403"
req GET "/service?action=start" $O | head -1 | grep -q " 405 " || fail "GET must be 405"
req POST "/other" $O | head -1 | grep -q " 404 " || fail "unknown path 404"
r=$(req OPTIONS "/service" $O); echo "$r" | head -1 | grep -q " 204 " || fail "OPTIONS 204"
echo "$r" | grep -qi "Access-Control-Allow-Methods" || fail "OPTIONS CORS"
sleep 1
[ ! -s "$T/calls" ] || fail "rejected requests must not run the script: $(cat "$T/calls")"

mkdir "$LOCK_DIR"   # a command is still running
req POST "/service?action=start" $O | head -1 | grep -q " 409 " || fail "busy must be 409"
rmdir "$LOCK_DIR"
req POST "/service?action=start" | head -1 | grep -q " 202 " || fail "no Origin header (curl) is allowed"
sleep 1
echo "svcctl ok"
