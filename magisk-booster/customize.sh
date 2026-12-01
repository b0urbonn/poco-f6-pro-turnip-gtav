SKIPUNZIP=0

ui_print "================================================"
ui_print " Poco F6 Pro GTA V Root Booster (HyperOS 2 / 12G)"
ui_print " Target: Project Fuzzy (com.thegwchr.fuzzy)"
ui_print "================================================"

ARCH="$(getprop ro.product.cpu.abi)"
SDK="$(getprop ro.build.version.sdk)"
DEV="$(getprop ro.product.device)"
ROM="$(getprop ro.build.version.incremental)"

ui_print "- Detected Device : ${DEV:-unknown} (${ARCH:-unknown})"
ui_print "- Detected ROM    : ${ROM:-unknown} (SDK ${SDK:-unknown})"

if [ "${SDK:-0}" -lt 33 ]; then
  abort "! Android 13+ (SDK 33+) is required."
fi

EXTM="$(getprop persist.miui.extm.enable)"
if [ "$EXTM" = "1" ] || [ "$EXTM" = "true" ]; then
  ui_print "! NOTE: HyperOS Memory Extension is currently ON."
  ui_print "  Recommended: Turn OFF Settings -> Additional settings -> Memory extension"
  ui_print "  for smoother frame pacing on your 12 GB LPDDR5X RAM."
fi

ui_print "- Installing safe per-app KGSL / Thermal / LMK daemon..."
ui_print "- System /vendor/lib64/hw/vulkan.adreno.so is NOT modified"
ui_print "  (keeps Xiaomi Camera, Gallery AI & SystemUI 100% intact)."

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

ui_print "- Done! Reboot to activate automatic GTA V boost."
