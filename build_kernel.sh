#!/bin/bash
#
# Xiaomi thyme kernel build script
#
# Usage: ./build_kernel.sh [device] [aosp|miui]
# aosp: LineageOS 24 userspace target
# miui: HyperOS userspace target
#
set -eu

DEVICE_NAME="${1:-thyme}"
TARGET_OS="${2:-miui}"
# KSU selects the KernelSU backend: sukisu (SukiSU Nova), bakasu or none.
KSU="${KSU:-sukisu}"
case "${KSU}" in
    sukisu|sukisunova|SukiSUNova) KSU_BACKEND=sukisu ;;
    bakasu|BakaSU) KSU_BACKEND=bakasu ;;
    none|noksu|off) KSU_BACKEND=none ;;
    *) echo "[!] unknown KSU backend: ${KSU}"; exit 1 ;;
esac

# SUSFS=1 builds the backend with the SUSFS inline hooks, SUSFS=0 without.
SUSFS="${SUSFS:-1}"
# The workflow passes true/false; accept those as well as 1/0 and y/n.
case "${SUSFS}" in
    1|true|TRUE|yes|y|Y|on) SUSFS=1 ;;
    *) SUSFS=0 ;;
esac
# SUSFS is a KernelSU feature; without a backend there is nothing to enable.
if [ "${KSU_BACKEND}" = "none" ]; then
    SUSFS=0
fi

# NOMOUNT=1 integrates the NoMount path-redirection subsystem.
NOMOUNT="${NOMOUNT:-0}"
case "${NOMOUNT}" in
    1|true|TRUE|yes|y|Y|on) NOMOUNT=1 ;;
    *) NOMOUNT=0 ;;
esac

# BBG=1 enables Baseband Guard radio and calibration protection; BBG=0 omits it.
BBG="${BBG:-1}"
case "${BBG}" in
    1|true|TRUE|yes|y|Y|on) BBG=1 ;;
    *) BBG=0 ;;
esac

KERNEL_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "${KERNEL_DIR}"

OUT_DIR="out_${TARGET_OS}"
ARCH=arm64
SUBARCH=arm64
CROSS_COMPILE="aarch64-linux-gnu-"
CROSS_COMPILE_ARM32="arm-linux-gnueabi-"
JOBS="${JOBS:-$(nproc)}"
CC_COMPILER="clang"
HOSTCC_COMPILER="clang"

# Reuse compiled objects between Actions runs.  The compiler is downloaded
# fresh on every runner, so its mtime cannot be part of the cache key; use the
# fixed toolchain version instead.
if [ "${USE_CCACHE:-0}" = "1" ]; then
    if ! command -v ccache >/dev/null 2>&1; then
        echo "[!] USE_CCACHE=1 but ccache was not found; building without it"
    else
        export CCACHE_DIR="${CCACHE_DIR:-${HOME}/.cache/ccache}"
        export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-2G}"
        export CCACHE_COMPRESS="${CCACHE_COMPRESS:-true}"
        export CCACHE_COMPILERCHECK="${CCACHE_COMPILERCHECK:-string:AOSP-clang-r487747c}"
        export CCACHE_BASEDIR="${CCACHE_BASEDIR:-${KERNEL_DIR}}"
        CC_COMPILER="ccache clang"
        HOSTCC_COMPILER="ccache clang"
        echo "[*] ccache enabled: $(ccache --version | head -n 1)"
        echo "[*] ccache dir: ${CCACHE_DIR}"
    fi
fi

if [ -d "${HOME}/toolchain/bin" ]; then
    export PATH="${HOME}/toolchain/bin:${PATH}"
elif [ -d "${HOME}/clang/bin" ]; then
    export PATH="${HOME}/clang/bin:${PATH}"
fi

MAKE_OPTS=(
    -j"${JOBS}"
    O="${OUT_DIR}"
    ARCH="${ARCH}"
    SUBARCH="${SUBARCH}"
    LLVM=1
    LLVM_IAS=1
    CC="${CC_COMPILER}"
    HOSTCC="${HOSTCC_COMPILER}"
    CROSS_COMPILE="${CROSS_COMPILE}"
    CROSS_COMPILE_ARM32="${CROSS_COMPILE_ARM32}"
)

