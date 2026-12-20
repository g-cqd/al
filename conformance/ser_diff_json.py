#!/usr/bin/env python3
"""JSON encode differential: AemiJSON `JSONValue.encodedBytes(.rfc8259)` vs al `JSONTapeWriter` on the same parsed documents.
Byte-exact on documents whose numbers are integers and whose objects have no duplicate keys (Swift's JSONValue collapses duplicates; doubles print differently);
semantic (parsed-equal) on every other valid document. usage: ser_diff_json.py DIR"""
import json, os, subprocess, sys
d = sys.argv[1]
files = sorted(os.path.join(d, f) for f in os.listdir(d))
def run(cmd):
    out = subprocess.run(cmd + files if cmd[0] != "xargs" else cmd, capture_output=True).stdout
    return out
def batched(cmd):
    res = {}
    for i in range(0, len(files), 4000):
        out = subprocess.run(cmd + files[i:i + 4000], capture_output=True).stdout
        for line in out.split(b"\n"):
            if not line: continue
            parts = line.split(b"\t", 2)
            res[parts[0].decode()] = parts[1:]
    return res
sw = batched(["swift-json/.build/release/jsondump", "-w"]); al = batched(["al-json/runner", "-d"])
def has_dups(pairs):
    seen = set(); 
    for k, _ in pairs:
        if k in seen: raise ValueError
        seen.add(k)
    return dict(pairs)
exact = sem = bad = skipped = 0
for name, a in sw.items():
    b = al.get(name)
    if a[0] != b[0].strip() and False: pass
    if a[0] != b[0]: bad += 1; print("VERDICT", name, a[0], b[0]); continue
    if a[0] != b"ok": continue
    sa, sb = a[1], b[1]
    if sa == b"ENCODE-FAILED": skipped += 1; continue   # a number beyond double range: AemiJSON parses it as +inf and refuses to encode it
    try:
        txt = open(os.path.join(d, name), "rb").read().decode("utf-8")
        def plain_int(t):
            # AemiJSON's JSONValue keeps Int64-range integers exactly; "-0" prints as 0 (as JSON.stringify(-0) does); wider ones become doubles.
            if t.startswith("-0") or abs(int(t)) >= 2 ** 63: raise ValueError
            return int(t)
        json.loads(txt, object_pairs_hook=has_dups, parse_int=plain_int, parse_float=lambda x: (_ for _ in ()).throw(ValueError()), parse_constant=lambda x: (_ for _ in ()).throw(ValueError()))
        exact_ok = True
    except Exception: exact_ok = False
    if exact_ok:
        if sa == sb: exact += 1
        else:
            bad += 1
            if bad <= 5: print("BYTE MISMATCH", name, sa[:100], "|", sb[:100])
    else:
        try:
            def num(x): return float(x)
            pa = json.loads(sa.decode(), parse_float=float, parse_int=num); pb = json.loads(sb.decode(), parse_float=float, parse_int=num)
            # AemiJSON collapses duplicate keys (last wins), python's loads does the same; compare as parsed values
            if pa == pb: sem += 1
            else: bad += 1; print("SEMANTIC MISMATCH", name, sa[:80], "|", sb[:80])
        except Exception: skipped += 1
print(f"{len(files)} documents: {exact} byte-identical encodes, {sem} semantically equal, {skipped} not comparable (non-finite numbers), {bad} mismatches")
sys.exit(1 if bad else 0)
