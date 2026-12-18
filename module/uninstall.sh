#!/system/bin/sh
# Give charging back to the phone when the module is removed
[ -f /data/adb/zenith/applied ] && echo 2 > /sys/class/power_supply/battery/smart_chg
rm -rf /data/adb/zenith
