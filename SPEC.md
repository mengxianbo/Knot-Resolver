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
4. Foreign recursion uses PassWall as the primary path and one user-configurable LAN SOCKS5 proxy as the optional standby path:
   - PassWall follows the currently selected PassWall node.
   - The standby SOCKS5 endpoint is entered and can be changed manually in LuCI; there is no fixed endpoint and no hard-coded 127.0.0.1:44025 dependency.
   - The standby SOCKS5 path is used only when the PassWall recursive path is unavailable or fails, after its own health checks pass. It is not a routine second race participant.
   - Each active path must complete genuine full iterative recursion.
   - SERVFAIL, malformed responses, timeouts, and transport errors are not winning answers.
   - UDP and TCP capability is measured separately for each path. A path may participate only over a transport that is actually working end-to-end.
   - SOCKS5 UDP is supported only after UDP ASSOCIATE and real recursive UDP traffic are verified. TCP-only SOCKS5 must never be reported as UDP-capable.
5. Fail closed: if PassWall and the configured standby SOCKS5 path both fail, block foreign recursive egress. Never leak foreign recursion directly to WAN. Valid cache entries may still be served.
6. During proxy/node changes, block recursive egress first, verify the new egress, then reopen it. Keep the two paths isolated to prevent routing loops.
7. Do not modify dnsmasq, DHCP, system port 53, existing PassWall node configuration, or unrelated firewall behavior. The resolver owns only 127.0.0.1:5703.

## Startup dependency and bootstrap DNS (critical)

DNS is a prerequisite for proxy-node startup. The service must not wait for PassWall/configured SOCKS5 standby path to become available before bringing up its own DNS bootstrap path; doing so creates a circular dependency in which proxy nodes need DNS but the DNS resolver waits for those same proxies.

Required staged startup state machine:

1. **BASE_DNS**: start the local Knot Resolver listener on 127.0.0.1:5703 (UDP and TCP). Confirm the process is healthy and both transports answer a local readiness probe. This listener is independent of dnsmasq and system port 53.
2. **BOOTSTRAP**: resolve only the configured proxy-node endpoint hostnames and the configured DoH endpoint hostnames through a dedicated bootstrap resolver path. Bootstrap must not depend on PassWall or the configured SOCKS5 standby proxy. Use an explicitly configured bootstrap DoH endpoint addressed through a pinned/bootstrap IP while preserving TLS SNI, certificate-chain validation, and hostname verification. Cache successful bootstrap answers with bounded TTL handling. Never silently use WAN plaintext DNS as a fallback.
3. **PROXY_START**: allow PassWall and the configured SOCKS5 standby proxy to start after their endpoint hostnames have usable bootstrap addresses. Do not rewrite their node configuration. Track node changes and invalidate only the affected bootstrap/egress validation state.
4. **PATH_PROBE**: independently verify PassWall and the configured SOCKS5 standby proxy egress, TCP recursive reachability, and SOCKS5 UDP ASSOCIATE plus real UDP recursive reachability. Record each transport separately; a failed UDP probe must not disable a verified TCP path, and vice versa.
5. **POLICY_READY**: enable the domestic DoH policy and foreign PassWall-primary iterative-recursion policy with validated SOCKS5 standby failover only after their required paths pass validation. Until then, serve valid cache entries and expose a truthful degraded/blocked state. Never leak foreign recursive queries directly to WAN.
6. **NODE_CHANGE / RECOVERY**: close the affected recursive egress gate before re-resolving the node endpoint and re-validating its path. Reopen only the validated path. Keep the unaffected path isolated and available where safe.

