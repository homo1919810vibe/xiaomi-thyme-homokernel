// SPDX-License-Identifier: GPL-2.0
/*
 * World-readable status node for the KernelSU integration.
 *
 * Without root, /proc/kallsyms and dmesg are unreadable, so this node exposes
 * just enough state to tell whether the KSU code is linked and whether its
 * hook entry points resolved. It lives under /proc/net because the SELinux
 * label on that directory allows the shell domain to read it.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>
#include <linux/kallsyms.h>
#include <linux/sched.h>
#include <net/net_namespace.h>
#include <linux/atomic.h>

#ifdef CONFIG_KSU
extern struct cred *ksu_cred;
#endif

static int homok_ksu_show(struct seq_file *m, void *v)
{
	seq_puts(m, "homok ksu status\n");

#ifdef CONFIG_KSU
	seq_puts(m, "config_ksu: y\n");
#else
	seq_puts(m, "config_ksu: n\n");
#endif

#ifdef CONFIG_KPROBES
	seq_puts(m, "config_kprobes: y\n");
#else
	seq_puts(m, "config_kprobes: n\n");
#endif

#ifdef CONFIG_KRETPROBES
	seq_puts(m, "config_kretprobes: y\n");
#else
	seq_puts(m, "config_kretprobes: n\n");
#endif

#ifdef CONFIG_KALLSYMS
	seq_puts(m, "config_kallsyms: y\n");
#else
	seq_puts(m, "config_kallsyms: n\n");
#endif

	seq_printf(m, "sym_ksu_handle_sys_reboot: %s\n",
		   kallsyms_lookup_name("ksu_handle_sys_reboot") ? "present" : "missing");
	seq_printf(m, "sym_ksu_handle_execveat_sucompat: %s\n",
		   kallsyms_lookup_name("ksu_handle_execveat_sucompat") ? "present" : "missing");
	seq_printf(m, "sym_kernelsu_init: %s\n",
		   kallsyms_lookup_name("kernelsu_init") ? "present" : "missing");
	seq_printf(m, "sym_ksu_handle_prctl: %s\n",
		   kallsyms_lookup_name("ksu_handle_prctl") ? "present" : "missing");
	seq_printf(m, "sym_kp_ksud_execve: %s\n",
		   kallsyms_lookup_name("kp_ksud_execve") ? "present" : "missing");

#ifdef CONFIG_KSU
	seq_printf(m, "ksu_cred_initialised: %s\n", ksu_cred ? "yes" : "no");
#endif

	seq_printf(m, "caller_uid: %u\n", current_uid().val);

	return 0;
}

static int homok_ksu_open(struct inode *inode, struct file *file)
{
	return single_open(file, homok_ksu_show, NULL);
}

static const struct file_operations homok_ksu_fops = {
	.owner = THIS_MODULE,
	.open = homok_ksu_open,
	.read = seq_read,
	.llseek = seq_lseek,
	.release = single_release,
};

static int __init homok_ksu_status_init(void)
{
	struct proc_dir_entry *entry;

	entry = proc_create("homok_ksu_status", 0444, init_net.proc_net,
			    &homok_ksu_fops);
	if (!entry) {
		pr_err("homok_ksu_status: failed to create net proc entry\n");
		return -ENOMEM;
	}

	pr_info("homok_ksu_status: created /proc/net/homok_ksu_status\n");
	return 0;
}

device_initcall(homok_ksu_status_init);
MODULE_LICENSE("GPL v2");
