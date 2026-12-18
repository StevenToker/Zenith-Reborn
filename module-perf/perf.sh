#!/system/bin/sh
# Zenith Performance - keep the CPU near its top speed in games
# for POCO X8 Pro Max / Redmi Turbo 5 Max (dash)
#
# Raises scaling_min_freq of every CPU cluster to <level>% of its stock
# maximum. The maximum is never changed (no overclock). Stops at high
# battery temperature and gives everything back when it ends.
#
# Modes: off | auto (only while a listed game is open) | on (always)
# Usage: perf.sh status | mode <off|auto|on> | set <key> <value> | tick | restore | apps

CPU=${RP_CPU:-/sys/devices/system/cpu/cpufreq}
BAT=${RP_BAT:-/sys/class/power_supply/battery}
DIR=${RP_DIR:-/data/adb/zenith_perf}
CONF=$DIR/config
ACTIVE=$DIR/active     # exists while our min freqs are applied
HOT=$DIR/hot           # exists while the heat guard holds boost off
CTRL_CONF=/data/adb/zenith/config   # Zenith Control game list, if installed

DEFAULT_GAMES="com.tencent.ig,com.pubg.imobile,com.pubg.krmobile,com.dts.freefireth,com.dts.freefiremax,com.activision.callofduty.shooter,com.garena.game.codm,com.miHoYo.GenshinImpact,com.HoYoverse.hkrpgoversea,com.mobile.legends,com.supercell.brawlstars,com.supercell.clashroyale,com.levelinfinite.sgameGlobal,com.ea.gp.fifamobile,com.roblox.client"

mkdir -p "$DIR"
if [ ! -f "$CONF" ]; then
	g=$(sed -n 's/^games=//p' "$CTRL_CONF" 2>/dev/null | tail -n 1)
	[ -n "$g" ] || g=$DEFAULT_GAMES
	printf 'mode=off\nlevel=70\nmax_temp=45\ngames=%s\n' "$g" > "$CONF"
fi

conf_get() { sed -n "s/^$1=//p" "$CONF" | tail -n 1; }
conf_set() {
	grep -v "^$1=" "$CONF" > "$CONF.tmp" 2>/dev/null
	echo "$1=$2" >> "$CONF.tmp"
	mv "$CONF.tmp" "$CONF"
}
num() { case "$1" in ''|*[!0-9]*) echo "";; *) echo "$1";; esac; }
read_int() { num "$(cat "$1" 2>/dev/null | tr -d ' \n')"; }

policies() { ls -d "$CPU"/policy* 2>/dev/null; }

foreground_pkg() {
	if [ -n "$RP_FG" ]; then echo "$RP_FG"; return; fi
	dumpsys activity activities 2>/dev/null \
		| grep -m 1 -E 'topResumedActivity|mResumedActivity' \
		| sed -n 's/.* \([a-zA-Z0-9_.]*\)\/.*/\1/p'
}
# every app on screen (floating windows and split screen too), focused app first
visible_pkgs() {
	if [ -n "$RP_FG" ]; then echo "$RP_FG" | tr ',' '\n'; return; fi
	dumpsys activity activities 2>/dev/null \
		| grep -E 'topResumedActivity|ResumedActivity' \
		| sed -n 's/.* \([a-zA-Z0-9_.]*\)\/.*/\1/p'
}
# first app on screen that is a game
visible_game() {
	for p in $(visible_pkgs); do
		in_games "$p" && { echo "$p"; return 0; }
	done
	return 1
}
# Game list shared by Zenith Control and Zenith Performance
SHARED_GAMES=${RH_SHARED_GAMES:-/data/adb/zenith_games}
GAME_CACHE=${RH_GAME_CACHE:-/data/adb/zenith_gamecache}
games_get() {
	if [ ! -s "$SHARED_GAMES" ]; then
		g=$(conf_get games); [ -n "$g" ] || g=$DEFAULT_GAMES
		echo "$g" > "$SHARED_GAMES"
	fi
	head -n 1 "$SHARED_GAMES"
}
games_set() { echo "$1" > "$SHARED_GAMES.tmp" && mv "$SHARED_GAMES.tmp" "$SHARED_GAMES"; }
# Apps that Android marks as games (android:appCategory="game")
is_game_app() {
	c=$(grep "^$1=" "$GAME_CACHE" 2>/dev/null | tail -n 1 | cut -d= -f2)
	if [ -z "$c" ]; then
		out=$(timeout 3 cmd game list-modes "$1" 2>&1)
		case "$out" in
		*"current mode"*)     c=1 ;;
		*"not of game type"*) c=0 ;;
		*) return 1 ;;   # no clear answer: ask again next time
		esac
		echo "$1=$c" >> "$GAME_CACHE"
	fi
	[ "$c" = "1" ]
}
in_games() {
	case ",$(games_get)," in *",$1,"*) return 0;; esac
	is_game_app "$1"
}
screen_on() {
	[ -n "$RP_FG" ] && return 0
	dumpsys power 2>/dev/null | grep -q -E 'mWakefulness=Awake|Display Power: state=ON'
}

