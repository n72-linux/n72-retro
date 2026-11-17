#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""
asmfix.py FILE...: rewrite (in place) GNU C inline ARM assembly that
writes operands declared as inputs only, the defect asmcheck.py finds.
Each such operand, [x] "r" (EXPR), becomes an output [x] "+r" (_asm_x) on a
local copy made just before the statement:
    { __typeof__(EXPR) _asm_x = (EXPR); __asm__ (... : [x] "+r" (_asm_x) ...); }
so the C variables stay unchanged, as the code expects, and the compiler
knows the register is clobbered. A statement that loads or stores memory
also gets a "memory" clobber. Text is inserted without new lines, so
macros with continuation lines stay intact.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asmcheck import statements, split_colons, strip_comments, operands, template, NOWRITE  # noqa: E402


def top_split(s, sep=','):
    out, cur, depth, instr, i = [], [], 0, None, 0
    while i < len(s):
        c = s[i]
        if instr:
            cur.append(c)
            if c == '\\' and i + 1 < len(s):
                cur.append(s[i + 1])
                i += 1
            elif c == instr:
                instr = None
        elif c in '"\'':
            instr = c
            cur.append(c)
        elif c in '([':
            depth += 1
            cur.append(c)
        elif c in ')]':
            depth -= 1
            cur.append(c)
        elif c == sep and depth == 0:
            out.append(''.join(cur))
            cur = []
        else:
            cur.append(c)
        i += 1
    out.append(''.join(cur))
    return out


def written_names(tpl):
    names = set()
    for ins_line in re.split(r'[\n;]', template(tpl)):
        s = re.sub(r'^\s*\w+:\s*', '', ins_line.split('@')[0]).strip()
        if not s or s.startswith('.'):
            continue
        mn, args = (re.split(r'\s+', s, maxsplit=1) + [''])[:2]
        args = args.strip()
        first = re.match(r'%\[(\w+)\]', args)
        if first and not NOWRITE.match(mn):
            names.add(first.group(1))
        for pat in (r'\[\s*%\[(\w+)\][^\]]*\]\s*!', r'\[\s*%\[(\w+)\]\s*\]\s*,', r'%\[(\w+)\]\s*!'):
            names.update(m.group(1) for m in re.finditer(pat, args))
    return names


def touches_memory(tpl):
    return re.search(r'\b(ldr|str|ldm|stm|pld)\w*\b', template(tpl), re.I) is not None


def fix(path):
    src = open(path).read()
    edits = []	# (start, end, replacement)
    n = 0
    for off, body in statements(src):
        orig_len = len(body)
        body = strip_comments(body)
        parts = split_colons(body)
        tpl, outs, ins, clob = parts[0], parts[1], parts[2], parts[3]
        extra = parts[4:]
        outnames = {nm for nm, _ in operands(outs) if nm}
        w = written_names(tpl)
        entries = top_split(ins) if ins.strip() else []
        keep, moved, decls = [], [], []
        for e in entries:
            m = re.match(r'(\s*(?:\\\n\s*)*)\[\s*(\w+)\s*\]\s*"r"\s*\((.*)\)[\s\\]*$', e, re.S)
            if m and m.group(2) in w and m.group(2) not in outnames:
                nm, expr = m.group(2), re.sub(r'\\\n', ' ', m.group(3)).strip()
                decls.append('__typeof__(%s) _asm_%s = (%s);' % (expr, nm, expr))
                moved.append('[%s] "+r" (_asm_%s)' % (nm, nm))
            else:
                keep.append(e)
        mem = touches_memory(tpl) and '"memory"' not in clob
        if not moved and not mem:
            continue
        n += 1
        # (inserted after the last operand or string, before any trailing
        # continuation backslash; at the front when the list is empty)
        new_outs = outs
        if moved:
            add = ', '.join(moved)
            if ')' in outs:
                i = outs.rindex(')') + 1
                new_outs = outs[:i] + ', ' + add + outs[i:]
            else:
                new_outs = ' ' + add + ' ' + outs
        new_ins = ','.join(keep) if keep else ' '
        new_clob = clob
        if mem:
            if '"' in clob:
                i = clob.rindex('"') + 1
                new_clob = clob[:i] + ', "memory"' + clob[i:]
            else:
                new_clob = ' "memory"' + clob
        new_body = ':'.join([tpl, new_outs, new_ins, new_clob] + extra)
        # the statement: from "asm" to its closing ")" and the ";" after it
        start = off
        paren = src.index('(', off + 3)
        end = paren + 1 + orig_len + 1
        semi = re.match(r'\s*;', src[end:])
        if not semi:
            raise SystemExit('%s:%d: no ";" after asm' % (path, src.count('\n', 0, off) + 1))
        head = src[start:paren + 1]
        tail_ws = src[end:end + semi.end() - 1]
        repl = head + new_body + ')' + tail_ws + ';'
        if decls:
            repl = '{ ' + ' '.join(decls) + ' ' + repl + ' }'
        edits.append((start, end + semi.end(), repl))
    for s, e, r in reversed(edits):
        src = src[:s] + r + src[e:]
    open(path, 'w').write(src)
    print('%s: %d statements fixed' % (path, n))


for p in sys.argv[1:]:
    fix(p)
