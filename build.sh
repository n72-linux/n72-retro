#!/bin/sh
# SPDX-License-Identifier: MIT
# Cross-build RetroArch and libretro cores for the iPod touch 2G (Alpine
# armhf: ARMv6 ARM1176, VFPv2, hard float, musl) on the Mac, with the cross
# gcc of n72-alpine/toolchain and the sysroot build/alpine/sysroot-armhf:
#   sh n72-retro/build.sh [STEP...]
#   N72_CC=clang sh n72-retro/build.sh [STEP...]     Homebrew clang + lld instead
# STEP: retroarch, or a core name (gambatte snes9x2002 quicknes picodrive
# gpsp pcsx_rearmed mame2003_plus; fceumm/snes9x2005 also kept if asked),
# kit (all built cores), or kit-gpl / apk-gpl (GPL-compatible cores only);
# default: active cores + kit.
# Sources are shallow git clones in build/alpine/src/retro (pinned commits
# below); each build runs in a copy under build/n72-retro/work and only the
# results land in build/n72-retro/out (stripped) and build/n72-retro/debug
# (unstripped, for addr2line).
#
# Variables (tools/variants*.sh use them for the build variants):
#   N72_OPT    the flags given as CFLAGS/CXXFLAGS            (default "-O2 -g")
#   N72_SED    a sed script applied to the core's makefiles after patching
#   N72_CF     more flags, for compiling and linking (-flto, -fprofile-...)
#   N72_ARGS   more make variables
#   N72_OUT    where out/ and debug/ go                     (build/n72-retro)
#   PGO_FROM   a directory of profiles, PGO_FROM/<core>/src/... mirroring
#              the build tree: copied next to the objects before the build
#   N72_PLAIN=1  no release recipe (below), just the flags given
#
# Release recipe (README "Core build tuning"): fceumm and snes9x2005 are
# -O3 + PGO, snes9x2002 -O3 + LTO + PGO, where the profile is what makes -O3
# pay. A gcc profile only fits the gcc release that wrote it: `pgo/` holds
# older gcc 15.2 profiles, and gcc 16 needs new ones in `pgo-gcc16/`
# (tools/variants-gcc.sh pgo-gen, tools/pgotrain.sh). Without a profile for
set -e
NR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$NR/.." && pwd)
TC=$ROOT/n72-alpine/toolchain
HOST=armv6-alpine-linux-musleabihf
command -v $HOST-gcc >/dev/null || . "$TC/env.sh"
SYSROOT=${N72_SYSROOT:-$ROOT/build/alpine/sysroot-armhf}
SRC=$ROOT/build/alpine/src/retro
OUT=${N72_OUT:-$ROOT/build/n72-retro}
B=${N72_BUILD:-$OUT/work}
J=${J:-$(sysctl -n hw.ncpu 2>/dev/null || nproc)}
MAKE=$(command -v gmake || echo make)
SED=$(command -v gsed || echo sed)	# the variants' scripts use GNU sed's \|
GPL_CORES="retroarch fceumm gambatte quicknes gpsp pcsx_rearmed"
STEPS=${*:-"retroarch gambatte snes9x2002 quicknes picodrive gpsp pcsx_rearmed mame2003_plus kit"}

N72_CC=${N72_CC:-gcc}
case $N72_CC in
gcc)   CC=$HOST-gcc CXX=$HOST-g++ AR=$HOST-gcc-ar ;;
clang) CC=$HOST-clang CXX=$HOST-clang++ AR=$HOST-ar ;;
*) echo "N72_CC: gcc or clang"; exit 1 ;;
esac
case "$($CC --version)" in *clang*) KIND=clang ;; *) KIND=gcc ;; esac
STRIP=$HOST-strip READELF=$HOST-readelf
export CC CXX AR STRIP
export PKG_CONFIG_SYSROOT_DIR=$SYSROOT
export PKG_CONFIG_LIBDIR=$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig
# RetroArch's configure and the cores' makefiles ask uname what to build
# for: on the Mac they would say Darwin (toolchain/cross-bin/uname)
PATH="$TC/cross-bin:$PATH"; export PATH
OPT=${N72_OPT:-"-O2 -g"}
echo "compiler: $($CC --version | head -1)"

