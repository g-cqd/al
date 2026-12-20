#!/usr/bin/env python3
"""Run every case through both parsers; report agreement with the RFC expectation and with each other."""
import subprocess, sys
METH = {1: "GET", 2: "HEAD", 3: "POST", 4: "PUT", 5: "DELETE", 6: "OPTIONS", 7: "PATCH", 8: "CONNECT", 9: "TRACE"}
cases = [l.rstrip("\n").split("\t") for l in open("/tmp/h1cases.txt")]
inp = "".join(h + "\n" for _, h, _ in cases)
sw = subprocess.run(["swift-h1/.build/release/h1diff"], input=inp, capture_output=True, text=True).stdout.splitlines()
al = subprocess.run(["al-h1/runner"], input=inp, capture_output=True, text=True).stdout.splitlines()
def norm(line, is_al):
    p = line.split(" ")
    if p[0] != "ok": return p[0]
    meth = METH.get(int(p[1]), "EXT") if is_al else (p[1] if p[1] in METH.values() else "EXT")   # al reports unknown/extension methods as code 0
    def val(h): return bytes.fromhex(h).decode("utf-8", "replace").encode().hex()   # F-HPACK-1/F-H1-1: Swift Strings replace non-UTF-8 octets
    hs = ",".join(sorted(f"{bytes.fromhex(a.split('=')[0]).lower().hex()}={val(a.split('=')[1])}" for a in (p[7].split(",") if len(p) > 7 and p[7] else [])))
    return f"ok {meth} {p[2]} v{p[3]} f{p[4]} cl{p[5]} consumed{p[6]} {hs}"
rows = []
for (name, h, exp), s, a in zip(cases, sw, al):
    ns, na = norm(s, False), norm(a, True)
    rows.append((name, exp, ns, na))
agree = sum(1 for r in rows if r[2] == r[3])
swok = sum(1 for r in rows if r[2].split()[0] == r[1]); alok = sum(1 for r in rows if r[3].split()[0] == r[1])
print(f"{len(rows)} cases | AemiHTTP matches RFC expectation: {swok} | al matches: {alok} | implementations agree: {agree}")
for name, exp, ns, na in rows:
    if ns != na or ns.split()[0] != exp or na.split()[0] != exp:
        print(f"  {name:40s} want={exp:3s} swift={ns.split()[0]:3s} al={na.split()[0]:3s}" + ("" if ns.split()[0] != "ok" or na.split()[0] != "ok" else f"\n      swift: {ns[:150]}\n      al   : {na[:150]}"))
