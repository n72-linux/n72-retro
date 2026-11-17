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
# snes9x2005: Gothicvania from power-on (intro and the heavy title scene),
# then a second run cycling Start: play (idle: Game Over within ~400
# frames), Start to the title, Start into play again.
R=/root/retro B=${RETROBENCH:-$R/retrobench} OUT=${PGO_OUT:-$R/pgo}
export LD_LIBRARY_PATH=$R/lib
NES_PAD="200-210:4;300-310:3;700-900:7;950-960:8;1000-1300:6;1350-1360:8;1400-1800:7;1850-1860:8;1900-2300:6;2400-2700:7;2750-2760:8;2800-3200:6"
SNES_PAD=${SNES_PAD:-"600-610:3;1100-1110:3;1400-1410:3;1900-1910:3;2200-2210:3;2700-2710:3;3000-3010:3;3500-3510:3"}
rm -rf $OUT; mkdir -p $OUT
for lv in o2:gcc-o2-pgogen o3:gcc-o3-builtin-pgogen; do
	l=${lv%%:*} D=$R/variants/${lv#*:}
	mkdir -p $OUT/$l/fceumm $OUT/$l/snes9x2005
	GCOV_PREFIX=$OUT/$l/fceumm GCOV_PREFIX_STRIP=0 RETROBENCH_OPT=fceumm_region=PAL \
		RETROBENCH_PAD="$NES_PAD" $B $D/fceumm_libretro.so $R/games/nes/RoboRun-NES_1.1.nes 3300 300
	GCOV_PREFIX=$OUT/$l/snes9x2005 GCOV_PREFIX_STRIP=0 \
		$B $D/snes9x2005_libretro.so $R/games/snes/gothicvania.sfc 3300 300
	GCOV_PREFIX=$OUT/$l/snes9x2005 GCOV_PREFIX_STRIP=0 RETROBENCH_PAD="$SNES_PAD" \
		$B $D/snes9x2005_libretro.so $R/games/snes/gothicvania.sfc 3300 300
	echo "$l: $(find $OUT/$l -name '*.gcda' | wc -l) profiles"
done
tar -C $OUT -czf /tmp/pgo.tar.gz .
ls -l /tmp/pgo.tar.gz
