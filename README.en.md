[中文](README.md) | [English](README.en.md)

# Third-party Kernel for Xiaomi 10S (thyme)

This repository provides a third-party custom kernel for the Xiaomi 10S (`thyme`, model M2102J2SC), intended for HyperOS 4 (Android 17).

## Features

- Optional kernel-level root: SukiSU Nova or BakaSU, choose either one.
- Optional SUSFS 2.4.0 integration: may be enabled or disabled at build time.
- Optional NoMount integration: enables the in-kernel mountless path redirection subsystem, and may be enabled or disabled at build time.
- Optional protection against bricking: Baseband Guard may be enabled or disabled at build time; when enabled, it enforces write protection on protected partitions, preventing in-system writes to the baseband and identity partitions and destructive block-device operations on them.
- The kernel may also be built without any root solution.

## Build

Run the `构建 thyme 内核` workflow manually from the Actions page, selecting the target OS, the root backend (`sukisunova`, `bakasu` or `none`), whether to enable SUSFS, whether to enable NoMount, and whether to enable anti-brick protection (Baseband Guard). Baseband Guard is enabled by default; when it is disabled, the AK3 package name gains a `-nobbg` suffix. Once the build completes, the ready-to-flash AK3 package is published with the corresponding release.

SukiSU current update page: <https://git.nya.shirkneko.top:20003/shirkneko/SukiSU> (`builtin` branch); this repository tracks that branch at build time.

Local builds require ZyC-Clang 16.0.6:

```bash
KSU=sukisu SUSFS=1 bash build_kernel.sh thyme miui
KSU=bakasu SUSFS=1 bash build_kernel.sh thyme miui
KSU=sukisu SUSFS=1 NOMOUNT=1 bash build_kernel.sh thyme miui
KSU=sukisu SUSFS=1 BBG=0 bash build_kernel.sh thyme miui
```

## Flashing

Flash `homokernel-thyme-<target>-<backend>[-susfs][-nomount][-nobbg]-ak3.zip` in Recovery, then reboot. AnyKernel3 selects the appropriate image according to `ro.build.flavor`.

## Acknowledgements

This kernel builds on, or refers to, the work of the following individuals and projects. We thank them all:

- [LineageOS 24.0 kernel source (Xiaomi SM8250)](https://github.com/LineageOS/android_kernel_xiaomi_sm8250/tree/lineage-24.0): the kernel source on which this project is based (Linux 4.19).
- [Xiaomi Kernel Open Source](https://github.com/MiCode/Xiaomi_Kernel_OpenSource): Xiaomi's official SM8250 kernel source.
- [kernel_xiaomi_sm8250](https://github.com/UtsavBalar1231/kernel_xiaomi_sm8250) (UtsavBalar1231): SM8250 kernel reference.
- [SukiSU Nova current update page](https://git.nya.shirkneko.top:20003/shirkneko/SukiSU): the upstream currently used by this repository; builds automatically follow the latest commit of its `builtin` branch. GitHub SukiSU-Nova/SukiSU-Nova is a mirror.
- [BakaSU](https://github.com/Baka-SU/BakaSU): root solution and manual hook interface.
- [KernelSU](https://github.com/tiann/KernelSU): kernel-level root framework and hook interface.
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) (simonpunk): SUSFS 2.4.0 and its kernel-side patches.
- [OnePlus_SM8250_BakaSU_SUSFS](https://github.com/chorusfruit-233/OnePlus_SM8250_BakaSU_SUSFS): reference for the SM8250 SUSFS 2.4.0 port.
- [android_kernel_oneplus_avicii](https://github.com/sreeshankark/android_kernel_oneplus_avicii): reference for SUSFS 2.4.0 adaptation.
- [NoMount](https://github.com/maxsteeel/nomount): mountless path redirection subsystem.
- [Baseband-guard](https://github.com/vc-teahouse/Baseband-guard): anti-bricking protection.
- [Xiaomi-fix-battery-one-percent](https://github.com/liyafe1997/Xiaomi-fix-battery-one-percent) (liyafe1997): reference for battery percentage display.
- [AnyKernel3](https://github.com/osm0sis/AnyKernel3) (osm0sis): flashing package template.
- [ZyC-Clang](https://github.com/ZyCromerZ/Clang) (ZyCromerZ): build toolchain.

This repository is released under GPL-2.0; the copyright notices in each subdirectory remain in effect.
