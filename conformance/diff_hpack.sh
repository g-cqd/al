#!/usr/bin/env bash
# usage: diff_hpack.sh SEED COUNT [TABLE]  — every connection must decode identically (fields in order, or error) in AemiHTTP and al
set -euo pipefail; cd "$(dirname "$0")"; seed=$1; count=$2; table=${3:-4096}
python3 fuzz_hpack.py "$seed" "$count" "$table" > /tmp/hp$seed.in
swift-hpack/.build/release/hpackdiff "$table" < /tmp/hp$seed.in | sed -E 's/ [n-]$//' > /tmp/hp$seed.sw
al-hpack/runner "$table" < /tmp/hp$seed.in | sed -E 's/ [n-]$//' > /tmp/hp$seed.al
python3 - "$seed" <<'PY'
import sys
seed=sys.argv[1]
def norm(l):
    # Swift's HeaderField stores Strings: non-UTF-8 octets are replaced by U+FFFD (finding F-HPACK-1); compare modulo that.
    if l.startswith("H "):
        _, n, v = l.split(" ")
        f = lambda h: bytes.fromhex(h).decode("utf-8", "replace").encode("utf-8").hex()
        return f"H {f(n)} {f(v)}"
    return l
def conns(p):
    out, cur = [], []
    for l in open(p).read().split("\n"):
        if l == "=": out.append(cur); cur = []
        else: cur.append(norm(l))
    return out
a, b, inp = conns(f"/tmp/hp{seed}.sw"), conns(f"/tmp/hp{seed}.al"), open(f"/tmp/hp{seed}.in").read().split("\n")
bad = 0; ok = 0; err = 0
for i, (x, y) in enumerate(zip(a, b)):
    if x == y:
        if "E" in x: err += 1
        else: ok += 1
    else:
        bad += 1
        if bad <= 5:
            k = next((j for j in range(max(len(x), len(y))) if (x[j] if j < len(x) else None) != (y[j] if j < len(y) else None)), 0)
            print("MISMATCH conn", i, "line", k, "\n  input:", inp[i][:160], "\n  swift:", x[k] if k < len(x) else None, "\n  al   :", y[k] if k < len(y) else None)
print(f"seed {seed}: {len(a)} connections ({ok} fully decoded, {err} ended in error), {bad} mismatches")
PY
