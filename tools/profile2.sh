#!/bin/sh
# Frame timing with the panel provably lit, old and new n72-gles, and the
# system calls per frame.
#   profile2.sh CORE ROM [FRAMES]
# For each run: panel_power 1 just before, the frame interrupts counted
# during the run (should be ~60/s), panel_power read after. Libraries: the
# system n72-gles ("sys") and /root/retro/lib-test ("test", if there).
R=/root/retro P=/sys/devices/platform/soc/38900000.lcd/panel_power
export RETROARCH_DRM_DRIVER=n72-clcd
core=$1 rom=$2 n=${3:-600}
printf 'screen_orientation = "1"\ninput_overlay = "%s"\n' \
	$R/overlays/n72-violet-dark/retropad.cfg > $R/logs/prof.cfg
irqs() { awk '/n72-clcd/ { print $2 }' /proc/interrupts; }
run() {	# name libdir [wrapper...]
	name=$1 lib=$2; shift 2
	echo 1 > $P
	i0=$(irqs); t0=$(cut -d' ' -f1 /proc/uptime)
	LD_LIBRARY_PATH=$lib:$R/lib RETROARCH_N72_TIMING=1 "$@" $R/bin/retroarch \
		--config=$R/play.cfg --appendconfig=$R/logs/prof.cfg \
		-L $R/cores/${core}_libretro.so --max-frames=$n "$rom" > $R/logs/p2-$name.log 2>&1
	i1=$(irqs); t1=$(cut -d' ' -f1 /proc/uptime)
	echo "== $core $name: panel after $(cat $P), frame irqs $(awk -v a=$i0 -v b=$i1 -v s=$t0 -v e=$t1 'BEGIN { printf "%.1f/s", (b - a) / (e - s) }')"
	grep '^\[n72t\]' $R/logs/p2-$name.log | tail -2 | sed 's/, /\n    /g' |
		grep -E 'period|upload|wait|video|core'
}
run sys /usr/lib
[ -f $R/lib-test/libn72gles.so.1 ] && run test $R/lib-test
if command -v strace >/dev/null; then
	echo "== system calls ($n frames)"
	run strace /usr/lib strace -f -c -o $R/logs/p2-strace.txt
	head -25 $R/logs/p2-strace.txt
	strace -f -e trace=openat,open,stat,statx,access,readlink -o $R/logs/p2-files.txt \
		$R/bin/retroarch --config=$R/play.cfg --appendconfig=$R/logs/prof.cfg \
		-L $R/cores/${core}_libretro.so --max-frames=300 "$rom" > /dev/null 2>&1
	echo "== files opened, most often"
	sed -n 's/.*\(open\|openat\|stat\|statx\|access\|readlink\)(\(AT_FDCWD, \)\?"\([^"]*\)".*/\3/p' \
		$R/logs/p2-files.txt | sort | uniq -c | sort -rn | head -15
else
	echo "(no strace on the device)"
fi
