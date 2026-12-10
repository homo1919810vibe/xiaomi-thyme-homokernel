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
 * How to use it
 * -------------
 *   echo 1 > /sys/module/dsh_bootled/parameters/enable
 *   echo 8 > /sys/module/dsh_bootled/parameters/interval_ms
 *
 * The thread blinks forever, so the LED keeps blinking after userspace is
 * up.  That is deliberate: it is how you tell "the kernel booted" from
 * "the kernel hung before userspace".  Turn it off from userspace with
 *   echo 0 > /sys/module/dsh_bootled/parameters/enable
 *
 * Written against 4.19; needs CONFIG_LEDS_TRIGGERS and a led_classdev.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/kthread.h>
#include <linux/delay.h>
#include <linux/leds.h>
#include <linux/slab.h>
#include <linux/string.h>

static int enable;
module_param(enable, int, 0644);
MODULE_PARM_DESC(enable, "Blink an LED from a kernel thread (default 0)");

static unsigned int interval_ms = 8;
module_param(interval_ms, uint, 0644);
MODULE_PARM_DESC(interval_ms, "Half-period of the blink in ms (default 8)");

static char *led_name = "white";
module_param(led_name, charp, 0644);
MODULE_PARM_DESC(led_name, "led_classdev name to blink (default white)");

static struct task_struct *blink_task;
static struct led_classdev *blink_led;
static struct device *blink_dev;
static bool blink_on;

static int dsh_match_name(struct device *dev, const void *data)
{
	if (!dev_name(dev))
		return 0;
	return !strcmp(dev_name(dev), (const char *)data);
}

static int dsh_blink(void *unused)
{
	unsigned int half;

	while (!kthread_should_stop()) {
		half = interval_ms ? interval_ms : 1;
		blink_on = !blink_on;
		led_set_brightness(blink_led, blink_on ? LED_FULL : LED_OFF);
		msleep(half);
	}

	led_set_brightness(blink_led, LED_OFF);
	return 0;
}

static int __init dsh_bootled_init(void)
{
	if (!enable)
		return 0;

	if (!led_name || !*led_name)
		return -EINVAL;

	blink_dev = class_find_device(leds_class, NULL, led_name,
				      dsh_match_name);
	if (!blink_dev) {
		pr_warn("dsh_bootled: LED \"%s\" not found, not blinking\n",
			led_name);
		return 0;
	}
	blink_led = dev_get_drvdata(blink_dev);
	if (!blink_led) {
		pr_warn("dsh_bootled: LED \"%s\" has no led_classdev\n",
			led_name);
		put_device(blink_dev);
		blink_dev = NULL;
		return 0;
	}

	blink_task = kthread_run(dsh_blink, NULL, "dsh_bootled");
	if (IS_ERR(blink_task)) {
		int ret = PTR_ERR(blink_task);

		blink_task = NULL;
		blink_led = NULL;
		put_device(blink_dev);
		blink_dev = NULL;
		pr_warn("dsh_bootled: kthread_run failed: %d\n", ret);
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
	if (blink_dev) {
		put_device(blink_dev);
		blink_dev = NULL;
	}
}

module_init(dsh_bootled_init);
module_exit(dsh_bootled_exit);

MODULE_LICENSE("GPL v2");
MODULE_DESCRIPTION("Kernel-space LED heartbeat for boot debugging");