Bootstrap policy constraints:
- Bootstrap queries are a narrowly scoped control-plane exception for proxy-node and DoH endpoint hostname resolution, not a general-purpose DNS forwarder.
- Bootstrap traffic must use the configured encrypted bootstrap transport; no ordinary UDP/TCP DNS fallback and no public recursive-forwarder fallback.
- If encrypted bootstrap cannot be established, report the exact blocked dependency and keep proxy recursion closed rather than creating a DNS/proxy startup loop or leaking queries.
- DoH certificate verification must use the configured hostname even when connecting to a bootstrap IP. IP pinning must never disable SNI or certificate hostname validation.
- The local listener may start before any proxy; foreign recursive traffic remains gated until at least one independently validated proxy path is ready. Both paths failing means fail-closed.
- LuCI must expose the current startup stage, readiness checks, bootstrap cache/expiry, per-path UDP/TCP validation, and the reason a stage is blocked. These values must come from the runtime backend, not hard-coded UI text.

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
- per-path PassWall and the configured SOCKS5 standby proxy latency, transport, RCODE, result validity, and failure reason
- winning path and winning answer

The backend must expose a local authenticated/same-origin API for LuCI. The UI refreshes automatically and offers search, type/status/time filters, bounded retention, export, and manual clear. When no real events exist, show “暂无数据”; never invent metrics. Keep memory bounded with a configurable record cap and ring buffer.

## LuCI pages

Chinese standalone menu and pages:
- 总览: real query totals, latency, cache and success metrics
- 实时查询: live query list and actual answer details
- 线路状态: PassWall primary-path status and configurable SOCKS5 standby-path TCP/UDP capability, activation reason, and failover results
- 国内 DoH: endpoint health, TLS verification, direct-only policy
- 缓存: real cache counters/entries where supported
- 设置: listener, retention, refresh interval and safe controls
- 日志: bounded backend/service logs

## Build and validation

- Build IPKs for OpenWrt 24.10.8 x86_64 in GitHub Actions.
- Validate package metadata, shell/Lua syntax, LuCI ACL/menu registration, service lifecycle, and generated package artifacts.
- Runtime acceptance must verify UDP and TCP queries separately, actual DoH TLS validation, full iterative recursion through each proxy path, SOCKS5 UDP ASSOCIATE, fail-closed behavior, no WAN leak, and real telemetry/answer fidelity.
- Do not claim runtime acceptance from a successful compile alone.

## DNS split-horizon policy and leak prevention (mandatory)

Domain classification is a security boundary, not merely a routing preference:

- Domains classified as domestic may use only the configured domestic encrypted DoH endpoints (AliDNS preferred, DNSPod fallback). They must never be sent to PassWall/configured SOCKS5 standby path foreign-recursion paths.
- Domains classified as foreign may use only the validated PassWall primary and configured SOCKS5 standby iterative-recursion paths. They must never be sent to domestic DoH.
- No classified query may silently fall back to the other class, system resolver, WAN plaintext DNS, or an unmarked default route.
- Classification must use maintained domain rules with deterministic precedence for exact domains, suffixes, and explicit exceptions. Conflicting or malformed rule entries must be detected and reported.
- Queries that cannot be classified safely must follow an explicit configurable unknown-domain policy. The safe default is fail-closed (serve a valid cache entry if available; otherwise block and report the classification reason), not an implicit plaintext or cross-class fallback.
- Enforce egress restrictions below the resolver policy layer as well (firewall/routing marks or equivalent isolation), so a policy bug cannot leak DNS packets through WAN or the wrong path.
- Log the selected domain class, matched rule/source, permitted egress, actual egress, and block reason for each query where applicable. LuCI must expose leak-prevention status and blocked-attempt counters from live backend data.
- Domestic DoH direct egress and foreign proxy recursion must remain isolated. Bootstrap DNS remains the narrowly scoped encrypted control-plane exception described above.

## Automatic domain-rule maintenance

Domestic/foreign classification rules must update automatically and safely:

