# 编译指南

## 目标
基于官方 OpenWrt **v25.12.5**（内核 6.12.94）编译 DoorNet1（EmbedFire，RK3328）固件。
关键改动以补丁/脚本形式保存在本仓库，可在干净源码上复现。

## 方式一：Docker（推荐）
```sh
# 1. 构建镜像
docker build -t doornet1-builder .

# 2. 一键编译（build 目录挂载出来，保留下载缓存和工具链，便于增量编译）
docker run --rm -it -v $PWD/build:/builder/build -e JOBS=$(nproc) doornet1-builder

# 若拉 GitHub 需要代理：
docker run --rm -it -v $PWD/build:/builder/build -e JOBS=$(nproc) \
  -e PROXY=http://<your-proxy>:<port> doornet1-builder
```
产物：`build/openwrt/bin/targets/rockchip/armv8/*doornet1*img.gz`。

容器内 `scripts/build.sh` 自动完成：clone v25.12.5 → 应用补丁 → 注入 DTS/bootscript →
repack U-Boot tarball（加入 doornet1 defconfig、115200 波特率）→ 生成 .config → 编译。

## 方式二：本机（Ubuntu 24.04）
按 `Dockerfile` 中 apt-get 列表安装依赖，然后：
```sh
export JOBS=$(nproc)
# 可选：export PROXY=http://<your-proxy>:<port>
./scripts/build.sh
```

## 关键补丁说明
| 文件 | 作用 |
| --- | --- |
| `patches/0001-doornet1-device.patch` | armv8.mk 增加 `Device/embedfire_doornet1`（RK3328、RTL8152、专用 bootscript） |
| `patches/0002-doornet1-uboot-makefile.patch` | 增加 `U-Boot/doornet1-rk3328` 目标 |
| `patches/0004-doornet1-network.patch` | 02_network：doornet1 LAN/WAN 与 MAC（eth1 LAN / eth0 WAN） |
| `patches/0005-doornet1-leds.patch` | 01_leds：doornet1 LED 映射 |
| `patches/0006-norelocatable-kernel.patch` | **关键**：关闭 `CONFIG_RELOCATABLE`/`CONFIG_RELR`，使 6.12 内核能在本板启动 |
| `files/rk3328-doornet1.dts` | 内核 DTS：115200 控制台，删除 6.12 不存在的 dmc/dfi 节点 |
| `files/uboot/*` | U-Boot doornet1 defconfig/DTS、替换用 uboot-rockchip Makefile（PKG_HASH=skip） |
| `patches/doornet1.bootscript` | 启动脚本，console=ttyS2,115200 |
| `config/config.seed` | 配置片段（ext4、4G rootfs、LuCI、RTL8152、urngd） |

### 为什么必须关闭 CONFIG_RELOCATABLE
RK3328（Cortex-A53，ARMv8.0）上，6.12 的可重定位内核（含 RELR 重定位）在 `bootm`
跳入后极早期挂死（无控制台、不进用户空间）。关闭 `CONFIG_RELOCATABLE` 与 `CONFIG_RELR`
后（R1 / "norelocatable" 内核）实测正常启动。build.sh 在 `make olddefconfig` 后写入这两项。

## 后期处理：注入增强功能
编译产出是基础固件。要注入「WiFi 默认开启 / PWM 风扇温控 / 开机统计 / WebUI 权限修复 /
urngd 自启」到 rootfs：
```sh
# 1) 从整卡镜像提取 p2（起始扇区 196608）
dd if=firmware.img of=p2.img bs=512 skip=196608 count=<p2_sectors> status=none

# 2) 注入（urngd 未编进镜像时用 URNGB_BIN 指定预编译二进制）
URNGB_BIN=path/to/urngd ./scripts/inject-rootfs.sh p2.img

# 3) 写回
dd if=p2.img of=firmware.img bs=512 seek=196608 conv=notrunc status=none
```
注意：提取/写回 p2 必须按**精确分区扇区数**，否则读到 p3（FAT32 诊断分区），
e2fsck 会报 inode 7 i_size 错误。

## 已知问题与解法
- **开机约 10 分钟才通网**：RK3328 无硬件熵源，6.12 的 rockchip-rng 驱动不支持
  cryptov1-rng。解法：编译并自启 urngd（config.seed 已启用 `CONFIG_PACKAGE_urngd`，
  `files/etc/init.d/urngd` START=00）。实测 `crng init done` 从 590s 降到 ~10s。
- **WebUI 报 `luci/getFeatures -32000`**：`/usr/share/rpcd/ucode/luci` 权限 0777 时
  rpcd 拒绝加载。注入脚本已改为 0755，ACL json 改为 0644。
- **串口无输出**：原厂控制台 1500000，本仓库固件全改为 115200（U-Boot defconfig +
  bootscript + DTS stdout-path 三处）；板载 TTL 未引出，需飞线 GPIO2_A0(TX)/A1(RX)。
