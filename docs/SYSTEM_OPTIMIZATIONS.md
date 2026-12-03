# DoorNet1 系统性能优化（可选注入包）

> 作者：sysopt-engineer（t5） · 日期：2026-12-03 · 依据：`docs/CURRENT_SYSTEM.md`（system-analyst, t3）
>
> 范围：只产出代码与文档，**未修改任何设备在线配置**，未触碰 `.github/`、`scripts/build.sh`、
> `scripts/package-firmware.sh` 或 `qa/`。所有内容不含口令、私钥、代理地址或内部网段。

## 1. 现状摘要与设计原则

| 维度 | 实测现状（t3） | 本优化包的处理 |
| --- | --- | --- |
| 启动 | urngd 已使 crng 从 ~590s 降到 ~10s；风扇/统计脚本由 rc.local 拉起，crontab 空 | 保留 urngd；提供只读启动项审计，列出可评估项（packet_steering/sysntpd/cron/led），**不直接禁用** |
| 网络 | 无 WAN，br-lan 桥接 eth0+eth1+WiFi；仅 eth1 链路 UP；内存 ~984MB，占用 ~5% | sysctl 采用保守 LAN/AP 参数，缩小 conntrack、调 TCP keepalive、忽略 ICMP 广播噪声 |
| 日志 | logd -S 64（64KB 内存环），掉电即失 | 用 OpenWrt 原生 `log_file` + `log_size` 落盘/轮转，无需新增软件包；可选 uci-defaults 首启注入 |
| 存储 | SD 卡整盘运行，根 FS 1.9G 仅用 2%；风扇每 30s 写日志 | sysctl 合并 5s 写回窗口，避免 1s 级频繁 flush；日志落在独立 FAT32 诊断分区 `/mnt/diag`，限制 256KiB |
| 安全（O1） | SSH root 口令登录、开放 WiFi、uhttpd 未强制 HTTPS | **不在本包内改动**：需用户决策与应急回退，O1 仅列为后续事项 |
| 可观测（O2） | 无 collectd/statistics | 建议由插件团队评估 apk 安装，本包只提供只读状态脚本 |
| WiFi（O3）/镜像精简（O5） | 单射频 5G ch36；大量未用 mt76/rtw89 驱动 | 需现场/云端回归，不在本包静默改动 |

原则：**默认不激活**。注入包是可选增强，任何版本的现有固件都保持原样；操作者必须显式选择注入并验证。

## 2. 文件清单

| 路径 | 目标位置 | 作用 |
| --- | --- | --- |
| `scripts/optimizations/inject-optimizations.sh` | host only | 用 debugfs 把下列文件写入 rootfs ext4 镜像；不碰 bootchain/内核 |
| `scripts/optimizations/sysctl.d/90-doornet1-optimized.conf` | `/etc/sysctl.d/90-doornet1-optimized.conf` | 网络 + SD 写回 sysctl；由原生 `/etc/init.d/sysctl`（START=11）加载 |
| `scripts/optimizations/etc/uci-defaults/90-doornet1-logging` | `/etc/uci-defaults/90-doornet1-logging` | 首启幂等写入日志 UCI 默认值（只在未设置时写） |
| `scripts/optimizations/usr/bin/doornet1-boot-audit` | `/usr/bin/doornet1-boot-audit` | 只读列出 rc.d 服务与可评估项 |
| `scripts/optimizations/usr/bin/doornet1-opt-status` | `/usr/bin/doornet1-opt-status` | 只读打印 sysctl/日志/磁盘/熵状态 |
| `scripts/optimizations/usr/bin/doornet1-logrotate` | `/usr/bin/doornet1-logrotate` | 手工轮转非 logread 管理的日志；系统主日志优先用原生轮转 |

## 3. 注入方法（离线，由构建/打包团队执行）

> 下面是**给 cloud 团队**的接口说明；t5 自身未修改其脚本。必须在提取到**精确分区扇区数**的 p2 ext4 镜像上操作，
> 否则可能读到 p3 并触发 e2fsck inode 错误（历史教训见 `docs/BUILD.md`）。