- Support configurable trusted rule sources, periodic scheduled checks, an update check at service startup, and a manual “立即更新” action in LuCI.
- Track source URL/name, upstream version or release identifier when available, content hash, fetch time, successful activation time, rule counts, and update result.
- Download into a staging area; validate source identity/format, integrity (cryptographic signature where the source provides one, otherwise a pinned/verified HTTPS source plus content hash), syntax, domain normalization, and rule-count sanity before activation.
- Activate a complete validated ruleset atomically. Never expose a partially downloaded or partially parsed ruleset to live queries.
- On network failure, invalid content, signature/hash mismatch, parse error, or suspicious empty/truncated data, retain the last-known-good ruleset and report the failure. Never replace working rules with an empty set.
- Reload policy without restarting the DNS listener or interrupting active queries. Verify the active generation after reload and roll back to the last-known-good generation if activation fails.
- Keep the last-known-good ruleset across reboot. Bound download size, parsing memory, update frequency, and retained historical generations.
- LuCI must show current active rule generation, source, rule counts, last check/update time, next scheduled check, update progress/result, last error, and whether the running policy matches the validated generation. All status must come from the real backend; no simulated success state.
- Rule-source defaults and update intervals must be documented and configurable. Do not silently introduce an unreviewed third-party rule source or transmit user query logs to rule providers.

## Manual cache management in LuCI

The Chinese LuCI interface must provide an explicit cache-management page and a clearly labeled **清理 DNS 缓存** action:

- Allow the user to inspect real cache statistics and, where the resolver exposes them safely, cache entries and remaining TTL.
- Provide a manual full-cache flush action with a confirmation step. The UI must explain that subsequent uncached queries may take longer while entries are repopulated.
- If the backend/resolver supports safe scoped invalidation, optionally allow clearing selected domain entries; do not simulate selective deletion if the underlying cache cannot guarantee it.
- The action must call a privileged local backend operation through the authenticated same-origin LuCI session/ACL. Never execute arbitrary shell commands supplied by the browser.
- Return and display the actual operation result, timestamp, number of entries removed when available, and any error. Do not display success before the backend confirms it.
- Cache clearing must not restart Knot Resolver, change DNS routing policies, erase domain rules, clear query-history records, or modify bootstrap cache unless the user explicitly selects a separately labeled bootstrap-cache action.
- Protect against accidental repeated clicks and concurrent cache operations. Keep cache statistics truthful during and after the flush.

## PassWall DNS integration and single local DNS entry point

PassWall must use the Knot Resolver listener as its DNS server:

- Configure PassWall's DNS server/upstream target to **127.0.0.1:5703** for both domestic and foreign domain handling. All ordinary DNS queries generated or forwarded by PassWall must enter the same local Knot Resolver policy engine; PassWall must not independently send domestic or foreign client DNS to its own public upstreams.
- Knot Resolver remains the sole policy decision point: domestic domains use only the configured domestic DoH policy; foreign domains use only the PassWall primary recursion with configured SOCKS5 standby failover. PassWall DNS configuration must not override, bypass, or duplicate these decisions.
- Do not modify unrelated PassWall node definitions or the user's selected node. Apply only the supported PassWall DNS/upstream integration setting, and preserve a backup plus a clear restore path.
- Prevent resolver recursion loops: the narrowly scoped bootstrap/control-plane lookups needed to resolve PassWall node endpoints and establish PassWall itself must use the independent encrypted bootstrap mechanism. They must not be sent back through PassWall's own DNS forwarding path or wait on the PassWall proxy that is being initialized.
- Verify the effective PassWall runtime configuration after applying the setting. Test domestic and foreign queries through PassWall and confirm that both arrive at 127.0.0.1:5703 and follow the correct class policy.
- Enforce the DNS egress firewall/routing gates so PassWall cannot silently fall back to a public resolver, WAN plaintext DNS, or another system DNS service if 127.0.0.1:5703 is unavailable. Fail closed and expose the exact failure in LuCI.
- Do not overwrite dnsmasq, DHCP, system port 53, or other DNS clients' settings as part of this integration. The only PassWall change is its DNS target, with user-visible status and rollback.
- LuCI must display the configured PassWall DNS target, the effective runtime target, last verification time, verification result, and any detected bypass/leak attempt using live backend data.

