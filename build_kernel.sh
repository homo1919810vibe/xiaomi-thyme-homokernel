#!/bin/bash
#
# homokernel build script - LineageOS 4.19 base, HyperOS target
#
# Usage: ./build_kernel.sh [device] [aosp|miui]
#
set -eu

DEVICE_NAME="${1:-thyme}"
TARGET_OS="${2:-miui}"

KERNEL_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "${KERNEL_DIR}"

OUT_DIR="out_${TARGET_OS}"
ARCH=arm64
SUBARCH=arm64
CROSS_COMPILE="aarch64-linux-gnu-"
CROSS_COMPILE_ARM32="arm-linux-gnueabi-"

if [ -d "${HOME}/zyc-clang/bin" ]; then
    export PATH="${HOME}/zyc-clang/bin:${PATH}"
fi

MAKE_OPTS=(
    -j"$(nproc)"
    O="${OUT_DIR}"
    ARCH="${ARCH}"
    SUBARCH="${SUBARCH}"
    LLVM=1
    LLVM_IAS=1
    CC="ccache clang"
    HOSTCC="ccache clang"
    CROSS_COMPILE="${CROSS_COMPILE}"
    CROSS_COMPILE_ARM32="${CROSS_COMPILE_ARM32}"
)

echo "==========================================="
echo " Building ${DEVICE_NAME} for ${TARGET_OS}"
echo "==========================================="

BASE_DEFCONFIG="arch/${ARCH}/configs/vendor/kona-perf_defconfig"
FRAG_COMMON="arch/${ARCH}/configs/vendor/xiaomi/sm8250-common.config"
FRAG_DEVICE="arch/${ARCH}/configs/vendor/xiaomi/${DEVICE_NAME}.config"

for f in "${BASE_DEFCONFIG}" "${FRAG_COMMON}" "${FRAG_DEVICE}"; do
    if [ ! -f "$f" ]; then
        echo "[!] missing $f"
        exit 1
    fi
done

# MIUI/HyperOS panel tuning.  The MIUI panel init codes differ from AOSP;
# the same substitutions were required by the previous kernel build.
DTS_DIR="arch/arm64/boot/dts/vendor/qcom"
if [ "${TARGET_OS}" = "miui" ] && [ -d "${DTS_DIR}" ]; then
    echo "[*] Applying MIUI DTS panel patches..."
    sed -i 's/<154>/<1537>/g' "${DTS_DIR}"/dsi-panel-j1s* 2>/dev/null || true
    sed -i 's/<154>/<1537>/g' "${DTS_DIR}"/dsi-panel-j2* 2>/dev/null || true
    sed -i 's/<155>/<1544>/g' "${DTS_DIR}"/dsi-panel-j3s-37-02-0a-dsc-video.dtsi 2>/dev/null || true
    sed -i 's/<155>/<1545>/g' "${DTS_DIR}"/dsi-panel-j11-38-08-0a-fhd-cmd.dtsi 2>/dev/null || true
    sed -i 's/<155>/<1546>/g' "${DTS_DIR}"/dsi-panel-k11a-38-08-0a-dsc-cmd.dtsi 2>/dev/null || true
    sed -i 's/<155>/<1546>/g' "${DTS_DIR}"/dsi-panel-l11r-38-08-0a-dsc-cmd.dtsi 2>/dev/null || true
fi

# ==========================================
# KernelSU (BakaSU)
# ==========================================
# BakaSU hooks the syscalls it needs from a driver rather than from
# patched call sites, so all this tree has to provide is the config it
# selects plus a place in drivers/ to build from.
if [ "${TARGET_OS}" = "miui" ]; then
    echo "==========================================="
    echo " [*] Initializing BakaSU"
    echo "==========================================="
    rm -rf KernelSU
    if git clone --depth=1 https://github.com/Baka-SU/BakaSU KernelSU; then
        SMN=KernelSU/kernel/infra/su_mount_ns.c
        if [ -f "$SMN" ]; then
            # uapi/linux/mount.h was only split out in 5.2.
            sed -i 's|#include <uapi/linux/mount.h>|#include <linux/mount.h>|' "$SMN"
            # path_mount() arrived in 5.12.
            sed -i 's#int pm_ret = path_mount(NULL, &root_path, NULL, MS_PRIVATE | MS_REC, NULL);#int pm_ret = 0; /* 4.19: no path_mount() */#' "$SMN"
        fi

        echo "[*] Wiring BakaSU into drivers/ ..."
        rm -f drivers/kernelsu
        ln -sfn ../KernelSU/kernel drivers/kernelsu
        grep -q "kernelsu" drivers/Makefile || \
            printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
        grep -q 'drivers/kernelsu/Kconfig' drivers/Kconfig || \
            sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' drivers/Kconfig
        KSU_OK=1
    else
        echo "[!] BakaSU clone failed; building without root"
        KSU_OK=0
    fi
