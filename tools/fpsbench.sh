#!/bin/sh
# SPDX-License-Identifier: MIT
# Phase 1 on the device: real frame rate on layer 0 (gl1 / GLES 1.1, vsync,
# ALSA), the panel lit. Each game runs twice, for A and for B frames; the
# difference leaves start-up and shut-down out:
#   fps = (B - A) / (t_B - t_A)
#   fpsbench.sh [A] [B]
R=/root/retro G=$R/games A=${1:-300} B=${2:-1200}
export LD_LIBRARY_PATH=$R/lib RETROARCH_DRM_DRIVER=n72-clcd
printf 'screen_orientation = "1"\ninput_overlay = "%s"\n' \
	$R/overlays/flat/retropad.cfg > $R/logs/fps.cfg
run() {	# core rom frames -> seconds (uptime clock)
	t0=$(cut -d' ' -f1 /proc/uptime)
	$R/bin/retroarch --config=$R/play.cfg --appendconfig=$R/logs/fps.cfg \
		-L $R/cores/$1_libretro.so --max-frames=$3 "$2" \
		> $R/logs/fps-$1-$3.log 2>&1
	t1=$(cut -d' ' -f1 /proc/uptime)
	awk -v a=$t0 -v b=$t1 'BEGIN { printf "%.3f", b - a }'
}
for x in "fceumm nes/RoboRun-NES_1.1.nes" "gambatte gbc/ucity.gbc" \
	 "snes9x2005 snes/gothicvania.sfc" "gpsp gba/BlindJump.gba" \
	 "pcsx_rearmed psx/quakepsx.cue"; do
	set -- $x
	ta=$(run $1 "$G/$2" $A)
	tb=$(run $1 "$G/$2" $B)
	awk -v c=$1 -v a=$A -v b=$B -v ta=$ta -v tb=$tb 'BEGIN {
		printf "%-14s %6.2f fps  (%d frames in %.2f s more)\n",
			c, (b - a) / (tb - ta), b - a, tb - ta }'
done 2>&1 | tee $R/logs/fpsbench.txt
