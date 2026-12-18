#!/system/bin/sh
# Zenith Control - bypass charging for POCO X8 Pro Max / Redmi Turbo 5 Max (dash)
#
# Uses the stock Xiaomi charger "navigation" charge-pause feature:
#   echo 3 > /sys/class/power_supply/battery/smart_chg   -> pause battery charging
#   echo 2 > /sys/class/power_supply/battery/smart_chg   -> resume
# The phone keeps running from the cable; all OEM charger protections stay active.
#
# Modes (any of them can request bypass):
#   bypass=1      manual, always on while charging
#   auto_game=1   on while a listed game is in the foreground
#   auto_limit=1  charge up to <limit>%, then bypass (resume charging below limit-3)
# Guard: at or below <min_level>% the battery always charges (until min_level+5).
#
# Usage: rh.sh status | on | off | toggle | set <key> <value> | guard | apps

PS=${RH_PS:-/sys/class/power_supply}
SMART=$PS/battery/smart_chg
DIR=${RH_DIR:-/data/adb/zenith}
CONF=$DIR/config
APPLIED=$DIR/applied      # exists while Zenith owns the pause
PAUSED=$DIR/low_paused    # exists while the low-battery guard lets the battery charge
LIMITED=$DIR/limit_hold   # exists while the charge limit holds bypass on
REASON=$DIR/reason

DEFAULT_GAMES="com.tencent.ig,com.pubg.imobile,com.pubg.krmobile,com.dts.freefireth,com.dts.freefiremax,com.activision.callofduty.shooter,com.garena.game.codm,com.miHoYo.GenshinImpact,com.HoYoverse.hkrpgoversea,com.mobile.legends,com.supercell.brawlstars,com.supercell.clashroyale,com.levelinfinite.sgameGlobal,com.ea.gp.fifamobile,com.roblox.client"

mkdir -p "$DIR"
[ -f "$CONF" ] || printf 'bypass=0\nauto_game=0\nauto_limit=0\nlimit=80\nguard=1\nmin_level=20\ngames=%s\n' "$DEFAULT_GAMES" > "$CONF"

conf_get() { sed -n "s/^$1=//p" "$CONF" | tail -n 1; }
conf_set() {
	grep -v "^$1=" "$CONF" > "$CONF.tmp" 2>/dev/null
	echo "$1=$2" >> "$CONF.tmp"
	mv "$CONF.tmp" "$CONF"
}
num() { case "$1" in ''|*[!0-9-]*) echo "";; *) echo "$1";; esac; }
read_int() { num "$(cat "$1" 2>/dev/null)"; }