# repository  commit (or tag)  for each step
pin() {
	case $1 in
	retroarch)     echo "RetroArch v1.22.2" ;;
	fceumm)        echo "libretro-fceumm e0f3086a8104f8fbbe49a2615b10401504a9533f" ;;
	gambatte)      echo "gambatte-libretro 77f2567d718b8973d02caa2daa8dce4953faf811" ;;
	snes9x2005)    echo "snes9x2005 a79dfe9047e7fec58808aefe48ad2bf499c7af11" ;;
	picodrive)     echo "picodrive 1890c2932234c9d30f4cd3851d02228baae8f09e" ;;
	gpsp)          echo "gpsp 5819380c2ffb0900219d700a382ee68c464ebb99" ;;
	pcsx_rearmed)  echo "pcsx_rearmed 7b0e8f8fadfbce3d170d195b9d9eecaabfa08c8e" ;;
	mame2003_plus) echo "mame2003-plus-libretro b8f3861f76cfa8e326ccd2ae14e5fc715228c1c7" ;;
	snes9x2002)    echo "snes9x2002 6ffbf9ef4f0063e1f1b78a40d10c50fc52f2524c" ;;
	quicknes)      echo "QuickNES_Core 26bb785c9deddb66a17717b21bb4e328f03ade32" ;;
	*) echo "unknown step $1" >&2; exit 1 ;;
	esac
}

# armhf libraries RetroArch links: from the cached .apks when the sysroot
# lacks them (no network)
need() { [ -f "$SYSROOT/usr/include/$1" ] || python3 -I "$TC/sysroot-add.py" $2; }
need libudev.h libudev-zero-dev
need alsa/asoundlib.h alsa-lib-dev
need zlib.h zlib-dev
need xf86drm.h libdrm-dev

sed_i() { "$SED" -i.n72bak "$1" "$2" && rm -f "$2.n72bak"; }

# fetch (once) and copy the pinned tree into $B/<step>
prepare() {
	set -- $(pin $1) $1
	repo=$1 rev=$2 step=$3
	if [ ! -d "$SRC/$repo" ]; then
		# into a temporary directory first: a failed fetch leaves nothing
		t=$SRC/.$repo.part; rm -rf "$t"; mkdir -p "$SRC"
		case $rev in
		v*) git clone -q --depth 1 --branch $rev https://github.com/libretro/$repo.git "$t" ;;
		*)  git init -q "$t"
		    git -C "$t" remote add origin https://github.com/libretro/$repo.git
		    git -C "$t" fetch -q --depth 1 origin $rev
		    git -C "$t" -c advice.detachedHead=false checkout -q FETCH_HEAD ;;
		esac
		git -C "$t" submodule -q update --init --recursive --depth 1
		mv "$t" "$SRC/$repo"
	fi
	rm -rf "$B/$step"; mkdir -p "$B"
	cp -a "$SRC/$repo" "$B/$step"
	for p in "$NR"/patches/$step/*.patch; do
		[ -f "$p" ] && patch -d "$B/$step" -p1 -s < "$p"
	done
	cd "$B/$step"
	# a training run's profiles, next to the objects where -fprofile-use looks
	[ -n "$PGO_FROM" ] && [ -d "$PGO_FROM/$step/src" ] && cp -a "$PGO_FROM/$step/src/." .
	for mk in Makefile Makefile.libretro Makefile.common; do
		[ -f $mk ] || continue
		[ -n "$BASE_SED" ] && sed_i "$BASE_SED" $mk
		[ -n "$N72_SED" ] && sed_i "$N72_SED" $mk
	done
	return 0
}

# install a core's .so (stripped) and its unstripped twin
put_core() {
	# musl's loader cannot apply text relocations: refuse such a core
	if $READELF -d $1 | grep -q TEXTREL; then
		echo "$1 has text relocations"; exit 1
	fi
	# nor initial-exec TLS: musl has no static TLS reserve for dlopen()
	if $READELF -r $1 | grep -q TLS_TPOFF; then
		echo "$1 uses initial-exec TLS"; exit 1
	fi
	mkdir -p "$OUT/out/cores" "$OUT/debug"
	cp $1 "$OUT/debug/"
	cp $1 "$OUT/out/cores/"
	case " $N72_CF " in
	*" -fprofile-generate"*)	# (instrumented: left whole)
		# its .gcda paths are this build tree's ($B/<step>/...): how many
		# leading directories pgotrain.sh has libgcov strip (GCOV_PREFIX_STRIP)
		# so that the profiles land as <core>/src/..., the layout PGO_FROM takes
		printf %s "$B/$s" | tr -cd / | wc -c | tr -d ' ' > "$OUT/pgo-strip" ;;
	*) $STRIP "$OUT/out/cores/${1##*/}" ;;
	esac
	ls -l "$OUT/out/cores/${1##*/}"
}

