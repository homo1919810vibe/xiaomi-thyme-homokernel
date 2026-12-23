# Baseband Guard（上游移植版）

本目录移植自 [vc-teahouse/Baseband-guard](https://github.com/vc-teahouse/Baseband-guard)，保留上游的**白名单 + 可信进程**设计，只做 4.19 适配。

## 设计

- **白名单**：只有列在 `allowlist_names[]`（`baseband_guard.h`）里的分区对不可信进程可写；不在名单里的（`persist`、`modemst1/2`、`mdm1m9kefs*`、`fsg`、`fsc`、`devinfo`、`modem*` 等）一律拒绝。
- **可信进程放行**：`current_process_trusted()` 判断当前进程是否来自 root 管理器域（`u:r:su:s0` / `u:r:magisk:s0` / `u:r:ksu:s0`）。可信进程（`fsck`、`ueventd`、boot HAL、`update_engine`、`vendor_rmt_storage` 等系统守护进程）**完全不检查**，因此开机、fsck、OTA 不会被拦。
- **进程标记**：`bprm_set_creds` 在 execve 时比对新旧 SELinux SID，命中 root 管理器域就把该 cred 的 `is_untrusted_process` 置位；`cred_prepare` / `cred_transfer` 让子进程继承这个标记。标记存在 LSM cred blob 里（`DEFINE_LSM` + `lsm_blob_sizes.lbs_cred`）。
- **钩子**：`file_permission`（写）、`file_ioctl`（破坏性 ioctl）、`inode_setattr`（改节点属性），外加三个 cred/exec 钩子。
- **例外**：`zram`、`dm-*`、`loop*` 直接放行（虚拟设备，绕过不了白名单）。

## 白名单内容

`boot`、`init_boot`、`vendor_boot`、`vendor_kernel_boot`、`dtbo`、`vbmeta`、`vbmeta_system`、`vbmeta_vendor`、`super`、`system`、`vendor`、`product`、`system_ext`、`odm`、`userdata`、`cache`、`metadata`、`misc`、`recovery`。

也就是说，**在系统里刷 boot / super / dtbo / vbmeta / recovery 仍然可行**；而 persist、基带 EFS 等设备唯一数据不在名单里，root 管理器派生的脚本写不了。

`CONFIG_BBG_BLOCK_BOOT` / `CONFIG_BBG_BLOCK_RECOVERY` 默认关闭（即 boot、recovery 在白名单里）；打开会把对应分区从白名单移除。

## 4.19 适配要点

- 用 `DEFINE_LSM(baseband_guard)` 注册（4.19 的 LSM 框架支持 `lsm_blob_sizes`），因此 **必须把 `baseband_guard` 写进 `CONFIG_LSM`**，否则内核会禁用它。构建脚本里由 `BBG=1` 自动追加。
- 4.19 没有 `security_initcall()`；未启用 `DEFINE_LSM` 时退回 `subsys_initcall`。
- 只使用公开 security API（`security_secctx_to_secid` / `security_cred_getsecid`）取 SID，不依赖 SELinux 私有头。
