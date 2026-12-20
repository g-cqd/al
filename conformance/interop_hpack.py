#!/usr/bin/env python3
"""Cross-implementation HPACK interop: al-encode -> AemiHTTP-decode and AemiHTTP-encode -> al-decode must round-trip random header lists."""
import random, re, subprocess, sys
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
def rb(lo, hi, a=32, b=127): return bytes(R.randrange(a, b) for _ in range(R.randint(lo, hi)))
lists = []
for _ in range(count):
    lists.append([(bytes(R.randrange(97, 123) for _ in range(R.randint(1, 14))) if R.random() < .7 else R.choice([b":method", b":path", b"content-type", b"cookie"]),
                   rb(0, 60) if R.random() < .85 else rb(100, 400)) for _ in range(R.randint(1, 8))])
spec = "\n".join(";".join(f"{n.hex()}:{v.hex()}" for n, v in l) for l in lists) + "\n"
def run(cmd, inp): return subprocess.run(cmd, input=inp, capture_output=True, text=True).stdout.splitlines()
def expected(l): return "".join(f"H {n.hex()} {v.hex()}\n" for n, v in l) + ".\n=\n"
bad = 0
for enc, dec, name in ((["al-hpack/encoder"], ["swift-hpack/.build/release/hpackdiff", "4096"], "al-encode -> AemiHTTP-decode"),
                       (["swift-hpack/.build/release/hpackdiff", "-e"], ["al-hpack/runner", "4096"], "AemiHTTP-encode -> al-decode")):
    blocks = run(enc, spec)
    out = "\n".join(run(dec, "\n".join(blocks) + "\n"))
    got = [g for g in re.sub(r" [n-]\n", "\n", out + "\n").split("=\n")]
    want = [expected(l)[:-2] for l in lists]
    mism = [i for i, (g, w) in enumerate(zip(got, want)) if g.strip() != w.strip()]
    print(f"{name}: {count} header lists, {len(mism)} mismatches")
    for i in mism[:3]: print("   list", i, "got", got[i][:120].replace("\n", "|"), "want", want[i][:120].replace("\n", "|"))
    bad += len(mism)
sys.exit(1 if bad else 0)
