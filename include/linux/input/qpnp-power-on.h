/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Copyright (c) 2012-2015, 2017-2019, The Linux Foundation.
 * All rights reserved.
 */

#ifndef QPNP_PON_H
#define QPNP_PON_H

#include <dt-bindings/input/qcom,qpnp-power-on.h>
#include <linux/errno.h>
#include <linux/types.h>

/**
 * enum pon_trigger_source: List of PON trigger sources
 * %PON_SMPL:		PON triggered by Sudden Momentary Power Loss (SMPL)
 * %PON_RTC:		PON triggered by real-time clock (RTC) alarm
 * %PON_DC_CHG:		PON triggered by insertion of DC charger
 * %PON_USB_CHG:	PON triggered by insertion of USB
 * %PON_PON1:		PON triggered by other PMIC (multi-PMIC option)
 * %PON_CBLPWR_N:	PON triggered by power-cable insertion
 * %PON_KPDPWR_N:	PON triggered by long press of the power-key
 */
enum pon_trigger_source {
	PON_SMPL = 1,
	PON_RTC,
	PON_DC_CHG,
	PON_USB_CHG,
	PON_PON1,
	PON_CBLPWR_N,
	PON_KPDPWR_N,
};

/**
 * enum pon_power_off_type: Possible power off actions to perform
 * %PON_POWER_OFF_RESERVED:          Reserved, not used
 * %PON_POWER_OFF_WARM_RESET:        Reset the MSM but not all PMIC peripherals
 * %PON_POWER_OFF_SHUTDOWN:          Shutdown the MSM and PMIC completely
 * %PON_POWER_OFF_HARD_RESET:        Reset the MSM and all PMIC peripherals
 * %PON_POWER_OFF_MAX_TYPE:          Reserved, not used
 */
enum pon_power_off_type {
	PON_POWER_OFF_RESERVED		= 0x00,
	PON_POWER_OFF_WARM_RESET	= PON_POWER_OFF_TYPE_WARM_RESET,
	PON_POWER_OFF_SHUTDOWN		= PON_POWER_OFF_TYPE_SHUTDOWN,
	PON_POWER_OFF_HARD_RESET	= PON_POWER_OFF_TYPE_HARD_RESET,
	PON_POWER_OFF_MAX_TYPE		= 0x10,
};

enum pon_restart_reason {
	PON_RESTART_REASON_UNKNOWN		= 0x00,
	PON_RESTART_REASON_RECOVERY		= 0x01,
	PON_RESTART_REASON_BOOTLOADER		= 0x02,
	PON_RESTART_REASON_RTC			= 0x03,
	PON_RESTART_REASON_DMVERITY_CORRUPTED	= 0x04,
	PON_RESTART_REASON_DMVERITY_ENFORCE	= 0x05,
	PON_RESTART_REASON_KEYS_CLEAR		= 0x06,
	PON_RESTART_REASON_EXAID		= 0x07,
	PON_RESTART_REASON_NORMAL		= 0x20,
};

/*
 * Persistent "what happened just before this reset" markers, kept in the
 * PMIC XVDD reboot-spare register.  The panic path cannot write its log to
 * flash on this device (mtd0 is block2mtd, no panic_write), so a panic or
 * an orderly kernel restart leaves no trace in the mtdoops record; a bit
 * in the spare register survives the reset instead.
 */
#define QPNP_PON_RB_MARK_PANIC		0x1
#define QPNP_PON_RB_MARK_RESTART	0x2
/*
 * set while the watchdog thread is inside ping_other_cpus(); it is never
 * cleared, so after a reset it means "the machine died during a watchdog
 * ipi ping" (i.e. at least one cpu had stopped answering)
 */
#define QPNP_PON_RB_MARK_PING		0x4
/* apps watchdog barked (bite is on its way, the freeze was long enough) */
#define QPNP_PON_RB_MARK_WATCHDOG	0x8
/*
 * bits 4..7: the cpu that had taken the watchdog pet ping and never
 * finished it, stored as cpu + 1; 0 means "no cpu known".
 */
#define QPNP_PON_RB_MARK_CPU_SHIFT	4
#define QPNP_PON_RB_MARK_CPU_MASK	(0xf << QPNP_PON_RB_MARK_CPU_SHIFT)
#define QPNP_PON_RB_MARK_ALL		0xff

#ifdef CONFIG_INPUT_QPNP_POWER_ON
int qpnp_pon_system_pwr_off(enum pon_power_off_type type);
int qpnp_pon_is_warm_reset(void);
int qpnp_pon_trigger_config(enum pon_trigger_source pon_src, bool enable);
int qpnp_pon_wd_config(bool enable);
int qpnp_pon_set_restart_reason(enum pon_restart_reason reason);
bool qpnp_pon_check_hard_reset_stored(void);
int qpnp_pon_modem_pwr_off(enum pon_power_off_type type);
int qpnp_pon_is_lpk(void);
int qpnp_pon_is_ps_hold_reset(void);
void qpnp_pon_reset_marker(unsigned long bit);
void qpnp_pon_reset_marker_bits(u8 mask, u8 val);
/*
 * Debug breadcrumb: store the last reached state of a subsystem in the
 * reboot-spare register of a secondary PMIC (survives a hard reset).
 */
void qpnp_pon_breadcrumb(u8 val);

#else

static int qpnp_pon_system_pwr_off(enum pon_power_off_type type)
{
	return -ENODEV;
}

static inline int qpnp_pon_is_warm_reset(void)
{
	return -ENODEV;
}

static inline int qpnp_pon_trigger_config(enum pon_trigger_source pon_src,
							bool enable)
{
	return -ENODEV;
}

int qpnp_pon_wd_config(bool enable)
{
	return -ENODEV;
}

static inline int qpnp_pon_set_restart_reason(enum pon_restart_reason reason)
{
	return -ENODEV;
}

static inline bool qpnp_pon_check_hard_reset_stored(void)
{
	return false;
}

static inline int qpnp_pon_modem_pwr_off(enum pon_power_off_type type)
{
	return -ENODEV;
}

static inline int qpnp_pon_is_lpk(void)
{
	return -ENODEV;
}

static inline int qpnp_pon_is_ps_hold_reset(void)
{
	return -ENODEV;
}

static inline void qpnp_pon_reset_marker(unsigned long bit)
{
}

static inline void qpnp_pon_reset_marker_bits(u8 mask, u8 val)
{
}

static inline void qpnp_pon_breadcrumb(u8 val)
{
}

#endif

#endif
