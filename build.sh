#!/bin/sh
# Cross-build RetroArch and libretro cores for the iPod touch 2G (Alpine
# armhf: ARMv6 ARM1176, VFPv2, hard float, musl) in the n72-alpine container,
# with its clang wrapper and /sysroot. Run from the workspace:
#   docker run --rm --tmpfs /build:size=1g,exec -v ~/n72-linux:/work \
#       n72-alpine sh n72-retro/build.sh [STEP...]
# STEP: retroarch, or a core name (fceumm gambatte snes9x2005 picodrive gpsp
# pcsx_rearmed mame2003_plus), or kit (pack the results for the device);
# default: all of them, then kit.
# Sources are shallow git clones in alpine-work/src/retro (pinned commits
# below); each build runs in /build (tmpfs: the Mac's disk is nearly full)
# and only the results land in n72-retro-build/out (stripped) and
# n72-retro-build/debug (unstripped, for addr2line).
set -e
ROOT=/work
NR=$ROOT/n72-retro
SRC=$ROOT/alpine-work/src/retro
OUT=${N72_OUT:-$ROOT/n72-retro-build}
HOST=armv6-alpine-linux-musleabihf
J=$(nproc)
STEPS=${*:-"retroarch fceumm gambatte snes9x2005 picodrive gpsp pcsx_rearmed mame2003_plus overlays kit"}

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
	*) echo "unknown step $1" >&2; exit 1 ;;
	esac
}

# armhf libraries RetroArch links (cached .apks: no network on later runs)
mkdir -p $ROOT/alpine-work/apk-cache
apk add -q --root /sysroot --arch armhf --no-scripts --cache-dir $ROOT/alpine-work/apk-cache \
	--keys-dir /usr/share/apk/keys/armhf \
	libstdc++-dev g++ alsa-lib-dev zlib-dev libdrm-dev libudev-zero-dev
# C++ (the image only has the C wrapper): clang++ with the sysroot's libstdc++
CXXW=/usr/local/bin/$HOST-g++
if [ ! -x $CXXW ]; then
	sed 's/^exec clang /exec clang++ /' /usr/local/bin/$HOST-gcc > $CXXW
	chmod 755 $CXXW
	ln -sf $HOST-g++ /usr/local/bin/$HOST-c++
fi
# GNU as for assembly clang's integrated assembler rejects (-fno-integrated-as)
ln -sf /usr/bin/arm-none-eabi-as /usr/local/bin/$HOST-as
export CC=$HOST-gcc CXX=$HOST-g++ AR=$HOST-ar STRIP=$HOST-strip
export PKG_CONFIG_SYSROOT_DIR=/sysroot
export PKG_CONFIG_LIBDIR=/sysroot/usr/lib/pkgconfig:/sysroot/usr/share/pkgconfig
# (overridable, for build variants: N72_OPT, N72_OUT, and N72_SED, a sed
# script applied to the core's makefiles after patching)
OPT=${N72_OPT:-"-O2 -g"}

# fetch (once) and copy the pinned tree into /build/<step>
prepare() {
	set -- $(pin $1) $1
	repo=$1 rev=$2 step=$3
	if [ ! -d $SRC/$repo ]; then
		# into a temporary directory first: a failed fetch leaves nothing
		t=$SRC/.$repo.part; rm -rf $t; mkdir -p $SRC
		case $rev in
		v*) git clone -q --depth 1 --branch $rev https://github.com/libretro/$repo.git $t ;;
		*)  git init -q $t
		    git -C $t remote add origin https://github.com/libretro/$repo.git
		    git -C $t fetch -q --depth 1 origin $rev
		    git -C $t -c advice.detachedHead=false checkout -q FETCH_HEAD ;;
		esac
		git -C $t submodule -q update --init --recursive --depth 1
		mv $t $SRC/$repo
	fi
	rm -rf /build/$step
	cp -a $SRC/$repo /build/$step
	for p in $NR/patches/$step/*.patch; do
		[ -f "$p" ] && patch -d /build/$step -p1 -s < $p
	done
	cd /build/$step
	if [ -n "$N72_SED" ]; then
		for mk in Makefile Makefile.libretro Makefile.common; do
			[ -f $mk ] && sed -i "$N72_SED" $mk
		done
	fi
}

# install a core's .so (stripped) and its unstripped twin
put_core() {
	# musl's loader cannot apply text relocations: refuse such a core
	if llvm-readelf -d $1 | grep -q TEXTREL; then
		echo "$1 has text relocations"; exit 1
	fi
	# nor initial-exec TLS: musl has no static TLS reserve for dlopen()
	if llvm-readelf -r $1 | grep -q TLS_TPOFF; then
		echo "$1 uses initial-exec TLS"; exit 1
	fi
	mkdir -p $OUT/out/cores $OUT/debug
	cp $1 $OUT/debug/
	cp $1 $OUT/out/cores/
	$STRIP $OUT/out/cores/${1##*/}
	ls -l $OUT/out/cores/${1##*/}
}

