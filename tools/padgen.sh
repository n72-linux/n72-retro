# SPDX-License-Identifier: MIT
# padgen: build RETROBENCH_PAD strings (sourced by the device scripts)
# hold FROM TO IDS            -> FROM-TO:IDS
# taps FROM TO PERIOD LEN IDS -> IDS pressed LEN frames every PERIOD frames
hold() { printf '%s-%s:%s;' $1 $2 $3; }
taps() { f=$1; while [ $f -lt $2 ]; do printf '%s-%s:%s;' $f $((f + $4 - 1)) $5; f=$((f + $3)); done; }
