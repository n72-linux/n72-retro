#!/bin/sh
# SPDX-License-Identifier: MIT
# Build variants of cores for speed comparison (on the Mac; N72_CC=clang
# for Homebrew clang instead of the cross gcc):
#   sh n72-retro/tools/variants.sh [CORE...]
# -> build/n72-retro/variants/<variant>/out/cores/<core>_libretro.so
# Each variant changes the build only (flags), never the emulation.
NR=$(cd "$(dirname "$0")/.." && pwd)
V=$(cd "$NR/.." && pwd)/build/n72-retro/variants
CORES=${*:-"snes9x2005 fceumm"}
O3='s/-O2\([[:space:]]\|$\)/-O3\1/g'
NB='s/-fno-builtin//g'
build() {	# variant opt sed cores
	echo "##### $1"
	N72_PLAIN=1 N72_OUT=$V/$1 N72_OPT="$2" N72_SED="$3" sh "$NR/build.sh" $4 2>&1 | grep -E '^===|libretro.so$|rror' | tail -4
}
build base "-O2 -g" "" "$CORES"
build o3 "-O3 -g" "$O3" "$CORES"
build builtin "-O2 -g" "$NB" "$CORES"
build o3-builtin "-O3 -g" "$O3;$NB" "$CORES"
case " $CORES " in *" snes9x2005 "*)
	build o3-builtin-aligned "-O3 -g -DFAST_ALIGNED_LSB_WORD_ACCESS" "$O3;$NB" snes9x2005 ;;
esac
ls -l $V/*/out/cores/
