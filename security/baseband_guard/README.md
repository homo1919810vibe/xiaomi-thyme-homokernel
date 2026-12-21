# Baseband Guard（4.19 适配版）

本目录提供基于 Linux 4.19 LSM 接口的块设备写保护。它仅保留分区写入和破坏性块设备 ioctl 拦截，未引入新内核版本的 SELinux 凭据扩展。

当前采用**关键分区黑名单**：只保护设备唯一、无法从公开固件恢复的身份/校准/基带数据分区，例如 `persist`、`persistbak`、`modemst1/2`、`mdm1m9kefs1/2/3/c`、`fsg`、`fsc`、`devinfo`。其余分区（包括 `boot`、`super`、`vbmeta` 等）保持可写，避免影响 OTA 与 TWRP 刷机。`dm-*`、`loop*` 等虚拟块设备（包括 DSU 的 `userdata_gsi` / `product_gsi` 和动态分区）不在保护范围内；无法解析到分区名的整盘物理块设备仍然拒绝写入，避免直接写整盘绕过黑名单。

`CONFIG_BBG_BLOCK_BOOT` 与 `CONFIG_BBG_BLOCK_RECOVERY` 默认关闭；开启时会把对应分区额外加入黑名单。`ks` 工具对 `mdm*`/`modem*` 的写入仍保留专用放行，以维持厂商基带 EFS 同步。
