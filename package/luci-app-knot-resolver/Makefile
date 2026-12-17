include $(TOPDIR)/rules.mk

LUCI_TITLE:=Knot Resolver 中文管理界面
LUCI_DEPENDS:=+luci-base +knot-resolver +dnstap +nftables +rpcd +knot-dig +luasocket +https-dns-proxy +curl +ca-bundle +socat
LUCI_PKGARCH:=all
PKG_VERSION:=0.1.0
PKG_RELEASE:=1



include $(TOPDIR)/feeds/luci/luci.mk

define Package/luci-app-knot-resolver/postinst
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] || {
	[ -x /etc/init.d/kresd ] && {
		/etc/init.d/kresd stop >/dev/null 2>&1 || true
		/etc/init.d/kresd disable >/dev/null 2>&1 || true
	}
	/etc/init.d/knot-resolver enable >/dev/null 2>&1 || true
	/etc/init.d/knot-resolver start >/dev/null 2>&1 || true
}
exit 0
endef

define Package/luci-app-knot-resolver/postinst
#!/bin/sh
root="${IPKG_INSTROOT}"
[ -n "$root" ] || root=""
chmod 0755 "$root/usr/libexec/knot-resolver/domain-rules-update" "$root/usr/libexec/knot-resolver/domain-rules-cron" "$root/usr/libexec/knot-resolver/bootstrap-doh-host" "$root/etc/uci-defaults/98-knot-resolver-domain-rules" 2>/dev/null || true
[ -n "${IPKG_INSTROOT}" ] || {
	[ -x /etc/init.d/kresd ] && {
		/etc/init.d/kresd stop >/dev/null 2>&1 || true
		/etc/init.d/kresd disable >/dev/null 2>&1 || true
	}
	/etc/init.d/knot-resolver enable >/dev/null 2>&1 || true
	/etc/init.d/knot-resolver start >/dev/null 2>&1 || true
}
exit 0
endef

# call BuildPackage - OpenWrt buildroot signature