fi

echo "[*] Preparing ${OUT_DIR}..."
rm -rf "${OUT_DIR}"
mkdir -p "${OUT_DIR}"

echo "[*] Base defconfig: ${BASE_DEFCONFIG}"
make "${MAKE_OPTS[@]}" vendor/kona-perf_defconfig

echo "[*] Merging ${FRAG_COMMON}"
scripts/kconfig/merge_config.sh -m -O "${OUT_DIR}" \
    "${OUT_DIR}/.config" "${FRAG_COMMON}" >/dev/null

echo "[*] Merging ${FRAG_DEVICE}"
scripts/kconfig/merge_config.sh -m -O "${OUT_DIR}" \
    "${OUT_DIR}/.config" "${FRAG_DEVICE}" >/dev/null

# Change a CONFIG value after the fragments are merged.  Any earlier
# assignment of the same symbol is dropped first: conf_read() aborts on a
# duplicate and olddefconfig would otherwise keep the first value.
cfg_set() {
    local line sym
    for line in "$@"; do
        sym="${line%%=*}"
        sym="${sym#\# }"
        sym="${sym%% *}"
        sed -i -e "/^${sym}=/d" -e "/^# ${sym} is not set\$/d" "${OUT_DIR}/.config"
        printf '%s\n' "${line}" >> "${OUT_DIR}/.config"
    done
}

# HyperOS requires the Xiaomi usermode helper; without it init fails early
# and the device reboots at the splash screen.
if [ "${TARGET_OS}" = "miui" ]; then
    # The stock HyperOS kernel and every kernel that has booted on this
    # device run with LTO_NONE and no CFI/SCS.  kona-perf_defconfig turns
    # all three on, which is a known source of very early boot failures on
    # a MIUI vendor tree: SCS owns x18 and any hand-written asm can trash
    # the shadow stack, and CFI (CFI_PERMISSIVE is off) panics from
    # cfi_check_fail() on container_of-style function pointer casts.
    # CFI and THINLTO depend on LTO_CLANG, so olddefconfig clears them too.
    cfg_set \
        'CONFIG_STATIC_USERMODEHELPER=y' \
        'CONFIG_STATIC_USERMODEHELPER_PATH="/system/bin/micd"' \
        'CONFIG_LTO_NONE=y' \
        '# CONFIG_LTO_CLANG is not set' \
        '# CONFIG_SHADOW_CALL_STACK is not set'

    # The stock HyperOS kernel ships MIHW, MILLET and XLOGCHAR, and the
    # vendor userspace talks to all three during boot: millet owns the
    # /proc/millet nodes, xlogchar owns /dev/xlog that init writes its
    # boot log into.  Without them the system image cannot finish
    # bringing up its services and the device reboots at the splash.
    # MILLET_BINDER_GKI stays off: it reaches into binder internals that
    # this tree keeps private to drivers/android/binder.c.
    cfg_set \
        'CONFIG_BBG=y' \
        '# CONFIG_BBG_BLOCK_BOOT is not set' \
        '# CONFIG_BBG_BLOCK_RECOVERY is not set' \
        'CONFIG_LSM="lockdown,yama,loadpin,safesetid,integrity,selinux,smack,tomoyo,apparmor,bpf,baseband_guard"' \
        'CONFIG_MIHW=y' \
        'CONFIG_ANDROID_VENDOR_HOOKS=y' \
        'CONFIG_MILLET_CORE=y' \
        'CONFIG_MILLET_CGROUP=y' \
        'CONFIG_MILLET_SIG=y' \
        'CONFIG_MILLET_PKG=y' \
        'CONFIG_MILLET_HS=y' \
        '# CONFIG_MILLET_BINDER is not set' \
        '# CONFIG_MILLET_BINDER_GKI is not set' \
        'CONFIG_XLOGCHAR=y'
