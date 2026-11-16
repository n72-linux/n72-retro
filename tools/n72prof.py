#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""
n72prof.py SAMPLES MAPS [BIN=LOCAL ...]: n72prof.so's samples by function.

SAMPLES is the .bin it wrote, MAPS a copy of /proc/PID/maps taken while the
program ran. Each sampled pc goes to its mapping's file; BIN=LOCAL gives
the local (unstripped, same build) copy of a device path, e.g.
  /root/retro/bin/retroarch=n72-retro-build/debug/retroarch
Without one, the device path is looked for under /sysroot. Symbols come
from llvm-nm (run in the n72-alpine container). Prints the share of
samples by file, then the top functions with their callers (lr).
"""
import bisect
import collections
import os
import struct
import subprocess
import sys

samp, mapsf = sys.argv[1], sys.argv[2]
local = dict(a.split('=', 1) for a in sys.argv[3:])

d = open(samp, 'rb').read()
assert d[:4] == b'N72Q'
n = struct.unpack('<I', d[4:8])[0]
triples = [struct.unpack('<III', d[8 + 12 * i:20 + 12 * i]) for i in range(n)]
pairs = [(pc, lr) for pc, lr, _ in triples]
tids = collections.Counter(t for _, _, t in triples)

maps = []	# (start, end, offset, path)
for line in open(mapsf):
    f = line.split()
    if len(f) < 6 or 'x' not in f[1]:
        continue
    s, e = (int(x, 16) for x in f[0].split('-'))
    maps.append((s, e, int(f[2], 16), f[5]))
maps.sort()
starts = [m[0] for m in maps]

symcache = {}
segcache = {}


def segs(path):
    """(file offset, size, vaddr) of the LOAD segments (llvm-readelf -l)"""
    if path in segcache:
        return segcache[path]
    lp = local.get(path) or ('/sysroot' + path if os.path.exists('/sysroot' + path) else path)
    out = []
    try:
        r = subprocess.run(['llvm-readelf', '-lW', lp], capture_output=True, text=True).stdout
    except OSError:
        r = ''
    for l in r.splitlines():
        p = l.split()
        if p and p[0] == 'LOAD':
            out.append((int(p[1], 16), int(p[4], 16), int(p[2], 16)))
    segcache[path] = out
    return out


def syms(path):
    if path in symcache:
        return symcache[path]
    lp = local.get(path) or ('/sysroot' + path if os.path.exists('/sysroot' + path) else path)
    out = []
    for args in (['llvm-nm', '-n', '--defined-only', lp], ['llvm-nm', '-n', '-D', '--defined-only', lp]):
        try:
            r = subprocess.run(args, capture_output=True, text=True).stdout
        except OSError:
            r = ''
        for l in r.splitlines():
            p = l.split()
            if len(p) == 3 and p[1] in 'tTwW':
                out.append((int(p[0], 16) & ~1, p[2]))
        if out:
            break
    out.sort()
    symcache[path] = ([a for a, _ in out], [b for _, b in out])
    return symcache[path]


def where(pc):
    i = bisect.bisect_right(starts, pc) - 1
    if i < 0 or pc >= maps[i][1]:
        return ('?', '?')
    s, e, off, path = maps[i]
    fo = pc - s + off		# the file offset, then its segment's vaddr
    v = fo
    for so, sz, va in segs(path):
        if so <= fo < so + sz:
            v = fo - so + va
            break
    addrs, names = syms(path)
    j = bisect.bisect_right(addrs, v) - 1
    return (os.path.basename(path), names[j] if j >= 0 else '?')


byfile = collections.Counter()
byfn = collections.Counter()
callers = collections.defaultdict(collections.Counter)
for pc, lr in pairs:
    f, fn = where(pc)
    byfile[f] += 1
    byfn[(f, fn)] += 1
    callers[(f, fn)][where(lr)[1]] += 1

print('%d samples' % n)
for t, c in tids.most_common():
    print('%6.2f%%  thread %d' % (100.0 * c / n, t))
for f, c in byfile.most_common():
    print('%6.2f%%  %s' % (100.0 * c / n, f))
print()
for (f, fn), c in byfn.most_common(int(os.environ.get('TOP', '45'))):
    top = ', '.join('%s %d%%' % (k, 100 * v // c) for k, v in callers[(f, fn)].most_common(3))
    print('%6.2f%%  %-28s %-40s <- %s' % (100.0 * c / n, f[:28], fn[:40], top))
