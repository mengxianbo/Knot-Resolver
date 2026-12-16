#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/run" "$TMP/passwall"
cat > "$TMP/passwall/var" <<'CACHE'
ACL_GLOBAL_node='cfg123'
GLOBAL_SOCKS_server='127.0.0.1:1070'
CACHE
cat > "$TMP/passwall/iptables.sh" <<'PASSWALL'
FWMARK="0x50005731"
PASSWALL
cat > "$TMP/bin/uci" <<'MOCK'
#!/bin/sh
case "$*" in
  "-q get passwall.@global[0].node") printf 'cfg123\n' ;;
  "-q get passwall.@global[0].enabled") printf '1\n' ;;
  "-q get passwall.@global[0].localhost_proxy") printf '1\n' ;;
  "-q get passwall.@global[0].tcp_proxy_mode") printf 'proxy\n' ;;
  "-q get passwall.@global[0].udp_proxy_mode") printf 'proxy\n' ;;
  "-q get passwall.@global_forwarding[0].tcp_proxy_way") printf 'redirect\n' ;;
  *) printf '\n' ;;
esac
MOCK
cat > "$TMP/bin/nft" <<'MOCK'
#!/bin/sh
case "$1" in
  list) exit 0 ;;
  add) exit 0 ;;
  -f) cat > "$KNOT_NFT_RULES"; exit 0 ;;
  *) exit 1 ;;
esac
MOCK
cat > "$TMP/bin/iptables" <<'MOCK'
#!/bin/sh
case "$*" in
  "-t mangle -S OUTPUT") printf '%s\n' '-A OUTPUT -j PSW_OUTPUT' ;;
  "-t mangle -S PSW_OUTPUT") printf '%s\n' '-A PSW_OUTPUT -p udp -j PSW_RULE' ;;
  "-t nat -S OUTPUT") printf '%s\n' '-A OUTPUT -j PSW_OUTPUT' ;;
  "-t nat -S PSW_OUTPUT") printf '%s\n' '-A PSW_OUTPUT -p tcp -j REDIRECT --to-ports 1041' ;;
  *) exit 1 ;;
esac
MOCK
cat > "$TMP/bin/ip" <<'MOCK'
#!/bin/sh
case "$*" in
  "rule show") printf '%s\n' '999: from all fwmark 0x50005731 lookup 999' ;;
  "route show table 999") printf '%s\n' 'local default dev lo scope host' ;;
  *) exit 1 ;;
esac
MOCK
cat > "$TMP/bin/su" <<'MOCK'
#!/bin/sh
case "$*" in
  *198.41.0.4*)
    printf '%s\n' ';; ->>HEADER<<- opcode: QUERY; status: NOERROR; id: 1' ';; ANSWER SECTION:' '. 86400 IN NS a.root-servers.net.'
    ;;
  *127.0.0.1*)
    printf '%s\n' ';; ->>HEADER<<- opcode: QUERY; status: NXDOMAIN; id: 2' ';; AUTHORITY SECTION:' 'iana.org. 300 IN SOA ns.iana.org. hostmaster.iana.org. 1 2 3 4 5'
    ;;
  *) exit 1 ;;
esac
MOCK
cat > "$TMP/bin/kdig" <<'MOCK'
#!/bin/sh
exit 0
MOCK
chmod 0755 "$TMP/bin/"*

GUARD="$ROOT/package/luci-app-knot-resolver/root/usr/libexec/knot-resolver/passwall-guard"
export PATH="$TMP/bin:$PATH"
export KNOT_PASSWALL_CACHE="$TMP/passwall/var"
export KNOT_PASSWALL_SCRIPT="$TMP/passwall/iptables.sh"
export KNOT_GUARD_RUN_DIR="$TMP/run"
export KNOT_GUARD_STATE_FILE="$TMP/run/state"
export KNOT_NFT_RULES="$TMP/nft.rules"
export KNOT_KRESD_UID=3536

sh "$GUARD" --once
grep -Fq 'state=ready' "$KNOT_GUARD_STATE_FILE"
grep -Fq 'reason=passwall_marked_recursive_path_verified' "$KNOT_GUARD_STATE_FILE"
grep -Fq 'meta mark != 0x50005731' "$KNOT_NFT_RULES"
grep -Fq 'udp dport 53' "$KNOT_NFT_RULES"
grep -Fq 'tcp dport 53' "$KNOT_NFT_RULES"
grep -Fq 'redirect to :1041' "$KNOT_NFT_RULES"

# A PassWall node transition closes the gate and drops all resolver DNS egress.
printf "ACL_GLOBAL_node='cfg456'\n" > "$KNOT_PASSWALL_CACHE"
sh "$GUARD" --once
grep -Fq 'state=blocked' "$KNOT_GUARD_STATE_FILE"
grep -Fq 'reason=selected_node_transition' "$KNOT_GUARD_STATE_FILE"
grep -Fq 'udp dport 53 counter drop' "$KNOT_NFT_RULES"
! grep -Fq 'meta mark !=' "$KNOT_NFT_RULES"

echo "PassWall fail-closed egress guard test: PASS"
