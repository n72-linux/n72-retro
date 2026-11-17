#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""
asmcheck.py FILE...: GNU C inline ARM assembly whose template writes an
operand that is declared as an input only ("r"), which the compiler may
assume is unchanged afterwards. Written means the destination of an
instruction (not cmp/cmn/tst/teq, stores or branches), a base register
with write-back ("[%[x], #1]!", "%[x]!" in ldm/stm) or post-indexed
("[%[x]], #2"). Prints FILE:LINE operand instruction for each.
(Approximate: a template is the concatenation of its string literals, and
macros are read as they stand in the source.)
"""
import re
import sys

NOWRITE = re.compile(r'^(cmp|cmn|tst|teq|str|stm|push|b|bl|bx|blx|pld|nop)', re.I)


def statements(src):
    """(offset, text) of each asm statement: asm [volatile] ( ... )"""
    for m in re.finditer(r'\b(__asm__|asm)\s*(__volatile__|volatile)?\s*\(', src):
        i, depth = m.end(), 1
        instr = None
        while i < len(src) and depth:
            c = src[i]
            if instr:
                if c == '\\':
                    i += 1
                elif c == instr:
                    instr = None
            elif src.startswith('//', i):
                j = src.find('\n', i)
                i = len(src) if j < 0 else j
                continue
            elif src.startswith('/*', i):
                j = src.find('*/', i + 2)
                i = len(src) if j < 0 else j + 2
                continue
            elif c in '"\'':
                instr = c
            elif c == '(':
                depth += 1
            elif c == ')':
                depth -= 1
            i += 1
        yield m.start(), src[m.end():i - 1]


def strip_comments(s):
    """C comments outside string literals replaced: // up to the line's end
    (kept), /* */ by a space"""
    out, i, instr = [], 0, None
    while i < len(s):
        c = s[i]
        if instr:
            out.append(c)
            if c == '\\' and i + 1 < len(s):
                out.append(s[i + 1])
                i += 1
            elif c == instr:
                instr = None
        elif c in '"\'':
            instr = c
            out.append(c)
        elif s.startswith('//', i):
            j = s.find('\n', i)
            j = len(s) if j < 0 else j
            # (a continuation backslash ending the comment's line is kept)
            if s[i:j].rstrip().endswith('\\'):
                out.append('\\')
            i = j
            continue
        elif s.startswith('/*', i):
            j = s.find('*/', i + 2)
            i = len(s) if j < 0 else j + 2
            out.append(' ')
            continue
        else:
            out.append(c)
        i += 1
    return ''.join(out)


def split_colons(body):
    """the template, outputs, inputs and clobbers: split at top-level ':'"""
    parts, cur, depth, instr, i = [], [], 0, None, 0
    while i < len(body):
        c = body[i]
        if instr:
            cur.append(c)
            if c == '\\' and i + 1 < len(body):
                cur.append(body[i + 1])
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
        elif c == ':' and depth == 0:
            parts.append(''.join(cur))
            cur = []
        else:
            cur.append(c)
        i += 1
    parts.append(''.join(cur))
    return parts + [''] * (4 - len(parts))


def operands(part):
    """[(name or None, constraint)] in order"""
    out = []
    for m in re.finditer(r'(?:\[\s*(\w+)\s*\])?\s*"([^"]*)"\s*\(', part):
        out.append((m.group(1), m.group(2)))
    return out


def template(t):
    t = re.sub(r'\\\n', '', t)
    return ''.join(bytes(s, 'utf-8').decode('unicode_escape') for s in re.findall(r'"((?:[^"\\]|\\.)*)"', t))


def check(path):
    src = open(path).read()
    for off, body in statements(src):
        line = src.count('\n', 0, off) + 1
        tpl, outs, ins, _ = split_colons(strip_comments(body))
        outs, ins = operands(outs), operands(ins)
        allops = outs + ins
        # the input-only operands: by name and by number
        ro = {}
        for k, (name, con) in enumerate(allops):
            if k >= len(outs) and not any(n == name and name for n, _ in outs):
                ro['%[' + name + ']' if name else '%' + str(k)] = con
                if name:
                    ro['%' + str(k)] = con
        for ins_line in re.split(r'[\n;]', template(tpl)):
            s = re.sub(r'^\s*\w+:\s*', '', ins_line.split('@')[0]).strip()
            if not s or s.startswith('.'):
                continue
            mn, args = (re.split(r'\s+', s, maxsplit=1) + [''])[:2]
            args = args.strip()
            written = set()
            first = re.match(r'(%\[\w+\]|%\d+)', args)
            if first and not NOWRITE.match(mn):
                written.add(first.group(1))
            for w in re.finditer(r'\[\s*(%\[\w+\]|%\d+)[^\]]*\]\s*!', args):
                written.add(w.group(1))
            for w in re.finditer(r'\[\s*(%\[\w+\]|%\d+)\s*\]\s*,', args):
                written.add(w.group(1))
            for w in re.finditer(r'(%\[\w+\]|%\d+)\s*!', args):
                written.add(w.group(1))
            for w in sorted(written & set(ro)):
                print('%s:%d %s (constraint "%s") %s' % (path, line, w, ro[w], s))


if __name__ == '__main__':
    for p in sys.argv[1:]:
        check(p)
