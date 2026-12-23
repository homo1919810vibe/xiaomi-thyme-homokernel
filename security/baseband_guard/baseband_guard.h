#define BB_ENFORCING 1

#ifdef CONFIG_BBG_DEBUG
#define BB_DEBUG 1
#else
#define BB_DEBUG 0
#endif

#define bb_pr(fmt, ...)    pr_debug("baseband_guard: " fmt, ##__VA_ARGS__)
#define bb_pr_rl(fmt, ...) pr_info_ratelimited("baseband_guard: " fmt, ##__VA_ARGS__)

#define BB_BYNAME_DIR "/dev/block/by-name"

/*
 * Allowlist, not a blacklist: anything not named here is refused for an
 * untrusted process.  Trusted processes (everything not spawned from a root
 * manager) bypass the check entirely, see current_process_trusted().
 *
 * The list keeps in-system flashing possible: boot/dtbo/vendor_boot/vbmeta
 * are writable so a kernel or an OTA can be installed from Android, and
 * "super" is listed for the same reason.  The dynamic partitions are listed
 * too because a vendor tool may address them by name before they are mapped.
 */
static const char * const allowlist_names[] = {
#ifndef CONFIG_BBG_BLOCK_BOOT
	"boot", "init_boot",
	"vendor_boot", "vendor_kernel_boot",
#endif
	"dtbo",
	"userdata", "cache", "metadata", "misc",
	"vbmeta", "vbmeta_system", "vbmeta_vendor",
	"super",
	"system", "vendor", "product", "system_ext", "odm",
#ifndef CONFIG_BBG_BLOCK_RECOVERY
	"recovery"
#endif
};
static const size_t allowlist_cnt = ARRAY_SIZE(allowlist_names);