echo "==========================================="
echo " Building ${DEVICE_NAME} for ${TARGET_OS}"
echo " Parallel jobs: ${JOBS}"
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

# HyperOS panel tuning. The AOSP/LineageOS target keeps the source DTS
# unchanged; only the HyperOS vendor target applies the vendor panel values.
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
# KernelSU backend
# ==========================================
# Two backends are supported.  SukiSU Nova gets the branch-link (no SUSFS)
# or the SUSFS inline hooks; BakaSU gets the SUSFS inline hooks or its own
# manual hook mode.  The kernel side carries the hook sites both expect.
SUKISU_REPO="https://git.nya.shirkneko.top:20003/shirkneko/SukiSU.git"
SUKISU_REF="${SUKISU_REF:-builtin}"
BAKASU_REPO="https://github.com/Baka-SU/BakaSU.git"
BAKASU_REF="${BAKASU_REF:-main}"

# Follow the upstream branch tip on every build.  The resolved commit is
# printed so the build log still records exactly what was compiled.
clone_ref_repo() {
    repo="$1"
    ref="$2"
    dir="$3"

    rm -rf "${dir}"
    if ! git clone --depth=1 --branch "${ref}" "${repo}" "${dir}"; then
        echo "[!] unable to clone ${ref} from ${repo}" >&2
        return 1
    fi
    echo "[*] ${dir}: $(git -C "${dir}" rev-parse --short=9 HEAD) ($(git -C "${dir}" log -1 --format=%s))"
}

if [ "${KSU_BACKEND}" != "none" ]; then
    echo "==========================================="
    echo " [*] Initializing KernelSU (${KSU_BACKEND})"
    echo "==========================================="
    rm -rf KernelSU
    case "${KSU_BACKEND}" in
    sukisu)
        if ! clone_ref_repo "${SUKISU_REPO}" "${SUKISU_REF}" KernelSU; then
            echo "[!] SukiSU source is unavailable; refusing to build" >&2
            exit 1
        fi

        # 4.19 has no path_mount(); the private remount of "/" is optional
        # hardening, so drop the call instead of pulling in a 5.12 API.
        python3 - KernelSU/kernel/infra/su_mount_ns.c <<'PYSMN'
import sys
p = sys.argv[1]
s = open(p).read()
old = "\tint pm_ret = path_mount(NULL, &root_path, NULL, MS_PRIVATE | MS_REC, NULL);\n"
new = "\tint pm_ret = 0; /* 4.19: no path_mount() */\n"
if old in s:
    s = s.replace(old, new)
    open(p, 'w').write(s)
    print('[*] su_mount_ns.c patched for 4.19')
PYSMN
        # Official builtin currently calls the 5.x two-argument access_ok()
        # form.  4.19 still needs the explicit access type.
        python3 - KernelSU/kernel/extension/kpm/kpm.c <<'PYKPM'
import sys
p = sys.argv[1]
s = open(p).read()
old = "if (!access_ok(u64_to_user_ptr(cmd.result_code), sizeof(result)))"
new = "if (!access_ok(VERIFY_READ, u64_to_user_ptr(cmd.result_code), sizeof(result)))"
if old in s:
    s = s.replace(old, new)
    open(p, 'w').write(s)
    print('[*] kpm.c access_ok patched for 4.19')
PYKPM
        # The policy pointer locals are only used by the >=5.10 branch; the
        # 4.19 policy path does not touch them and -Werror rejects them.
        python3 - KernelSU/kernel/selinux/rules.c <<'PYRULES'
import sys
p = sys.argv[1]
s = open(p).read()
old = "    struct selinux_policy *pol, *old_pol;"
new = "    struct selinux_policy *pol __maybe_unused, *old_pol __maybe_unused;"
if old in s:
    s = s.replace(old, new)
    open(p, 'w').write(s)
    print('[*] selinux/rules.c unused locals patched for 4.19')
