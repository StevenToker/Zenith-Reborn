#!/system/bin/sh
# KernelSU / Magisk "Action" button: turn manual bypass charging on or off
MODDIR=${0%/*}
export MODDIR
sh "$MODDIR/rh.sh" toggle
S=$(sh "$MODDIR/rh.sh" status)
get() { echo "$S" | sed -n "s/^$1=//p"; }
if [ "$(get supported)" != "1" ]; then
	echo "❌ This ROM has no /sys/class/power_supply/battery/smart_chg"
	exit 0
fi
if [ "$(get bypass)" = "1" ]; then
	echo "⚡ Manual bypass: ON"
	echo "   The phone runs from the cable; the battery does not charge."
else
	echo "🔋 Manual bypass: OFF"
fi
[ "$(get auto_game)" = "1" ] && echo "🎮 Auto (games): ON"
[ "$(get auto_limit)" = "1" ] && echo "🔒 Auto (charge limit $(get limit)%): ON"
[ "$(get applied)" = "1" ] && echo "Now: bypass active ($(get reason))" || echo "Now: charging normally"
echo "Battery: $(get capacity)%  Temp: $(( $(get temp) / 10 ))°C"
echo "More options: open the module's WebUI in KernelSU"
