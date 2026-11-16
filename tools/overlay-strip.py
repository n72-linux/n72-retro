#!/usr/bin/env python3
"""
overlay-strip.py LIMIT CFG... : move RetroArch overlay buttons clear of the
top strip that n72-ui keeps for itself over an application (APP_EDGE_H,
24 px of the 320 px landscape screen: a touch there pulls n72-ui's bar and
never reaches the game).

In every landscape overlay of each CFG (in place), a button whose picture
reaches above LIMIT (a fraction of the screen height) is moved down until it
does not; if that would put it over another button, it is shortened from
the top instead (its bottom stays). Its touch area may still reach into the
strip by its range_mod margin: only that margin is lost. Portrait overlays
are left as they are (games play in landscape here). Prints what changed.
"""
import re
import sys

limit = float(sys.argv[1])
DESC = re.compile(r'^(overlay(\d+)_desc(\d+)\s*=\s*")([^"]*)(".*)$')

for path in sys.argv[2:]:
    lines = open(path).read().split('\n')
    names = dict(re.findall(r'^overlay(\d+)_name\s*=\s*"([^"]*)"', '\n'.join(lines), re.M))
    descs = {}		# overlay -> [[desc, name, x, y, rx, ry, line index]]
    for i, l in enumerate(lines):
        m = DESC.match(l)
        if not m:
            continue
        p = m.group(4).split(',')
        if len(p) < 6:
            continue
        descs.setdefault(m.group(2), []).append(
            [m.group(3), p[0], float(p[1]), float(p[2]), float(p[4]), float(p[5]), i])
    moved = 0
    for o, ds in descs.items():
        if 'portrait' in names.get(o, ''):
            continue
        for d in ds:
            if d[3] - d[5] >= limit:
                continue
            m = DESC.match(lines[d[6]])
            p = m.group(4).split(',')
            y, ry = limit + d[5], d[5]
            if any(e is not d and abs(e[2] - d[2]) < e[4] + d[4] and
                   abs(e[3] - y) < e[5] + ry for e in ds):
                bottom = d[3] + d[5]	# (another button in the way: shorter)
                y, ry = (limit + bottom) / 2, (bottom - limit) / 2
            p[2], p[5] = '%.5f' % y, '%.5f' % ry
            lines[d[6]] = m.group(1) + ','.join(p) + m.group(5)
            print('%s: %s %s: y %.5f -> %.5f, height %.5f -> %.5f' %
                  (path, names.get(o, o), d[1], d[3], y, d[5], ry))
            d[3], d[5] = y, ry
            moved += 1
    if moved:
        open(path, 'w').write('\n'.join(lines))
