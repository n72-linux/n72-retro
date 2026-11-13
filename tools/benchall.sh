#!/bin/sh
# SPDX-License-Identifier: MIT
# Phase 0 on the device: corebench.sh over the test games in
# /root/retro/games (n72-retro-games.tar.gz unpacked there).
#   benchall.sh [FRAMES]
R=/root/retro G=$R/games F=${1:-3600}
for x in "fceumm nes/RoboRun-NES_1.1.nes" "gambatte gbc/ucity.gbc" \
	 "snes9x2005 snes/gothicvania.sfc" "gpsp gba/BlindJump.gba" \
	 "pcsx_rearmed psx/quakepsx.cue"; do
	set -- $x
	[ -f "$G/$2" ] && $R/corebench.sh $1 "$G/$2" $F
done 2>&1 | tee $R/logs/benchall.txt
