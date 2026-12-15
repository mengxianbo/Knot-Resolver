# Knot Resolver for OpenWrt — Product and Engineering Specification

## Target

- OpenWrt: 24.10.8
- Architecture: x86_64
- Resolver: Knot Resolver
- LuCI: standalone Chinese-language administration interface
- Local listener: 127.0.0.1:5703, both UDP and TCP
- DNSSEC validation: disabled; recursive resolution remains enabled

## Non-negotiable behavior

1. UDP and TCP DNS are both supported by the local listener and upstream recursive paths.
2. Domestic domains use encrypted DNS over HTTPS (DoH), direct egress only:
   - https://dns.alidns.com/dns-query (preferred)
   - https://doh.pub/dns-query (fallback)
   - https://223.5.5.5/dns-query (bootstrap/IP endpoint; TLS hostname verification must remain enabled)
   Do not fall back to plaintext DNS if all configured DoH endpoints fail.
3. Foreign domains use full iterative recursion from root hints through TLD and authoritative servers. Do not forward foreign queries to public recursive DNS.
4. Foreign recursion is attempted independently through PassWall and OpenRung:
   - PassWall follows the currently selected PassWall node.
   - OpenRung uses SOCKS5 at 127.0.0.1:44025.
   - Each path must complete an independent recursive resolution. The first valid DNS answer wins.
   - SERVFAIL, malformed responses, timeouts, and transport errors are not winning answers.
   - UDP and TCP capability is measured separately for each path. A path may participate only over a transport that is actually working end-to-end.
   - SOCKS5 UDP is supported only after UDP ASSOCIATE and real recursive UDP traffic are verified. TCP-only SOCKS5 must never be reported as UDP-capable.
5. Fail closed: if both proxy recursion paths fail, block foreign recursive egress. Never leak foreign recursion directly to WAN. Valid cache entries may still be served.
6. During proxy/node changes, block recursive egress first, verify the new egress, then reopen it. Keep the two paths isolated to prevent routing loops.
7. Do not modify dnsmasq, DHCP, system port 53, existing PassWall node configuration, or unrelated firewall behavior. The resolver owns only 127.0.0.1:5703.

## Real DNS telemetry is mandatory

The LuCI UI must show real query events and actual returned answers collected from the resolver/backend. Simulated, seeded, fabricated, or static sample records are prohibited.

Each query record should include, where available:
- timestamp and correlation/query ID
- queried name and QTYPE
- client address
- transport (UDP/TCP)
- RCODE and completion status
- actual answer data (A/AAAA/CNAME/MX etc.)
- TTL values
- total response latency
- cache hit/miss
- per-path PassWall and OpenRung latency, transport, RCODE, result validity, and failure reason
- winning path and winning answer

The backend must expose a local authenticated/same-origin API for LuCI. The UI refreshes automatically and offers search, type/status/time filters, bounded retention, export, and manual clear. When no real events exist, show “暂无数据”; never invent metrics. Keep memory bounded with a configurable record cap and ring buffer.

## LuCI pages

Chinese standalone menu and pages:
- 总览: real query totals, latency, cache and success metrics
- 实时查询: live query list and actual answer details
- 线路竞速: independent PassWall/OpenRung UDP/TCP capability and per-query race results
- 国内 DoH: endpoint health, TLS verification, direct-only policy
- 缓存: real cache counters/entries where supported
- 设置: listener, retention, refresh interval and safe controls
- 日志: bounded backend/service logs

## Build and validation

- Build IPKs for OpenWrt 24.10.8 x86_64 in GitHub Actions.
- Validate package metadata, shell/Lua syntax, LuCI ACL/menu registration, service lifecycle, and generated package artifacts.
- Runtime acceptance must verify UDP and TCP queries separately, actual DoH TLS validation, full iterative recursion through each proxy path, SOCKS5 UDP ASSOCIATE, fail-closed behavior, no WAN leak, and real telemetry/answer fidelity.
- Do not claim runtime acceptance from a successful compile alone.
