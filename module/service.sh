#!/system/bin/sh
# Zenith Control: restore settings after boot, then watch charger and battery.
MODDIR=${0%/*}
export MODDIR

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 5; done
sleep 20

# SuSFS: Zenith Kernel has a short version name, so KernelSU-Next cannot
# read the KMI from it. Turn on SuSFS auto-load once with the right KMI.
# If the user turns it off later in KernelSU-Next, it stays off.
KSUD=/data/adb/ksud
SUSFS_DONE=/data/adb/zenith/susfs_setup
mkdir -p /data/adb/zenith
if [ ! -f "$SUSFS_DONE" ] && [ -x "$KSUD" ] && "$KSUD" susfs autoload status >/dev/null 2>&1; then
	case "$(uname -r)" in
	6.6.*)
		if "$KSUD" susfs autoload enable --kmi android15-6.6 >/dev/null 2>&1; then
			"$KSUD" susfs load --kmi android15-6.6 >/dev/null 2>&1
			touch "$SUSFS_DONE"
		fi
		;;
	esac
fi

# Never run two watchers
PIDF=/data/adb/zenith/guard.pid
if [ -f "$PIDF" ] && kill -0 "$(cat $PIDF)" 2>/dev/null; then exit 0; fi
echo $$ > "$PIDF"

while true; do
	sh "$MODDIR/rh.sh" guard >/dev/null 2>&1
	# Check often only while a charger is connected
	if grep -q 1 /sys/class/power_supply/usb/online /sys/class/power_supply/ac/online 2>/dev/null; then
		sleep 10
	else
		sleep 30
	fi
done
