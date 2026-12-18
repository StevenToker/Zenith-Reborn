#!/system/bin/sh
ui_print "- Zenith Control (bypass charging) by @dv_Achraf"
DEV=$(getprop ro.product.vendor.device); [ -n "$DEV" ] || DEV=$(getprop ro.product.device)
case "$DEV" in
	dash*) ui_print "- Device: $DEV" ;;
	*) ui_print "! Made for POCO X8 Pro Max (dash). This device: $DEV"
	   ui_print "! Installing anyway: it only works if smart_chg exists" ;;
esac
if [ -e /sys/class/power_supply/battery/smart_chg ]; then
	ui_print "- smart_chg found: bypass charging supported"
else
	ui_print "! smart_chg not found: bypass charging will not work on this ROM"
fi
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/rh.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
