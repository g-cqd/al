#!/usr/bin/env python3
"""Compare canonical dumps (TSV: name, ok|err[, json]) from AemiJSON and al. Strings compare decoded; numbers compare as float."""
import sys, json, math
def load(p):
    d = {}
    for line in open(p, encoding="utf-8", errors="surrogateescape"):
        parts = line.rstrip("\n").split("\t", 2)
        d[parts[0]] = parts[1:] 
    return d
def norm(x):
    if isinstance(x, bool) or x is None or isinstance(x, str): return x
    if isinstance(x, (int, float)): return ("n", float(x))
    if isinstance(x, list): return [norm(i) for i in x]
    if isinstance(x, dict): return {k: norm(v) for k, v in x.items()}
def _int(t):
    try: return float(int(t))
    except OverflowError: return float('inf') if not t.startswith('-') else float('-inf')
def parse(t):
    return norm(json.loads(t, parse_float=float, parse_int=_int, parse_constant=lambda c: (_ for _ in ()).throw(ValueError(c))))
a, b = load(sys.argv[1]), load(sys.argv[2])
n = bad = 0
for name in sorted(a):
    n += 1
    ra, rb = a[name], b.get(name)
    if rb is None or ra[0] != rb[0]:
        bad += 1; print("VERDICT", name, ra[0], rb and rb[0]); continue
    if ra[0] == "ok":
        try:
            if parse(ra[1]) != parse(rb[1]): bad += 1; print("VALUE", name, ra[1][:100], "|", rb[1][:100])
        except Exception as e:
            bad += 1; print("PARSEFAIL", name, e, ra[1][:80], "|", rb[1][:80])
    if bad > 8: break
print(f"{n} docs compared, {bad} mismatches")
sys.exit(1 if bad else 0)