PYRULES
        # The official builtin-new SUSFS path relies on input.c to call this
        # handler, but the handler never checks the runtime input-hook gate.
        # Count only real key-down events, and stop as soon as post-fs-data
        # disables the early-boot volume-key safe-mode detector.
        python3 - KernelSU/kernel/runtime/ksud_integration.c <<'PYINP'
import re
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
start = s.find('int ksu_handle_input_handle_event(')
if start >= 0:
    end = s.find('\n}\n', start)
    if end >= 0:
        chunk = s[start:end]
        if 'ksu_input_hook_active()' not in chunk:
            m = re.search(r'\n([ \t]*)static int vol_down_cnt = 0;[ \t]*\n\n', chunk)
            if m:
                indent = m.group(1)
                insert = '\n' + indent + 'if (!ksu_input_hook_active())\n' + indent + '    return 0;\n'
                chunk = chunk[:m.end()] + insert + chunk[m.end():]
        chunk = chunk.replace('|| !*value)', '|| *value != 1)', 1)
        s = s[:start] + chunk + s[end:]
        open(p, 'w', encoding='utf-8').write(s)
        print('[*] input safe-mode handler patched for 4.19')
PYINP
        # SukiSU's ksu_is_safe_mode() returns false on the first post-boot
        # query but leaves already_checked clear.  A later volume-key count
        # can then set safe_mode_flag and the manager reports a false Safe
        # mode.  Latch the early-boot decision so it cannot flip later.
        python3 - KernelSU/kernel/runtime/ksud.c KernelSU/kernel/runtime/ksud_integration.c <<'PYSAFE'
import sys
for p in sys.argv[1:]:
    s = open(p, encoding='utf-8').read()
    old = "static bool already_checked = false;\n\tif (already_checked)\n\t\treturn true;\n"
    new = "static bool already_checked = false;\n\tstatic bool decided = false;\n\n\tif (already_checked)\n\t\treturn true;\n\tif (decided)\n\t\treturn false;\n\tdecided = true;\n"
    if old in s:
        s = s.replace(old, new, 1)
        open(p, 'w', encoding='utf-8').write(s)
        print('[*] safe-mode decision latched in', p)
    else:
        print('[!] safe-mode pattern not found in', p)
PYSAFE
        ;;
    bakasu)
        if ! clone_ref_repo "${BAKASU_REPO}" "${BAKASU_REF}" KernelSU; then
            echo "[!] BakaSU source is unavailable; refusing to build" >&2
            exit 1
        fi

        SMN=KernelSU/kernel/infra/su_mount_ns.c
        if [ -f "${SMN}" ]; then
            # uapi/linux/mount.h was only split out in 5.2.
            sed -i 's|#include <uapi/linux/mount.h>|#include <linux/mount.h>|' "${SMN}"
            sed -i 's#int pm_ret = path_mount(NULL, &root_path, NULL, MS_PRIVATE | MS_REC, NULL);#int pm_ret = 0; /* 4.19: no path_mount() */#' "${SMN}"
        fi
        ;;
    esac

    rm -f drivers/kernelsu
    ln -sfn ../KernelSU/kernel drivers/kernelsu
    grep -q "kernelsu" drivers/Makefile || \
        printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
    grep -q 'drivers/kernelsu/Kconfig' drivers/Kconfig || \
        sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' drivers/Kconfig
    KSU_OK=1
fi

# NoMount is a VFS path-redirection subsystem, independent of the root
# backend.  Its own setup script wires it into fs/; do the same here so a
# fresh checkout builds the same way.
if [ "${NOMOUNT}" = "1" ]; then
    echo "==========================================="
    echo " [*] Initializing NoMount"
    echo "==========================================="
    NOMOUNT_REF="${NOMOUNT_REF:-master}"
    if ! clone_ref_repo "https://github.com/maxsteeel/nomount" "${NOMOUNT_REF}" NoMount; then
        echo "[!] NoMount clone failed"
        exit 1
    fi
    if [ ! -d NoMount/kernel/src ]; then
        echo "[!] NoMount/kernel/src missing"
        exit 1
    fi
    rm -f fs/nomount
    ln -sfn ../NoMount/kernel/src fs/nomount
    grep -q "nomount" fs/Makefile || \
        printf '\nobj-$(CONFIG_NOMOUNT) += nomount/\n' >> fs/Makefile
    if ! grep -q 'source "fs/nomount/Kconfig"' fs/Kconfig; then
        python3 - <<'NMK'
