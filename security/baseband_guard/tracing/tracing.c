#include <linux/version.h>
#include <linux/kernel.h>
#include <linux/cred.h>
#include <linux/lsm_hooks.h>
#include <linux/security.h>
#include <linux/errno.h>
#include <linux/string.h>
#include <linux/binfmts.h>

#include "tracing.h"

int bb_cred_prepare(struct cred *new, const struct cred *old, gfp_t gfp);
void bb_cred_transfer(struct cred *new, const struct cred *old);
int bb_bprm_set_creds(struct linux_binprm *bprm);

#ifdef BBG_USE_DEFINE_LSM
struct lsm_blob_sizes bbg_blob_sizes __lsm_ro_after_init = {
	.lbs_cred = sizeof(struct bbg_cred_security_struct),
};
#endif

int bb_cred_prepare(struct cred *new, const struct cred *old,
		    gfp_t gfp)
{
	const struct bbg_cred_security_struct *old_tsec = bbg_cred(old);
	struct bbg_cred_security_struct *tsec = bbg_cred(new);

	if (!tsec || !old_tsec)
		return 0;

	*tsec = *old_tsec;
	return 0;
}

void bb_cred_transfer(struct cred *new, const struct cred *old)
{
	const struct bbg_cred_security_struct *old_tsec = bbg_cred(old);
	struct bbg_cred_security_struct *tsec = bbg_cred(new);

	if (!tsec || !old_tsec)
		return;

	*tsec = *old_tsec;
}

/*
 * Mark a process as untrusted when it is (or was just) in a root-manager
 * SELinux domain.  Only public security APIs are used, so the module does
 * not depend on SELinux private headers.
 *
 * The sids are cached once resolved; a failed lookup is retried on the next
 * execve because policy may not be loaded yet on the first ones.
 */
int bb_bprm_set_creds(struct linux_binprm *bprm)
{
	static u32 su_sid, magisk_sid, ksu_sid;
	u32 old_sid = 0, new_sid = 0;
	struct bbg_cred_security_struct *new_tsec = bbg_cred(bprm->cred);
	const struct bbg_cred_security_struct *old_tsec =
		bbg_cred(current_cred());

	if (!new_tsec)
		return 0;

	new_tsec->is_untrusted_process =
		old_tsec ? old_tsec->is_untrusted_process : 0;
	if (new_tsec->is_untrusted_process)
		return 0;

	if (!su_sid)
		security_secctx_to_secid("u:r:su:s0", strlen("u:r:su:s0"),
					 &su_sid);
	if (!magisk_sid)
		security_secctx_to_secid("u:r:magisk:s0",
					 strlen("u:r:magisk:s0"), &magisk_sid);
	if (!ksu_sid)
		security_secctx_to_secid("u:r:ksu:s0", strlen("u:r:ksu:s0"),
					 &ksu_sid);

	if (!su_sid && !magisk_sid && !ksu_sid)
		return 0;

	security_cred_getsecid(current_cred(), &old_sid);
	security_cred_getsecid(bprm->cred, &new_sid);

	if ((su_sid && (old_sid == su_sid || new_sid == su_sid)) ||
	    (magisk_sid && (old_sid == magisk_sid || new_sid == magisk_sid)) ||
	    (ksu_sid && (old_sid == ksu_sid || new_sid == ksu_sid))) {
		new_tsec->is_untrusted_process = 1;
		pr_info("baseband_guard: pid %d marked untrusted (sid %u -> %u)\n",
			current->pid, old_sid, new_sid);
	}

	return 0;
}
