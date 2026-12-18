#!/system/bin/sh
# Zenith Performance: watch the foreground app and apply the mode.
MODDIR=${0%/*}
export MODDIR

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 5; done
sleep 20

DIR=/data/adb/zenith_perf
PIDF=$DIR/watch.pid
mkdir -p "$DIR"
if [ -f "$PIDF" ] && kill -0 "$(cat $PIDF)" 2>/dev/null; then exit 0; fi
echo $$ > "$PIDF"

# a reboot always starts from stock values
rm -f "$DIR"/orig_* "$DIR/active" "$DIR/hot"

while true; do
	sh "$MODDIR/perf.sh" tick >/dev/null 2>&1
	case "$(sed -n 's/^mode=//p' $DIR/config 2>/dev/null | tail -n 1)" in
	off) sleep 15 ;;
	*)   sleep 3 ;;
	esac
done
