/*
 * dsh_bootled.c - drive an LED from kernel space to make boot progress
 * observable without a working console.
 *
 * Why this exists
 * ---------------
 * On thyme every console channel is unusable while bringing up a
 * MIUI/HyperOS boot:
 *
 *   - /proc/last_kmsg does not exist on 4.19
 *   - pstore console needs a ramoops region; HyperOS's DTB has none, and
 *     ramoops_memreserve=4M only reserves memory, so no backend ever
 *     registers and /sys/fs/pstore stays empty
 *   - the UART is not routed to the USB port on a retail unit
 *   - the display is not up until late, so a splash-screen reboot is
 *     indistinguishable from an early panic
 *
 * A kernel thread blinking an LED leaves a trace the eye can read: the
 * pattern tells how far the kernel got, and a pattern that freezes at a
 * particular count tells exactly which initcall hung.
 *
 * How it works
 * ------------
 * The LED is looked up by walking the LED list (led_cdev->node) against
 * led_cdev->dev->name, because drivers/leds keeps its class pointer
 * private.  Brightness goes through led_cdev->brightness_set(), the
 * callback the LED driver guarantees will not sleep, so nothing here can
 * block: led_set_brightness() queues the LED's own set_brightness_work and
 * waits for it whenever the LED is suspended or software-blinking, which
 * a single-threaded loop could never let run.
 *
 * Written against 4.19; needs CONFIG_LEDS_TRIGGERS for the LED list.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/kthread.h>
#include <linux/delay.h>
#include <linux/leds.h>
#include <linux/string.h>

/*
 * 4.19 keeps the LED list and the extra LED core entry points in
 * drivers/leds/leds.h, which is not exported to modules.  Only what this
 * file actually needs is declared here.
 */
extern struct rw_semaphore leds_list_lock;
extern struct list_head leds_list;

static int enable;
module_param(enable, int, 0644);
MODULE_PARM_DESC(enable, "Blink an LED from a kernel thread (default 0)");

static unsigned int interval_ms = 8;
module_param(interval_ms, uint, 0644);
MODULE_PARM_DESC(interval_ms, "Half-period of the blink in ms (default 8)");

static char *led_name = "white";
module_param(led_name, charp, 0644);
MODULE_PARM_DESC(led_name, "LED name in /sys/class/leds (default white)");

static struct task_struct *blink_task;
static struct led_classdev *blink_led;
static int blink_on;

static void dsh_led_set(int on)
{
	if (blink_led && blink_led->brightness_set)
		blink_led->brightness_set(blink_led, on ? LED_FULL : LED_OFF);
}

static int dsh_blink(void *unused)
{
	unsigned int half;

	while (!kthread_should_stop()) {
		half = interval_ms ? interval_ms : 1;
		blink_on = !blink_on;
		dsh_led_set(blink_on);
		msleep(half);
	}

	dsh_led_set(0);
	return 0;
}

static struct led_classdev *dsh_find_led(const char *name)
{
	struct led_classdev *led_cdev;

	down_read(&leds_list_lock);
	list_for_each_entry(led_cdev, &leds_list, node) {
		if (led_cdev->dev && dev_name(led_cdev->dev) &&
		    !strcmp(dev_name(led_cdev->dev), name)) {
			up_read(&leds_list_lock);
			return led_cdev;
		}
	}
	up_read(&leds_list_lock);

	return NULL;
}

static int __init dsh_bootled_init(void)
{
	if (!enable)
		return 0;

	if (!led_name || !*led_name)
		return -EINVAL;

	blink_led = dsh_find_led(led_name);
	if (!blink_led) {
		pr_warn("dsh_bootled: no LED named \"%s\"\n", led_name);
		return 0;
	}

	if (!blink_led->brightness_set) {
		pr_warn("dsh_bootled: \"%s\" has no non-sleeping brightness_set\n",
			led_name);
		blink_led = NULL;
		return 0;
	}

	blink_task = kthread_run(dsh_blink, NULL, "dsh_bootled");
	if (IS_ERR(blink_task)) {
		pr_warn("dsh_bootled: kthread_run failed: %ld\n",
			PTR_ERR(blink_task));
		blink_task = NULL;
		blink_led = NULL;
		return 0;
	}

	pr_info("dsh_bootled: blinking \"%s\" every %u ms\n",
		led_name, interval_ms);
	return 0;
}

static void __exit dsh_bootled_exit(void)
{
	if (blink_task) {
		kthread_stop(blink_task);
		blink_task = NULL;
	}
	blink_led = NULL;
}

module_init(dsh_bootled_init);
module_exit(dsh_bootled_exit);

MODULE_LICENSE("GPL v2");
MODULE_DESCRIPTION("Kernel-space LED heartbeat for boot debugging");
