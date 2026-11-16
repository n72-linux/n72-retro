#!/bin/sh
# SPDX-License-Identifier: MIT
# Where a frame's time goes on layer 0 (panel lit):
#   profile.sh CORE ROM [FRAMES]
# 1. RETROARCH_N72_TIMING: RetroArch's stages per frame (ALSA, audio sync)
# 2. the same with audio off
# 3. n72-gles' GPU times (N72_GLES_STATS, frames synchronous: N72_GLES_ASYNC=0)
R=/root/retro
export LD_LIBRARY_PATH=$R/lib RETROARCH_DRM_DRIVER=n72-clcd
core=$1 rom=$2 n=${3:-900}
printf 'screen_orientation = "1"\ninput_overlay = "%s"\n' \
	$R/overlays/flat/retropad.cfg > $R/logs/prof.cfg
printf 'screen_orientation = "1"\ninput_overlay = "%s"\naudio_driver = "null"\n' \
	$R/overlays/flat/retropad.cfg > $R/logs/prof-noaudio.cfg
ra() {	# cfg log [env...]
	cfg=$1 log=$2; shift 2
	env "$@" $R/bin/retroarch --config=$R/play.cfg --appendconfig=$cfg \
		-L $R/cores/${core}_libretro.so --max-frames=$n "$rom" > $log 2>&1
}
echo "== $core $(basename "$rom"): stages (ms; average (max))"
ra $R/logs/prof.cfg $R/logs/prof-$core.log RETROARCH_N72_TIMING=1
grep '^\[n72t\]' $R/logs/prof-$core.log | tail -3
echo "== audio off"
ra $R/logs/prof-noaudio.cfg $R/logs/prof-$core-noaudio.log RETROARCH_N72_TIMING=1
grep '^\[n72t\]' $R/logs/prof-$core-noaudio.log | tail -3
echo "== GPU per scene (synchronous frames)"
ra $R/logs/prof-noaudio.cfg $R/logs/prof-$core-gpu.log N72_GLES_STATS=1 N72_GLES_ASYNC=0
grep '^be_mbx: [0-9]* words' $R/logs/prof-$core-gpu.log | tail -300 | awk '
	{ w += $2; ta += $5; r += $8; io += $11; n++ }
	END { if (n) printf "%d scenes: %.0f words, TA %.2f ms, render %.2f ms, ioctl %.2f ms (averages)\n",
		n, w / n, ta / n / 1000, r / n / 1000, io / n / 1000 }'
