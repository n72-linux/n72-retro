#!/bin/sh
# SPDX-License-Identifier: MIT
# Train the instrumented cores (variants-gcc.sh pgo-gen: one per level,
# /root/retro/variants/gcc-o2-pgogen and gcc-o3-builtin-pgogen) on gameplay:
# retrobench drives each test game with scripted buttons (RETROBENCH_PAD).
# gcc's profiles land in /root/retro/pgo/<level>/<core>/src/... (the
# objects' build paths under GCOV_PREFIX; runs add up). Copy the tarball
# back to n72-retro-build/pgo for variants-gcc.sh pgo-use.
#   pgotrain.sh
# PGO_CORES (default "fceumm snes9x2005"): the cores to train; a snes9x
# core gets the SNES scenes. Profiles are counts, so the runs can also be
# made under qemu on the Mac (the same ARM code, the same counts):
#   RETROBENCH="qemu-arm -L /sysroot n72-retro-build/retrobench" \
#   PGO_VARIANTS=DIR PGO_GAMES=retro-games \
#   PGO_OUT=/work/n72-retro-build/pgo-new PGO_CORES=snes9x2002 sh pgotrain.sh
# (DIR/<variant>/ holding the cores: links to variants/<variant>/out/cores)
# fceumm: RoboRun is a PAL game (NTSC shows a "wrong region" screen): title,
# then Up+Start into level 1, standing, then walking and jumping.
# snes9x2005, snes9x2002: Gothicvania from power-on to the (heavy) title,
# then twice into play: Start at frame 600, right held (the level scrolls), Y (attack)
# tapped every 20 frames, B (jump) every 160 or 110; that survives past frame
# 2000 (idle, Game Over comes within ~400 frames), so the runs end at 2300.
R=/root/retro B=${RETROBENCH:-$R/retrobench} OUT=${PGO_OUT:-$R/pgo} G=${PGO_GAMES:-$R/games}
# Where libgcov writes: the cores' .gcda paths are their objects' build paths.
# Container builds had /src/...; Mac builds have the Mac's build tree, and
# the kit's pgo-strip says how many leading directories to drop so that the
# result is again <core>/src/... (PGO_STRIP overrides).
GSTRIP=${PGO_STRIP:-$(cat "${0%/*}/pgo-strip" 2>/dev/null || echo 0)}
GSUB=; [ "$GSTRIP" = 0 ] || GSUB=/src
export LD_LIBRARY_PATH=$R/lib
NES_PAD="200-210:4;300-310:3;700-900:7;950-960:8;1000-1300:6;1350-1360:8;1400-1800:7;1850-1860:8;1900-2300:6;2400-2700:7;2750-2760:8;2800-3200:6"
. ${0%/*}/padgen.sh
SNES_PLAY="$(hold 600 610 3)$(hold 620 2300 7)$(taps 640 2300 20 8 1)"
SNES_PAD1="$SNES_PLAY$(taps 700 2300 160 10 0)" SNES_PAD2="$SNES_PLAY$(taps 680 2300 110 10 0)"
rm -rf $OUT; mkdir -p $OUT
# PGO_CORES: which cores (fceumm gets the NES scenes, a snes9x the SNES ones)
# PGO_LEVELS: level:variant pairs (the LTO ones: see variants-gcc.sh lto-gen)
for lv in ${PGO_LEVELS:-o2:gcc-o2-pgogen o3:gcc-o3-builtin-pgogen}; do
	l=${lv%%:*} D=${PGO_VARIANTS:-$R/variants}/${lv#*:}
	for c in ${PGO_CORES:-fceumm snes9x2005}; do
		P=$OUT/$l/$c; mkdir -p $P
		case $c in
		fceumm)
			GCOV_PREFIX=$P$GSUB GCOV_PREFIX_STRIP=$GSTRIP RETROBENCH_OPT=fceumm_region=PAL \
				RETROBENCH_PAD="$NES_PAD" $B $D/${c}_libretro.so $G/nes/RoboRun-NES_1.1.nes 3300 300 ;;
		snes9x*)
			GCOV_PREFIX=$P$GSUB GCOV_PREFIX_STRIP=$GSTRIP \
				$B $D/${c}_libretro.so $G/snes/gothicvania.sfc 900 300
			for pad in "$SNES_PAD1" "$SNES_PAD2"; do
				GCOV_PREFIX=$P$GSUB GCOV_PREFIX_STRIP=$GSTRIP RETROBENCH_PAD="$pad" \
					$B $D/${c}_libretro.so $G/snes/gothicvania.sfc 2000 300
			done ;;
		esac
	done
	echo "$l: $(find $OUT/$l -name '*.gcda' | wc -l) profiles"
done
tar -C $OUT -czf $OUT.tar.gz .
ls -l $OUT.tar.gz
