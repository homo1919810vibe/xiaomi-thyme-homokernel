[中文](README.md) | [English](README.en.md)

# 小米 10S 第三方内核（thyme）

本仓库为小米 10S（`thyme`，型号 M2102J2SC）提供第三方自定义内核，适用于澎湃 OS 4（Android 17）。

## 功能特性

- 可选的内核级 root 方案：SukiSU Nova 或 BakaSU，两者任选其一。
- 可选集成 SUSFS 2.4.0：可在构建时选择启用或关闭。
- 可选集成 NoMount：在内核中启用无挂载的路径重定向子系统，可在构建时选择启用或关闭。
- 可选的防格机保护：可在构建时启用或关闭 Baseband Guard；启用时对受保护分区实施写入保护，阻止系统内对基带及身份信息相关分区的写入与破坏性块设备操作。
- 构建时亦可完全不启用任何 root 方案。

## 构建

在 Actions 页面手动运行「构建 thyme 内核」工作流，依次选择目标系统、root 后端（`sukisunova`、`bakasu` 或 `none`）、是否启用 SUSFS、是否启用 NoMount 以及是否启用防格机保护（Baseband Guard）。防格机保护默认开启，关闭时 AK3 包名会追加 `-nobbg`。构建完成后，可直接刷入的 AK3 包会随对应的 Release 发布。

SukiSU 当前更新页：<https://git.nya.shirkneko.top:20003/shirkneko/SukiSU>（`builtin` 分支）；本仓库构建时自动跟随该分支。

本地构建需使用 ZyC-Clang 16.0.6：

```bash
KSU=sukisu SUSFS=1 bash build_kernel.sh thyme miui
KSU=bakasu SUSFS=1 bash build_kernel.sh thyme miui
KSU=sukisu SUSFS=1 NOMOUNT=1 bash build_kernel.sh thyme miui
KSU=sukisu SUSFS=1 BBG=0 bash build_kernel.sh thyme miui
```

## 刷入

在 Recovery 中刷入 `homokernel-thyme-<目标>-<后端>[-susfs][-nomount][-nobbg]-ak3.zip` 后重启。AnyKernel3 将依据 `ro.build.flavor` 自动选择对应镜像。

## 致谢

本内核的实现参考或使用了下列个人与项目的成果，在此一并致谢：

- [LineageOS 24.0 内核源码（Xiaomi SM8250）](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/tree/lineage-24.0)：本内核所基于的源码（Linux 4.19）。
- [小米内核开源仓库](https://github.com/MiCode/Xiaomi_Kernel_OpenSource)：小米官方 SM8250 内核源码。
- [kernel_xiaomi_sm8250](https://github.com/UtsavBalar1231/kernel_xiaomi_sm8250)（UtsavBalar1231）：SM8250 内核参考。
- [SukiSU Nova 当前更新页](https://git.nya.shirkneko.top:20003/shirkneko/SukiSU)：本仓库当前使用的 SukiSU 上游，构建时自动跟随 `builtin` 分支的最新提交；GitHub 上的 SukiSU-Nova/SukiSU-Nova 为镜像。
- [BakaSU](https://github.com/Baka-SU/BakaSU)：root 方案与手动挂钩接口。
- [KernelSU](https://github.com/tiann/KernelSU)：内核级 root 框架及挂钩接口。
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu)（simonpunk）：SUSFS 2.4.0 及其内核侧补丁。
- [OnePlus_SM8250_BakaSU_SUSFS](https://github.com/chorusfruit-233/OnePlus_SM8250_BakaSU_SUSFS)：SM8250 平台的 SUSFS 2.4.0 移植参考。
- [android_kernel_oneplus_avicii](https://github.com/sreeshankark/android_kernel_oneplus_avicii)：SUSFS 2.4.0 适配参考。
- [NoMount](https://github.com/maxsteeel/nomount)：无挂载路径重定向子系统。
- [Baseband-guard](https://github.com/vc-teahouse/Baseband-guard)：防格机保护。
- [Xiaomi-fix-battery-one-percent](https://github.com/liyafe1997/Xiaomi-fix-battery-one-percent)（liyafe1997）：电量显示修复参考。
- [AnyKernel3](https://github.com/osm0sis/AnyKernel3)（osm0sis）：刷机包模板。
- [ZyC-Clang](https://github.com/ZyCromerZ/Clang)（ZyCromerZ）：构建工具链。

本仓库以 GPL-2.0 发布，各子目录以其原有版权声明为准。
