# DoorNet1 优化成果 Review（t6）

- 审阅人：opt-reviewer
- 日期：2026-12-03
- 审阅范围：plugin-engineer(t4) 的 LuCI 插件与 sysopt-engineer(t5) 的系统优化包；参考 system-analyst(t3) 的现状报告与仓库既有固件基线。
- 写范围：仅本文件 `qa/opt-review.md`。

## 结论：PASS（可在真实设备部署，但需按“部署前置条件”执行）

t4/t5 产物整体质量良好：边界清晰、默认不激活、无敏感信息泄露、未触碰云端构建/QA 文件，且与现有固件核心功能（urngd 快启、PWM 风扇温控、开机统计、双 LAN/br-lan、rtw88 WiFi、LuCI 权限修复）未见破坏性冲突。所有 shell/JSON/JS 静态语法检查通过，静态敏感信息扫描通过。ota/在线部署仍需用户按文档显式启用并现场回归；“未做真实设备动态验证”作为遗留风险记录，不构成本次拒绝理由。

## 审阅依据

- t3 报告：`docs/CURRENT_SYSTEM.md`（OpenWrt 25.12.5，内核 6.12.94，urngd 快启、风扇/统计脚本、双 LAN + 5G AP 等现状）。
- t4 插件：`files/luci/luci-app-doornet1/` 与 `docs/LUCI_PLUGIN.md`。
- t5 优化包：`scripts/optimizations/` 与 `docs/SYSTEM_OPTIMIZATIONS.md`。
- 固件基线：`files/etc/rc.local`、`files/etc/init.d/urngd`、`files/etc/config/wireless`、`files/usr/bin/rockchip-fan.sh`、`files/usr/bin/rockchip-stats.sh`、`scripts/inject-rootfs.sh`。
- 参考：OpenWrt 源码 `package/base-files/files/etc/init.d/sysctl`、`build_dir/.../rpcd-*/uci.c`（确认 sysctl.d 加载路径与 uci.apply 的 ACL 语义）。

## 一、敏感信息检查：PASS

- 对 t4/t5 新增目录及文档执行敏感模式扫描（私钥 PEM 头、长 base64、内部代理地址、内部测试网段、sshpass/SSHPASS、口令赋值、密钥文件名、密钥存放路径）：无真实敏感值。
- 仅命中的是说明性文字（如 “No passwords, proxies or device credentials”、docs/LUCI_PLUGIN.md 中“不包含密钥文件、口令、代理”），属于安全声明，不是泄露。
- t4/t5 未读取或修改密钥文件与 SSH 配置、代理配置；未触碰 `.github/`、`scripts/build.sh`、`scripts/package-firmware.sh` 与 `qa/`。

## 二、与现有固件功能冲突检查：PASS（有使用前提）

| 既有能力 | 审阅结论 | 依据/注意 |
| --- | --- | --- |
| LuCI 权限（rpcd 0777 坑） | 无冲突；插件 ACL 为最小权限，文档提示权限修复 | `files/luci/.../rpcd/acl.d/luci-app-doornet1.json` 只授予 `luci.doornet1` status/action 与 doornet1 UCI 读写；`docs/LUCI_PLUGIN.md` 明确要求 ucode 脚本非 0777。注意：插件 ucode 脚本不在现有 `scripts/inject-rootfs.sh` 的 chmod 列表内，必须按方法一构建安装（luci.mk）或方法二手工 chmod 0755，否则 rpcd 静默拒绝加载。 |
| urngd（启动快启） | 无冲突 | t5 启动审计把 S00urngd 标为 KEEP，未禁用；t4 只读状态，不碰熵源。 |
| 风扇脚本 | 功能互补，有降级路径 | `fan-auto` 会 pkill 并重启 `/usr/bin/rockchip-fan.sh`，`fan-off` 关闭 pwm enable 并停止脚本；下次开机 rc.local 恢复自动。插件本身不写 rc.local。 |
| 开机统计 | 无冲突 | 插件仅读取 `/etc/doornet1-stats/*` 展示，不修改；t5 未触碰统计脚本。 |
| 双 LAN（br-lan = eth0 + eth1） | 无冲突 | t5 sysctl 按“无 WAN、纯 br-lan”设计，未改网络 UCI；t4 不触碰 network 配置。 |
| rtw88 WiFi | 无冲突，有开关语义注意 | `wifi-on/off` 改 `wireless.default_radio0.disabled` 并 `wifi reload`；后端用 `/tmp/doornet1-wifi.disabled` 作为状态标记（重启后清空，UCI disabled 值仍保留），重启后页面显示可能为 enabled 而实际 UCI 仍 disabled，需现场确认。 |
| 日志 | 无冲突，默认关闭 | t5 uci-defaults 仅在首启且键未设置时写 `log_file=/mnt/diag/system.log`；文档明确要求先验证 `/mnt/diag` 已挂载否则不要启用，未挂载镜像不注入该文件即可。 |

