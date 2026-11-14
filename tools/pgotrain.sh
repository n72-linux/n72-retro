#!/bin/sh
# Train the instrumented (-fprofile-generate) cores in
# /root/retro/variants/gcc-o3-builtin-pgogen: retrobench runs each on its
# test game; gcc's profiles land in /root/retro/pgo/<core>/src/... (the
# objects' build paths under GCOV_PREFIX). Copy that tree back for pgo-use.
#   pgotrain.sh [FRAMES]
R=/root/retro F=${1:-3600} D=$R/variants/gcc-o3-builtin-pgogen
export LD_LIBRARY_PATH=$R/lib
for core_game in "snes9x2005 snes/gothicvania.sfc" "fceumm nes/RoboRun-NES_1.1.nes"; do
	set -- $core_game
	rm -rf $R/pgo/$1; mkdir -p $R/pgo/$1
	GCOV_PREFIX=$R/pgo/$1 GCOV_PREFIX_STRIP=0 \
		$R/retrobench $D/$1_libretro.so $R/games/$2 $F 300
	echo "$1: $(find $R/pgo/$1 -name '*.gcda' | wc -l) profiles"
done
tar -C $R/pgo -czf $R/logs/pgo.tar.gz .
ls -l $R/logs/pgo.tar.gz
