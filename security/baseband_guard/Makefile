obj-$(CONFIG_BBG) += baseband_guard.o blkdev_helper.o tracing/tracing.o

ccflags-y += -I$(srctree)/security/selinux -I$(srctree)/security/selinux/include
ccflags-y += -I$(srctree)/block

ifeq ($(shell grep -q "file_ioctl_compat" $(srctree)/include/linux/lsm_hook_defs.h $(srctree)/include/linux/lsm_hooks.h 2>/dev/null && echo true),true)
    ccflags-y += -DBB_HAS_IOCTL_COMPAT
endif

ifneq ($(shell grep -q "disk_get_part" $(srctree)/include/linux/genhd.h 2>/dev/null && echo true),true)
    ccflags-y += -DBBG_COMPAT_HAS_BLOCK_DEVICE_API
endif

# DEFINE_LSM() exists in this tree, so the module can register as a normal
# LSM with a cred blob instead of using an initcall.  That only works when
# the kernel is told to initialize it, i.e. when it is in CONFIG_LSM.
HAS_DEFINE_LSM := $(shell grep -q "\#define DEFINE_LSM(lsm)" $(srctree)/include/linux/lsm_hooks.h && echo true)

ifeq ($(CONFIG_BBG),y)
  ifeq ($(HAS_DEFINE_LSM),true)
    ifneq ($(findstring baseband_guard,$(CONFIG_LSM)),baseband_guard)
      $(error CONFIG_BBG=y but baseband_guard is missing from CONFIG_LSM)
    else
      ccflags-y += -DBBG_USE_DEFINE_LSM
    endif
  endif
endif
