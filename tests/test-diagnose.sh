#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin"

cat > "$TMP/bin/pidof" <<'MOCK'
#!/bin/sh
[ "$1" = "kresd" ] && printf '1234\n'
MOCK
cat > "$TMP/bin/ss" <<'MOCK'
#!/bin/sh
cat <<'SOCKETS'
udp UNCONN 0 0 127.0.0.1:5703 0.0.0.0:*
tcp LISTEN 0 128 127.0.0.1:5703 0.0.0.0:*
SOCKETS
MOCK
cat > "$TMP/bin/uci" <<'MOCK'
#!/bin/sh
case "$*" in
  "-q get passwall.@global[0].node") printf 'cfg123\n' ;;
  "-q get passwall.@global[0].enabled") printf '1\n' ;;
  "-q get knot-resolver.standby.enabled") printf '1\n' ;;
  "-q get knot-resolver.standby.host") printf '192.0.2.10\n' ;;
  "-q get knot-resolver.standby.port") printf '1080\n' ;;
  "-q get knot-resolver.standby.username") printf 'test-user\n' ;;
  "-q get knot-resolver.standby.password") printf 'test-pass\n' ;;
  "-q get knot-resolver.standby.probe_domain") printf 'www.iana.org\n' ;;
  "-q get knot-resolver.main.query_log_limit") printf '2000\n' ;;
  *) printf '1\n' ;;
esac
MOCK
chmod +x "$TMP/bin/"*

OUTPUT="$(PATH="$TMP/bin:$PATH" sh "$ROOT/package/luci-app-knot-resolver/root/usr/libexec/knot-resolver/diagnose")"
python3 -c '
import json, sys
data = json.loads(sys.argv[1])
assert data["enabled"] is True
assert data["process_running"] is True
assert data["udp_socket"] is True
assert data["tcp_socket"] is True
assert data["features"]["domestic_doh"] == "not_implemented"
assert data["telemetry"]["available"] is False
assert data["release_ready"] is False
' "$OUTPUT"
echo "diagnostic backend test: PASS"

RPC="$ROOT/package/luci-app-knot-resolver/root/usr/libexec/rpcd/knot-resolver"
METHODS="$(sh "$RPC" list)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert {"diagnose","probe_local","passwall_status","socks5_status","probe_socks5_udp","probe_passwall_udp","service_start","service_stop","service_restart"}.issubset(d)' "$METHODS"
if printf '%s' '{"unsafe":"value"}' | sh "$RPC" call probe_local >/dev/null 2>&1; then
  echo "rpcd plugin accepted unexpected arguments" >&2
  exit 1
fi
echo "rpcd interface test: PASS"

# Test PassWall's selected-node marker without sourcing its runtime cache.
RPC_TEST="$TMP/rpc-knot-resolver"
sed -e "s|/etc/config/passwall|$TMP/passwall-config|g" \
    -e "s|/tmp/etc/passwall/var|$TMP/passwall-var|g" \
    -e "s|/usr/libexec/knot-resolver/socks5-udp-probe|$TMP/socks5-udp-probe|g" \
    -e "s|/var/log/knot-resolver/events.jsonl|$TMP/events.jsonl|g" "$RPC" > "$RPC_TEST"
: > "$TMP/passwall-config"
printf "ACL_GLOBAL_node='cfg123'\nGLOBAL_SOCKS_server='127.0.0.1:1070'\n" > "$TMP/passwall-var"
PW_STATUS="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call passwall_status)"
python3 -c '
import json,sys
d=json.loads(sys.argv[1])
assert d["installed"] is True
assert d["enabled"] is True
assert d["configured_node"] == "cfg123"
assert d["active_node"] == "cfg123"
assert d["sync_state"] == "synced"
assert d["socks_server"] == "127.0.0.1:1070"
' "$PW_STATUS"
printf "ACL_GLOBAL_node='cfg456'\nGLOBAL_SOCKS_server='127.0.0.1:1070'\n" > "$TMP/passwall-var"
PW_STATUS="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call passwall_status)"
python3 -c 'import json,sys; assert json.loads(sys.argv[1])["sync_state"] == "mismatch"' "$PW_STATUS"
echo "PassWall selected-node status test: PASS"

