#!/usr/bin/env python3
"""Turns words-*.txt (English|Spanish|German|French|Georgian) into the .lproj folders given as the first argument."""
import sys, glob, os, re
here, out = os.path.dirname(os.path.abspath(__file__)), sys.argv[1]
rows = []
for f in sorted(glob.glob(here + '/words-*.txt')):
    for n, l in enumerate(open(f, encoding='utf-8'), 1):
        l = l.rstrip('\n')
        if not l: continue
        p = l.split('|')
        if len(p) != 5: sys.exit(f'{f}:{n}: {len(p)} columns')
        if len({x.count('%@') for x in p}) != 1: sys.exit(f'{f}:{n}: %@ differs')
        rows.append(p)
esc = lambda s: s.replace('\\', '\\\\').replace('"', '\\"')
for i, code in enumerate(['en', 'es', 'de', 'fr', 'ka']):
    d = f'{out}/{code}.lproj'; os.makedirs(d, exist_ok=True)
    open(d + '/Localizable.strings', 'w', encoding='utf-8').write(''.join(f'"{esc(r[0])}" = "{esc(r[i])}";\n' for r in rows))
for i, code in enumerate(['en', 'es', 'de', 'fr', 'ka']):
    lines = [l.rstrip('\n').split('|') for l in open(here + '/permissions.txt', encoding='utf-8') if l.strip()]
    open(f'{out}/{code}.lproj/InfoPlist.strings', 'w', encoding='utf-8').write(''.join(f'"{l[0]}" = "{esc(l[i + 1])}";\n' for l in lines))
print(len(rows), 'texts in 5 languages')
