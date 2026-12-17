#!/bin/sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/rules"
cat > "$TMP/bin/uci" <<'MOCK'
#!/bin/sh
case "$*" in
  "-q get knot-resolver.rules.domestic_url") echo "https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/direct-list.txt" ;;
  "-q get knot-resolver.rules.foreign_url") echo "https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release/proxy-list.txt" ;;
  *) exit 1 ;;
esac
MOCK
cat > "$TMP/bin/curl" <<'MOCK'
#!/bin/sh
out= url=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    http://*|https://*) url="$1"; shift ;;
    *) shift ;;
  esac
done
case "$url" in
  *direct-list.txt)
    if [ "\${KNOT_TEST_BAD:-0}" = 1 ]; then printf '%s\n' 'not a valid domain!' > "$out"
    else printf '%s\n' 'cn.example' 'example.cn' 'sub.cn.example' > "$out"; fi ;;
  *proxy-list.txt) printf '%s\n' 'foreign.example' 'example.net' 'sub.foreign.example' > "$out" ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH"
export KNOT_RULES_BASE="$TMP/rules"
export KNOT_RULES_STATUS="$TMP/status.json"
export KNOT_RULES_CONTROL="$TMP/no-control.sock"
UPDATER="$ROOT/package/luci-app-knot-resolver/root/usr/libexec/knot-resolver/domain-rules-update"
sh "$UPDATER" --boot
test -L "$TMP/rules/current"
GEN="$(readlink "$TMP/rules/current")"
test -s "$TMP/rules/$GEN/domestic.txt"
test -s "$TMP/rules/$GEN/foreign.txt"
grep -qx 'example.cn' "$TMP/rules/current/domestic.txt"
grep -qx 'example.net' "$TMP/rules/current/foreign.txt"
OLD="$(readlink "$TMP/rules/current")"
if KNOT_TEST_BAD=1 sh "$UPDATER" --boot; then
  echo "invalid rules unexpectedly accepted" >&2
  exit 1
fi
test "$(readlink "$TMP/rules/current")" = "$OLD"
grep -q '"result":"failed"' "$TMP/status.json"
echo "Domain rules atomic update test: PASS"
