### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## Zenith Kernel for POCO X8 Pro Max / Redmi Turbo 5 Max (dash) by Ajith

### AnyKernel setup
# global properties
properties() { '
kernel.string=Zenith Kernel by Ajith
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=dash
device.name2=dash_global
device.name3=dashin
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
## boot shell variables
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# Zenith: pick the kernel that matches the ROM's GKI modules (system_dlkm)
AKH="${AKHOME:-$home}";
rh_ver="";
rh_scan() {
  for ko in $(find "$1" -name '*.ko' 2>/dev/null | head -n 5); do
    rh_ver=$(grep -a -o -m1 'vermagic=6\.6\.[0-9]*' "$ko" | head -n1 | cut -d= -f2);
    [ -n "$rh_ver" ] && return 0;
  done;
  return 1;
}
for d in /system_dlkm/lib/modules /system_dlkm /system/lib/modules; do
  rh_scan "$d" && break;
done;
if [ -z "$rh_ver" ]; then
  # Recovery: mount system_dlkm of the current slot read-only
  rh_slot=$(getprop ro.boot.slot_suffix);
  rh_mnt=/tmp/rh_sdlkm;
  mkdir -p $rh_mnt;
  for blk in /dev/block/mapper/system_dlkm$rh_slot /dev/block/mapper/system_dlkm; do
    [ -e "$blk" ] || continue;
    mount -o ro "$blk" $rh_mnt 2>/dev/null || mount -t erofs -o ro "$blk" $rh_mnt 2>/dev/null || continue;
    rh_scan $rh_mnt;
    umount $rh_mnt 2>/dev/null;
    [ -n "$rh_ver" ] && break;
  done;
fi;
[ -n "$rh_ver" ] || abort "Could not detect the ROM kernel version. Nothing was flashed.";
ui_print "ROM kernel: $rh_ver";
if [ -f "$AKH/Image-$rh_ver" ]; then
  mv -f "$AKH/Image-$rh_ver" "$AKH/Image";
  rm -f "$AKH"/Image-6.6.*;
  ui_print "Zenith kernel: $rh_ver";
else
  up_img=$(ls "$AKH"/Image-6.6.* 2>/dev/null | head -n1);
  if [ -n "$up_img" ]; then
    up_ver=$(basename "$up_img" | sed 's/^Image-//');
    mv -f "$up_img" "$AKH/Image";
    rm -f "$AKH"/Image-6.6.*;
    ui_print "Zenith upstream kernel: $up_ver (ROM modules: $rh_ver)";
  else
    abort "No 6.6.x Zenith Image found in zip. Nothing was flashed.";
  fi;
fi;

# boot install: replace only the kernel Image, keep ramdisk and vendor modules
split_boot;
flash_boot;
## end boot install
