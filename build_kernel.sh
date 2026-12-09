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

# HyperOS requires the Xiaomi usermode helper; without it init fails early
# and the device reboots at the splash screen.
if [ "${TARGET_OS}" = "miui" ]; then
    cat >> "${OUT_DIR}/.config" <<'MIUICFG'
CONFIG_STATIC_USERMODEHELPER=y
CONFIG_STATIC_USERMODEHELPER_PATH="/system/bin/micd"
CONFIG_PERF_CRITICAL_RT_TASK=y
CONFIG_SF_BINDER=y
MIUICFG
fi

# Keep the previous boot's console so a failed boot leaves evidence in
# /sys/fs/pstore instead of rebooting silently.
cat >> "${OUT_DIR}/.config" <<'PSTORECFG'
CONFIG_PSTORE=y
CONFIG_PSTORE_CONSOLE=y
CONFIG_PSTORE_PMSG=y
CONFIG_PSTORE_RAM=y
PSTORECFG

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