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
