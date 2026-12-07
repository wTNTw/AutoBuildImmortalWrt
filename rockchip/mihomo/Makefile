include $(TOPDIR)/rules.mk

PKG_NAME:=mihomo
PKG_VERSION:=$(shell cat $(CURDIR)/version)
PKG_RELEASE:=1
PKG_LICENSE:=GPL-3.0-or-later

include $(INCLUDE_DIR)/package.mk

define Package/mihomo
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Mihomo official stable Linux binary
  URL:=https://github.com/MetaCubeX/mihomo
  DEPENDS:=+ca-bundle +ip-full +kmod-inet-diag +kmod-tun
  CONFLICTS:=mihomo-alpha mihomo-meta
  ALTERNATIVES:=300:/usr/bin/mihomo:/usr/libexec/mihomo
endef

define Build/Compile
endef

define Package/mihomo/install
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_BIN) $(CURDIR)/mihomo $(1)/usr/libexec/mihomo
endef

$(eval $(call BuildPackage,mihomo))
