#!/bin/sh
# Build variants of cores for speed comparison (in the n72-alpine container):
#   docker run --rm --tmpfs /build:size=1g,exec -v ~/n72-linux:/work \
#       n72-alpine sh n72-retro/tools/variants.sh [CORE...]
# -> n72-retro-build/variants/<variant>/cores/<core>_libretro.so
# Each variant changes the build only (flags), never the emulation.
NR=/work/n72-retro V=/work/n72-retro-build/variants
CORES=${*:-"snes9x2005 fceumm"}
O3='s/-O2\([[:space:]]\|$\)/-O3\1/g'
NB='s/-fno-builtin//g'
build() {	# variant opt sed cores
	echo "##### $1"
	N72_OUT=$V/$1 N72_OPT="$2" N72_SED="$3" sh $NR/build.sh $4 2>&1 | grep -E '^===|libretro.so$|rror' | tail -4
}
build base "-O2 -g" "" "$CORES"
build o3 "-O3 -g" "$O3" "$CORES"
build builtin "-O2 -g" "$NB" "$CORES"
build o3-builtin "-O3 -g" "$O3;$NB" "$CORES"
case " $CORES " in *" snes9x2005 "*)
	build o3-builtin-aligned "-O3 -g -DFAST_ALIGNED_LSB_WORD_ACCESS" "$O3;$NB" snes9x2005 ;;
esac
ls -l $V/*/cores/
