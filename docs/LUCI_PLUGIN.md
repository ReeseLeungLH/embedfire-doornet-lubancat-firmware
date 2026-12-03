# DoorNet1 LuCI 增强插件：luci-app-doornet1

本插件为 DoorNet1（RK3328，OpenWrt 25.12.5）提供一个“状态 + 白名单快捷操作”页面：
显示温度、PWM 风扇占空比、开机统计与 WiFi 状态，并允许执行**固定白名单**操作。
插件不读取、不保存任何口令、私钥、代理地址；不提供任意命令执行能力。

源码位置：`files/luci/luci-app-doornet1/`（与 `files/usr/bin/` 中已有的风扇/统计脚本协同工作）。

## 设计依据

依据 `docs/CURRENT_SYSTEM.md`：设备内存与根分区余量充足，基础 LuCI 正常，
但无增值插件；现场已部署 PWM 风扇温控脚本、开机统计脚本，无线为单射频 5 GHz AP。
因此选择“受控命令面板”方案：只暴露固定操作，避免引入终端类插件的攻击面。

## 功能

- 状态展示
  - SoC 温度：`/sys/class/thermal/thermal_zone0/temp`
  - PWM 风扇：period/duty_cycle/enable，换算占空比百分比
  - 开机统计：boot_count、累计运行时长（来自 `/etc/doornet1-stats/`）
  - WiFi：当前 UCI 启用状态与 SSID
  - 依赖检查：风扇/统计脚本与 action helper 是否存在
- 快捷操作（全部经 `/usr/bin/doornet1-action` 白名单）
  - `wifi-on` / `wifi-off`：修改 `wireless.default_radio0.disabled` 并 `wifi reload`
  - `fan-auto`：启用 pwm0 并拉起 `/usr/bin/rockchip-fan.sh`
  - `fan-off`：关闭 pwm0 并停止温控脚本（下次开机由 `/etc/rc.local` 恢复自动）
  - 无 reboot 按钮；`reboot_control` 仅为保留开关，不对应任何暴露的操作

## UCI 配置

配置文件：`/etc/config/doornet1`

```uci
config global 'global'
	option title 'DoorNet1'
	option wifi_control '1'
	option fan_control '1'
	option reboot_control '0'
```

| 选项 | 默认 | 作用 |
| --- | --- | --- |
| `wifi_control` | `1` | 显示 WiFi 开/关按钮；为 `0` 时后端拒绝 WiFi 操作 |
| `fan_control` | `1` | 显示风扇自动/关闭按钮；为 `0` 时后端拒绝风扇操作 |
| `reboot_control` | `0` | 预留开关；当前版本**没有**对应 ubus 方法或按钮 |
| `title` | `DoorNet1` | 仅记录用途，不参与权限判断 |

修改方式（SSH）：

```sh
uci set doornet1.global.wifi_control=0
uci commit doornet1
/etc/init.d/rpcd restart
```

Web 页面路径：LuCI → Status → DoorNet1（菜单条目 `admin/status/doornet1`）。

## 安装方法

### 方法一：随固件构建时集成（推荐）

1. 将本仓库源码树放到 OpenWrt 顶层目录，使 `files/luci/luci-app-doornet1` 成为
   `<openwrt-root>/package/feeds/luci/luci-app-doornet1`（或复制整个目录过去）。
2. 执行 `make menuconfig`，选择：
   `LuCI → Applications → luci-app-doornet1`。
3. 正常编译：`make -j$(nproc)`。

插件会安装以下文件：

| 文件 | 用途 |
| --- | --- |
| `/usr/bin/doornet1-action` | 固定白名单操作脚本（0755） |
| `/usr/share/rpcd/ucode/luci.doornet1` | ubus 对象 `luci.doornet1`（0755） |
| `/usr/share/rpcd/acl.d/luci-app-doornet1.json` | rpcd ACL（0644） |
| `/usr/share/luci/menu.d/luci-app-doornet1.json` | LuCI 菜单 |
| `/www/luci-static/resources/view/doornet1/status.js` | Web 视图 |
| `/etc/config/doornet1` | UCI 默认配置 |

### 方法二：按需注入已构建 rootfs（不修改 `scripts/`）

构建仓库的 `scripts/inject-rootfs.sh` 会注入 `files/usr/bin/` 下的风扇/统计脚本，
但**不**自动注入 `files/luci/`。如要在既有 R1-full-fastboot 镜像上加入本插件，
可手工把上述 6 个文件复制到 rootfs 对应路径并设置权限：

```sh
# 在设备上（挂载可写 rootfs 后）或调试环境中复制源码文件
chmod 0755 /usr/bin/doornet1-action /usr/share/rpcd/ucode/luci.doornet1
chmod 0644 /usr/share/rpcd/acl.d/luci-app-doornet1.json
/etc/init.d/rpcd restart
```

> 权限坑：`rpcd` 会拒绝加载全局可写的 ucode 脚本。若 WebUI 报
> `getFeatures -32000`，请确认 `/usr/share/rpcd/ucode/luci` 与
> `/usr/share/rpcd/ucode/luci.doornet1` 均非 0777，详见
> [docs/TROUBLESHOOTING.md](TROUBLESHOOTING.md)。

## 验证清单

```sh
ubus list | grep luci.doornet1
ubus -v list luci.doornet1
ubus call luci.doornet1 status
# 白名单校验（应返回 failed）
ubus call luci.doornet1 action '{"action":"rm -rf /"}'
# 合法操作（按需）
ubus call luci.doornet1 action '{"action":"wifi-on"}'
```

- `status` 返回 temperature_c、fan.duty_percent、stats.boot_count 等字段。
- 非法 action 返回 `failed: unsupported action`；插件不会执行任意命令。
- WebUI 菜单可见且无需刷新其他 LuCI 组件。
- ACL 仅授予 `luci.doornet1.status` 读权限与 `luci.doornet1.action` 写权限。

## 安全说明

- 后端只接受 `ALLOWED_ACTIONS` 中的固定字符串，忽略其他输入。
- `doornet1-action` 使用 `case` 分支，不解析用户参数、不调用 `eval`。
- 不提供 reboot 按钮，避免远程误操作导致管理中断。
- WiFi 开关会持久修改 UCI；风扇开关仅运行时生效，重启恢复原状。
- 插件不保存任何凭据；密钥文件、口令、代理等敏感信息不在本插件范围。