# highest available frequency <= level% of the stock maximum (never rounds up to max)
target_freq() {
	p=$1; lvl=$2
	max=$(read_int "$p/cpuinfo_max_freq"); [ -n "$max" ] || return 1
	want=$((max * lvl / 100))
	best=""
	for f in $(cat "$p/scaling_available_frequencies" 2>/dev/null); do
		f=$(num "$f"); [ -n "$f" ] || continue
		if [ "$f" -le "$want" ] && { [ -z "$best" ] || [ "$f" -gt "$best" ]; }; then best=$f; fi
	done
	[ -n "$best" ] || best=$(read_int "$p/cpuinfo_min_freq")
	[ -n "$best" ] || return 1
	echo "$best"
}

apply_boost() {
	lvl=$(num "$(conf_get level)"); [ -n "$lvl" ] || lvl=70
	for p in $(policies); do
		n=$(basename "$p")
		# remember the min freq we found, once per boost session
		[ -f "$DIR/orig_$n" ] || cat "$p/scaling_min_freq" > "$DIR/orig_$n" 2>/dev/null
		t=$(target_freq "$p" "$lvl") || continue
		cur=$(read_int "$p/scaling_min_freq")
		[ "$cur" = "$t" ] || echo "$t" > "$p/scaling_min_freq" 2>/dev/null
	done
	touch "$ACTIVE"
}

restore() {
	for p in $(policies); do
		n=$(basename "$p")
		if [ -f "$DIR/orig_$n" ]; then
			echo "$(cat "$DIR/orig_$n")" > "$p/scaling_min_freq" 2>/dev/null
			rm -f "$DIR/orig_$n"
		fi
	done
	rm -f "$ACTIVE"
}

update_description() {
	PROP=${MODDIR:-/data/adb/modules/zenith_performance}/module.prop
	[ -f "$PROP" ] || return
	m=$(conf_get mode)
	if [ -f "$HOT" ]; then d="🌡️ Too hot: performance paused ($m)"
	elif [ -f "$ACTIVE" ]; then d="🚀 Performance ON ($m, $(conf_get level)%)"
	else
		case "$m" in
		auto) d="🎮 Performance: auto in games" ;;
		on)   d="🚀 Performance: on" ;;
		*)    d="💤 Performance mode: off" ;;
		esac
	fi
	sed -i "s|^description=.*|description=$d|" "$PROP"
}

tick() {
	mode=$(conf_get mode)
	tmax=$(num "$(conf_get max_temp)"); [ -n "$tmax" ] || tmax=45
	temp=$(read_int "$BAT/temp")   # tenths of °C

	# heat guard: pause at max_temp, resume 3°C lower
	if [ -n "$temp" ]; then
		if [ "$temp" -ge $((tmax * 10)) ]; then touch "$HOT"
		elif [ -f "$HOT" ] && [ "$temp" -le $(((tmax - 3) * 10)) ]; then rm -f "$HOT"
		fi
	fi

	want=0
	case "$mode" in
	on) screen_on && want=1 ;;
	auto)
		if screen_on; then
			visible_game >/dev/null && want=1
		fi
		;;
	esac
	[ -f "$HOT" ] && want=0

	if [ $want = 1 ]; then apply_boost
	elif [ -f "$ACTIVE" ]; then restore
	fi
	update_description
}

case "$1" in
status)
	echo "mode=$(conf_get mode)"
	echo "level=$(conf_get level)"
	echo "max_temp=$(conf_get max_temp)"
	echo "games=$(games_get)"
	echo "active=$([ -f "$ACTIVE" ] && echo 1 || echo 0)"
	echo "hot=$([ -f "$HOT" ] && echo 1 || echo 0)"
	echo "temp=$(read_int "$BAT/temp")"
	echo "foreground=$(foreground_pkg)"
	echo "kernel=$(uname -r)"
	for p in $(policies); do
		n=$(basename "$p")
		echo "cpu_$n=$(read_int "$p/scaling_cur_freq") $(read_int "$p/scaling_min_freq") $(read_int "$p/cpuinfo_max_freq")"
	done
	;;
mode)
	case "$2" in off|auto|on) ;; *) exit 1 ;; esac
	conf_set mode "$2"; tick ;;
set)
	case "$2" in
	level) [ -n "$(num "$3")" ] && [ "$3" -ge 30 ] && [ "$3" -le 100 ] || exit 1 ;;
	max_temp) [ -n "$(num "$3")" ] && [ "$3" -ge 35 ] && [ "$3" -le 50 ] || exit 1 ;;
	games) case "$3" in *[!a-zA-Z0-9_.,]*) exit 1;; esac ;;
	*) exit 1 ;;
	esac
	if [ "$2" = "games" ]; then games_set "$3"; else conf_set "$2" "$3"; fi
	# new level: apply it right away if boost is on
	[ "$2" = "level" ] && [ -f "$ACTIVE" ] && { restore; }
	tick ;;
tick)    tick ;;
restore) restore; update_description ;;
apps)    pm list packages -3 2>/dev/null | sed 's/^package://' | sort ;;
*) echo "usage: $0 status|mode <off|auto|on>|set <key> <value>|tick|restore|apps"; exit 1 ;;
esac
