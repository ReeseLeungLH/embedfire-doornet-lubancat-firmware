# DoorNet1 当前系统现状与优化需求分析

> 采集日期：2026-12-03（Asia/Shanghai）
> 采集方式：通过 SSH 只读登录设备（口令仅经环境变量传递，不落盘、不写入本文档），全部命令为只读查询，未修改任何设备配置。
> 脱敏声明：本文档不含任何口令、私钥、代理地址或内部测试网段地址；管理 IP 仅保留设备默认地址 `192.168.1.1`；MAC 地址已部分遮蔽。
> 数据来源：现场设备实时采集（主要） + 构建仓库历史记录（标注处）。

---

## 1. 系统概览（System Overview）

| 项 | 值 |
| --- | --- |
| 设备型号 | EmbedFire DoorNet1（Rockchip RK3328，四核 Cortex-A53，aarch64） |
| 发行版 | OpenWrt `25.12.5`，revision `r33051-f5dae5ece4` |
| 内核 | `6.12.94`（ SMP Wed Dec 2 11:59:55 CST 2026，aarch64-openwrt-linux-musl-gcc 14.3.0） |
| 目标架构 | `rockchip/armv8`，`aarch64_generic` |
| 主机名 | `DoorNet1` |
| 包管理器 | **apk**（25.12 起默认；`opkg` 命令存在但软件源缓存为空，不可用——见 §8 注意） |
| 已装包数 | 250 |
| 管理 IP | `192.168.1.1/24`（br-lan，静态） |
| 默认网关/WAN | **无**（当前为纯双 LAN 配置，无 WAN 接口） |
| 控制台 | 原厂 1500000（UART2 未引出板载接口） |

---

## 2. CPU / 内存 / 存储

### 2.1 CPU
- 4 × ARMv8 核心（RK3328 四核 A53），Features: `fp asimd evtstrm aes pmull sha1 sha2 crc32 cpuid`。
- 采集时负载极低：`load average: 0.03, 0.05, 0.01`（up 4 min 时）。

### 2.2 内存
| 项 | 值 |
| --- | --- |
| MemTotal | 1008072 kB（≈ 984 MB） |
| MemFree | ≈ 920 MB |
| MemAvailable | ≈ 907–911 MB |
| Swap | 无 |
| 结论 | 内存极为充裕（占用约 5%），足以承载监控/日志/Web 类插件 |

### 2.3 存储（SD 卡整盘运行，无板载 eMMC）
| 设备 | 大小 | 用途 |
| --- | --- | --- |
| `mmcblk1` | 15558144 扇区（≈ 7.4 GiB） | 整盘 |
| `mmcblk1p1` | 32768 扇区（16 MB，实际 boot 分区 32M 对齐） | boot.scr + kernel.img |
| `mmcblk1p2` | 2097152 扇区（1 GiB 表项，实际 2G ext4 根文件系统） | `/dev/root` |
| `mmcblk1p3` | 262144 扇区（128 MB） | `/mnt/diag`（FAT32 诊断区） |

`df -h`：
- `/dev/root`：1.9G，用 40.5M（2%），剩 1.8G —— 根文件系统几乎是空的。
- `tmpfs /tmp`：492.2M；`/dev`：512K。
- `/dev/mmcblk1p3`：252M 挂在 `/mnt/diag`。

> fstab 中三个挂载项的 `enabled` 均为 `0`（p3 当前由内核自动挂载或手工挂载，未走 fstab）。

---

## 3. 已安装软件包（apk，共 250 个）

按功能归类（完整列表见采集原始输出）：

