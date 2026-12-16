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
 * Only device-unique partitions are protected.  These hold calibration,
 * identity or modem-runtime data that cannot be downloaded from a public
 * firmware image and must be backed up per device.  Everything else,
 * including boot/super/vbmeta, is left writable so OTA and TWRP flashing
 * continue to work.
 */
static const char * const blacklist_names[] = {
	"persist", "persistbak",
	"modemst1", "modemst2",
	"mdm1m9kefs1", "mdm1m9kefs2", "mdm1m9kefs3", "mdm1m9kefsc",
	"fsg", "fsc",
	"devinfo",
#ifdef CONFIG_BBG_BLOCK_BOOT
	"boot", "init_boot",
	"vendor_boot", "vendor_kernel_boot",
#endif
#ifdef CONFIG_BBG_BLOCK_RECOVERY
	"recovery",
#endif
};
static const size_t blacklist_cnt = ARRAY_SIZE(blacklist_names);