fi

# /data on HyperOS is f2fs; keep the compression support the stock kernel
# has so a filesystem formatted with it still mounts.
cfg_set \
    'CONFIG_F2FS_FS_COMPRESSION=y' \
    'CONFIG_F2FS_FS_LZO=y' \
    'CONFIG_F2FS_FS_LZ4=y' \
    'CONFIG_F2FS_FS_LZ4HC=y' \
    'CONFIG_F2FS_FS_ZSTD=y'

# Keep the previous boot's console so a failed boot leaves evidence in
# /sys/fs/pstore instead of rebooting silently.  kona's fs/pstore/ram.c
# reserves ramoops_memreserve from CONFIG_CMDLINE at a fixed address, so
# this works without a ramoops node in the HyperOS DTB.
# Optional kernel-space LED heartbeat, wired in by CI for boot debugging.
if grep -q '^config DSH_BOOTLED$' drivers/dsh_bootled/Kconfig 2>/dev/null; then
    cfg_set 'CONFIG_DSH_BOOTLED=y'
fi

# BakaSU needs kprobes to install its syscall hooks; this tree ships
# CONFIG_KPROBES off in every kona flavour.
if [ "${KSU_OK:-0}" = "1" ]; then
    cfg_set \
        'CONFIG_KALLSYMS=y' \
        'CONFIG_KPROBES=y' \
        'CONFIG_KSU=y' \
        'CONFIG_KSU_MANUAL_HOOK=y' \
        '# CONFIG_KSU_TRACEPOINT_HOOK is not set' \
        '# CONFIG_KSU_SUSFS is not set' \
        'CONFIG_KSU_MANUAL_HOOK_AUTO_SETUID_HOOK=y' \
        'CONFIG_KSU_MANUAL_HOOK_AUTO_INITRC_HOOK=y' \
        'CONFIG_KSU_MANUAL_HOOK_AUTO_INPUT_HOOK=y'
fi

# /vendor ships its .ko files built against the stock kernel's
# module_layout CRC.  This tree's struct module differs from that build in
# a way the loader rejects, so every module fails with "disagrees about
# version of symbol module_layout" and wifi, audio and the rest stay dark
# even though the hardware comes up.  Drop symbol versioning so the
# loader stops comparing CRCs.
cfg_set \
    '# CONFIG_MODVERSIONS is not set'

cfg_set \
    'CONFIG_PSTORE=y' \
    'CONFIG_PSTORE_CONSOLE=y' \
    'CONFIG_PSTORE_PMSG=y' \
    'CONFIG_PSTORE_RAM=y'

# kona-perf_defconfig leaves the QCA6390 behind: kona only carries
# CNSS_QCA6390 in its iot variants.  Without it cnss2 has no driver to
# bind, so both WiFi and Bluetooth stay dead while the rest of the system
# comes up.  thyme ships that part, so turn it on for both targets.
cfg_set \
    'CONFIG_CNSS_QCA6390=y' \
    'CONFIG_ZRAM_WRITEBACK=y'

# Identify the build
if ! grep -q '^CONFIG_LOCALVERSION=' "${OUT_DIR}/.config"; then
    echo 'CONFIG_LOCALVERSION="-homokernel"' >> "${OUT_DIR}/.config"
else
    sed -i 's|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION="-homokernel"|' "${OUT_DIR}/.config"
fi

echo "[*] olddefconfig"
make "${MAKE_OPTS[@]}" olddefconfig

echo "[*] Building kernel..."
make "${MAKE_OPTS[@]}"

echo "[+] Done."
ls -l "${OUT_DIR}/arch/arm64/boot/Image" "${OUT_DIR}/arch/arm64/boot/dtb" 2>/dev/null || true