## PassWall selected-node synchronization for recursive DNS

The PassWall recursive-DNS path must automatically follow the node currently selected by PassWall, without requiring the user to reconfigure Knot Resolver:

- Monitor the effective PassWall node selection and runtime outbound state using supported local configuration/runtime interfaces (including node switch, restart, reconnect, subscription refresh, and recovery events).
- On every detected selection or outbound change, immediately close the PassWall recursive-DNS egress gate before the old route can be reused. Keep the configured SOCKS5 standby proxy available if it remains healthy.
- Resolve the newly selected node's endpoint hostname through the independent encrypted bootstrap path, not through PassWall itself. Do not modify the selected node definition, server address, port, UUID, credentials, transport, TLS, or other node parameters.
- Re-bind the PassWall recursion route to the newly selected node's actual outbound path/mark/interface using a supported integration. Do not assume that a fixed interface, stale mark, or old node process represents the current selection.
- Re-run independent TCP and UDP recursive-path probes through the new selected node. UDP participation requires real end-to-end UDP recursive success; SOCKS5 UDP requires a verified UDP ASSOCIATE. Keep TCP and UDP readiness independent.
- Reopen only the transport gates that pass validation. If the new PassWall node is not ready, keep that path blocked and report the exact reason; do not fall back to WAN or silently use the previous node. The configured SOCKS5 standby path may take over when PassWall is unavailable.
- Ensure in-flight queries are safely completed, retried through another validated path when policy permits, or failed closed. Never send a query through both old and new node routes after a switch in a way that can leak or create a routing loop.
- Debounce rapid UI/node changes and handle PassWall restarts, crashes, and configuration reloads idempotently. Recover automatically when the selected node becomes healthy.
- LuCI must show the currently selected PassWall node identity (non-secret label/ID only), detected switch time, synchronization state, active egress binding, separate UDP/TCP probe results, and any blocked reason. Never expose node credentials or secrets.
- Acceptance tests must switch between at least two distinct PassWall nodes while generating continuous DNS queries, and verify that subsequent PassWall recursion uses the newly selected node, no stale route remains, no WAN plaintext fallback occurs, and the configured SOCKS5 standby proxy remains isolated.

## Manually configurable LAN SOCKS5 standby recursive-DNS path

There are exactly two foreign recursive-DNS paths in this design: (1) the PassWall path, which automatically follows the currently selected PassWall node, and (2) one optional user-configured LAN SOCKS5 standby path. There is no separate fixed OpenRung recursive-DNS path, no hard-coded SOCKS5 endpoint, and no third recursive path.

- Provide a disabled-by-default standby path in Chinese LuCI. The user can manually set and later change the LAN SOCKS5 IP/hostname and port. Username and password are optional; leave both empty when the proxy does not require authentication. Support LAN-reachable private addresses and loopback. Never hard-code 127.0.0.1:44025.
- The normal path is PassWall using its currently selected node. The configurable SOCKS5 standby path remains idle while PassWall recursion is healthy; activate it only when PassWall is unavailable or fails, and only after the standby path passes its own health checks.
- The standby path performs full iterative recursion from root hints through TLD and authoritative servers. It must not forward queries to a public recursive DNS server.
- Probe TCP and UDP independently. TCP is eligible only after a real end-to-end recursive TCP probe succeeds. UDP is eligible only after SOCKS5 UDP ASSOCIATE and a real end-to-end recursive UDP probe both succeed. A TCP-only SOCKS5 proxy must be reported as TCP-only and never treated as UDP-capable.
- Validate SOCKS5 handshake, authentication, UDP relay address/reachability, DNS response validity, and route isolation before opening the standby path.
- If PassWall fails, use only the configured standby SOCKS5 path over transports that have passed validation. If both fail, fail closed. Never fall back to direct WAN, domestic DoH, system DNS, or an unmarked default route. Valid cache entries may still be served.
- On PassWall node changes, rebind and revalidate the PassWall path using the newly selected node. Keep the configured standby SOCKS5 endpoint unchanged and independently validated; never silently substitute a fixed endpoint.
- Changes to the SOCKS5 endpoint or credentials immediately close the standby gate, securely apply the new settings, re-probe, and reopen only validated transports.
- Store credentials with restrictive permissions and redact them from status output, logs, exports, and all UI/API responses. Never put secrets in command-line arguments or logs.
- LuCI shows enabled state, editable endpoint, masked authentication state, TCP/UDP readiness, UDP ASSOCIATE result, probe latency, last validation time, whether standby is active, activation reason, and exact failure reason using live backend data.
- Provide “测试连接” and explicit save/apply actions. A successful TCP handshake alone must not be reported as successful recursive DNS capability.
- Acceptance tests verify that the standby path remains unused while PassWall is healthy, activates only after PassWall fails, performs genuine iterative recursion over each validated transport, and yields back to PassWall after recovery.


