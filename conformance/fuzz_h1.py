#!/usr/bin/env python3
"""Mutation fuzz of the HTTP/1 request-head corpus; compares al std/http vs AemiHTTP (verdict + method/target/version/framing/CL/consumed/headers)."""
import random, subprocess, sys
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
METH = {1: "GET", 2: "HEAD", 3: "POST", 4: "PUT", 5: "DELETE", 6: "OPTIONS", 7: "PATCH", 8: "CONNECT", 9: "TRACE"}
base = [bytes.fromhex(l.split("\t")[1]) for l in open("/tmp/h1cases.txt") if len(l.split("\t")[1]) < 4000]
TOK = [b"\r\n", b"\r", b"\n", b" ", b"\t", b":", b",", b"\x00", b"\xe9", b"chunked", b"Content-Length: 5\r\n", b"Transfer-Encoding: chunked\r\n", b"Host: x\r\n", b"HTTP/1.1", b"\r\n\r\n", b"#", b"%", b"[", b"]", b"@", b";", b"0", b"99999999999999999999", b"-"]
def mutate(b):
    b = bytearray(b)
    for _ in range(R.randint(1, 4)):
        if not b: b = bytearray(R.choice(base))
        k = R.random(); i = R.randrange(len(b))
        if k < .25: b[i] = R.randrange(256)
        elif k < .45: del b[i:i + R.randint(1, 5)]
        elif k < .75: b[i:i] = R.choice(TOK)
        elif k < .85: b = b[:i]
        else: b[i:i] = R.choice(base)[:R.randint(1, 60)]
    return bytes(b)
muts = [mutate(R.choice(base)) for _ in range(count)]
inp = "".join(m.hex() + "\n" for m in muts)
sw = subprocess.run(["swift-h1/.build/release/h1diff"], input=inp, capture_output=True, text=True).stdout.splitlines()
al = subprocess.run(["al-h1/runner"], input=inp, capture_output=True, text=True).stdout.splitlines()
def val(h): return bytes.fromhex(h).decode("utf-8", "replace").encode().hex()
def norm(line, is_al):
    p = line.split(" ")
    if p[0] != "ok": return p[0]
    meth = METH.get(int(p[1]), "EXT") if is_al else (p[1] if p[1] in METH.values() else "EXT")
    hs = ",".join(sorted(f"{bytes.fromhex(a.split('=')[0]).lower().hex()}={val(a.split('=')[1])}" for a in (p[7].split(",") if len(p) > 7 and p[7] else [])))
    return f"ok {meth} {p[2]} v{p[3]} f{p[4]} cl{p[5]} consumed{p[6]} {hs}"
assert len(sw) == len(al) == count, (len(sw), len(al), count)
bad = 0; kinds = {}
for m, s, a in zip(muts, sw, al):
    ns, na = norm(s, False), norm(a, True)
    kinds[ns.split()[0]] = kinds.get(ns.split()[0], 0) + 1
    # A buffer without a complete head terminator is a streaming state, not a verdict: the AemiHTTP server frames the head before
    # parsing while al reports "incomplete" vs an early error depending on where it notices the defect. Equal for our purposes.
    if b"\r\n\r\n" not in m and ns.split()[0] in ("inc", "err") and na.split()[0] in ("inc", "err"): continue
    # al's head parse also enforces the body-size policy (HTTPLimits.maximumBodyBytes = 16 MiB): a larger Content-Length is a
    # 413 there; AemiHTTP frames the head first and applies its body limit when reading the body. Policy, not grammar.
    if ns.startswith("ok") and na == "err" and " cl" in ns and int(ns.split(" cl")[1].split()[0]) > 16_777_216: continue
    if ns != na:
        bad += 1
        if bad <= 6: print("MISMATCH", m[:140], "\n   swift:", ns[:140], "\n   al   :", na[:140])
print(f"seed {seed}: {count} mutated request heads ({kinds}), {bad} mismatches")
sys.exit(1 if bad else 0)
