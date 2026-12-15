# Knot Resolver for OpenWrt

面向 OpenWrt 24.10.8 x86_64 的 Knot Resolver 独立中文 LuCI 插件。

## 当前目标

- 本地 DNS：127.0.0.1:5703，UDP + TCP。
- 国内域名：加密 DoH，直连 DoH 服务端；DoH 全部失败时不回退明文 DNS。
- 国外域名：从 Root Hints 开始完整迭代递归；PassWall 与 OpenRung 两路独立递归竞速。
- OpenRung SOCKS5：127.0.0.1:44025；UDP 能力必须经过 SOCKS5 UDP ASSOCIATE 和真实递归验证。
- DNSSEC 验证关闭，但保留完整递归。
- LuCI 中文界面必须展示真实查询和真实答案，不允许模拟数据。

## 构建

GitHub Actions 使用 OpenWrt 24.10.8 x86_64 SDK 构建 IPK。构建产物仅代表编译结果；代理 UDP/TCP、递归隔离、无泄漏和真实查询监控仍需设备验收。

详细约束见 [SPEC.md](SPEC.md)。