# Makefile.libretro builds: our compiler, ARMv6 flags, no -march guesses
# (flags through the environment: a command-line CFLAGS would wipe the
# makefiles' own CFLAGS += lines)
core_make() {
	CFLAGS="$OPT $N72_CF" CXXFLAGS="$OPT $N72_CF" LDFLAGS="$N72_CF $LDFLAGS" \
		$MAKE -j$J -f ${MK:-Makefile.libretro} platform=${PLAT:-unix} \
		CC=$CC CXX=$CXX AR=$AR "$@" $N72_ARGS
}

# The release recipe of a profiled core, when a profile for this compiler is
# there (see the head of this file): sets N72_SED, N72_CF, PGO_FROM.
O3='s/-O2\([[:space:]]\|$\)/-O3\1/g'
NB='s/-fno-builtin//g'
release_recipe() {	# core [lto]
	[ -n "$N72_PLAIN$N72_OPT$N72_SED$N72_CF$PGO_FROM" ] && return 0	# a variant: as given
	[ "$KIND" = gcc ] || return 0
	P="$NR/pgo-gcc$($CC -dumpversion | cut -d. -f1)"
	if [ -d "$P/$1/src" ]; then
		PGO_FROM=$P
		N72_SED="$O3;$NB"
		N72_CF="-fprofile-use -fprofile-partial-training -Wno-missing-profile -Wno-coverage-mismatch"
		[ "$2" = lto ] && N72_CF="-flto=$J $N72_CF"
		echo "$1: -O3 + PGO${2:+ + LTO} ($P/$1)"
	elif [ "$1" = snes9x2002 ]; then
		N72_SED="$O3;$NB"
		N72_CF="-flto=$J"
		echo "$1: -O3 + LTO (non-PGO default)"
	else
		echo "$1: no profile for this compiler in $P/$1: built -O2, not the measured -O3 + PGO"
	fi
	return 0
}
recipe_done() { [ -n "$RECIPE" ] && unset N72_SED N72_CF PGO_FROM; RECIPE=; return 0; }
with_recipe() {	# core [lto]: release_recipe, remembering to undo it
	RECIPE=
	[ -z "$N72_PLAIN$N72_OPT$N72_SED$N72_CF$PGO_FROM" ] && RECIPE=1
	release_recipe "$@"
}