```sh
# 1) 从整卡镜像提取 p2（示例：起始扇区 196608，count 用实际 p2 扇区数）
dd if=firmware.img of=p2.img bs=512 skip=196608 count=<p2_sectors> status=none

# 2) 先执行既有 inject-rootfs.sh（cloud 团队维护），再执行本可选注入
URNGB_BIN=path/to/urngd ./scripts/inject-rootfs.sh p2.img
./scripts/optimizations/inject-optimizations.sh p2.img

# 3) 校验/修复后按相同偏移写回
e2fsck -fy p2.img
dd if=p2.img of=firmware.img bs=512 seek=196608 conv=notrunc status=none
```

注入脚本只执行 `mkdir/write/sif/rm`：sysctl conf 0644，其余可执行脚本 0755。
不写 `/etc/rc.local`、不建 rc.d 链接、不改 UCI 现有配置（uci-defaults 仅在首启且键未设置时生效）。

### 3.1 设备端启用步骤（需人工确认，t5 不代为执行）

1. **先验证 diag 挂载**：`mount | grep /mnt/diag`。若没有，不要启用日志落盘；sysctl 部分仍可单独使用。
2. 首启后 uci-defaults 会写入 `system.@system[0].log_file=/mnt/diag/system.log`、`log_size=256`（KiB）、`log_buffer_size=64`（KB）。
   原生 `/etc/init.d/log` 在文件超过阈值时将其改名为 `system.log.old` 并新建文件（单代轮转，由 logread 源码确认）。
3. 若首启未生效，可手工执行：
   ```sh
   uci set system.@system[0].log_buffer_size=64
   uci set system.@system[0].log_file=/mnt/diag/system.log
   uci set system.@system[0].log_size=256
   uci commit system
   /etc/init.d/log restart
   ```
4. sysctl 在下次启动由原生 init 自动加载；立即生效可执行 `/etc/init.d/sysctl restart`。
5. 启动项精简只做**审计**：运行 `doornet1-boot-audit`，人工确认后由操作者决定是否 `/etc/init.d/<svc> disable`。
   **禁止禁用** urngd（启动快启依赖）、sysctl、log、network/firewall/dropbear/dnsmasq/wpad/odhcpd、uhttpd/rpcd。

## 4. 验证与回退

| 验证项 | 命令 | 预期 |
| --- | --- | --- |
| 注入文件落位 | `debugfs -R 'ls -l /etc/sysctl.d' p2.img` 等 | 文件存在，conf 0644、脚本 0755 |
| sysctl 生效 | `doornet1-opt-status` | dirty_writeback=500、swappiness=0、conntrack_max=16384 等 |
| 日志落盘 | `ls -lh /mnt/diag/system.log` | 文件存在且增长；超过 256KiB 后出现 `.old` |
| 启动审计 | `doornet1-boot-audit` | 列出服务并标注 KEEP/OPTIONAL，无配置变更 |
| 网络回归 | ping/ssh/双 LAN 与 WiFi AP 仍可用 | 与注入前一致 |
| 温度/风扇 | `logread -e doornet1` 或 `/tmp/doornet1-fan.log` | 温控仍工作 |

**回退**：
- 设备端：删除注入文件（`rm -f` 对应路径），若启用了日志 UCI，则 `uci -q delete system.@system[0].log_file` 等后 `uci commit system; /etc/init.d/log restart`；sysctl 改回 `/etc/init.d/sysctl restart`。
- 镜像端：本包从不修改既有文件，仅新增 5 个文件；从备份 p2 重新执行注入流程即可完全回退。

## 5. 未纳入本包的事项与理由

| 优化点 | 状态 | 理由 |
| --- | --- | --- |
| O1 安全加固（SSH 密钥/WPA/HTTPS） | 待用户决策 | 有把自己锁在门外的风险，必须保留 TTL/本地回退；不在无人值守 t5 中静默改动 |
| O2 collectd + luci-app-statistics | 交插件/云团队 | 在线安装必须用 `apk add`（t3 §8），且涉及构建配置，超出 t5 写范围 |
| O3 WiFi 频段/WPA | 待现场确认 | 单射频 2.4G/5G 二选一，需实测覆盖 |
| O5 驱动裁剪（mt76/rtw89） | 交云团队 | 需回归 WiFi/LAN，属构建配置范围 |
| O6 只读根/overlayfs | 中长期 | 需改分区/启动流程，风险中 |

> 本包仅提供**保守、可回退、可验证**的启动/网络/存储/日志优化；所有需要用户决策或云端构建配合的项目均以建议形式列在上述文档中，未被静默实施。
