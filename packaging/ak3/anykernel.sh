### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=Homokernel for Xiaomi 10S (thyme)
do.devicecheck=0
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=thyme
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties


### AnyKernel install
# boot shell variables
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;
NO_BLOCK_DISPLAY=1;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# The package is built for one Android base only.  Refuse to flash it on the
# other one: the two targets differ in vendor configuration and device tree.
pkg_os=$(cat $AKHOME/target_os 2>/dev/null);
rom_os=aosp;
# HyperOS keeps these properties in /product, which /system/product points at.
miui_version=$(file_getprop /system/product/etc/build.prop ro.miui.ui.version.name 2>/dev/null);
[ "$miui_version" ] || miui_version=$(file_getprop /system/build.prop ro.miui.ui.version.name 2>/dev/null);
[ "$miui_version" ] && rom_os=miui;
if [ "$pkg_os" != "$rom_os" ]; then
    abort "This package is built for $pkg_os, but the installed ROM is $rom_os. Aborting...";
fi;
ui_print " " "Package target: $pkg_os";

# boot install
split_boot;

flash_boot;
flash_generic dtbo;
## end boot install
