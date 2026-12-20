#!/usr/bin/env python3
"""Encoder differential: random field specs -> Python reference bytes vs AemiProtobuf WireWriter vs al ProtoWire. usage: pb_enc_diff.py SEED COUNT"""
import random, subprocess, sys, struct
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
def varint(v):
    out = bytearray()
    while v >= 0x80: out.append((v & 0x7F) | 0x80); v >>= 7
    out.append(v); return bytes(out)
def tag(n, w): return varint((n << 3) | w)
def zz32(v): v &= 0xFFFFFFFF; s = v - (1 << 32) if v >> 31 else v; return ((s << 1) ^ (s >> 31)) & 0xFFFFFFFF
def zz64(v): s = v - (1 << 64) if v >> 63 else v; return ((s << 1) ^ (s >> 63)) & 0xFFFFFFFFFFFFFFFF
specs, ref = [], []
for _ in range(count):
    lines, b = [], b""
    for _f in range(R.randint(1, 8)):
        n = R.choice([1, 2, 15, 16, 2047, 2048, 536870911]) if R.random() < .5 else R.randint(1, 5000)
        k = R.choice([0, 0, 1, 2, 5, 10, 11, 12, 13])
        v = R.choice([0, 1, 127, 128, 2**31, 2**32 - 1, 2**63, 2**64 - 1]) if R.random() < .5 else R.getrandbits(R.choice([8, 16, 32, 64]))
        if k == 0: b += tag(n, 0) + varint(v); lines.append(f"0 {n} {v}")
        elif k == 1: b += tag(n, 1) + struct.pack("<Q", v); lines.append(f"1 {n} {v}")
        elif k == 5: v &= 0xFFFFFFFF; b += tag(n, 5) + struct.pack("<I", v); lines.append(f"5 {n} {v}")
        elif k == 2:
            pl = bytes(R.getrandbits(8) for _ in range(R.choice([0, 1, 5, 130, 1000]))); b += tag(n, 2) + varint(len(pl)) + pl; lines.append(f"2 {n} 0 {pl.hex()}")
        elif k == 10: v &= 0xFFFFFFFF; b += tag(n, 0) + varint(zz32(v)); lines.append(f"10 {n} {v}")
        elif k == 11: b += tag(n, 0) + varint(zz64(v)); lines.append(f"11 {n} {v}")
        elif k == 12: b += tag(n, 3); lines.append(f"12 {n} 0")
        else: b += tag(n, 4); lines.append(f"13 {n} 0")
    specs.append("\n".join(lines) + "\n"); ref.append(b.hex())
inp = "\n".join(specs) + "\n"
def run(cmd): return [l for l in subprocess.run(cmd, input=inp, capture_output=True, text=True).stdout.split("\n")][:count]
sw = run(["swift-pb/.build/release/pbdump", "-e"]); al = run(["al-pb/runner", "-e"])
bad = sum(1 for r, s, a in zip(ref, sw, al) if not (r == s == a))
for r, s, a in [(r, s, a) for r, s, a in zip(ref, sw, al) if not (r == s == a)][:3]: print("MISMATCH\n ref  ", r[:100], "\n swift", s[:100], "\n al   ", a[:100])
print(f"seed {seed}: {count} encoded messages, reference == AemiProtobuf WireWriter == al ProtoWire for {count - bad}, {bad} mismatches")
sys.exit(1 if bad else 0)
