#include <linux/version.h>
#include <linux/kernel.h>
#include <linux/cred.h>
#include <linux/lsm_hooks.h>
#include <linux/security.h>
#include <linux/errno.h>
#include <linux/string.h>
#include <linux/binfmts.h>

#include "tracing.h"

/*
 * SECINITSID_KERNEL: the SID every task carries before SELinux policy is
 * loaded, and the SID security_context_to_sid_core() returns for an unknown
 * context while no policy is loaded yet.
 */
#define BBG_INITIAL_SID	1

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
 * Resolve a SELinux context string to a SID.  Returns 0 unless the policy
 * is loaded and really knows that context: before policy load the initial
 * SID (1) is returned for anything unknown, which must not be compared
 * against task SIDs because every task still has the initial SID then.
 */
static u32 bbg_ctx_sid(const char *ctx)
{
	u32 sid = 0;

	if (security_secctx_to_secid(ctx, strlen(ctx), &sid))
		return 0;

	return sid > BBG_INITIAL_SID ? sid : 0;
}

/*
 * Mark a process as untrusted when it is (or was just) in a root-manager
 * SELinux domain.  Only public security APIs are used, so the module does
 * not depend on SELinux private headers.
 *
 * The sids are cached once policy is loaded; before that every task has the
 * initial SID and the lookup above returns 0, so nothing is marked.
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
		su_sid = bbg_ctx_sid("u:r:su:s0");
	if (!magisk_sid)
		magisk_sid = bbg_ctx_sid("u:r:magisk:s0");
	if (!ksu_sid)
		ksu_sid = bbg_ctx_sid("u:r:ksu:s0");

	if (!su_sid && !magisk_sid && !ksu_sid)
		return 0;

	security_cred_getsecid(current_cred(), &old_sid);
	security_cred_getsecid(bprm->cred, &new_sid);

	/* Before policy load every task carries the initial SID.  Do not let
	 * that compare equal to a cached root-manager SID and taint init. */
	if (old_sid <= BBG_INITIAL_SID && new_sid <= BBG_INITIAL_SID)
		return 0;

	if ((su_sid && (old_sid == su_sid || new_sid == su_sid)) ||
	    (magisk_sid && (old_sid == magisk_sid || new_sid == magisk_sid)) ||
	    (ksu_sid && (old_sid == ksu_sid || new_sid == ksu_sid))) {
		new_tsec->is_untrusted_process = 1;
		pr_info("baseband_guard: pid %d marked untrusted (sid %u -> %u)\n",
			current->pid, old_sid, new_sid);
	}

	return 0;
}
