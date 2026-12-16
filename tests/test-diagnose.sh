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
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert {"diagnose","probe_local","passwall_status"}.issubset(d)' "$METHODS"
if printf '%s' '{"unsafe":"value"}' | sh "$RPC" call probe_local >/dev/null 2>&1; then
  echo "rpcd plugin accepted unexpected arguments" >&2
  exit 1
fi
echo "rpcd interface test: PASS"

# Test that the runtime selected-node API reads PassWall UCI and the active
# node marker without sourcing its cache file or exposing credentials.
RPC_TEST="$TMP/rpc-knot-resolver"
sed -e "s|/etc/config/passwall|$TMP/passwall-config|g" \
    -e "s|/tmp/etc/passwall/var|$TMP/passwall-var|g" "$RPC" > "$RPC_TEST"
: > "$TMP/passwall-config"
printf "ACL_GLOBAL_node='cfg123'\n" > "$TMP/passwall-var"
PW_STATUS="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call passwall_status)"
python3 -c '
import json,sys
d=json.loads(sys.argv[1])
assert d["installed"] is True
assert d["enabled"] is True
assert d["configured_node"] == "cfg123"
assert d["active_node"] == "cfg123"
assert d["sync_state"] == "synced"
' "$PW_STATUS"
printf "ACL_GLOBAL_node='cfg456'\n" > "$TMP/passwall-var"
PW_STATUS="$(printf '{}' | PATH="$TMP/bin:$PATH" sh "$RPC_TEST" call passwall_status)"
python3 -c 'import json,sys; assert json.loads(sys.argv[1])["sync_state"] == "mismatch"' "$PW_STATUS"
echo "PassWall selected-node status test: PASS"

# Resolver configuration contract: one listener, iterative recursion, no
# duplicated procd -a listener, and official OpenWrt root-hints path.
KRES="$ROOT/package/luci-app-knot-resolver/root/etc/knot-resolver/kresd.conf"
INIT="$ROOT/package/luci-app-knot-resolver/root/etc/init.d/knot-resolver"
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
echo "resolver configuration contract test: PASS"
