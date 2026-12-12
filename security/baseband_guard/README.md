# Baseband Guard（4.19 适配版）

本目录提供基于 Linux 4.19 LSM 接口的块设备写保护。它仅保留分区写入和破坏性块设备 ioctl 拦截，未引入新内核版本的 SELinux 凭据扩展。

`CONFIG_BBG_BLOCK_BOOT` 与 `CONFIG_BBG_BLOCK_RECOVERY` 默认关闭，以保留系统内刷写和恢复操作能力。
