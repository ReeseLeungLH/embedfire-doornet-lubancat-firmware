# DoorNet1 风扇控制

DoorNet1（RK3328，塑料外壳带风扇版本）的 PWM 风扇控制采用用户态脚本，无需重编内核：

- PWM 控制器：pwmchip0（ff1b0020.pwm），导出 pwm0 后写 period / duty_cycle / enable。
- 频率：25 kHz（period = 40000 ns），占空比 0..40000。
- 温度源：/sys/class/thermal/thermal_zone0/temp（毫摄氏度）。

## 温度曲线

| 温度 | 占空比 | 转速 |
|---|---|---|
| > 65 度 | 40000 | 100% |
| > 60 度 | 28000 | 70% |
| > 50 度 | 20000 | 50% |
| > 40 度 | 8000 | 20% |
| <= 40 度 | 0 | 0%（停转） |

轮询周期 30 秒。

## 组件

- /usr/bin/rockchip-fan.sh：温控守护脚本（开机由 /etc/rc.local 拉起，写 /tmp/doornet1-fan.log）。
- luci-app-doornet1-fan：独立 LuCI 页面（状态/自动/全速/关闭按钮），后端为 ubus luci.doornet1-fan。
- /usr/bin/doornet1-fan-action：仅接受白名单动作 fan-auto / fan-full / fan-off，不执行任何来自 Web 的任意命令。

## 固件集成

scripts/inject-rootfs.sh 在打包阶段把风扇脚本与 LuCI 插件注入 rootfs（仅改 p2，bootchain/内核逐字节不变）。ACL/ucode 文件必须是安全权限（ucode 0755、ACL 0644），否则 rpcd 会拒绝加载（参见 docs/SECURITY.md）。

## 手动验证

    # 查看 PWM
    cat /sys/class/pwm/pwmchip0/pwm0/period
    cat /sys/class/pwm/pwmchip0/pwm0/duty_cycle
    cat /sys/class/pwm/pwmchip0/pwm0/enable
    # 手动设置（临时）
    echo 0 > /sys/class/pwm/pwmchip0/export
    echo 40000 > /sys/class/pwm/pwmchip0/pwm0/period
    echo 20000 > /sys/class/pwm/pwmchip0/pwm0/duty_cycle
    echo 1 > /sys/class/pwm/pwmchip0/pwm0/enable
    # 通过 ubus 查看状态
    ubus call luci.doornet1-fan status

## 云端编译发布（2026-12-04）

- GitHub Actions run `47280487219`（commit `aaebe9c9`）云端从零编译成功，Release `20261204fan` 已发布：
  https://github.com/ReeseLeungLH/embedfire-doornet-lubancat-firmware/releases/tag/20261204fan
- 资产 `doornet1-R1-full-fastboot-20261204fan.img.gz`，大小 26,313,332 B，SHA256 `ed68a477906bfc8c5b1b16e71761c4cd34d5ffea279b10b0e7a2ad8a5ab19308`。
- 云端镜像已核验：MBR 0x5452574f、p1 32M/p2 4G、sector64 idbloader、sector16384 FDT；6 个风扇插件文件权限与源码逐字节一致（ucode/action 0755，其余 0644）；urngd 链接存在；e2fsck 无错误。
- 本地同版镜像 SHA256 `b15236807b3a5be8a9a795eb7d9b3065b91aa97ff5a56deee8e9b1040cb5561d`（gzip 时间戳与内核 build id 不同，解压内容与云端功能等价）。

## 安全说明

无敏感信息（口令/密钥/代理）写入本组件。Web 动作是固定白名单，不接受任意命令字符串。
