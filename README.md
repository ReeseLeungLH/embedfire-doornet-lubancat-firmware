# DoorNet1 OpenWrt Builder

EmbedFire DoorNet1（RK3328）OpenWrt 固件构建工程。基于官方 OpenWrt **v25.12.5**（内核 6.12.94），
以补丁 + 脚本 + 配置的方式保存全部 Device 移植、U-Boot 适配、波特率修改和 rootfs 增强，
力求可在干净源码/Docker 环境中一键复现。

> 安全说明：本仓库**不含任何凭据**。设备 root 口令、内部代理地址、WSL 用户名、本机绝对路径
> 均以占位符或环境变量表示；实际使用时请通过环境变量注入。

## 设备事实速览
- 芯片：Rockchip RK3328，四核 Cortex-A53 1.3GHz，1GB DDR4
- **无板载 eMMC，整盘系统跑在 SD 卡上**
- 网口：靠近 USB 的为 WAN（eth0，原生 GMAC）；相邻为 LAN（eth1，USB RTL8153 0bda:8153）
- WiFi：USB RTL8811CU/8821CU（0bda:c811），驱动 rtw88_8821cu 已内置
- 调试串口：UART2/ttyS2，3.3V TTL，**官方未引出接口**（需飞线 GPIO2_A0=TX / A1=RX）
- 控制台波特率：原厂 1500000，本工程固件统一改为 **115200**
- 默认管理 IP：**192.168.1.1**，root 口令见交付说明（不在本仓库记录）

## 目录结构
- `Dockerfile` — Ubuntu 24.04 编译容器（安装 OpenWrt 构建依赖 + debugfs/mtools）
- `scripts/build.sh` — 一键编译：clone → patch → repack U-Boot → config → make
- `scripts/repack-uboot-tarball.sh` — 向 U-Boot 源码包注入 doornet1 defconfig/DTS
- `scripts/inject-rootfs.sh` — 向已编译 rootfs 注入 WiFi/风扇/统计/urngd/权限修复
- `patches/` — 源码补丁（设备定义、U-Boot、网络、LED、内核 norelocatable）
- `files/` — DTS、bootscript、U-Boot 配置、rootfs 脚本
- `config/config.seed` — OpenWrt .config 片段
- `docs/` — BUILD.md（编译）、FLASH.md（刷写）、TROUBLESHOOTING.md（排障）、PROJECT_HISTORY.md（过程记录）
- `.gitignore` — 忽略构建产物和下载缓存

## 快速开始
```sh
docker build -t doornet1-builder .
docker run --rm -it -v $PWD/build:/builder/build -e JOBS=$(nproc) doornet1-builder
```
产物在 `build/openwrt/bin/targets/rockchip/armv8/`。详细步骤见 [docs/BUILD.md](docs/BUILD.md)。

## 三个关键坑（详见 docs/TROUBLESHOOTING.md）
1. **6.12 内核挂死**：必须关闭 `CONFIG_RELOCATABLE`/`CONFIG_RELR`（补丁 0006）。
2. **开机 ~10 分钟才通网**：RK3328 无硬件熵源，需 urngd 自启（config.seed 已启用）。
3. **WebUI `getFeatures -32000`**：rpcd ucode 脚本权限必须为 0755（注入脚本已处理）。

## 已验证固件（交付在 A 盘，不纳入本仓库）
- `doornet1-R1-full-fastboot.img.gz`（推荐）：6.12.94 + LuCI + 双 LAN + WiFi + 风扇 + 开机统计 + urngd 快速启动。
  SHA256: `c60c1752b67dca7a7537449c85b79f0e42657986ca22c8b076f5fb30da28ed11`
- 刷写方式与验证清单见 [docs/FLASH.md](docs/FLASH.md)。