# Makefile.libretro builds: our compiler, ARMv6 flags, no -march guesses
# (flags through the environment: a command-line CFLAGS would wipe the
# makefiles' own CFLAGS += lines)
core_make() {
	CFLAGS="$OPT" CXXFLAGS="$OPT" make -j$J -f ${MK:-Makefile.libretro} platform=${PLAT:-unix} \
		CC=$CC CXX=$CXX AR=$AR "$@"
}

for s in $STEPS; do
	echo "=== $s"
	case $s in
	retroarch)
		prepare retroarch
		# n72-gles (OpenGL ES 1.1, EGL, GBM on the MBX): its headers and a
		# snapshot of its shared library, read-only from ../n72-gles (that
		# checkout belongs to the GLES work; the device has the real one)
		G=$ROOT/n72-gles
		cp -R $G/include/EGL $G/include/GLES $G/include/KHR $G/include/gbm.h \
			$G/include/n72egl.h /sysroot/usr/include/
		cp $G/build/libn72gles.so.1 /sysroot/usr/lib/
		for l in libEGL libGLESv1_CM libgbm; do
			ln -sf libn72gles.so.1 /sysroot/usr/lib/$l.so
		done
		for pc in egl glesv1_cm gbm; do
			sed 's:@PREFIX@:/usr:' $G/pkgconfig/$pc.pc.in > /sysroot/usr/lib/pkgconfig/$pc.pc
		done
		# the gl1 driver on GLES 1.1 (patch 0001) over the KMS/GBM context,
		# turned by the display (0002, 0003); udev input with every finger
		# as a pointer, for overlays (0004, libudev-zero); ALSA, threads,
		# the command port, RGUI for debugging.
		CFLAGS="$OPT" CXXFLAGS="$OPT" ./configure --prefix=/usr --sysconfdir=/etc \
			--disable-x11 --disable-wayland --disable-vulkan --disable-opengl \
			--disable-opengl_core --enable-egl --enable-kms --enable-opengles1 \
			--disable-sdl --disable-sdl2 --disable-qt --disable-ffmpeg \
			--disable-pulse --disable-jack --disable-oss --disable-pipewire \
			--disable-al --disable-freetype --enable-udev --disable-libusb \
			--disable-materialui --disable-xmb --disable-ozone --enable-rgui \
			--disable-cheevos --disable-discord --disable-translate \
			--disable-accessibility --disable-v4l2 --disable-videocore \
			--disable-online_updater --disable-ssl --disable-builtinmbedtls \
			--disable-cdrom --disable-shaderpipeline \
			--disable-glsl --disable-cg --disable-slang --disable-spirv_cross \
			--disable-glslang \
			--enable-alsa --enable-threads --enable-command --enable-networking \
			--enable-zlib --enable-floathard
		grep -q '^HAVE_OPENGLES1 = 1' config.mk || { echo "no OpenGL ES 1.1"; exit 1; }
		grep -q '^HAVE_KMS = 1' config.mk || { echo "no KMS context"; exit 1; }
		make -j$J
		mkdir -p $OUT/out/bin $OUT/debug
		cp retroarch $OUT/debug/
		cp retroarch $OUT/out/bin/
		$STRIP $OUT/out/bin/retroarch
		ls -l $OUT/out/bin/retroarch
		;;
	fceumm)
		prepare fceumm
		core_make
		put_core fceumm_libretro.so ;;
	gambatte)
		prepare gambatte
		core_make
		put_core gambatte_libretro.so ;;
	snes9x2005)
		prepare snes9x2005
		MK=Makefile core_make
		put_core snes9x2005_libretro.so ;;
	picodrive)
		prepare picodrive
		# ARCH=arm picks its ARM defaults: Cyclone 68000 and DRZ80 in
		# assembly, SH2 and SVP dynarecs, assembly renderer and mixer
		# Its assembly is pre-UAL (stmneia...): GNU as, not clang's.
		# The Cyclone generator runs here: build it with the host compiler.
		apk add -q --cache-dir $ROOT/alpine-work/apk-cache g++ >/dev/null
		# (CC through the environment only: a command-line CC would reach
		# the generator's sub-make too)
		CFLAGS="$OPT -fno-integrated-as" make -j$J -f Makefile.libretro \
			platform=unix ARCH=arm HAVE_ARMv6=1 CYCLONE_CC=gcc CYCLONE_CXX=g++
		put_core picodrive_libretro.so ;;
	gpsp)
		prepare gpsp
		MK=Makefile core_make CPU_ARCH=arm HAVE_DYNAREC=1
		put_core gpsp_libretro.so ;;
	pcsx_rearmed)
		prepare pcsx_rearmed
		# ari64 ARM dynarec; no NEON on the ARM1176, so the unai GPU.
		# Its assembly is pre-UAL (ldmeqfd...): GNU as, not clang's.
		OPT="$OPT -fno-integrated-as" core_make ARCH=arm DYNAREC=ari64 HAVE_NEON=0 \
			BUILTIN_GPU=unai
		put_core pcsx_rearmed_libretro.so ;;
	mame2003_plus)
		prepare mame2003_plus
		MK=Makefile core_make ARCH=arm
		put_core mame2003_plus_libretro.so ;;
	overlays)
		# Material You gamepad overlays, every n72-ui accent, dark and light
		apk add -q --cache-dir $ROOT/alpine-work/apk-cache py3-pillow >/dev/null
		rm -rf $OUT/out/overlays
		python3 $NR/tools/mkoverlay.py $OUT/out/overlays \
			$ROOT/lvgl-src/lvgl/scripts/built_in_font/Montserrat-Medium.ttf | tail -1
		;;
	vkit)
		# the build variants (tools/variants*.sh) with retrobench and the
		# bench/PGO scripts: retro/variants/<variant>/<core>.so, root-owned,
		# for tar xzf ... -C /root
		K=/build/vkit/retro; rm -rf /build/vkit; mkdir -p $K/variants
		for d in $OUT/variants/*/; do
			v=$(basename $d); mkdir -p $K/variants/$v
			cp $d/out/cores/*.so $K/variants/$v/
			case $v in *pgogen*) ;; *) $STRIP $K/variants/$v/*.so ;; esac
		done
		cp $OUT/retrobench $NR/tools/variantbench.sh $NR/tools/pgotrain.sh $K/
		chown -R 0:0 $K
		tar -C /build/vkit -czf $OUT/n72-retro-variants.tar.gz --numeric-owner retro
		ls -l $OUT/n72-retro-variants.tar.gz ;;
	kit)
		# the phase 0 kit for the device: /root/retro/{bin,cores} + bench tools
		K=/build/kit/root/retro; rm -rf /build/kit; mkdir -p $K
		cp -a $OUT/out/bin $OUT/out/cores $K/
		[ -d $OUT/out/overlays ] && cp -a $OUT/out/overlays $K/
		# RetroArch's own "flat" gamepads, one layout per system
		# (libretro/common-overlays, CC-BY-4.0; see overlays/flat/SOURCE)
		CO=$SRC/common-overlays
		if [ -d $CO/gamepads/flat ]; then
			mkdir -p $K/overlays/flat
			cp -a $CO/gamepads/flat/*.cfg $CO/gamepads/flat/img $K/overlays/flat/
			cp $CO/COPYING $K/overlays/flat/COPYING
			printf '%s\n' "RetroArch's \"flat\" gamepad overlays, from" \
				"https://github.com/libretro/common-overlays (gamepads/flat)," \
				"commit $(git -C $CO rev-parse --short HEAD), licence CC-BY-4.0 (COPYING)." \
				> $K/overlays/flat/SOURCE
			# the layouts n72-retro-launch uses: buttons out of n72-ui's
			# top strip (APP_EDGE_H, 24 of 320 px; touches there pull its
			# bar), 0.08 of the height. (CC-BY: the change is noted.)
			( cd $K/overlays/flat && python3 $NR/tools/overlay-strip.py 0.08 \
				snes.cfg nes.cfg gameboy.cfg gba.cfg genesis.cfg sms.cfg \
				psx.cfg arcade.cfg retropad.cfg ) > $K/overlays/flat/CHANGES
			printf '%s\n' "Changed for n72-retro: the buttons listed in CHANGES moved" \
				"(or shortened) below the top 8% of the screen." >> $K/overlays/flat/SOURCE
		fi
		# libudev-zero (RetroArch's udev input) beside it, not as a system
		# package: the scripts set LD_LIBRARY_PATH=/root/retro/lib
		apk add -q --root /sysroot --arch armhf --no-scripts \
			--cache-dir $ROOT/alpine-work/apk-cache \
			--keys-dir /usr/share/apk/keys/armhf libudev-zero >/dev/null
		mkdir -p $K/lib
		cp -a /sysroot/usr/lib/libudev.so.1* $K/lib/
		ls $K/lib
		cp $NR/tools/bench.cfg $NR/tools/corebench.sh $NR/tools/play.cfg $NR/tools/play.sh \
			$NR/tools/n72-retro-launch $NR/tools/defaults.cfg $NR/tools/benchall.sh $NR/tools/quiet.sh $NR/tools/fpsbench.sh $K/
		# only retro/... and root-owned: extract with tar xzf ... -C /root.
		# Never "./" or "./root" entries: extracting those as root would
		# give / and /root this archive's owner and modes (a Mac-made one
		# chowned /root to uid 501 once, and dropbear then refused all keys)
		chown -R 0:0 /build/kit/root/retro
		tar -C /build/kit/root -czf $OUT/n72-retro-kit.tar.gz --numeric-owner retro
		ls -l $OUT/n72-retro-kit.tar.gz ;;
	*) echo "unknown step $s"; exit 1 ;;
	esac
done
