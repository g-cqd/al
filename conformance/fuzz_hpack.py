#!/usr/bin/env python3
"""Seeded HPACK differential fuzz. Huffman encoder is built from RFC 7541 Appendix B (independent of both implementations).
usage: fuzz_hpack.py SEED COUNT TABLE > lines (one connection per line); then diff_hpack.sh compares decoders."""
import random, re, sys
seed, count, table = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
R = random.Random(seed)
txt = open("rfc7541.txt").read()
app = txt[txt.index("Appendix B.  Huffman Code"):txt.index("Appendix C.  Examples")]
HUF = {}
for m in re.finditer(r"\((\s*\d+)\)\s+\|?\s*([01|]+)\s+([0-9a-f]+)\s+\[\s*(\d+)\]", app):
    pass
for line in app.splitlines():
    m = re.match(r"\s+(?:'.'|\s{3}|\S+)?\s*\(\s*(\d+)\)\s+([01|]+)\s+([0-9a-f]+)\s+\[\s*(\d+)\]", line)
    if m:
        HUF[int(m.group(1))] = (int(m.group(3), 16), int(m.group(4)))
assert len(HUF) == 257, len(HUF)
def huff(b, pad_ok=True):
    acc, bits = 0, 0
    for c in b:
        code, n = HUF[c]; acc = (acc << n) | code; bits += n
    pad = (-bits) % 8
    acc = (acc << pad) | ((1 << pad) - 1) if pad_ok else (acc << pad)
    bits += pad
    return acc.to_bytes(bits // 8, "big")
def integer(v, prefix, first):
    mx = (1 << prefix) - 1
    if v < mx: return bytes([first | v])
    out = [first | mx]; v -= mx
    while v >= 128: out.append((v & 127) | 128); v >>= 7
    out.append(v); return bytes(out)
WORDS = [b"", b"a", b"www.example.com", b"custom-key", b"custom-value", b"gzip, deflate", b"/index.html", b"no-cache", b"x" * 40, b"\x7f~ !\"#", bytes(range(32, 127))[:60]]
def rstr(allow_bad=True):
    s = R.choice(WORDS) if R.random() < .6 else bytes(R.randrange(32, 127) for _ in range(R.randint(0, 24)))
    k = R.random()
    if k < .5: return integer(len(s), 7, 0) + s
    if k < .97: h = huff(s); return integer(len(h), 7, 0x80) + h
    if allow_bad and R.random() < .3:
        h = bytearray(huff(s)) if s else bytearray(R.randbytes(R.randint(1, 4)))
        j = R.random()
        if j < .4 and h: h[-1] &= 0xF0 if R.random() < .5 else 0xFE   # bad padding
        elif j < .7: h += b"\xff\xff\xff\xff"                          # EOS / over-long padding
        else: h = bytearray(R.randbytes(R.randint(1, 8)))
        return integer(len(h), 7, 0x80) + bytes(h)
    return integer(len(s), 7, 0) + s
def field():
    if R.random() < .3:
        idx = R.choice([0, 100, 127, 128, 1000, 4096, 10**6, 2**31]) if R.random() < .06 else R.randint(1, 64)
        return integer(idx, 7, 0x80)
    first, prefix = R.choice([(0x40, 6), (0x00, 4), (0x10, 4)])
    if R.random() < .5:
        return integer(0, prefix, first) + rstr() + rstr()
    return integer(R.choice([1, 2, 4, 15, 16, 17, 32, 58, 61, 62, 63, 64]) if R.random() < .95 else R.choice([0x7f, 200, 5000]), prefix, first) + rstr()
def block():
    b = b""
    for _ in range(R.choice([0, 0, 0, 1, 1, 2, 2, 3])): b += integer(R.choice([0, 0, 1, 31, 32, 200, table, table, table, table + 1 if R.random() < .2 else table]) , 5, 0x20)
    for _ in range(R.randint(0, 6)): b += field()
    if R.random() < .04: b += integer(R.randint(0, 300), 5, 0x20)  # size update after fields
    if R.random() < .12 and b:
        b = bytearray(b)
        for _ in range(R.randint(1, 2)):
            if not b: break
            i = R.randrange(len(b)); k = R.random()
            if k < .5: b[i] = R.randrange(256)
            elif k < .75: b = b[:i]
            else: b[i:i] = bytes([R.randrange(256)])
        b = bytes(b)
    return b
for _ in range(count):
    bl = []
    while len(bl) < R.randint(1, 4):
        b = block()
        if b: bl.append(b.hex())
    print(" ".join(bl))