## 三、真实设备安全部署评估：PASS（附条件）

1. **插件安装权限**：推荐随固件构建（luci.mk 会按源码 mode 安装）；手工注入时必须执行 `chmod 0755 /usr/bin/doornet1-action /usr/share/rpcd/ucode/luci.doornet1`、`chmod 0644 /usr/share/rpcd/acl.d/luci-app-doornet1.json` 并 restart rpcd。源码树中 ucode/action 文件的 host mode 为 0600，手工 `cp -p` 会把 0600 带入设备，导致 `rpcd` 拒绝加载（已知 -32000 坑）——这是最需要强调的部署前置条件。
2. **UCI 应用 ACL**：`status.js` 的 `applyChanges` 调用 `uci.changes` + `uci.apply`；rpcd 源码中 `uci.apply` 仅校验待提交 config 的 write 权限，插件 ACL 已对 `uci` 的 `doornet1` 授予 write，故可生效；未越权到其他 config。
3. **白名单防注入**：`luci.doornet1.action` 仅接受 `wifi-on|wifi-off|fan-auto|fan-off`，`shquote` 通过 `replace()` 将单引号转义为 `'\\''`，helper 用 case 分支，无 eval，未见命令注入面。
4. **sysctl 配置**：`90-doornet1-optimized.conf` 中的键与 OpenWrt 6.12.94 内核兼容；`rp_filter=1` 对纯 br-lan 无副作用；`nf_conntrack_max=16384` 在无 NAT/WAN 场景足够。注入脚本只在显式执行时生效。
5. **回退性**：t5 注入包只新增 5 个文件、不修改既有文件；文档给出设备端与镜像端回退步骤。t4 插件 WiFi 开关持久改 UCI，但可通过 SSH 手工 `uci set wireless.default_radio0.disabled=0/1` 回退。
6. **静态验证**：sh -n（6 个脚本）、python3 json.tool（2 个 JSON）、node --check（status.js）均通过；host 无 ucode 二进制，未做 ucode -c 语法校验（作者声称已在其环境通过），此项作为低优先级遗留。

## 四、发现的关注点（非阻塞，建议下轮优化）

1. **权限坑（中）**：见上第 1 点；建议在 `docs/LUCI_PLUGIN.md` 手工注入命令中把 `cp -p` 改为 `cp` 并随后 chmod，或把新 ucode 文件路径加入 `scripts/inject-rootfs.sh` 的 chmod 列表——但这属于 cloud-builder 写范围，需 captain 协调，不在 t6 修改。
2. **WiFi 状态标记重启后可能失真（低）**：`/tmp/doornet1-wifi.disabled` 重启丢失，页面可能把 UCI disabled=1 的 WiFi 显示为 enabled；建议以 `uci get wireless.default_radio0.disabled` 为准或持久化标记。
3. **host 无 ucode 校验（低）**：本次 review 环境没有 ucode 解释器，未能本地复跑 `ucode -c`；上线前可在真机 `ubus call luci.doornet1 status` 验证。

## 五、验收结论

- t4/t5 均完成且边界合规：未改设备在线配置、未改云端脚本/QA 目录、未引入敏感信息。
- 与现有固件核心功能无破坏性冲突；部署步骤、权限要求与回退路径已文档化。
- 结论为 **PASS**。真实设备动态部署前请执行“部署前置条件”中的 chmod/ubus 验证与基础回归（SSH/ping/双 LAN/WiFi/风扇/urngd 快启）。
