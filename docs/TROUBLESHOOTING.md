# 故障排查记录

本文件记录 DoorNet1 固件调试中遇到的关键问题、根因与修复，供后续维护参考。

## 1. 6.12 内核 bootm 后挂死（不进用户空间）
- **现象**：FAT 里程碑日志显示 U-Boot 启动、boot.scr 执行、kernel.img 加载，
  `bootm` 跳入内核后无任何后续标记（diag_4 永不出现），所有灯灭、网络不通。
- **交叉实验**：vendor 6.1.35 内核 + 我们的 rootfs 可启动；我们 6.12 内核 + vendor DTB 仍失败
  → 问题在内核二进制，不在 DTB / U-Boot / rootfs。
- **根因**：RK3328（ARMv8.0 Cortex-A53）上 6.12 的可重定位内核（`CONFIG_RELOCATABLE` + `CONFIG_RELR`）
  在极早期挂死。
- **修复**：关闭 `CONFIG_RELOCATABLE` 与 `CONFIG_RELR`（补丁 0006 / config-R1.diff），
  得到 "R1 / norelocatable" 内核，实测正常启动。

## 2. 开机约 10 分钟才通网
- **现象**：刷机后约 10 分钟才能 ping 通/SSH。
- **根因**：RK3328 无可用硬件熵源：6.12 的 `rockchip-rng.c` 只支持 rk3568/3576/3588，
  DoorNet1 的 `rockchip,cryptov1-rng`(`rng@ff060000`) 在 DTB 中是 disabled；固件未编入 urngd。
  `/etc/urandom.seed` 的 `cat > /dev/urandom` 只混熵、不增加熵计数，CRNG 只能靠中断 timing 攒。
- **实测**：`crng init done` 在第 590~660 秒，期间 dropbear/hostapd 全部阻塞。
- **修复**：编译 urngd（jitter entropy 守护进程），设 `START=00` 自启，
  通过 `RNDADDENTROPY` 真正喂熵。`crng init done` 提前到第 ~10 秒，21 秒可 SSH。

## 3. LuCI WebUI `getFeatures -32000 Object not found`
- **现象**：新 LuCI 前端报 RPC 错误；`ubus list` 只有 `luci-rpc`、没有 `luci`。
- **根因**：`/usr/share/rpcd/ucode/luci` 权限 0777（全局可写），rpcd 打印
  "Ignoring ucode script ... because it is world writable" 并拒绝加载。ACL json 也是 0777。
- **修复**：`chmod 755 /usr/share/rpcd/ucode/luci`、`chmod 644 /usr/share/rpcd/acl.d/*.json`、
  重启 rpcd。注入脚本已固化此修复。
- **注意**：未登录访问 `/cgi-bin/luci/` 返回 403 + 登录页 HTML 是**正常**行为，不是故障。
- **注意**：本 build 上 `rpcd -h` 不会退出而是挂起，勿用。

## 4. eth1（USB RTL8153）不出现 / kmodloader 不加载
- **根因**：模块目录版本必须与 `uname -r` 一致。vendor 6.1.35 内核配 25.12 rootfs 时，
  rootfs 只有 `/lib/modules/6.12.94`，导致 `kmodloader: no module folders for kernel version 6.1.35`。
- **修复**：把对应内核版本的 `r8152.ko`/`usbnet.ko` 放进 `/lib/modules/<uname -r>/`，
  且 `/etc/modules.d/` 有条目，kmodloader 就会自动加载。

## 5. WiFi 实测
- 芯片 0bda:c811（RTL8811CU/8821CU），驱动 rtw88_8821cu + firmware 24.11.0 已在 25.12 固件中。
- 默认 `/etc/config/wireless` 里 `disabled=1`，改为 `0` 并 `wifi reload` 后 AP 起来（SSID OpenWrt）。
- **固件已预置启用**（`files/etc/config/wireless`）。

## 6. 网口/串口排查教训
- 曾因插错网口（WAN vs LAN）、刷错设备镜像（LubanCat-1N 刷到 DoorNet1）浪费大量时间。
- 排查前务必先确认：设备型号、SD 卡内容、插的是哪个 RJ45、PC 网卡 IP。
- DoorNet1 的 TTL 官方未引出，板上排针不是 UART2；要飞线到 GPIO2_A0/A1。
