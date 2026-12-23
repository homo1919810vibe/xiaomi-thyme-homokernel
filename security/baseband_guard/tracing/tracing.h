#ifndef _BBG_TRACING_H_
#define _BBG_TRACING_H_

#include <linux/cred.h>
#include <linux/lsm_hooks.h>

struct bbg_cred_security_struct {
	unsigned is_untrusted_process:1;	/* spawned from a root manager */
};

#ifdef BBG_USE_DEFINE_LSM
extern struct lsm_blob_sizes bbg_blob_sizes;

static __maybe_unused inline struct bbg_cred_security_struct *
bbg_cred(const struct cred *cred)
{
	if (!cred || !cred->security)
		return NULL;
	return cred->security + bbg_blob_sizes.lbs_cred;
}
#else
/*
 * Without a cred blob there is nowhere to keep the flag, so the module
 * cannot tell trusted from untrusted processes.  Report "trusted" rather
 * than aliasing another LSM's cred struct.
 */
static __maybe_unused inline struct bbg_cred_security_struct *
bbg_cred(const struct cred *cred)
{
	return NULL;
}
#endif

/*
 * A trusted process is any process that was not forked/exec'd from a root
 * manager domain (su, magisk, kernelsu).  System daemons such as fsck,
 * ueventd, the boot HAL and update_engine stay trusted, so they keep their
 * normal access to the block devices the kernel hands them.
 */
static __maybe_unused inline int current_process_trusted(void)
{
	struct bbg_cred_security_struct *bbg_tsec;

	bbg_tsec = bbg_cred(current_cred());
	if (!bbg_tsec)
		return 1;

	return !bbg_tsec->is_untrusted_process;
}

#endif
