# Knot Resolver for OpenWrt

面向 OpenWrt 24.10.8 x86_64 的独立中文 Knot Resolver 插件。

## 设计目标（以 SPEC.md 为准）

- 本地监听固定为 `127.0.0.1:5703`，同时提供 UDP 与 TCP；不占用系统 DNS 53 端口。
- 国内域名仅通过经过 TLS 证书与主机名校验的 DoH 直连解析；所有 DoH 端点失败时 fail-closed，不回退明文 DNS。
- 国外域名执行 Root Hints → TLD → 权威服务器的完整迭代递归，不转发到公共递归 DNS。
- 国外递归首选 PassWall 当前选中节点；仅在主线路不可用时，才启用用户在 LuCI 中自行配置的 LAN SOCKS5 备用线路。
- SOCKS5 的 UDP 能力必须通过 UDP ASSOCIATE 和真实端到端递归验证。TCP 与 UDP 分开判定，不能用 TCP 握手冒充 UDP 可用。
- PassWall DNS 目标按规格统一指向 `127.0.0.1:5703`；节点启动所需的 bootstrap DoH 与递归数据面隔离，防止 DNS 依赖环。
- 关闭 DNSSEC 验证，但保留完整迭代递归。
- 所有查询记录、答案、缓存统计、线路状态和规则状态必须来自真实后端数据；禁止模拟数据。

## 安全边界

- 不修改 dnsmasq、DHCP、系统 53 端口或无关防火墙行为。
- 不修改 PassWall 节点定义、节点凭据或用户选中节点。
- 不允许国外递归流量回落到 WAN 明文 DNS、系统 DNS 或未验证的默认路由。
- 规则更新采用暂存、校验、原子切换和 last-known-good 回滚。
- 线路、路由标记或防火墙隔离无法验证时保持对应出口关闭，并报告阻塞原因。

## 构建与验收

GitHub Actions 构建 OpenWrt 24.10.8 x86_64 IPK。编译成功仅证明软件包可构建，不代表代理递归、DoH、UDP、节点切换、防回环、防泄漏或真实监控已通过设备验收。

完整产品约束、启动状态机和 release gate 见 [SPEC.md](SPEC.md)。

## 国内 DoH 与域名分类

- 国内 DoH 使用阿里 DNS（`dns.alidns.com`）与 DNSPod（`doh.pub`）两个 HTTPS 端点；DoH 代理使用系统 CA bundle，HTTPS URL 的主机名用于 SNI/证书校验。阿里端点使用固定 bootstrap IP；DNSPod 端点通过阿里 DNS的 HTTPS JSON API 动态获取 A 记录后写入 hosts，实际 HTTPS 连接仍使用 doh.pub 主机名进行 TLS 校验。Knot Resolver 根据上游 RTT 选择两个本地 DoH 端点，不保证固定的主备优先顺序。
- Knot Resolver 5.7 的上游策略层没有 RFC 8484 DoH 客户端接口，因此软件包使用独立的 `https-dns-proxy` 进程作为 DoH 传输适配层，Knot Resolver 只向其 loopback DNS 端口转发国内分类查询。
- 默认分类数据源为 Loyalsoldier/v2ray-rules-dat 的 `direct-list.txt` 与 `proxy-list.txt`。来源 URL 可在 LuCI 中查看/配置；下载仅允许该项目的 raw.githubusercontent.com 与 jsdelivr 镜像地址。
- 分类采用最长匹配后缀优先；`full:` 条目作为精确域名规则并优先于后缀规则。上游列表存在重叠时，最具体规则决定分类；相同优先级域名同时出现在国内和国外集合时，该域名 fail-closed，并在规则状态中计入冲突项。
- 无规则命中的域名 fail-closed。当前上游的 `regexp:` 条目暂不执行，数量会显示在 LuCI 状态中；仅匹配这些正则的域名会作为未知域名阻断，不会被错误地送往任一出口。Knot Resolver 5.7 的 policy 模块按原始客户端请求分类，跟随 CNAME 的内部子查询不会重新执行分类。规则更新经 HTTPS/DoH 引导下载、格式与数量校验、冲突统计、SHA-256 记录及原子切换；运行时重载失败则回滚 last-known-good。
- 本规则源是第三方社区维护列表，适合按网络策略分流，不是对域名物理归属或实际服务器所在地的证明。用户可在 LuCI 中调整可信来源 URL（目前受允许的来源主机范围约束）。

