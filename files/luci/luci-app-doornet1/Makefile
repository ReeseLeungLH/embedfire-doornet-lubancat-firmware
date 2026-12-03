# SPDX-License-Identifier: Apache-2.0
# Copyright (C) 2026 DoorNet1 OpenWrt Builder contributors
#
# Standalone LuCI application for DoorNet1 (RK3328): status overview and
# whitelisted quick actions. No passwords, proxies or device credentials
# are stored by this package.

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-doornet1
PKG_VERSION:=1.0
PKG_RELEASE:=1

LUCI_TITLE:=DoorNet1 Status and Quick Actions
LUCI_DESCRIPTION:=Show DoorNet1 temperature, PWM fan, boot statistics and WiFi state; run a fixed set of safe quick actions.
LUCI_DEPENDS:=+luci-base +rpcd-mod-ucode
LUCI_PKGARCH:=all

PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=DoorNet1 OpenWrt Builder contributors

include ../../luci.mk

# call BuildPackage - OpenWrt buildroot signature