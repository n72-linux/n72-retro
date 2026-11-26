#!/bin/sh
# SPDX-License-Identifier: MIT
# gcc build variants of cores, for speed comparison and for the profiled
# release builds. On the Mac, with the cross gcc (n72-alpine/toolchain):
#   sh n72-retro/tools/variants-gcc.sh [MODE ...]
# -> build/n72-retro/variants/gcc-o2/..., gcc-o3-builtin/... (out/cores/<core>_libretro.so)
# Each build is build.sh's own (same sources, patches and makefile
# arguments), with the variant's flags (using the Mac cross gcc; earlier
# builds used Alpine armhf gcc 15.2 under qemu).
#
# Profiles belong to the gcc release that wrote them: this compiler's go to
# ../pgo-gcc<major> (PGO_STORE), and build.sh uses them for the release
# cores when they are there.
set -e
NR=$(cd "$(dirname "$0")/.." && pwd)
ROOT=$(cd "$NR/.." && pwd)
HOST=armv6-alpine-linux-musleabihf
command -v $HOST-gcc >/dev/null || . "$ROOT/n72-alpine/toolchain/env.sh"
V=$ROOT/build/n72-retro/variants
LOGS=$ROOT/build/n72-retro/logs; mkdir -p "$LOGS"
J=$(sysctl -n hw.ncpu 2>/dev/null || nproc)
PGO_STORE=${PGO_STORE:-$NR/pgo-gcc$($HOST-gcc -dumpversion | cut -d. -f1)}
echo "$($HOST-gcc --version | head -1)"
strip_arm() { $HOST-strip "$1"; }
build() {	# variant core makefile-sed extra-cflags
	v=$1 c=$2 sedx=$3 cf=$4
	echo "##### $v $c"
	# N72_PLAIN: exactly these flags (build.sh's release recipe is one of
	# the variants here); XARGS: more make variables (extra mode)
	N72_PLAIN=1 N72_CC=gcc N72_OUT=$V/$v N72_SED="$sedx" N72_CF="$cf" N72_ARGS="$XARGS" \
		sh "$NR/build.sh" $c > "$LOGS/$v-$c.log" 2>&1 ||
		{ tail -5 "$LOGS/$v-$c.log"; return 1; }
	ls -l "$V/$v/out/cores/${c}_libretro.so"
}
O3='s/-O2\([[:space:]]\|$\)/-O3\1/g'
NB='s/-fno-builtin//g'
# MODE (first argument): variants (default), pgo-gen (instrumented builds;
# their profiles land under GCOV_PREFIX on the device), pgo-use (rebuild
# with the profiles in build/n72-retro/pgo/<core>/src/..., which mirror the
# build tree)
case ${1:-variants} in
variants)
	for c in snes9x2005 fceumm; do
		build gcc-o2 $c "" ""
		build gcc-o3-builtin $c "$O3;$NB" ""
	done ;;
release)
	# the release cores where gcc won (README "Core build tuning"): built
	# here, copied over the clang ones in out/cores and debug/ (run after
	# build.sh's own core steps, before "kit")
	O=$ROOT/build/n72-retro
	rel() {	# variant core sed cflags
		build $1 $2 "$3" "$4" || exit 1
		cp $V/$1/out/cores/$2_libretro.so $O/debug/
		cp $V/$1/out/cores/$2_libretro.so $O/out/cores/
		strip_arm $O/out/cores/$2_libretro.so
	}
	export PGO_FROM=$PGO_STORE
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	# RELEASE_ONLY=CORE: that core alone (the others stay as they are)
	case ${RELEASE_ONLY:-all} in all|snes9x2005) rel rel-snes9x2005 snes9x2005 "$O3;$NB" "$PU" ;; esac
	case ${RELEASE_ONLY:-all} in all|fceumm) rel rel-fceumm fceumm "$O3;$NB" "$PU" ;; esac
	# snes9x2002 at -O3 + LTO + PGO (README "LTO + PGO": 8-12% faster than
	# -O2 + PGO; its profiles in pgo/ are from the -O3 LTO training)
	case ${RELEASE_ONLY:-all} in all|snes9x2002) rel rel-snes9x2002 snes9x2002 "$O3;$NB" "-flto=$J $PU" ;; esac
	unset PGO_FROM
	case ${RELEASE_ONLY:-all} in all|gambatte) rel rel-gambatte gambatte "" "" ;; esac ;;
