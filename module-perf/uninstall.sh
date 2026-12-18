#!/system/bin/sh
# Give the stock CPU min speeds back when the module is removed
for f in /data/adb/zenith_perf/orig_policy*; do
	[ -f "$f" ] || continue
	n=${f##*/orig_}
	cat "$f" > /sys/devices/system/cpu/cpufreq/$n/scaling_min_freq 2>/dev/null
done
rm -rf /data/adb/zenith_perf