# SOCKS credentials are passed through the protected environment, not argv.
cat > "$TMP/socks5-udp-probe" <<'MOCK'
#!/bin/sh
{ [ "$1" = "192.0.2.10" ] && [ "$2" = "1080" ] || [ "$1" = "127.0.0.1" ] && [ "$2" = "1070" ]; } && [ "$3" = "www.iana.org" ] && [ "$4" = "5" ]
if [ "$1" = "127.0.0.1" ]; then
  [ -z "$KNOT_SOCKS_USERNAME" ] && [ -z "$KNOT_SOCKS_PASSWORD" ]
else
  [ "$KNOT_SOCKS_USERNAME" = "test-user" ] && [ "$KNOT_SOCKS_PASSWORD" = "test-pass" ]
fi
MOCK
chmod 0755 "$TMP/socks5-udp-probe"
SOCKS_STATUS="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call socks5_status)"
python3 -c '
import json,sys
d=json.loads(sys.argv[1])
assert d["enabled"] is True and d["host"] == "192.0.2.10" and d["port"] == "1080"
assert "password" not in d and "username" not in d
' "$SOCKS_STATUS"
SOCKS_PROBE="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call probe_socks5_udp)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["udp_associate"] == "passed" and d["root_dns_udp"] == "passed" and d["recursive_dns"] == "passed"' "$SOCKS_PROBE"
PASSWALL_PROBE="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call probe_passwall_udp)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["udp_associate"] == "blocked" and d["reason"] == "passwall_selected_node_not_synchronized"' "$PASSWALL_PROBE"
printf "ACL_GLOBAL_node='cfg123'\nGLOBAL_SOCKS_server='127.0.0.1:1070'\n" > "$TMP/passwall-var"
PASSWALL_PROBE="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call probe_passwall_udp)"
# The current backend performs the real iterative UDP probe through the
# synchronized PassWall SOCKS endpoint. The expected state is therefore
# 'passed', not the stale pre-implementation value 'not_proven'.
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["udp_associate"] == "passed" and d["root_dns_udp"] == "passed" and d["recursive_dns"] == "passed" and d["transport"] == "udp"' "$PASSWALL_PROBE"
echo "SOCKS5 and PassWall UDP RPC probe interface tests: PASS"

# Query event API returns actual stored dnstap JSON objects.
cat > "$TMP/events.jsonl" <<'EVENTS'
{"type":"Message","message":{"type":"CLIENT_QUERY","query_time":"2026-12-16T12:00:00Z","query_address":"192.0.2.20","query_message":"question"}}
{"type":"Message","message":{"type":"CLIENT_RESPONSE","response_time":"2026-12-16T12:00:00.010Z","query_address":"192.0.2.20","query_message":"question","response_message":"actual answer"}}
EVENTS
EVENTS_JSON="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call query_events)"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert len(d["events"]) == 2 and d["events"][1]["message"]["response_message"] == "actual answer"' "$EVENTS_JSON"
echo "real query event API test: PASS"

# Resolver configuration contract: one listener, iterative recursion, no
# duplicated procd -a listener, and official OpenWrt root-hints path.
KRES="$ROOT/package/luci-app-knot-resolver/root/etc/knot-resolver/kresd.conf"
INIT="$ROOT/package/luci-app-knot-resolver/root/etc/init.d/knot-resolver"
STOCK_DISABLE="$ROOT/package/luci-app-knot-resolver/root/etc/uci-defaults/99-knot-resolver-disable-stock-kresd"
grep -Fq "net.listen('127.0.0.1', 5703, { kind = 'dns' })" "$KRES"
grep -Fq "modules.load('iterate')" "$KRES"
grep -Fq "hints.root_file('/etc/knot-resolver/root.hints')" "$KRES"
grep -Fq 'ROOT_HINTS=/etc/knot-resolver/root.hints' "$INIT"
grep -Fq 'chown -R kresd:kresd "$CACHE_DIR"' "$INIT"
grep -Fq "net.bufsize(1232)" "$KRES"
grep -Fq "net.tcp_pipeline(100)" "$KRES"
grep -Fq "cache.storage = 'lmdb:///var/cache/knot-resolver'" "$KRES"
! grep -Fq "cache.current_storage =" "$KRES"
! grep -Fq "net.tcp_pipeline(true)" "$KRES"
! grep -Fq 'procd_append_param command -a' "$INIT"
grep -Fq '/etc/init.d/kresd disable' "$STOCK_DISABLE"
grep -Fq '/etc/init.d/kresd stop' "$STOCK_DISABLE"
echo "resolver configuration contract test: PASS"
