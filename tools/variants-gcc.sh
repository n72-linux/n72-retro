#!/bin/sh
# gcc builds of cores (Alpine armhf's own gcc, run under qemu-arm in an
# armhf root, as n72-alpine/aports/build-aport.sh does; run n72-binfmt first):
#   docker run --rm --privileged --tmpfs /build:size=1g,exec \
#       -v ~/n72-linux:/work n72-alpine sh n72-retro/tools/variants-gcc.sh
# -> n72-retro-build/variants/gcc-o2/..., gcc-o3-builtin/... (cores/<core>_libretro.so)
set -e
SRC=/work/alpine-work/src/retro V=/work/n72-retro-build/variants R=/build/root
n72-binfmt >/dev/null 2>&1 || true
mkdir -p $R/etc/apk/keys
cp /usr/share/apk/keys/armhf/*.pub $R/etc/apk/keys/
printf '%s\n' https://dl-cdn.alpinelinux.org/alpine/v3.24/main > $R/etc/apk/repositories
apk add -q -U --root $R --arch armhf --initdb --keys-dir $R/etc/apk/keys \
	--cache-dir /work/alpine-work/apk-cache busybox musl-dev gcc g++ make binutils linux-headers
gcc_ver=$(chroot $R gcc -dumpversion); echo "gcc $gcc_ver (armhf, $(chroot $R gcc -Q --help=target 2>/dev/null | grep -E '^ +-march=|^ +-mfpu=|^ +-mfloat-abi=' | tr -s ' ' | tr '\n' ' '))"
TUNE="-mtune=arm1176jzf-s"
strip_arm() { llvm-strip "$1"; }
build() {	# variant core makefile-sed extra-cflags
	v=$1 c=$2 sedx=$3 cf=$4
	args= cxx= base=
	case $c in
	snes9x2005) repo=snes9x2005 mk=Makefile ;;
	fceumm)     repo=libretro-fceumm mk=Makefile.libretro ;;
	# snes9x2002: its ARM renderer (as on the 3DS and Miyoo: ARM_ASM=1
	# without the assembly CPU and SPC700; our patch fixes its operand
	# constraints), at -O2 like the others (its Makefile says -O3), and
	# -Wno-error=incompatible-pointer-types: the renderer assigns functions
	# with a uint32 Offset to pointers with an int32 one, the same in the
	# ABI, an error since gcc 14
	snes9x2002) repo=snes9x2002 mk=Makefile args="ARM_ASM=1 ASM_CPU=0 ASM_SPC700=0" \
		base='s/-O3 -DNDEBUG/-O2 -DNDEBUG/' cf="-Wno-error=incompatible-pointer-types $cf" ;;
	quicknes)   repo=QuickNES_Core mk=Makefile cxx=1 ;;
	gambatte)   repo=gambatte-libretro mk=Makefile.libretro ;;
	gpsp)       repo=gpsp mk=Makefile args="CPU_ARCH=arm HAVE_DYNAREC=1" ;;
	pcsx_rearmed) repo=pcsx_rearmed mk=Makefile.libretro \
		args="ARCH=arm DYNAREC=ari64 HAVE_NEON=0 BUILTIN_GPU=unai" ;;
	esac
	args="$args $XARGS"	# XARGS: more make variables (extra mode)
	out=${c}_libretro.so
	rm -rf $R/src; cp -a $SRC/$repo $R/src
	# our patches, as build.sh applies them (PIC fixes for musl)
	for p in /work/n72-retro/patches/$c/*.patch; do
		[ -f "$p" ] && patch -d $R/src -p1 -s < $p
	done
	# PGO_FROM: a training run's profiles (their paths: /src/...), put
	# next to the objects where -fprofile-use looks for them
	[ -n "$PGO_FROM" ] && cp -a $PGO_FROM/$c/src/. $R/src/
	[ -n "$base" ] && sed -i "$base" $R/src/$mk
	[ -n "$sedx" ] && sed -i "$sedx" $R/src/$mk
	# TRY_ASM=FILE.S (try mode, tests only): assembled and linked into the
	# core, e.g. n72-string's memset made the core's own (hidden)
	ld_extra=
	if [ -n "$TRY_ASM" ]; then
		cp $TRY_ASM $R/src/n72_try.S
		[ -n "$TRY_ASM_DIR" ] && cp $TRY_ASM_DIR/*.S $R/src/
		chroot $R sh -c "cd /src && gcc -c -mcpu=arm1176jzf-s -mfpu=vfpv2 -mfloat-abi=hard -o n72_try.o n72_try.S" || return 1
		ld_extra=/src/n72_try.o
	fi
	echo "##### $v $c"
	cxf=; [ -n "$cxx" ] && cxf="CXXFLAGS='-g $TUNE $cf'"	# (C++ cores)
	chroot $R sh -c "cd /src && $cxf CFLAGS='-g $TUNE $cf' LDFLAGS='$cf $ld_extra' make -j4 -f $mk platform=unix CC=gcc CXX=g++ $args" > /build/$v-$c.log 2>&1 ||
		{ tail -5 /build/$v-$c.log; return 1; }
	# musl cannot load text relocations or initial-exec TLS (see build.sh)
	if readelf -d $R/src/$out | grep -q TEXTREL || readelf -r $R/src/$out | grep -q TLS_TPOFF; then
		echo "$v $c: text relocations or initial-exec TLS, not used"; return 1
	fi
	mkdir -p $V/$v/out/cores
	cp $R/src/$out $V/$v/out/cores/
	ls -l $V/$v/out/cores/$out
}
O3='s/-O2\([[:space:]]\|$\)/-O3\1/g'
NB='s/-fno-builtin//g'
# MODE (first argument): variants (default), pgo-gen (instrumented builds;
# their profiles land under GCOV_PREFIX on the device), pgo-use (rebuild
# with the profiles in /work/n72-retro-build/pgo/<core>/, which mirror the
# objects' paths: /src/...)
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
	O=/work/n72-retro-build
	rel() {	# variant core sed cflags
		build $1 $2 "$3" "$4" || exit 1
		cp $V/$1/out/cores/$2_libretro.so $O/debug/
		cp $V/$1/out/cores/$2_libretro.so $O/out/cores/
		strip_arm $O/out/cores/$2_libretro.so
	}
	export PGO_FROM=/work/n72-retro/pgo
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	# RELEASE_ONLY=CORE: that core alone (the others stay as they are)
	case ${RELEASE_ONLY:-all} in all|snes9x2005) rel rel-snes9x2005 snes9x2005 "$O3;$NB" "$PU" ;; esac
	case ${RELEASE_ONLY:-all} in all|fceumm) rel rel-fceumm fceumm "$O3;$NB" "$PU" ;; esac
	# snes9x2002 at -O3 + LTO + PGO (README "LTO + PGO": 8-12% faster than
	# -O2 + PGO; its profiles in pgo/ are from the -O3 LTO training)
	case ${RELEASE_ONLY:-all} in all|snes9x2002) rel rel-snes9x2002 snes9x2002 "$O3;$NB" "-flto=4 $PU" ;; esac
	unset PGO_FROM
	case ${RELEASE_ONLY:-all} in all|gambatte) rel rel-gambatte gambatte "" "" ;; esac ;;
try)	# try-<name>: CORE as released (gcc -O3, the release profile), with
	# the patches as they are now, beside the release (nothing replaced)
	shift; export PGO_FROM=/work/n72-retro/pgo
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	build try-${2:-new} $1 "$O3;$NB" "$PU" ;;
extra)	# the extra cores for comparison (SOURCES.md): snes9x2002 with its ARM
	# renderer and in C, QuickNES; -O2 and -O3 each
	for l in o2 o3; do
		sx=; [ $l = o3 ] && sx="$O3;$NB"
		build gcc-$l-arm snes9x2002 "$sx" "" || true
		XARGS=ARM_ASM=0 build gcc-$l-c snes9x2002 "$sx" "" || true
		build gcc-$l quicknes "$sx" "" || true
	done ;;
one)	# one CORE, gcc -O2, its log printed when it fails (XARGS kept)
	shift; build gcc-o2 $1 "" "" || cat /build/gcc-o2-$1.log | grep -B3 -A8 -m3 -i error ;;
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
	L="-flto=4"
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	P=${PGO_DIR:-/work/n72-retro-build/pgo-lto}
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
	# profiles from pgotrain.sh: /work/n72-retro-build/pgo/{o2,o3}/<core>/
	PU="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
	P=${PGO_DIR:-/work/n72-retro-build/pgo}
	for c in ${PGO_CORES:-snes9x2005 fceumm}; do
		[ -d $P/o2/$c ] && PGO_FROM=$P/o2 build gcc-o2-pgo $c "" "$PU"
		[ -d $P/o3/$c ] && PGO_FROM=$P/o3 build gcc-o3-builtin-pgo $c "$O3;$NB" "$PU"
	done ;;
esac
