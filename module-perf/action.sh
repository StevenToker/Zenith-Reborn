#!/system/bin/sh
# KernelSU / Magisk "Action" button: off -> auto -> on -> off
MODDIR=${0%/*}
export MODDIR
P="sh $MODDIR/perf.sh"
get() { $P status | sed -n "s/^$1=//p"; }
case "$(get mode)" in
off) $P mode auto ;;
auto) $P mode on ;;
*) $P mode off ;;
esac
case "$(get mode)" in
auto) echo "🎮 Performance: AUTO (only in your games)" ;;
on)   echo "🚀 Performance: ON (always, screen on)" ;;
*)    echo "💤 Performance: OFF" ;;
esac
echo "CPU min speed: $(get level)% of stock max (max is not changed)"
[ "$(get hot)" = "1" ] && echo "🌡️ Paused: battery above $(get max_temp)°C"
echo "More options: open the module's WebUI in KernelSU"