## Mandatory loop-prevention and DNS dependency isolation (release blocker)

This section is a release-blocking requirement. The package must not be described as complete or ready for user testing until the implementation and acceptance tests below pass.

### Non-negotiable routing invariants
- The only client-facing resolver listener owned by this package is 127.0.0.1:5703 over UDP and TCP. Knot Resolver must never forward a query to itself, to 127.0.0.1:5703, or to any address/port that routes back into this listener.
- PassWall's domestic and foreign DNS target must both point to 127.0.0.1:5703 as explicitly requested, but the resolver's own upstream traffic must be isolated from PassWall's DNS interception/redirect rules. A DNS packet emitted by Knot Resolver must never be captured and sent back to 127.0.0.1:5703.
- Resolver-originated domestic DoH traffic goes directly to the configured HTTPS DoH endpoints and must bypass PassWall proxy redirection. Resolver-originated foreign iterative traffic goes only through the currently validated PassWall selected-node egress, or through the explicitly configured SOCKS5 standby after primary failure. Neither path may be redirected back to the resolver or recursively depend on the DNS listener.
- Bootstrap DNS is a separate, narrowly scoped control-plane path. It resolves only PassWall node endpoint hostnames and configured DoH endpoint hostnames using authenticated encrypted DoH with pinned bootstrap IPs and normal TLS SNI, certificate-chain, and hostname verification. It must not use PassWall, SOCKS5 standby, the resolver listener, system DNS, or plaintext WAN DNS.
- No implicit fallback to dnsmasq, system port 53, public recursive DNS, WAN DNS, or an unmarked default route is permitted for resolver upstream traffic.
- Do not change PassWall node definitions or credentials. Integrate through the supported PassWall DNS target and selected-node/runtime interfaces, and verify actual behavior rather than assuming UCI fields or firewall chains.

### Required loop-prevention implementation
1. Give Knot Resolver upstream sockets a dedicated, stable process identity and packet mark/routing class distinct from PassWall client traffic, SOCKS5 standby traffic, bootstrap DoH, and ordinary LAN clients.
2. Add explicit firewall/nftables or iptables rules (matching the actual OpenWrt/PassWall runtime) that:
   - exempt resolver domestic DoH and bootstrap DoH sockets from PassWall DNS interception;
   - permit foreign recursive sockets only through the validated selected-node egress or the validated SOCKS5 standby;
   - reject any resolver-originated DNS packet whose destination or route would re-enter 127.0.0.1:5703, PassWall's DNS redirect, dnsmasq, or another local DNS proxy;
   - block direct WAN UDP/TCP port 53 from resolver-owned processes;
   - fail closed if marks, policy rules, route tables, or required firewall hooks cannot be installed or verified.
