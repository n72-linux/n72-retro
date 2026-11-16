#!/bin/sh
# SPDX-License-Identifier: MIT
# Where the CPU goes while a game plays on layer 0 (perf kernel: cpu-clock
# sampling; panel lit). Unstripped binaries from /root/retro/debug.
#   perfprof.sh CORE ROM [FRAMES]
R=/root/retro D=$R/debug
export LD_LIBRARY_PATH=$R/lib RETROARCH_DRM_DRIVER=n72-clcd
core=$1 rom=$2 n=${3:-900}
printf 'screen_orientation = "1"\ninput_overlay = "%s"\n' \
	$R/overlays/flat/retropad.cfg > $R/logs/perf.cfg
out=$R/logs/perf-$core.data
perf record -q -e cpu-clock -F 997 -o $out -- \
	$D/retroarch --config=$R/play.cfg --appendconfig=$R/logs/perf.cfg \
	-L $D/${core}_libretro.so --max-frames=$n "$rom" > $R/logs/perf-$core.log 2>&1
echo "== $core: by thread and object"
perf report -i $out --stdio --sort comm,dso 2>/dev/null | grep -v '^#' | grep -v '^$' | head -25
echo "== $core: top symbols"
perf report -i $out --stdio --sort dso,sym 2>/dev/null | grep -v '^#' | grep -v '^$' | head -45