- **基础系统**：base-files, busybox, procd, procd-ujail, procd-seccomp, ubox, ubus, ubusd, uci, logd, getrandom, urandom-seed, fstools, block-mount, partx-utils, mtd, uboot-envtools, e2fsprocs/e2fsprogs, mkf2fs, zlib, ca-bundle。
- **网络核心**：netifd, firewall4, nftables-json, dnsmasq-full, odhcpd/odhcpd-ipv6only, odhcp6c, ppp/ppp-mod-pppoe, resolveip, cgi-io。
- **SSH/Web**：dropbear, uhttpd, uhttpd-mod-ubus。
- **WiFi（hostapd/wpa_supplicant）**：wpad-basic, hostapd-common, iw, iwinfo, wifi-scripts, wireless-regdb, mac80211 相关 kmod。
- **WiFi 驱动（大量，多数未使用）**：rtw88 系列（rtw88-8821cu 等）、rtw89 系列、mt76/mt7603/mt7915e/mt7921u 等——对应多个固件包（rtl8821ce/rtl8822be/rtl8851be 等）。**实际在用的仅 rtw88-8821cu（USB WiFi）**。
- **USB/网卡**：kmod-usb2/3/xhci/ehci, kmod-usb-net-rtl8152（LAN2 eth1）, kmod-r8169, kmod-phy-realtek, usbutils, usbids, r8152-firmware。
- **LuCI（基础）**：luci, luci-base, luci-light, luci-compat, luci-mod-* （admin-full/dashboard/network/status/system）, luci-app-firewall, luci-app-package-manager, luci-theme-bootstrap, luci-lua-runtime, luci-lib-* 等。
- **ubus/rpcd**：rpcd, rpcd-mod-file, rpcd-mod-iwinfo, rpcd-mod-luci, rpcd-mod-rrdns, rpcd-mod-ucode。
- **加密/语言**：openssl（多项 CONFIG_OPENSSL_* 已启用）、mbedtls（apk-mbedtls, libmbedtls21）、lua, ucode 及 ucode-mod-*。

**结论**：这是一个"较完整官方固件 + 少量定制"的包集合；SSD/内存余量大，但有明显的**精简空间**（见 §6 优化点 O5）。

---

## 4. /etc/config 现状

| 文件 | 关键内容摘要 |
| --- | --- |
| `network` | loopback + `br-lan`（桥接 `eth0`+`eth1`）+ `lan` 静态 `192.168.1.1`；**无 wan/wan6**；`ula_prefix=fd00::/48`。 |
| `wireless` | `radio0` = mac80211，USB 路径 `platform/ff5c0000.usb/usb3/3-1/3-1:1.0`，`band=5g, channel=36, htmode=VHT80`；`default_radio0` = AP，SSID `OpenWrt`，`encryption=none`，`disabled=0`（已启用）。 |
| `dhcp` | dnsmasq-full：DNS 缓存 1000，权威模式；LAN DHCP `start=100, limit=150, leasetime=12h`，DHCPv4/DHCPv6 + RA 均开；`wan` 段 `ignore=1`。 |
| `firewall` | 默认 `input REJECT / output ACCEPT / forward REJECT`；lan zone 全 ACCEPT；wan zone 输入 REJECT、伪装；允许 DHCP/ping/ICMPv6/IPSec 等入站规则（**标准官方模板**）。 |
| `dropbear` | 端口 22，`PasswordAuth=on`、`RootPasswordAuth=on`（**口令登录开启，见 §6 安全优化 O1**）。 |
| `system` | hostname `DoorNet1`，zonename `UTC`，`conloglevel=8`。 |
| `luci` | 主题 `bootstrap-light`，`pollinterval=5`，session 3600s，ccache 开，apply rollback 90s。 |
| `luci_plugins` | 空配置（`config global 'global'`）。 |
| `rpcd` | ubus.sock，timeout 30；root 账户 `read '*' / write '*'`（`$p$root` 为系统占位口令哈希，**非明文**）。 |
| `uhttpd` | HTTP 80 / HTTPS 443，`redirect_https=0`，`cgi_prefix=/cgi-bin`，`ubus_prefix=/ubus`，max_connections=100；证书为默认 `OpenWrt` 自签名（country ZZ）。 |
| `fstab` | 3 个挂载项 `enabled=0`（见 §2.3）。 |
| `ubootenv` | 空。 |

---

## 5. LuCI 现有插件 / WebUI 能力