for s in $STEPS; do
	echo "=== $s"
	BASE_SED= MK= PLAT=
	case $s in
	retroarch)
		prepare retroarch
		# n72-gles (OpenGL ES 1.1, EGL, GBM on the MBX): its headers and a
		# snapshot of its shared library, read-only from ../n72-gles (that
		# checkout belongs to the GLES work; the device has the real one),
		# in a prefix of this build's own, ahead of the sysroot's Mesa
		G=$ROOT/n72-gles GP=$B/gles GB=build
		[ "$N72_CC" = clang ] && [ -f "$G/build-clang/libn72gles.so.1" ] && GB=build-clang
		[ -f "$G/$GB/libn72gles.so.1" ] || { echo "no $G/$GB/libn72gles.so.1: make -C n72-gles"; exit 1; }
		rm -rf "$GP"; mkdir -p "$GP/include" "$GP/lib"
		cp -R "$G/include/EGL" "$G/include/GLES" "$G/include/KHR" "$G/include/gbm.h" \
			"$G/include/n72egl.h" "$GP/include/"
		cp "$G/$GB/libn72gles.so.1" "$GP/lib/"
		for l in libEGL libGLESv1_CM libgbm; do
			ln -sf libn72gles.so.1 "$GP/lib/$l.so"
		done
		for pc in egl glesv1_cm gbm; do
			[ -f "$SYSROOT/usr/lib/pkgconfig/$pc.pc" ] && continue
			echo "the sysroot has no $pc.pc (python3 -I n72-alpine/toolchain/sysroot-add.py mesa-dev)"; exit 1
		done
		# the gl1 driver on GLES 1.1 (patch 0001) over the KMS/GBM context,
		# turned by the display (0002, 0003); udev input with every finger
		# as a pointer, for overlays (0004, libudev-zero); ALSA, threads,
		# the command port, RGUI for debugging. (xdelta off: it would link
		# liblzma, which configure finds now that the sysroot has it; the
		# container's sysroot did not, and the device build never had it.)
		RA_OPT="$OPT" RA_CF="$N72_CF"
		if [ -z "$N72_PLAIN$N72_OPT$N72_CF" ] && [ "$KIND" = gcc ]; then
			RA_OPT="-Os -g"
			RA_CF="-flto=$J"
		fi
		CFLAGS="$RA_OPT $RA_CF -I$GP/include" CXXFLAGS="$RA_OPT $RA_CF -I$GP/include" \
		LDFLAGS="$RA_CF -L$GP/lib" ./configure --prefix=/usr --sysconfdir=/etc \
			--disable-x11 --disable-wayland --disable-vulkan --disable-opengl \
			--disable-opengl_core --enable-egl --enable-kms --enable-opengles1 \
			--enable-n72scaler \
			--disable-sdl --disable-sdl2 --disable-qt --disable-ffmpeg \
			--disable-pulse --disable-jack --disable-oss --disable-pipewire \
			--disable-al --disable-freetype --enable-udev --disable-libusb \
			--disable-materialui --disable-xmb --disable-ozone --enable-rgui \
			--disable-cheevos --disable-discord --disable-translate \
			--disable-accessibility --disable-v4l2 --disable-videocore \
			--disable-online_updater --disable-ssl --disable-builtinmbedtls \
			--disable-cdrom --disable-shaderpipeline \
			--disable-glsl --disable-cg --disable-slang --disable-spirv_cross \
			--disable-glslang --disable-xdelta \
			--enable-alsa --enable-threads --enable-command --enable-networking \
			--enable-zlib --enable-floathard
		grep -q '^HAVE_OPENGLES1 = 1' config.mk || { echo "no OpenGL ES 1.1"; exit 1; }
		grep -q '^HAVE_KMS = 1' config.mk || { echo "no KMS context"; exit 1; }
		grep -q '^HAVE_N72SCALER = 1' config.mk || { echo "no n72scaler driver"; exit 1; }
		$MAKE -j$J $N72_ARGS
		$READELF -d retroarch | grep -q 'libn72gles.so.1' || { echo "retroarch is not linked to libn72gles.so.1"; exit 1; }
		mkdir -p "$OUT/out/bin" "$OUT/debug"
		cp retroarch "$OUT/debug/"
		cp retroarch "$OUT/out/bin/"
		$STRIP "$OUT/out/bin/retroarch"
		ls -l "$OUT/out/bin/retroarch"
		;;
	fceumm)
		with_recipe fceumm
		prepare fceumm
		core_make
		put_core fceumm_libretro.so
		recipe_done ;;
	gambatte)
		RECIPE=
		if [ -z "$N72_PLAIN$N72_OPT$N72_SED$N72_CF$PGO_FROM" ] && [ "$KIND" = gcc ]; then
			RECIPE=1; N72_SED="$O3"
		fi
		prepare gambatte
		core_make
		put_core gambatte_libretro.so
		recipe_done ;;
	snes9x2005)
		with_recipe snes9x2005
		prepare snes9x2005
		MK=Makefile core_make
		put_core snes9x2005_libretro.so
		recipe_done ;;
	snes9x2002)
		# its ARM renderer (as on the 3DS and Miyoo: ARM_ASM=1 without the
		# assembly CPU and SPC700; our patch fixes its operand constraints),
		# at -O2 like the others unless N72_SED says otherwise (its Makefile
		# says -O3), and -Wno-error=incompatible-pointer-types: the renderer
		# assigns functions with a uint32 Offset to pointers with an int32
		# one, the same in the ABI, an error since gcc 14
		with_recipe snes9x2002 lto
		BASE_SED='s/-O3 -DNDEBUG/-O2 -DNDEBUG/'
		prepare snes9x2002
		OPT="$OPT -Wno-error=incompatible-pointer-types" MK=Makefile core_make \
			${SNES9X2002_ARGS:-ARM_ASM=1 ASM_CPU=0 ASM_SPC700=0}
		put_core snes9x2002_libretro.so
		recipe_done ;;
	quicknes)
		RECIPE=
		if [ -z "$N72_PLAIN$N72_OPT$N72_SED$N72_CF$PGO_FROM" ] && [ "$KIND" = gcc ]; then
			RECIPE=1; N72_SED="$O3"; N72_CF="-flto=$J"
		fi
		prepare quicknes
		MK=Makefile core_make
		put_core quicknes_libretro.so
		recipe_done ;;
	picodrive)
		prepare picodrive
		# ARCH=arm picks its ARM defaults: Cyclone 68000 and DRZ80 in
		# assembly, SH2 and SVP dynarecs, assembly renderer and mixer
		# Its assembly is pre-UAL (stmneia...): GNU as, not clang's.
		# The Cyclone generator runs here: build it with the host compiler.
		# (CC through the environment only: a command-line CC would reach
		# the generator's sub-make too)
		AS_OPT=; [ "$KIND" = clang ] && AS_OPT=-fno-integrated-as
		CFLAGS="$OPT $N72_CF $AS_OPT" LDFLAGS="$N72_CF" $MAKE -j$J -f Makefile.libretro \
			platform=unix ARCH=arm HAVE_ARMv6=1 \
			CYCLONE_CC="${HOSTCC:-cc}" CYCLONE_CXX="${HOSTCXX:-c++}" $N72_ARGS
		put_core picodrive_libretro.so ;;
	gpsp)
		RECIPE=
		if [ -z "$N72_PLAIN$N72_OPT$N72_SED$N72_CF$PGO_FROM" ] && [ "$KIND" = gcc ]; then
			RECIPE=1; N72_CF="-flto=$J"
		fi
		prepare gpsp
		MK=Makefile core_make CPU_ARCH=arm HAVE_DYNAREC=1
		put_core gpsp_libretro.so
		recipe_done ;;
	pcsx_rearmed)
		prepare pcsx_rearmed
		# ari64 ARM dynarec; no NEON on the ARM1176, so the unai GPU.
		# Its assembly is pre-UAL (ldmeqfd...): GNU as, not clang's.
		# Pass CFLAGS_OPT explicitly so upstream's CFLAGS_OPT ?= -Ofast does not override OPT.
		AS_OPT=; [ "$KIND" = clang ] && AS_OPT=-fno-integrated-as
		PCSX_OPT=-O2
		for f in $OPT; do case $f in -O*) PCSX_OPT=$f ;; esac; done
		OPT="$OPT $AS_OPT" core_make ARCH=arm DYNAREC=ari64 HAVE_NEON=0 \
			BUILTIN_GPU=unai CFLAGS_OPT="$PCSX_OPT"
		put_core pcsx_rearmed_libretro.so ;;
	mame2003_plus)
		prepare mame2003_plus
		MK=Makefile core_make ARCH=arm
		put_core mame2003_plus_libretro.so ;;
	vkit)
		# the build variants (tools/variants*.sh) with retrobench and the
		# bench/PGO scripts: retro/variants/<variant>/<core>.so, root-owned,
		# for tar xzf ... -C /root
		K=$B/vkit/retro; rm -rf "$B/vkit"; mkdir -p "$K/variants"
		for d in "$OUT"/variants/*/; do
			v=$(basename "$d"); mkdir -p "$K/variants/$v"
			cp "$d"/out/cores/*.so "$K/variants/$v/"
			case $v in
			*pgogen*) [ -f "$d/pgo-strip" ] && cp "$d/pgo-strip" "$K/pgo-strip" ;;
			*) $STRIP "$K/variants/$v"/*.so ;;
			esac
		done
		cp "$OUT/retrobench" "$NR/tools/variantbench.sh" "$NR/tools/pgotrain.sh" "$K/"
		python3 -I "$TC/roottar.py" "$OUT/n72-retro-variants.tar.gz" "$B/vkit" retro
		ls -l "$OUT/n72-retro-variants.tar.gz" ;;
	kit)
		# the phase 0 kit for the device: /root/retro/{bin,cores} + bench tools
		K=$B/kit/root/retro; rm -rf "$B/kit"; mkdir -p "$K"
		cp -a "$OUT/out/bin" "$OUT/out/cores" "$K/"
		# RetroArch's own "flat" gamepads, one layout per system
		# (libretro/common-overlays, CC-BY-4.0; see overlays/flat/SOURCE)
		CO=$SRC/common-overlays
		if [ -d "$CO/gamepads/flat" ]; then
			mkdir -p "$K/overlays/flat"
			cp -a "$CO"/gamepads/flat/*.cfg "$CO/gamepads/flat/img" "$K/overlays/flat/"
			cp "$CO/COPYING" "$K/overlays/flat/COPYING"
			printf '%s\n' "RetroArch's \"flat\" gamepad overlays, from" \
				"https://github.com/libretro/common-overlays (gamepads/flat)," \
				"commit $(git -C "$CO" rev-parse --short HEAD), licence CC-BY-4.0 (COPYING)." \
				> "$K/overlays/flat/SOURCE"
		fi
		# libudev-zero (RetroArch's udev input) beside it, not as a system
		# package: the scripts set LD_LIBRARY_PATH=/root/retro/lib
		mkdir -p "$K/lib"
		cp -a "$SYSROOT"/usr/lib/libudev.so.1* "$K/lib/"
		ls "$K/lib"
		cp "$NR/tools/bench.cfg" "$NR/tools/corebench.sh" "$NR/tools/play.cfg" "$NR/tools/play.sh" \
			"$NR/tools/n72-retro-launch" "$NR/tools/defaults.cfg" "$NR/tools/benchall.sh" "$NR/tools/quiet.sh" "$NR/tools/fpsbench.sh" "$K/"
		# only retro/... and root-owned: extract with tar xzf ... -C /root.
		# Never "./" or "./root" entries: extracting those as root would
		# give / and /root this archive's owner and modes (a Mac-made one
		# chowned /root to uid 501 once, and dropbear then refused all keys).
		# roottar.py writes every entry as 0:0 and refuses such names.
		KIT=${N72_KIT:-$OUT/n72-retro-kit.tar.gz}
		python3 -I "$TC/roottar.py" "$KIT" "$B/kit/root" retro
		ls -l "$KIT" ;;
	kit-gpl|apk-gpl)
		# Publicly distributable staging (GPL/LGPL/CC-BY only; excludes
		# non-commercial snes9x2002, snes9x2005, picodrive, mame2003_plus)
		local gpl="$OUT/out-gpl" core
		rm -rf "$gpl"
		mkdir -p "$gpl/usr/bin" "$gpl/usr/lib/libretro" "$gpl/usr/share/n72-retro/overlays" "$gpl/usr/share/licenses/n72-retro"
		[ -x "$OUT/out/bin/retroarch" ] || { echo "missing $OUT/out/bin/retroarch: build retroarch first"; exit 1; }
		install -m 0755 "$OUT/out/bin/retroarch" "$gpl/usr/bin/retroarch"
		install -m 0755 "$NR/tools/n72-retro-launch" "$gpl/usr/bin/n72-retro-launch"
		install -m 0644 "$NR/tools/defaults.cfg" "$gpl/usr/share/n72-retro/defaults.cfg"
		for core in fceumm gambatte quicknes gpsp pcsx_rearmed; do
			[ -f "$OUT/out/cores/${core}_libretro.so" ] &&
				install -m 0755 "$OUT/out/cores/${core}_libretro.so" "$gpl/usr/lib/libretro/"
		done
		if [ -d "$SRC/common-overlays/gamepads/flat" ]; then
			mkdir -p "$gpl/usr/share/n72-retro/overlays/flat"
			cp -a "$SRC"/common-overlays/gamepads/flat/*.cfg "$SRC/common-overlays/gamepads/flat/img" "$gpl/usr/share/n72-retro/overlays/flat/"
			install -m 0644 "$SRC/common-overlays/COPYING" "$gpl/usr/share/licenses/n72-retro/COPYING.common-overlays"
		fi
		[ -f "$SRC/RetroArch/COPYING" ] && install -m 0644 "$SRC/RetroArch/COPYING" "$gpl/usr/share/licenses/n72-retro/COPYING.RetroArch"
		ls -la "$gpl/usr/lib/libretro"
		if [ "$s" = kit-gpl ]; then
			mkdir -p "$B/kit-gpl/root/retro/bin" "$B/kit-gpl/root/retro/cores" "$B/kit-gpl/root/retro/lib"
			cp -a "$gpl/usr/bin/." "$B/kit-gpl/root/retro/bin/"
			cp -a "$gpl/usr/lib/libretro/." "$B/kit-gpl/root/retro/cores/"
			cp -a "$gpl/usr/share/n72-retro/overlays" "$B/kit-gpl/root/retro/" 2>/dev/null || true
			cp -a "$gpl/usr/share/licenses/n72-retro" "$B/kit-gpl/root/retro/licenses"
			cp -a "$SYSROOT"/usr/lib/libudev.so.1* "$B/kit-gpl/root/retro/lib/" 2>/dev/null || true
			python3 -I "$TC/roottar.py" "$OUT/n72-retro-kit-gpl.tar.gz" "$B/kit-gpl/root" retro
			ls -l "$OUT/n72-retro-kit-gpl.tar.gz"
		fi ;;
	*) echo "unknown step $s"; exit 1 ;;
	esac
done
