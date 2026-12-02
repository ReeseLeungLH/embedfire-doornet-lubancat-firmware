# DoorNet1 U-Boot 目标 —— 参考补丁（不自动应用）

`0002-doornet1-uboot-makefile.patch` 记录的是从"官方 v25.12.5 U-Boot Makefile"到
"本项目所用 2024.10 + doornet1 目标 Makefile"的增量。

但在本项目实际构建流程里，build.sh **不应用此补丁**，而是直接用
`files/uboot/uboot-rockchip-Makefile`（已验证的完整版本）覆盖包内 Makefile。
原因是本项目的 U-Boot 包树本身就被手工改过（PKG_VERSION=2024.10、PKG_HASH=skip），
官方树直接用此补丁会因上下文不符而失败。

因此此文件保留为 `.ref` 供审阅 diff 用，不参与自动构建。
构建时真正生效的是：
1. `files/uboot/uboot-rockchip-Makefile`（覆盖 Makefile，含 doornet1 目标）
2. `scripts/repack-uboot-tarball.sh`（把 defconfig/DTS 注入 U-Boot tarball）
3. `patches/uboot/*.patch`（U-Boot 包保留的两个上游 patch）