- **已安装 LuCI 模块（menu.d）**：`luci-base`, `luci-mod-dashboard`, `luci-mod-network`, `luci-mod-status`, `luci-mod-system`, `luci-app-firewall`, `luci-app-package-manager`。
- **主题**：bootstrap / bootstrap-dark / bootstrap-light（当前 bootstrap-light）。
- **rpcd acl.d**：上述模块对应 9 个 ACL JSON + `unauthenticated.json`。
- **LuCI ucode RPC**：`/usr/share/rpcd/ucode/luci`（0755）、acl.d/*.json（0644），权限已修复（历史 -32000 getFeatures 权限坑已规避）；`ubus list` 同时存在 `luci` 与 `luci-rpc` 两个对象，WebUI 正常。
- **无第三方/增值插件**：无 statistics、ttyd、commands、wifischedule、VPN 等。

> 结论：WebUI 仅具备官方"状态/网络/系统/防火墙/软件包"基础功能，缺少监控、远程终端、自动化等增强能力。

---

## 6. WiFi 状态

- **硬件**：USB WiFi（Realtek RTL8811CU，`0bda:c811`），驱动 `rtw88_8821cu` 已加载，固件版本 24.11.0（构建仓库历史记录）。
- **phy**：`phy0`，支持 2.4 GHz（Band 1，ch1–14）与 5 GHz（Band 2，ch36–165），1×1（VHT 最高 390 Mbps 理论，实际 1 流）。
- **当前接口**：`phy0-ap0`，AP 模式，SSID `OpenWrt`，5 GHz ch36 / 80 MHz，txpower 20 dBm，`encryption=none`（**开放网络，无加密**）。
- **桥接**：`phy0-ap0` 已加入 `br-lan`，与 eth0/eth1 同网段。
- **站点数**：0（采集时无客户端连接）。
- **注意**：该 USB 网卡为**单 phy 单射频**，2.4G/5G 只能二选一工作；当前配置仅 5G。若现场 2.4G 覆盖更优，可评估切换（见 §6 优化点 O3）。

---

## 7. 启动项 / 后台脚本 / 定时任务

### 7.1 开机启动链（/etc/rc.d 关键项）
- `S00sysfixtime` → **`S00urngd`（自定义，加固熵源/快速启动）** → `S10boot/system` → `S11fstab/sysctl` → `S12log/rpcd` → `S19dnsmasq/dropbear/firewall/wpad` → `S20network` → `S25packet_steering` → `S35odhcpd` → `S50cron/uhttpd` → `S80ucitrack` → `S94gpio_switch` → `S95done` → `S96led` → `S98sysntpd` → `S99urandom_seed`；`S99zzdiaglog` 为诊断脚本。
- shutdown 链：K10gpio_switch … K90boot/network/umount 等。

### 7.2 自定义脚本（由 `/etc/rc.local` 拉起，均为 0755 可执行）
| 脚本 | 作用 | 当前状态 |
| --- | --- | --- |
| `/usr/bin/rockchip-fan.sh` | 用户态 PWM 温控风扇：pwmchip0 (ff1b0020.pwm)，period=40000ns（25 kHz），阈值 65/60/50/40℃ → duty 100%/70%/50%/20%，30 s 轮询 | 运行中（PID 1645）；`pwm0: period=40000, duty_cycle=8000, enable=0` |
| `/usr/bin/rockchip-stats.sh` | 开机计数 + 累计运行时长，状态写 `/etc/doornet1-stats/` | 运行中（PID 1646）；`boot_count=2`, `total_seconds≈65268`, `base_seconds=65132` |
| `/usr/bin/doornet1-stats` | 查询/展示上述统计（CLI） | 可用 |
| `/sbin/urngd` | 非阻塞熵源守护，解决 RK3328 无硬件 RNG 导致的启动阻塞 | 运行中（PID 337）；`entropy_avail=256`，**crng 初始化提前到约 10 s，冷启约 20 s 可 SSH**（构建仓库实测） |

- **风扇/温度实测**：`thermal_zone0` 当前 ≈ 37 ℃；日志显示 37–45 ℃ 区间 duty 在 0–8000（0–20%）间切换，温控逻辑工作正常。
- **crontab**：空（无定时任务）。

---

## 8.  notable 现状 / 注意事项

1. **仅一条网口链路**：`eth0` = `NO-CARRIER … state DOWN`（原生 GMAC），`eth1` = `UP`（USB RTL8153）。即当前仅 USB 网口实际插线并链路正常；`br-lan` 同时包含二者与 `phy0-ap0`。
2. **无 WAN**：设备定位为"纯 LAN 桥接 + AP"，`dhcp`/`firewall` 中虽有 wan 段，但 `network` 未定义 wan 接口。
3. **安全面偏弱**：SSH root 口令登录开启、WiFi 为开放网络（无 WPA）、uhttpd 未强制 HTTPS、证书为默认自签名。
4. **opkg 不可用**：`opkg list-installed` 为空且软件源缓存缺失；**后续在线安装必须用 `apk add`**。
5. **构建仓库状态**：`doornet1-openwrt-builder` 已推送 GitHub（`build/doornet1` 分支）+ Release tag 发版流程已跑通（见构建仓库 `docs/PROJECT_HISTORY.md`）；当前推荐固件为 R1-full-fastboot（含 WiFi 启用、风扇、统计、权限修复、urngd 快启）。

---

## 9. 高价值 LuCI 插件候选（按 收益 / 风险 排序）

> 排序依据：对"门锁/智能家居网关 + QA-loop"场景的实际价值、与现有资源的匹配度、引入的复杂度与安全风险。均需 captain 与用户确认后再纳入构建。

| 排名 | 候选 | 收益 | 风险/代价 | 说明 |
| --- | --- | --- | --- | --- |
| 1 | **luci-app-statistics（+ collectd）** | ★★★★★ | 低-中（+约 2–3 MB，可只启用 cpu/memory/thermal/interface 插件） | 将 CPU/内存/温度/流量做成 Web 图表，直接呼应本项目"风扇温控 + QA 观测"主线；内存/存储余量充足。 |
| 2 | **luci-app-ttyd（Web 终端）** | ★★★★☆ | 中（须限制仅 LAN 访问并启用认证；否则扩大攻击面） | 免 SSH 即可在浏览器排障，适合现场/云端 QA；与"严格不泄露敏感信息"要求需在配置层加固。 |
| 3 | **luci-app-commands（预置命令面板）** | ★★★☆☆ | 中（只暴露白名单脚本，禁止任意 shell） | 把风扇/统计/重启等做成 Web 按钮，便于用户与 QA 操作；须用受控命令清单避免任意命令执行。 |
| 4 | **luci-app-wifischedule（WiFi 定时开关）** | ★★★☆☆ | 低 | 对门禁/传感类设备可分时段节能、降低开放网络暴露窗口；与现有单射频 WiFi 兼容。 |
| 5 | **luci-app-wireguard（VPN 远程管理）** | ★★★☆☆ | 中-高（密钥管理复杂，需明确安全边界） | 提供加密远程接入替代"开放 WiFi + 口令 SSH"；但引入密钥生命周期管理，须用户确认需求后再定。 |

> 备选（暂不推荐）：`luci-app-sqm`（本设备无 WAN，QoS 价值低）、`luci-app-adblock/banip`（依赖 WAN）、`luci-app-upnp`（无 WAN 且有安全风险）。

---

## 10. 系统优化点（按 收益 / 风险 排序）

| 编号 | 优化点 | 收益 | 风险 | 具体建议 |
| --- | --- | --- | --- | --- |
| **O1** | **安全加固**（最高优先） | ★★★★★ | 中（存在把自己锁在门外的风险，须保留应急回退） | 关闭 SSH root 口令登录改密钥、给 WiFi 配 WPA2-PSK（或改为隐藏/定时）、uhttpd 强制 HTTPS 并换自签证书主题。每步保留 TTL/本地回退路径。 |
| **O2** | **可观测性增强**（配合插件候选 1） | ★★★★☆ | 低 | 部署 collectd + luci-app-statistics，采集温度/CPU/内存/网口流量；为 QA-loop 提供可量化基线。 |
| **O3** | **WiFi 射频/频段策略** | ★★★☆☆ | 低 | 评估现场覆盖，必要时将单射频从 5G ch36 切到 2.4G（穿墙更好）或按 schedule 定时；并结合 O1 加密。 |
| **O4** | **日志持久化与轮转** | ★★★☆☆ | 低 | 当前 `logd -S 64`（64 KB 内存缓冲），掉电即失；可加日志落盘/远程 syslog，便于 QA 追溯启动与温控事件。 |
| **O5** | **镜像精简** | ★★☆☆☆ | 低-中（误删驱动会导致硬件失效，须回归验证） | 裁剪未用 WiFi 驱动（mt76/rtw89 系列及对应固件）——当前仅 rtw88_8821cu 在用；可缩小镜像并减少攻击面，改后必须回归 WiFi/LAN。 |
| **O6** | **根文件系统可靠性** | ★★☆☆☆ | 中（需改分区/启动流程） | 评估 SD 卡掉电损坏风险，考虑只读根 + overlayfs 或定期健康巡检；属中长期项。 |

---

## 11. 待 captain / 用户确认事项

1. 是否采纳 §9 插件候选，采纳哪几个（建议先 1 + 2）。
2. O1 安全加固是否现在执行、以何种方式保留应急回退（口令登录是否关闭、WiFi 是否加密及 SSID/口令策略）。
3. WiFi 频段保持 5G 还是切 2.4G，是否启用定时。
4. O5 镜像精简是否纳入本次云端构建（涉及回归测试范围）。

> 本文档为只读采集与建议，未对设备或仓库做任何配置修改。后续脚本/配置变更由相应任务在各自范围内实施。
