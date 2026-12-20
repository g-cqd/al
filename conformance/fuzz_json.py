#!/usr/bin/env python3
"""Seeded differential fuzz: al std/text/json vs AemiJSON.parse (strict). Usage: fuzz_json.py SEED COUNT OUTDIR"""
import random, sys, os, subprocess, json as pyjson
seed, count, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
R = random.Random(seed)
os.makedirs(out, exist_ok=True)
for f in os.listdir(out): os.unlink(os.path.join(out, f))
NUMS = ["0","-0","1","-1","12","1.5","-1.5e10","1E+2","1e-2","0.0","0e0","01","1.","-",".5","+1","1e","1e+","0x1","1_0","Infinity","NaN","-Infinity","9"*30,"1"+"0"*400,"1e999","-0.0e-0","2.5E3"]
LITS = ["true","false","null","True","nul","truee","nulL"]
ESC = ['\\"','\\\\','\\/','\\b','\\f','\\n','\\r','\\t','\\u0041','\\u00e9','\\uD834\\uDD1E','\\uD800','\\uDC00','\\uD800\\u0041','\\u12','\\x41','\\u00G0','\\','\\U0041']
CHARS = ["a","b"," ","é","✓","😀","\u2028","\x7f","\x00","\x1f","\t","\n","'",'"',"\\"]
WS = ["", " ", "\t", "\n", "\r", "\r\n", "\x0b", "\x0c", "\u00a0", "\ufeff"]
def ws(): return R.choice(WS) if R.random() < .3 else ""
def string():
    parts = []
    for _ in range(R.randint(0, 5)):
        parts.append(R.choice(ESC) if R.random() < .4 else R.choice(CHARS))
    return '"' + "".join(parts) + ('"' if R.random() < .97 else "")
def value(d):
    r = R.random()
    if d > 0 and r < .25: 
        items = [ws() + value(d-1) + ws() for _ in range(R.randint(0, 4))]
        return "[" + ",".join(items) + ("," if R.random() < .03 else "") + "]"
    if d > 0 and r < .5:
        items = [ws() + string() + ws() + ":" + ws() + value(d-1) + ws() for _ in range(R.randint(0, 4))]
        return "{" + ",".join(items) + ("," if R.random() < .03 else "") + "}"
    if r < .65: return string()
    if r < .85: return R.choice(NUMS)
    return R.choice(LITS)
def mutate(b):
    b = bytearray(b)
    for _ in range(R.randint(0, 3)):
        if not b: break
        k = R.random()
        i = R.randrange(len(b))
        if k < .25: b[i] = R.randrange(256)
        elif k < .5: del b[i:i+R.randint(1,3)]
        elif k < .7: b[i:i] = bytes([R.choice(b'{}[],:"\\ 0-e.')])
        elif k < .85: b = b[:i]
        else: b[i:i] = R.choice([b"\xc0\x80", b"\xed\xa0\x80", b"\xf4\x90\x80\x80", b"\xff", b"\xe2\x82", b"\xef\xbb\xbf"])
    return bytes(b)
for n in range(count):
    d = R.choice([0, 1, 2, 3, 5, 8])
    doc = ws() + value(d) + ws()
    if R.random() < .02: doc = "[" * R.choice([511, 512, 513, 600]) + "]" * R.choice([511, 512, 513, 600])
    b = doc.encode("utf-8", "surrogatepass")
    if R.random() < .5: b = mutate(b)
    open(os.path.join(out, f"{n:06d}.json"), "wb").write(b)
