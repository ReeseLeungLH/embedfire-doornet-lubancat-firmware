# 刷写指南

## 整卡镜像结构（DoorNet1 无 eMMC，系统跑在 SD 卡）
| 区域 | 起始扇区 | 大小 | 内容 |
| --- | --- | --- | --- |
| idbloader | 64 | - | SPL/TPL（vendor bootchain） |
| u-boot.itb | 16384 | - | U-Boot proper（magic `LOADER`） |
| p1 | 65536 | 32M | ext2 boot：`boot.scr` + `kernel.img`(FIT) |
| p2 | 196608 | 2G | ext4 rootfs |
| p3 | 4390912 | 256M | FAT32 诊断分区（可选） |
MBR 签名：`0x5452574f`（PARTUUID=5452574f-02 对应 p2 rootfs）。

## 刷写步骤
1. 用 balenaEtcher 选 `.img.gz` 整卡刷入 SD 卡（刷 `.gz` 或解压后的 `.img` 均可）。
2. 插卡上电。PC 设 `192.168.1.x/24`，接**相邻 USB 口那个 RJ45（LAN, eth1）**。
3. 约 20~30 秒后 `ping 192.168.1.1` 应通，浏览器访问 `http://192.168.1.1`。
4. WiFi：搜 SSID `OpenWrt`（5GHz channel 36，无密码）。

## 验证清单（设备上执行）
```sh
uname -r                                    # 6.12.94
cat /etc/banner | head -3                    # OpenWrt 25.12.5
ubus list | grep luci                        # 应有 luci / luci-rpc
ubus call luci getFeatures                   # 返回 JSON，无 -32000
iw dev                                       # 应有 phy0-ap0 (OpenWrt)
doornet1-stats                               # 开机次数 + 累计运行时长
cat /sys/class/pwm/pwmchip0/pwm0/duty_cycle  # 风扇占空比 0~40000
```

## 网口确认
- 靠近 USB 口 = **WAN**（eth0，原生 GMAC）——默认未接，灯不亮属正常。
- 相邻 = **LAN**（eth1，USB RTL8153）——管理入口，接 PC。
- 两个网口均桥接在 `br-lan`（本固件为双 LAN 配置），均可通过 192.168.1.1 管理。

## 串口（可选，需飞线）
- UART2/ttyS2，3.3V TTL，波特率 115200/8N1。
- RK3328 uart2m1_xfer：GPIO2_A0 = TX，GPIO2_A1 = RX。TX→PC RX，RX→PC TX，共地。
- 注意：U-Boot SPL/TPL 早期阶段仍为 1500000，内核起来后才是 115200。
