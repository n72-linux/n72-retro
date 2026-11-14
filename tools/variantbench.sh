#!/bin/sh
# SPDX-License-Identifier: MIT
# Core-only speed of every build variant (retrobench: the core renders every
# frame; no display, no sound device). /root/retro/variants/<variant>/<core>.so
#   variantbench.sh [FRAMES] [WARMUP]
R=/root/retro F=${1:-1800} W=${2:-300}
export LD_LIBRARY_PATH=$R/lib
for core_game in "snes9x2005 snes/gothicvania.sfc" "fceumm nes/RoboRun-NES_1.1.nes"; do
	set -- $core_game
	echo "== $1"
	for d in $R/variants/*/; do
		case $d in *pgogen*) continue ;; esac
		so=$d${1}_libretro.so
		[ -f $so ] || continue
		printf '%-22s ' "$(basename $d)"
		$R/retrobench $so $R/games/$2 $F $W 2>/dev/null | sed 's/^[^ ]* *//'
	done
done 2>&1 | tee $R/logs/variantbench.txt
