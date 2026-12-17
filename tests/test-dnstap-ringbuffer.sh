#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
SCRIPT="$TMP/ringbuffer"
sed -e "s|/var/log/knot-resolver|$TMP/log|g" -e 's/MAX_RECORDS=2000/MAX_RECORDS=2/' \
  "$ROOT/package/luci-app-knot-resolver/root/usr/libexec/knot-resolver/dnstap-ringbuffer" > "$SCRIPT"

printf '%s\n' '{"id":1}' '{"id":2}' '{"id":3}' '{"id":4}' | sh "$SCRIPT"
test "$(wc -l < "$TMP/log/events.jsonl" | tr -d ' ')" = "2"
grep -Fq '{"id":3}' "$TMP/log/events.jsonl"
grep -Fq '{"id":4}' "$TMP/log/events.jsonl"
! grep -Fq '{"id":1}' "$TMP/log/events.jsonl"
echo "dnstap bounded ring buffer test: PASS"
