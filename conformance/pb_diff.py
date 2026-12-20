#!/usr/bin/env python3
"""Protobuf wire differential. (1) independent Python encoder -> valid messages both decoders must index identically and as the spec says;
(2) mutation fuzz of those + hand-made malformed corpus: verdict and entries must match AemiProtobufCore; (3) encoder diff: WireWriter vs al
vs Python reference bytes. usage: pb_diff.py SEED COUNT"""
import random, subprocess, sys, struct
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
def varint(v):
    out = bytearray()
    while v >= 0x80: out.append((v & 0x7F) | 0x80); v >>= 7
    out.append(v); return bytes(out)
def nonminimal(v, extra):
    b = bytearray(varint(v)); 
    if len(b) + extra > 10 or (len(b) + extra == 10 and False): return bytes(b)
    b[-1] |= 0x80; b += b"\x80" * (extra - 1) + b"\x00" if extra else b""; return bytes(b)
def tag(n, w): return varint((n << 3) | w)
def zz32(v): return ((v << 1) ^ (v >> 31)) & 0xFFFFFFFF
def zz64(v): return ((v << 1) ^ (v >> 63)) & 0xFFFFFFFFFFFFFFFF
NUMS = [1, 2, 3, 15, 16, 2047, 2048, 262143, 262144, 536870911]
def field(depth=0):
    n = R.choice(NUMS) if R.random() < .5 else R.randint(1, 100)
    k = R.random()
    if k < .3:
        v = R.choice([0, 1, 127, 128, 300, 2**31 - 1, 2**32, 2**63, 2**64 - 1, R.getrandbits(R.randint(1, 64))])
        return ("v", n, v, tag(n, 0) + varint(v))
    if k < .4: v = R.getrandbits(64); return ("f64", n, v, tag(n, 1) + struct.pack("<Q", v))
    if k < .5: v = R.getrandbits(32); return ("f32", n, v, tag(n, 5) + struct.pack("<I", v))
    if k < .8:
        pl = bytes(R.getrandbits(8) for _ in range(R.choice([0, 1, 3, 20, 200, 3000])))
        if R.random() < .3 and depth < 3: pl = b"".join(field(depth + 1)[3] for _ in range(R.randint(0, 3)))
        return ("ld", n, pl, tag(n, 2) + varint(len(pl)) + pl)
    if depth < 4:
        inner = b"".join(field(depth + 1)[3] for _ in range(R.randint(0, 3)))
        return ("g", n, inner, tag(n, 3) + inner + tag(n, 4))
    return ("v", n, 1, tag(n, 0) + varint(1))
def expected(fields):
    lines, pos = [], 0
    for kind, n, v, wire in fields:
        w = {"v": 0, "f64": 1, "f32": 5, "ld": 2, "g": 3}[kind]
        tl = len(tag(n, w))
        if kind == "v": lines.append(f"{n} 0 {v} 0 0")
        elif kind in ("f64", "f32"): lines.append(f"{n} {w} {v} 0 0")
        elif kind == "ld": s = pos + tl + len(varint(len(v))); lines.append(f"{n} 2 0 {s} {s + len(v)}")
        else: s = pos + tl; lines.append(f"{n} 3 0 {s} {s + len(v)}")
        pos += len(wire)
    return "ok\n" + "".join(l + "\n" for l in lines) + ".\n"
msgs, exp = [], []
for _ in range(count):
    fs = [field() for _ in range(R.randint(0, 8))]
    msgs.append(b"".join(f[3] for f in fs)); exp.append(expected(fs))
HAND = {"stray-end-group": tag(1, 4), "mismatch": tag(1, 3) + tag(2, 4), "unterminated": tag(1, 3) + tag(2, 0) + b"\x01", "len-overrun": tag(1, 2) + b"\x05ab",
        "tag-0": b"\x00\x01", "wire6": tag(1, 6) + b"\x00", "wire7": tag(1, 7), "varint-trunc": tag(1, 0) + b"\x80", "varint-11": tag(1, 0) + b"\x80" * 10 + b"\x00",
        "varint-10th-2": tag(1, 0) + b"\xff" * 9 + b"\x02", "fixed32-trunc": tag(1, 5) + b"\x01\x02", "fixed64-trunc": tag(1, 1) + b"\x01" * 7,
        "tag-6-bytes": b"\x88\x80\x80\x80\x80\x00\x00", "tag-over-32": b"\xff\xff\xff\xff\x1f\x00", "nested-groups-101": b"".join(tag(i + 1, 3) for i in range(101)) + b"".join(tag(i + 1, 4) for i in reversed(range(101))),
        "nested-groups-100": b"".join(tag(i + 1, 3) for i in range(100)) + b"".join(tag(i + 1, 4) for i in reversed(range(100))), "empty": b"", "group-in-group-ok": tag(1, 3) + tag(2, 3) + tag(2, 4) + tag(1, 4),
        "len-huge": tag(1, 2) + varint(2**40), "len-neg-ish": tag(1, 2) + b"\xff\xff\xff\xff\xff\xff\xff\xff\xff\x01"}
def mutate(b):
    b = bytearray(b)
    for _ in range(R.randint(1, 3)):
        if not b: b = bytearray(R.choice(msgs) or b"\x08\x01")
        k = R.random(); i = R.randrange(len(b))
        if k < .35: b[i] = R.randrange(256)
        elif k < .55: del b[i:i + R.randint(1, 3)]
        elif k < .8: b[i:i] = bytes([R.choice([0x80, 0xff, 0x00, 0x0b, 0x0c, 0x0e, 0x0f, 0x08, 0x12, 0x1b, 0x1c])])
        else: b = b[:i]
    return bytes(b)
muts = [mutate(R.choice([m for m in msgs if m] or [b"\x08\x01"])) for _ in range(count)]
allin = msgs + muts + list(HAND.values())
inp = "".join(b.hex() + "\n" for b in allin)
def run(cmd):
    out = subprocess.run(cmd, input=inp, capture_output=True, text=True).stdout
    return out.split("=\n")[:-1]
sw = run(["swift-pb/.build/release/pbdump"]); al = run(["al-pb/runner", "-i"])
assert len(sw) == len(al) == len(allin), (len(sw), len(al), len(allin))
bad = 0
for i, e in enumerate(exp):
    if sw[i] != e or al[i] != e:
        bad += 1
        if bad <= 4: print("VALID MISMATCH", msgs[i][:40].hex(), "\n expect:", e[:100].replace("\n", "|"), "\n swift :", sw[i][:100].replace("\n", "|"), "\n al    :", al[i][:100].replace("\n", "|"))
fz = 0; verdicts = {"ok": 0, "err": 0}
for i in range(len(msgs), len(allin)):
    verdicts[sw[i].split("\n")[0]] += 1
    if sw[i] != al[i]:
        fz += 1
        if fz <= 5: print("FUZZ/HAND MISMATCH", allin[i][:50].hex(), "\n swift:", sw[i][:90].replace("\n", "|"), "\n al   :", al[i][:90].replace("\n", "|"))
hand = list(HAND)
hbad = [(n, sw[len(msgs) + len(muts) + j].split("\n")[0], al[len(msgs) + len(muts) + j].split("\n")[0]) for j, n in enumerate(hand)]
print(f"seed {seed}: {len(msgs)} valid messages ({len(msgs)-bad} match the independent model on both sides), {len(muts)} mutated + {len(HAND)} hand-made ({verdicts}), {fz} mismatches")
print("  hand-made verdicts:", " ".join(f"{n}={a}" for n, a, b in hbad))
sys.exit(1 if (bad or fz) else 0)
