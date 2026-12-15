# luci-app-knot-resolver build notes

This directory contains the standalone Chinese LuCI frontend package for Knot Resolver.

Target build: OpenWrt 24.10.8 x86_64 SDK.

The package depends on `luci-base` and the OpenWrt `knot-resolver` package. Build and package installation do not by themselves prove runtime DNS policy, proxy isolation, SOCKS5 UDP, or leak-prevention acceptance; those require device-side tests described in the repository-level `SPEC.md`.