p = 'fs/Kconfig'
s = open(p, encoding='utf-8').read()
i = s.rfind('endmenu')
if i < 0:
    raise SystemExit('no endmenu in fs/Kconfig')
s = s[:i] + 'source "fs/nomount/Kconfig"\n\n' + s[i:]
open(p, 'w', encoding='utf-8').write(s)
NMK
    fi
    echo "[+] NoMount wired into fs/"
else
    # Drop wiring left by an earlier local build, so NOMOUNT=0 is deterministic.
    rm -f fs/nomount
    sed -i '/obj-\$(CONFIG_NOMOUNT) += nomount\//d' fs/Makefile
    sed -i '/source "fs\/nomount\/Kconfig"/d' fs/Kconfig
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
    # MILLET_BINDER_GKI reaches into binder internals that 4.19 keeps
    # private to drivers/android/binder.c, so the tree does not build it.
    # MILLET_BINDER uses the non-GKI OEM binder hooks instead; binder.c
    # provides oem_register_binder_hook() and calls the hook set from the
    # transaction, reply, wait and buffer-allocation paths.
    cfg_set \
        'CONFIG_LSM="lockdown,yama,loadpin,safesetid,integrity,selinux,smack,tomoyo,apparmor,bpf"' \
        'CONFIG_MIHW=y' \
        'CONFIG_ANDROID_VENDOR_HOOKS=y' \
        'CONFIG_MILLET_CORE=y' \
        'CONFIG_MILLET_CGROUP=y' \
        'CONFIG_MILLET_SIG=y' \
        'CONFIG_MILLET_PKG=y' \
        'CONFIG_MILLET_HS=y' \
        'CONFIG_MI_MEM_ENGINE=y' \
        'CONFIG_MILLET_BINDER=y' \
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
# KernelSU configuration.  SukiSU Nova hooks syscalls by rewriting call sites
# and the syscall table, so it needs neither kprobes nor a kprobe-capable
# config; its non-SUSFS backend is the ARM64 branch-link one.  BakaSU either
# drives the SUSFS inline hooks or its own manual hooks.
if [ "${KSU_OK:-0}" = "1" ]; then
    cfg_set \
        'CONFIG_KALLSYMS=y' \
        'CONFIG_KALLSYMS_ALL=y' \
        'CONFIG_KSU=y' \
        '# CONFIG_KSU_DEBUG is not set'

    if [ "${KSU_BACKEND}" = "sukisu" ]; then
        cfg_set \
            '# CONFIG_KSU_HACK_ARM64_BRANCH_LINK is not set' \
            '# CONFIG_KSU_TAMPER_SYSCALL_TABLE is not set' \
            '# CONFIG_KPM is not set'

        if [ "${SUSFS}" = "1" ]; then
            cfg_set \
                'CONFIG_KSU_SUSFS=y' \
                'CONFIG_KSU_SUSFS_INLINE_HOOK=y' \
                'CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y' \
                'CONFIG_KSU_SUSFS_SUS_PATH=y' \
                'CONFIG_KSU_SUSFS_SUS_MOUNT=y' \
                'CONFIG_KSU_SUSFS_SUS_KSTAT=y' \
                'CONFIG_KSU_SUSFS_SPOOF_UNAME=y' \
                'CONFIG_KSU_SUSFS_ENABLE_LOG=y' \
                'CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y' \
                'CONFIG_KSU_SUSFS_OPEN_REDIRECT=y' \
                'CONFIG_KSU_SUSFS_SUS_MAP=y' \
                'CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y'
        else
            cfg_set \
                '# CONFIG_KSU_SUSFS is not set' \
                'CONFIG_KSU_HACK_ARM64_BRANCH_LINK=y'
        fi
    else
        cfg_set 'CONFIG_HOMOKERNEL_KSU_BAKASU=y'

        if [ "${SUSFS}" = "1" ]; then
            cfg_set \
                '# CONFIG_KSU_TRACEPOINT_HOOK is not set' \
                '# CONFIG_KSU_MANUAL_HOOK is not set' \
                'CONFIG_KSU_SUSFS=y' \
                'CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y' \
                'CONFIG_KSU_SUSFS_SUS_PATH=y' \
                'CONFIG_KSU_SUSFS_SUS_MOUNT=y' \
                'CONFIG_KSU_SUSFS_SUS_KSTAT=y' \
                'CONFIG_KSU_SUSFS_SPOOF_UNAME=y' \
                'CONFIG_KSU_SUSFS_ENABLE_LOG=y' \
                'CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y' \
                'CONFIG_KSU_SUSFS_OPEN_REDIRECT=y' \
                'CONFIG_KSU_SUSFS_SUS_MAP=y' \
                'CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y'
        else
            cfg_set \
                '# CONFIG_KSU_SUSFS is not set' \
                '# CONFIG_KSU_TRACEPOINT_HOOK is not set' \
                'CONFIG_KSU_MANUAL_HOOK=y' \
                'CONFIG_KSU_MANUAL_HOOK_AUTO_SETUID_HOOK=y' \
                'CONFIG_KSU_MANUAL_HOOK_AUTO_INITRC_HOOK=y' \
                'CONFIG_KSU_MANUAL_HOOK_AUTO_INPUT_HOOK=y' \
                'CONFIG_KPROBES=y'
        fi
    fi
