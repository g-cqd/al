#!/usr/bin/env python3
"""Typed-field differential: last-occurrence-wins + packed varint/fixed decoding, AemiProtobufCore vs al ProtoFields. usage: pb_fields_diff.py SEED COUNT"""
import random, struct, subprocess, sys
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
def varint(v):
    o = bytearray()
    while v >= 0x80: o.append((v & 0x7F) | 0x80); v >>= 7
    o.append(v); return bytes(o)
def tag(n, w): return varint((n << 3) | w)
def zz(v, bits): return ((v << 1) ^ (v >> (bits - 1))) & ((1 << bits) - 1)
VALS = [0, 1, 127, 128, 255, 300, 2**31 - 1, 2**31, 2**32 - 1, 2**32, 2**63 - 1, 2**63, 2**64 - 1]
def packed_payload(mode):
    n = R.choice([0, 1, 2, 3, 5, 17, 100])
    vs = [R.choice(VALS) if R.random() < .5 else R.getrandbits(R.choice([7, 14, 31, 32, 63, 64])) for _ in range(n)]
    if mode in (6, 8): return b"".join(struct.pack("<I", v & 0xFFFFFFFF) for v in vs)
    if mode in (7, 9): return b"".join(struct.pack("<Q", v) for v in vs)
    if mode == 4: return b"".join(varint(zz(v, 64)) for v in vs)
    if mode == 5: return b"".join(varint(zz(v, 32)) for v in vs)
    return b"".join(varint(v) for v in vs)
cases = []
for _ in range(count):
    mode = R.randint(0, 9); N = R.choice([1, 2, 5, 15, 16, 100, 2048])
    parts = []
    for _f in range(R.randint(0, 5)):   # unrelated and duplicate fields around the one asked for
        k = R.random(); n = R.choice([N, N, R.randint(1, 30)])
        if k < .55: pl = packed_payload(R.randint(0, 9) if n != N else mode); parts.append(tag(n, 2) + varint(len(pl)) + pl)
        elif k < .75: parts.append(tag(n, 0) + varint(R.choice(VALS)))
        elif k < .85: parts.append(tag(n, 5) + struct.pack("<I", R.getrandbits(32)))
        else: parts.append(tag(n, 1) + struct.pack("<Q", R.getrandbits(64)))
    b = b"".join(parts)
    r = R.random()
    if r < .08 and b: b = b[:R.randrange(len(b))]                                   # truncated message
    elif r < .16:                                                                   # corrupt the last packed payload
        pl = bytearray(packed_payload(mode)) or bytearray(b"\x80"); 
        if R.random() < .5: pl += b"\x80"                                           # dangling continuation byte
        elif R.random() < .5: pl += b"\x80" * 10 + b"\x01"                          # 11-byte varint
        else: pl = pl[:max(len(pl) - 1, 0)]                                         # cut a fixed word / varint
        b += tag(N, 2) + varint(len(pl)) + bytes(pl)
    elif r < .22: b += tag(N, R.choice([0, 1, 5])) + (varint(7) if R.random() < .5 else b"\0" * 8)   # last occurrence has another wire type
    cases.append((b, N, mode))
inp = "".join(f"{b.hex()} {n} {m}\n" for b, n, m in cases)
sw = subprocess.run(["swift-pb/.build/release/pbdump", "-f"], input=inp, capture_output=True, text=True).stdout.splitlines()
al = subprocess.run(["al-pb/runner", "-f"], input=inp, capture_output=True, text=True).stdout.splitlines()
assert len(sw) == len(al) == count, (len(sw), len(al), count)
bad = 0; kinds = {}
for (b, n, m), s, a in zip(cases, sw, al):
    k = s.split(":")[0]; kinds[k] = kinds.get(k, 0) + 1
    if s != a:
        bad += 1
        if bad <= 6: print("MISMATCH field", n, "mode", m, b[:40].hex(), "\n  swift:", s[:100], "\n  al   :", a[:100])
print(f"seed {seed}: {count} lookups {dict(sorted(kinds.items()))}, {bad} mismatches")
sys.exit(1 if bad else 0)
