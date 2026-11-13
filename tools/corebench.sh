#!/bin/sh
# SPDX-License-Identifier: MIT
# Phase 0: how long one emulated frame takes, per core and game, on the iPod.
#   corebench.sh CORE ROM [FRAMES]      e.g. corebench.sh snes9x2005 /root/retro/roms/x.sfc
# Runs RetroArch unthrottled (null video, no vsync, no audio sync) twice:
# audio "null" = the core alone; audio "alsa" = core + resampler + ALSA.
# Prints wall ms/frame, CPU ms/frame (user+sys) and the peak RSS.
# The first 300 frames (boot screens) are measured in the same run, so use a
# few thousand frames and compare like with like (same game, same count).
set -e
R=/root/retro
# RetroArch's own libraries (libudev-zero) and display layer 0 by its
# DRM driver's name (card numbers change between kernels)
export LD_LIBRARY_PATH=/root/retro/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export RETROARCH_DRM_DRIVER=n72-clcd
core=$1 rom=$2 frames=${3:-3600}
[ -f "$rom" ] || { echo "usage: $0 CORE ROM [FRAMES]"; exit 1; }
mkdir -p $R/system $R/saves $R/states $R/logs
for audio in null alsa; do
	cfg=$R/logs/bench-$audio.cfg
	{ cat $R/bench.cfg; echo "audio_driver = \"$audio\""; } > $cfg
	log=$R/logs/$core-$(basename "$rom")-$audio.log
	t0=$(cut -d' ' -f1 /proc/uptime)
	/usr/bin/time -f "%U %S %M" -o $R/logs/time.txt \
		$R/bin/retroarch --config=$cfg -L $R/cores/${core}_libretro.so \
		--max-frames=$frames "$rom" > "$log" 2>&1 || true
	t1=$(cut -d' ' -f1 /proc/uptime)
	read u s m < $R/logs/time.txt
	awk -v a=$audio -v f=$frames -v t0=$t0 -v t1=$t1 -v u=$u -v s=$s -v m=$m \
		-v c=$core -v r="$(basename "$rom")" 'BEGIN {
		printf "%-14s %-28s audio=%-5s %6.2f ms/frame wall %6.2f ms/frame cpu  %5.1f MiB peak\n",
			c, r, a, (t1-t0)*1000/f, (u+s)*1000/f, m/1024 }'
done
