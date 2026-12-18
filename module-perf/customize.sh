#!/system/bin/sh
ui_print "- Zenith Performance by @dv_Achraf"
DEV=$(getprop ro.product.vendor.device); [ -n "$DEV" ] || DEV=$(getprop ro.product.device)
case "$DEV" in
	dash*) ui_print "- Device: $DEV" ;;
	*) ui_print "! Made for POCO X8 Pro Max (dash). This device: $DEV" ;;
esac
ui_print "- Mode starts OFF: use the Action button or the WebUI"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/perf.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