3. Avoid self-dependency during startup. Start and readiness-test the local listener first. Establish encrypted bootstrap independently. Only then allow PassWall endpoint hostname resolution and proxy start. Open recursive egress gates only after actual selected-node path probes pass.
4. Prevent node-change races: close the old PassWall recursive egress gate before changing route bindings; bootstrap the new endpoint independently; bind and probe the newly selected node; then reopen only verified transports. Never retain stale marks/routes or briefly fall back to WAN.
5. Prevent SOCKS5 recursion: the SOCKS5 proxy server address itself must be reached through the explicitly configured LAN route, not through PassWall or Knot Resolver. If the proxy hostname needs bootstrap, resolve it only through the independent encrypted bootstrap channel. SOCKS5 credentials must not appear in logs or telemetry.
6. Detect and reject configuration loops, including a SOCKS5 endpoint that resolves/routes through the resolver itself, a PassWall DNS target other than 127.0.0.1:5703, a proxy endpoint captured by its own proxy rules, and a DoH endpoint routed through the DNS policy it is meant to bootstrap.
7. Keep domestic DoH, foreign iterative recursion, bootstrap DoH, PassWall node transport, and SOCKS5 standby in distinct routing classes. Record intended path and actual egress for diagnostics without recording secrets.

### Mandatory loop acceptance tests
- Query a domestic domain while capturing packets and prove the resolver's DoH request exits directly over HTTPS and is not redirected into PassWall or the local DNS listener.
- Query a foreign domain and prove iterative DNS packets use the currently selected PassWall node; verify no resolver-generated DNS packet returns to 127.0.0.1:5703 or the PassWall DNS redirect.
- Force PassWall failure and prove the configured SOCKS5 standby is used only after its own TCP/UDP validation; verify its server connection does not recurse through PassWall or Knot Resolver.
- Restore PassWall and prove traffic returns to the selected PassWall node without stale routes or simultaneous unintended paths.
- Change PassWall nodes while generating continuous queries and prove old egress is closed before new egress opens, with no loop, stale route, or WAN plaintext fallback.
- Deliberately configure a looped SOCKS5 endpoint or invalid DNS target and prove the service rejects it and reports the exact reason.
- Verify resolver-owned direct WAN UDP/TCP port 53 is blocked, including service restart, firewall reload, PassWall restart, and network interface flap cases.
- Run packet-capture-backed tests for both UDP and TCP DNS and for IPv4/IPv6 where supported. A UI status alone is not evidence of loop prevention.

### Release gate
Do not mark the feature complete, publish a production-ready IPK, or claim loop prevention works until the above invariants are implemented and packet-capture-backed tests pass on OpenWrt 24.10.8 x86_64 with the supported PassWall runtime. If any required isolation hook cannot be verified, keep the affected egress closed and report degraded/blocked status.

## Telemetry implementation detail

- Build the official Knot Resolver 5.7.9 package with its optional `dnstap` module enabled.
- Run the OpenWrt `dnstap` collector before `kresd`; the resolver must not start if the collector socket is unavailable.
- Capture both `CLIENT_QUERY` and `CLIENT_RESPONSE` events with wire messages enabled. Decode events to JSON using the official dnstap collector and retain a bounded ring buffer (default 2,000 events).
- The LuCI query page must display the actual query and response messages from the collector. Empty capture state is displayed as “暂无真实 DNS 查询事件”.
- The collector and ring buffer are supervised by procd. The collector socket, event file, and process state are reported from live runtime state.
- A successful standalone SOCKS5 UDP probe is not equivalent to enabling the standby recursive egress path. The UI must keep these states separate.

## Current implementation boundary

- The optional SOCKS5 standby UI and genuine UDP ASSOCIATE + recursive DNS probe are implemented as a manual diagnostic.
- PassWall's current global node marker and runtime global SOCKS listener are read without sourcing its runtime cache; the dashboard can probe the current listener and refuses to report success if the configured and active node IDs differ or change during the probe.
- Automatic routing of Knot Resolver iterative traffic through the selected PassWall node, failover gate orchestration, domestic DoH transport, domain classification, rule maintenance, cache operations, and device-level leak acceptance remain separate required implementation work. Do not represent these as complete until their runtime paths are implemented and tested.