fi

# NoMount's Kconfig selects KEYS by itself; only the main symbol has to be
# set here.
if [ "${NOMOUNT}" = "1" ]; then
    cfg_set 'CONFIG_NOMOUNT=y'
fi

# /vendor ships its .ko files built against the stock kernel's
# module_layout CRC.  This tree's struct module differs from that build in
# a way the loader rejects, so every module fails with "disagrees about
# version of symbol module_layout" and wifi, audio and the rest stay dark
# even though the hardware comes up.  Drop symbol versioning so the
# loader stops comparing CRCs.
cfg_set \
    '# CONFIG_MODVERSIONS is not set'

# On thyme protect device-specific UFS data, not generic firmware images.
# It registers through DEFINE_LSM with a cred blob, so it has to be listed in
# CONFIG_LSM; without that the kernel disables the LSM and the Makefile
# refuses to build.  The list is set here so both targets get it.
BBG_LSM_BASE='lockdown,yama,loadpin,safesetid,integrity,selinux,smack,tomoyo,apparmor,bpf'
if [ "${BBG}" = "1" ]; then
    cfg_set \
        'CONFIG_BBG=y' \
        'CONFIG_BBG_THYME_DEVICE_ONLY=y' \
        '# CONFIG_BBG_BLOCK_BOOT is not set' \
        '# CONFIG_BBG_BLOCK_RECOVERY is not set' \
        "CONFIG_LSM=\"${BBG_LSM_BASE},baseband_guard\""
else
    cfg_set \
        '# CONFIG_BBG is not set' \
        '# CONFIG_BBG_THYME_DEVICE_ONLY is not set' \
        '# CONFIG_BBG_BLOCK_BOOT is not set' \
        '# CONFIG_BBG_BLOCK_RECOVERY is not set' \
        "CONFIG_LSM=\"${BBG_LSM_BASE}\""
fi

cfg_set \
    'CONFIG_PSTORE=y' \
    'CONFIG_PSTORE_CONSOLE=y' \
    'CONFIG_PSTORE_PMSG=y' \
    'CONFIG_PSTORE_RAM=y' \
    'CONFIG_SOFTLOCKUP_DETECTOR=y' \
    'CONFIG_DETECT_HUNG_TASK=y' \
    'CONFIG_WQ_WATCHDOG=y'

