#!/bin/sh
# SPDX-License-Identifier: MIT
# Silent test runs (the speaker stays quiet; dmix still mixes, so the CPU
# cost is unchanged).
#   quiet.sh on    note the mixer (alsactl store to /root/retro/logs) and mute
#                  every playback switch of card 0
#   quiet.sh off   restore exactly what "on" noted
# n72-ui's /var/lib/n72/ui.conf is not touched.
S=/root/retro/logs/mixer-before.state
L=/root/retro/logs/mixer-before.txt
mkdir -p /root/retro/logs
case $1 in
on)
	[ -f $S ] && { echo "quiet.sh: already on ($S exists)"; exit 1; }
	amixer -c 0 contents > $L
	alsactl -f $S store 0 || { echo "quiet.sh: alsactl store failed"; exit 1; }
	amixer -c 0 scontrols | sed "s/^Simple mixer control '\(.*\)',\([0-9]*\)$/\1,\2/" |
	while IFS= read -r c; do
		amixer -c 0 sget "$c" | grep -q pswitch &&
			amixer -q -c 0 sset "$c" mute
	done
	echo "quiet.sh: muted; before: $L"
	;;
off)
	[ -f $S ] || { echo "quiet.sh: nothing noted"; exit 1; }
	alsactl -f $S restore 0 && mv $S $S.restored
	amixer -c 0 contents | diff -q $L - >/dev/null &&
		echo "quiet.sh: restored, identical to before" ||
		echo "quiet.sh: restored; contents differ from $L (check)"
	;;
*) echo "usage: $0 on|off"; exit 2 ;;
esac
