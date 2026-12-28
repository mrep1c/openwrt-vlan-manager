include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-vlan-manager
PKG_VERSION:=1.0.1
PKG_RELEASE:=1
PKG_LICENSE:=MIT

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-vlan-manager
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=OpenWrt VLAN Manager
  DEPENDS:=+rpcd +jsonfilter +firewall4 +ip-bridge
  PKGARCH:=all
endef

define Build/Compile
endef

define Package/luci-app-vlan-manager/install
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/usr/libexec/rpcd $(1)/usr/share/vlan-manager
	$(INSTALL_DATA) ./root/usr/share/vlan-manager/connections.sh $(1)/usr/share/vlan-manager/
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view
	$(INSTALL_BIN) ./root/usr/sbin/vlan-manager $(1)/usr/sbin/
	$(INSTALL_BIN) ./root/usr/libexec/rpcd/vlan-manager $(1)/usr/libexec/rpcd/
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-vlan-manager.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-vlan-manager.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DATA) ./root/www/luci-static/resources/view/vlan-manager.js $(1)/www/luci-static/resources/view/
endef

define Package/luci-app-vlan-manager/postinst
#!/bin/sh
[ -n "$$IPKG_INSTROOT" ] || {
	rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*
	/etc/init.d/rpcd reload || true
}
exit 0
endef

$(eval $(call BuildPackage,luci-app-vlan-manager))