# Xiaomi's /sys/bootinfo interface (powerup_reason / poweroff_reason).  The
# vendor poweroffm64 daemon reads it on every charger boot and aborts init
# when the nodes are missing (USB plug/unplug -> SIGABRT -> reboot).
cfg_set \
    'CONFIG_BOOT_INFO=y'

# kona-perf_defconfig leaves the QCA6390 behind: kona only carries
# CNSS_QCA6390 in its iot variants.  Without it cnss2 has no driver to
# bind, so both WiFi and Bluetooth stay dead while the rest of the system
# comes up.  thyme ships that part, so turn it on for both targets.
cfg_set \
    'CONFIG_CNSS_QCA6390=y' \
    'CONFIG_ZRAM_WRITEBACK=y'

# Identify the build. Keep LOCALVERSION_AUTO so the version carries the git
# short hash, but version the tree-scoped suffix off: the KernelSU checkout and
# its symlink are created during the build, so the working tree is always dirty
# and setlocalversion would append a stray -dirty marker.
if ! grep -q '^CONFIG_LOCALVERSION=' "${OUT_DIR}/.config"; then
    echo 'CONFIG_LOCALVERSION="-homokernel"' >> "${OUT_DIR}/.config"
else
    sed -i 's|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION="-homokernel"|' "${OUT_DIR}/.config"
fi
sed -i 's|^# CONFIG_LOCALVERSION_AUTO is not set|CONFIG_LOCALVERSION_AUTO=y|' "${OUT_DIR}/.config"
grep -q '^CONFIG_LOCALVERSION_AUTO=y' "${OUT_DIR}/.config" || \
    echo 'CONFIG_LOCALVERSION_AUTO=y' >> "${OUT_DIR}/.config"

# setlocalversion appends -dirty whenever the working tree is modified, and this
# build always modifies drivers/Makefile and drivers/Kconfig to wire in the
# KernelSU tree. Keep the short hash but never report dirty.
if [ -f scripts/setlocalversion ] && ! grep -q 'LOCALVERSION_NO_DIRTY' scripts/setlocalversion; then
    sed -i 's|printf .%s. -dirty|: # LOCALVERSION_NO_DIRTY|' scripts/setlocalversion
fi

if [ "${KSU_BACKEND}" = "none" ]; then
    cfg_set '# CONFIG_KSU is not set'
fi

echo "[*] olddefconfig"
make "${MAKE_OPTS[@]}" olddefconfig

if [ "${BBG}" = 1 ]; then
    for sym in BBG SECURITY_SELINUX; do
        grep -qx "CONFIG_${sym}=y" "${OUT_DIR}/.config" || {
            echo "[!] Required CONFIG_${sym} is missing"; exit 1;
        }
    done
    grep -Fxq "CONFIG_LSM=\"${BBG_LSM_BASE},baseband_guard\"" "${OUT_DIR}/.config" || {
        echo "[!] Baseband Guard LSM configuration changed"; exit 1;
    }
    if [ "${DEVICE_NAME}" = thyme ]; then
        grep -qx 'CONFIG_BBG_THYME_DEVICE_ONLY=y' "${OUT_DIR}/.config" || {
            echo "[!] Missing thyme device-only BBG policy"; exit 1;
        }
    fi
fi

# A SukiSU build that silently loses CONFIG_KSU produces a kernel with no
# root interface while still booting, which is hard to diagnose on device.
if [ "${KSU_OK:-0}" = "1" ]; then
    if ! grep -q '^CONFIG_KSU=y' "${OUT_DIR}/.config"; then
        echo "[!] CONFIG_KSU did not survive olddefconfig; refusing to build"
        grep -E 'KSU' "${OUT_DIR}/.config" || true
        exit 1
    fi
    echo "[*] CONFIG_KSU=y confirmed"
fi

echo "[*] Building kernel..."
make "${MAKE_OPTS[@]}"

if [ "${USE_CCACHE:-0}" = "1" ] && command -v ccache >/dev/null 2>&1; then
    ccache --show-stats
fi

echo "[+] Done."
ls -l "${OUT_DIR}/arch/arm64/boot/Image" "${OUT_DIR}/arch/arm64/boot/dtb" 2>/dev/null || true