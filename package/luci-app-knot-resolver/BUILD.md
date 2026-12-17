# luci-app-knot-resolver build notes

This directory contains the standalone Chinese LuCI frontend and OpenWrt service integration for the official Knot Resolver engine.

## Official resolver core

- OpenWrt feed: `openwrt/packages`, branch `openwrt-24.10`
- Upstream package: `net/knot-resolver`
- Official Knot Resolver version: **5.7.9**
- Upstream source archive: `https://knot-resolver.nic.cz/release/knot-resolver-5.7.9.tar.xz`
- Upstream source SHA-256: `3627332dbfc308cafad38c8e3fecb3635a283080402455901c5cfbc4bc84eb5e`

The LuCI package depends on the OpenWrt feed's official `knot-resolver` package; it does not fork or replace the resolver engine.

## Target build

OpenWrt 24.10.8 x86_64 SDK.

Package installation and a successful compile do not prove runtime DNS policy, proxy isolation, SOCKS5 UDP, or leak-prevention acceptance. Those require device-side tests described in the repository-level `SPEC.md`.
