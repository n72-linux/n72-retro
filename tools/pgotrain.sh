#!/bin/sh
# Train the instrumented cores (variants-gcc.sh pgo-gen: one per level,
# /root/retro/variants/gcc-o2-pgogen and gcc-o3-builtin-pgogen) on gameplay:
# retrobench drives each test game with scripted buttons (RETROBENCH_PAD).
# gcc's profiles land in /root/retro/pgo/<level>/<core>/src/... (the
# objects' build paths under GCOV_PREFIX; runs add up). Copy the tarball
# back to n72-retro-build/pgo for variants-gcc.sh pgo-use.
#   pgotrain.sh
# fceumm: RoboRun is a PAL game (NTSC shows a "wrong region" screen): title,
# then Up+Start into level 1, standing, then walking and jumping.
# snes9x2005: Gothicvania from power-on to the (heavy) title, then twice
# into play: Start at frame 600, right held (the level scrolls), Y (attack)
# tapped every 20 frames, B (jump) every 160 or 110; that survives past frame
# 2000 (idle, Game Over comes within ~400 frames), so the runs end at 2300.
R=/root/retro B=${RETROBENCH:-$R/retrobench} OUT=${PGO_OUT:-$R/pgo}
export LD_LIBRARY_PATH=$R/lib
NES_PAD="200-210:4;300-310:3;700-900:7;950-960:8;1000-1300:6;1350-1360:8;1400-1800:7;1850-1860:8;1900-2300:6;2400-2700:7;2750-2760:8;2800-3200:6"
. ${0%/*}/padgen.sh
SNES_PLAY="$(hold 600 610 3)$(hold 620 2300 7)$(taps 640 2300 20 8 1)"
SNES_PAD1="$SNES_PLAY$(taps 700 2300 160 10 0)" SNES_PAD2="$SNES_PLAY$(taps 680 2300 110 10 0)"
rm -rf $OUT; mkdir -p $OUT
for lv in o2:gcc-o2-pgogen o3:gcc-o3-builtin-pgogen; do
	l=${lv%%:*} D=${PGO_VARIANTS:-$R/variants}/${lv#*:}
	mkdir -p $OUT/$l/fceumm $OUT/$l/snes9x2005
	GCOV_PREFIX=$OUT/$l/fceumm GCOV_PREFIX_STRIP=0 RETROBENCH_OPT=fceumm_region=PAL \
		RETROBENCH_PAD="$NES_PAD" $B $D/fceumm_libretro.so $R/games/nes/RoboRun-NES_1.1.nes 3300 300
	GCOV_PREFIX=$OUT/$l/snes9x2005 GCOV_PREFIX_STRIP=0 \
		$B $D/snes9x2005_libretro.so $R/games/snes/gothicvania.sfc 900 300
	for pad in "$SNES_PAD1" "$SNES_PAD2"; do
		GCOV_PREFIX=$OUT/$l/snes9x2005 GCOV_PREFIX_STRIP=0 RETROBENCH_PAD="$pad" \
			$B $D/snes9x2005_libretro.so $R/games/snes/gothicvania.sfc 2000 300
	done
	echo "$l: $(find $OUT/$l -name '*.gcda' | wc -l) profiles"
done
tar -C $OUT -czf $OUT.tar.gz .
ls -l $OUT.tar.gz
