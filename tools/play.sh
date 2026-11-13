#!/bin/sh
# Phase 1: run a game on the screen (layer 0) for SECS seconds and log it.
#   play.sh CORE ROM [SECS]
# n72-ui stays on layer 1 (its own KMS device); RetroArch takes layer 0.
# Stop it early with: retroarch --command QUIT (network command port).
R=/root/retro
core=$1 rom=$2 secs=${3:-30}
[ -f "$rom" ] || { echo "usage: $0 CORE ROM [SECS]"; exit 1; }
mkdir -p $R/system $R/saves $R/states $R/logs
log=$R/logs/play-$core-$(basename "$rom").log
$R/bin/retroarch --config=$R/play.cfg -L $R/cores/${core}_libretro.so "$rom" > "$log" 2>&1 &
pid=$!
sleep $secs
kill $pid 2>/dev/null; wait $pid 2>/dev/null
grep -E "GL1|KMS|EGL|Video|ERROR" "$log" | head -30