try)	# try-<name>: CORE as released (gcc -O3, the release profile), with
	# the patches as they are now, beside the release (nothing replaced)
	shift; export PGO_FROM=$PGO_STORE
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	build try-${2:-new} $1 "$O3;$NB" "$PU" ;;
extra)	# the extra cores for comparison (SOURCES.md): snes9x2002 with its ARM
	# renderer and in C, QuickNES; -O2 and -O3 each
	for l in o2 o3; do
		sx=; [ $l = o3 ] && sx="$O3;$NB"
		build gcc-$l-arm snes9x2002 "$sx" "" || true
		SNES9X2002_ARGS='ARM_ASM=0 ASM_CPU=0 ASM_SPC700=0' build gcc-$l-c snes9x2002 "$sx" "" || true
		build gcc-$l quicknes "$sx" "" || true
	done ;;
one)	# one CORE, gcc -O2, its log printed when it fails (XARGS kept)
	shift; build gcc-o2 $1 "" "" || cat "$LOGS/gcc-o2-$1.log" | grep -B3 -A8 -m3 -i error ;;
others)
	for c in gambatte gpsp pcsx_rearmed; do
		build gcc-o2 $c "" "" || true
	done ;;
pgo-gen)
	# an instrumented build per level, so that each profile matches the
	# code it is used for (an -O3 profile on -O2 code mismatches)
	for c in ${PGO_CORES:-snes9x2005 fceumm}; do
		build gcc-o2-pgogen $c "" "-fprofile-generate -fprofile-update=single"
		build gcc-o3-builtin-pgogen $c "$O3;$NB" "-fprofile-generate -fprofile-update=single"
	done ;;
lto-gen|lto-use)
	# -flto (with PGO): instrumented builds per level (lto-gen), trained by
	# pgotrain.sh with PGO_LEVELS="o2:gcc-o2-lto-pgogen o3:gcc-o3-lto-pgogen",
	# then rebuilt with those profiles (lto-use, PGO_DIR = their folder)
	L="-flto=$J"
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	P=${PGO_DIR:-$ROOT/build/n72-retro/pgo-lto}
	for c in ${PGO_CORES:-snes9x2002 snes9x2005 fceumm}; do
		if [ $1 = lto-gen ]; then
			build gcc-o2-lto-pgogen $c "" "$L -fprofile-generate -fprofile-update=single"
			build gcc-o3-lto-pgogen $c "$O3;$NB" "$L -fprofile-generate -fprofile-update=single"
		else
			[ -d $P/o2/$c ] && PGO_FROM=$P/o2 build gcc-o2-lto-pgo $c "" "$L $PU"
			[ -d $P/o3/$c ] && PGO_FROM=$P/o3 build gcc-o3-lto-pgo $c "$O3;$NB" "$L $PU"
		fi
	done ;;
pgo-use)
	# profiles from pgotrain.sh: build/n72-retro/pgo/{o2,o3}/<core>/
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	P=${PGO_DIR:-$ROOT/build/n72-retro/pgo}
	for c in ${PGO_CORES:-snes9x2005 fceumm}; do
		[ -d $P/o2/$c ] && PGO_FROM=$P/o2 build gcc-o2-pgo $c "" "$PU"
		[ -d $P/o3/$c ] && PGO_FROM=$P/o3 build gcc-o3-builtin-pgo $c "$O3;$NB" "$PU"
	done ;;
esac
