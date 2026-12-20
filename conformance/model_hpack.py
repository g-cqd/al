#!/usr/bin/env python3
"""Independent reference HPACK *encoder with dynamic-table model* (RFC 7541 §2.3, §4, §6), built from RFC Appendix A/B text.
Generates valid connections plus the expected decoded header lists. usage: model_hpack.py SEED COUNT TABLE OUTPREFIX"""
import random, re, sys
txt = open("rfc7541.txt").read()
appA = txt[txt.index("Appendix A.  Static Table Definition"):txt.index("Appendix B.  Huffman Code")]
STATIC = {}
for m in re.finditer(r"\|\s*(\d+)\s*\|\s*(:?[a-z0-9-]+)\s*\|([^|\n]*)\|", appA):
    STATIC[int(m.group(1))] = (m.group(2).encode(), m.group(3).strip().encode())
assert len(STATIC) == 61, len(STATIC)
appB = txt[txt.index("Appendix B.  Huffman Code"):txt.index("Appendix C.  Examples")]
HUF = {}
for line in appB.splitlines():
    m = re.match(r"\s+(?:'.'|\s{3}|\S+)?\s*\(\s*(\d+)\)\s+([01|]+)\s+([0-9a-f]+)\s+\[\s*(\d+)\]", line)
    if m: HUF[int(m.group(1))] = (int(m.group(3), 16), int(m.group(4)))
assert len(HUF) == 257
def huff(b):
    acc, bits = 0, 0
    for c in b: code, n = HUF[c]; acc = (acc << n) | code; bits += n
    pad = (-bits) % 8
    return (((acc << pad) | ((1 << pad) - 1)) if pad else acc).to_bytes((bits + pad) // 8, "big")
def integer(v, prefix, first):
    mx = (1 << prefix) - 1
    if v < mx: return bytes([first | v])
    out = [first | mx]; v -= mx
    while v >= 128: out.append((v & 127) | 128); v >>= 7
    out.append(v); return bytes(out)
class Enc:
    def __init__(self, R, max_size): self.R, self.max, self.dyn, self.size = R, max_size, [], 0   # dyn[0] is newest
    def entry(self, n, v): return len(n) + len(v) + 32
    def evict(self, limit):
        while self.size > limit: n, v = self.dyn.pop(); self.size -= self.entry(n, v)
    def add(self, n, v):
        e = self.entry(n, v)
        self.evict(self.max - e) if e <= self.max else (self.dyn.clear(), setattr(self, "size", 0))
        if e <= self.max: self.dyn.insert(0, (n, v)); self.size += e
    def find(self, n, v):
        full = name = None
        for i, (sn, sv) in STATIC.items():
            if sn == n and name is None: name = i
            if sn == n and sv == v and full is None: full = i
        for j, (dn, dv) in enumerate(self.dyn):
            i = 62 + j
            if dn == n and name is None: name = i
            if dn == n and dv == v and full is None: full = i
        return full, name
    def string(self, s):
        if self.R.random() < .5 and s: h = huff(s); return integer(len(h), 7, 0x80) + h
        return integer(len(s), 7, 0) + s
    def field(self, n, v):
        R = self.R; full, name = self.find(n, v)
        k = R.random()
        if full and k < .6: return integer(full, 7, 0x80)
        mode = R.choice(["inc", "inc", "without", "never"])
        first, prefix = {"inc": (0x40, 6), "without": (0x00, 4), "never": (0x10, 4)}[mode]
        out = integer(name, prefix, first) + self.string(v) if (name and R.random() < .8) else integer(0, prefix, first) + self.string(n) + self.string(v)
        if mode == "inc": self.add(n, v)
        return out
    def update(self, new):
        self.max = new; self.evict(new); return integer(new, 5, 0x20)
NAMES = [b"content-type", b"x-custom", b"accept", b"cookie", b":path", b":method", b"user-agent", b"x-trace-id", b"etag", b"cache-control"]
VALS = [b"", b"text/html", b"a", b"GET", b"/index.html", b"gzip, deflate", b"x" * 50, b"abc=def; ghi=jkl", bytes(range(33, 127)), b"v" * 300]
def main():
    seed, count, table, pre = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
    R = random.Random(seed); fin = open(pre + ".in", "w"); fexp = open(pre + ".exp", "w")
    pool_names = NAMES + [bytes(R.randrange(97, 123) for _ in range(R.randint(1, 12))) for _ in range(12)]
    pool_vals = VALS + [bytes(R.randrange(32, 127) for _ in range(R.randint(0, 40))) for _ in range(12)]
    for _ in range(count):
        e = Enc(R, table); blocks = []; exp = []
        proto_max = table
        for _b in range(R.randint(1, 6)):
            b = b""
            if R.random() < .2:   # at most two updates, smallest then final (RFC 7541 §4.2)
                lo = R.randint(0, proto_max); fin_ = R.randint(lo, proto_max)
                if R.random() < .5: b += e.update(lo)
                b += e.update(fin_)
            hdrs = []
            for _f in range(R.randint(0, 10)):
                if R.random() < .4 and e.dyn: n, v = R.choice(e.dyn)           # re-send a known field
                elif R.random() < .3: i = R.choice(list(STATIC)); n, v = STATIC[i]
                else: n, v = R.choice(pool_names), R.choice(pool_vals)
                b += e.field(n, v); hdrs.append((n, v))
            if not b: b = e.field(b"x", b"y"); hdrs.append((b"x", b"y"))
            blocks.append(b.hex()); exp.append(hdrs)
        fin.write(" ".join(blocks) + "\n")
        for hdrs in exp:
            for n, v in hdrs: fexp.write(f"H {n.hex()} {v.hex()}\n")
            fexp.write(".\n")
        fexp.write("=\n")
main()
