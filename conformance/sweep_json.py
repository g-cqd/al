#!/usr/bin/env python3
"""Alignment sweep: tricky tokens at every offset 0..160 inside strings/keys/numbers/whitespace so SIMD block boundaries (16/32/64 B) are exercised."""
import os, sys
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
for f in os.listdir(out): os.unlink(os.path.join(out, f))
TOK = [b"\\n", b"\\u00e9", b"\\uD834\\uDD1E", b"\\uD800", b"\\uDC00", b"\\x", b"\\u12", b'\\"', b"\\\\", b"\xc3\xa9", b"\xe2\x9c\x93", b"\xf0\x9f\x98\x80",
       b"\xf4\x8f\xbf\xbf", b"\xf4\x90\x80\x80", b"\xc0\x80", b"\xc1\xbf", b"\xe0\x80\x80", b"\xed\xa0\x80", b"\xed\x9f\xbf", b"\xef\xbf\xbe", b"\xef\xbf\xbf",
       b"\xff", b"\x80", b"\xc3", b"\xe2\x9c", b"\xf0\x9f\x98", b"\x00", b"\x1f", b"\x7f", b"\t", b"\n", b"\xe2\x80\xa8"]
n = 0
def w(b):
    global n; open(os.path.join(out, f"{n:06d}.json"), "wb").write(b); n += 1
for L in range(0, 161):
    pad = b"a" * L
    for t in TOK:
        w(b'["' + pad + t + b'"]')
        w(b'{"' + pad + t + b'":1}')
        w(b'["' + pad + t + b'b"]')
    for ws in (b" ", b"\t", b"\n", b"\r", b"\x0b", b"\xc2\xa0"):
        w(pad.replace(b"a", ws) + b"[1]")
        w(b"[" + pad.replace(b"a", ws) + b"1]")
    w(b"[" + b"1" * (L + 1) + b"]"); w(b"[" + b"1" * L + b".5e+3]"); w(b"[-" + b"0" * L + b"]"); w(b"[0." + b"0" * L + b"1]")
    w(b'["' + pad + b'"' + b" " * L + b"]"); w(b'["' + pad)
print(n, "docs")