supported() { [ -e "$SMART" ] && [ -w "$SMART" ]; }
nav_active() {
	v=$(read_int "$SMART")
	[ -n "$v" ] && [ $((v & 2)) -ne 0 ]
}
charger_online() {
	for s in usb ac wireless; do
		[ "$(read_int $PS/$s/online)" = "1" ] && return 0
	done
	return 1
}
foreground_pkg() {
	if [ -n "$RH_FG" ]; then echo "$RH_FG"; return; fi
	dumpsys activity activities 2>/dev/null \
		| grep -m 1 -E 'topResumedActivity|mResumedActivity' \
		| sed -n 's/.* \([a-zA-Z0-9_.]*\)\/.*/\1/p'
}
# every app on screen (floating windows and split screen too), focused app first
visible_pkgs() {
	if [ -n "$RH_FG" ]; then echo "$RH_FG" | tr ',' '\n'; return; fi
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

apply_on() {
	supported || return 1
	if nav_active && [ ! -f "$APPLIED" ]; then
		return 2   # the ROM already uses navigation charge limiting: never take it over
	fi
	echo 3 > "$SMART" 2>/dev/null || return 1
	touch "$APPLIED"
}
apply_off() {
	supported || return 1
	[ -f "$APPLIED" ] || return 0
	echo 2 > "$SMART" 2>/dev/null || return 1
	rm -f "$APPLIED"
}

update_description() {
	PROP=${MODDIR:-/data/adb/modules/zenith_control}/module.prop
	[ -f "$PROP" ] || return
	r=$(cat "$REASON" 2>/dev/null)
	if ! supported; then d="❌ Not supported on this ROM (smart_chg missing)"
	elif [ -f "$PAUSED" ]; then d="⚠️ Battery low: charging normally"
	elif [ -f "$APPLIED" ]; then d="⚡ Bypass ON ($r): power from cable"
	else
		m=""
		[ "$(conf_get bypass)" = "1" ] && m="$m manual"
		[ "$(conf_get auto_game)" = "1" ] && m="$m games"
		[ "$(conf_get auto_limit)" = "1" ] && m="$m limit-$(conf_get limit)%"
		[ -n "$m" ] && d="🔋 Charging normally · auto:$m" || d="🔋 Bypass OFF"
	fi
	sed -i "s|^description=.*|description=$d|" "$PROP"
}

guard_once() {
	min=$(num "$(conf_get min_level)"); [ -n "$min" ] || min=20
	lim=$(num "$(conf_get limit)"); [ -n "$lim" ] || lim=80
	cap=$(read_int $PS/battery/capacity)
	online=0; charger_online && online=1

	# 1. what is asked for
	want=0; why=""
	if [ "$(conf_get bypass)" = "1" ]; then want=1; why="manual"; fi
	if [ $want = 0 ] && [ "$(conf_get auto_game)" = "1" ] && [ $online = 1 ]; then
		fg=$(visible_game) && { want=1; why="game: $fg"; }
	fi
	if [ "$(conf_get auto_limit)" = "1" ] && [ -n "$cap" ]; then
		if [ "$cap" -ge "$lim" ] || { [ -f "$LIMITED" ] && [ "$cap" -gt $((lim - 3)) ]; }; then
			touch "$LIMITED"
			[ $want = 0 ] && { want=1; why="limit ${lim}%"; }
		else
			rm -f "$LIMITED"
		fi
	else
		rm -f "$LIMITED"
	fi

	# 2. low-battery guard wins
	if [ "$(conf_get guard)" = "1" ] && [ -n "$cap" ]; then
		if [ "$cap" -le "$min" ]; then touch "$PAUSED"
		elif [ -f "$PAUSED" ] && [ "$cap" -ge $((min + 5)) ]; then rm -f "$PAUSED"
		fi
	else
		rm -f "$PAUSED"
	fi
	[ -f "$PAUSED" ] && want=0

	# 3. apply
	if [ $want = 1 ]; then
		echo "$why" > "$REASON"
		[ -f "$APPLIED" ] || apply_on
	else
		rm -f "$REASON"
		apply_off
	fi
	update_description
}

case "$1" in
status)
	echo "supported=$(supported && echo 1 || echo 0)"
	for k in bypass auto_game auto_limit limit guard min_level; do echo "$k=$(conf_get $k)"; done
	echo "games=$(games_get)"
	echo "applied=$([ -f "$APPLIED" ] && echo 1 || echo 0)"
	echo "reason=$(cat "$REASON" 2>/dev/null)"
	echo "low_paused=$([ -f "$PAUSED" ] && echo 1 || echo 0)"
	echo "nav_active=$(nav_active && echo 1 || echo 0)"
	echo "smart_chg=$(read_int "$SMART")"
	echo "online=$(charger_online && echo 1 || echo 0)"
	echo "capacity=$(read_int $PS/battery/capacity)"
	echo "temp=$(read_int $PS/battery/temp)"
	echo "current_now=$(read_int $PS/battery/current_now)"
	echo "status_text=$(cat $PS/battery/status 2>/dev/null)"
	echo "foreground=$(foreground_pkg)"
	echo "kernel=$(uname -r)"
	;;
on)     conf_set bypass 1; guard_once ;;
off)    conf_set bypass 0; guard_once ;;
toggle) if [ "$(conf_get bypass)" = "1" ]; then conf_set bypass 0; else conf_set bypass 1; fi; guard_once ;;
set)
	case "$2" in
	bypass|auto_game|auto_limit|guard) [ "$3" = "1" ] || [ "$3" = "0" ] || exit 1 ;;
	limit) [ -n "$(num "$3")" ] && [ "$3" -ge 40 ] && [ "$3" -le 100 ] || exit 1 ;;
	min_level) [ -n "$(num "$3")" ] && [ "$3" -ge 5 ] && [ "$3" -le 50 ] || exit 1 ;;
	games) case "$3" in *[!a-zA-Z0-9_.,]*) exit 1;; esac ;;
	*) exit 1 ;;
	esac
	if [ "$2" = "games" ]; then games_set "$3"; else conf_set "$2" "$3"; fi; guard_once ;;
guard)  guard_once ;;
apps)   pm list packages -3 2>/dev/null | sed 's/^package://' | sort ;;
*) echo "usage: $0 status|on|off|toggle|set <key> <value>|guard|apps"; exit 1 ;;
esac
