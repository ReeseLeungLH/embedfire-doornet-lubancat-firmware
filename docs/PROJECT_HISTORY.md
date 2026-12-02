# 项目历史

按时间顺序记录本固件从错误设备到最终可用固件的完整过程，便于理解各补丁/脚本的由来。

1. **初始误解**：用户以为是 LubanCat-1N（RK3568），实际设备是 EmbedFire DoorNet1（RK3328）。
   曾把 LubanCat-1N 镜像刷入 DoorNet1，导致只有一个网口灯闪、网络不通。
2. **正确固件**：刷入 DoorNet1 原厂镜像后 `192.168.x.x（原厂默认）` 可达，确认设备与网口映射。
3. **硬件澄清**：DoorNet1 无板载 eMMC，整盘跑在 SD 卡；TTL(UART2) 未引出；原厂 console 1500000。
4. **编译规划**：对比 upstream / LubanCatWrt 各分支，DoorNet1 设备定义只完整存在于 v21.02；
   main/24.10 缺失。最终采用官方 v25.12.5 + 从 v21.02/lede 回移植设备定义。
5. **R1 内核**：团队二分定位 6.12 内核挂死根因为 CONFIG_RELOCATABLE/RELR，关闭后正常启动。
6. **WebUI 权限**：修复 rpcd ucode 脚本 0777 导致的 getFeatures -32000。
7. **开机慢**：定位为无硬件熵源，编译并自启 urngd，CRNG 初始化从 590s 降到 ~10s。
8. **最终固件**：`doornet1-R1-full-fastboot.img.gz`（6.12 + LuCI + 双 LAN + WiFi + 风扇 +
   开机统计 + urngd），实测两个网口与 WebUI 全部正常，开机约 21 秒可管理。

更多过程细节见历史文档：`doornet1-openwrt-build-plan.md`、`doornet1-openwrt-latest-build-plan.md`、
`doornet1-collected-info.md`（这些文件在工作区根目录，敏感信息已脱敏后可选纳入 docs/）。
