#!/usr/bin/env python3
"""Chunked-body (RFC 9112 §7.1) corpus + mutation fuzz; AemiHTTP ChunkedDecoder vs al ChunkedCodec. usage: chunk_diff.py SEED COUNT"""
import random, subprocess, sys
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
def chunk(data, ext=b"", size_hex=None): return (size_hex or format(len(data), "x").encode()) + ext + b"\r\n" + data + b"\r\n"
CORPUS = {
 "ok:simple": (chunk(b"hello") + b"0\r\n\r\n", "ok"), "ok:two": (chunk(b"abc") + chunk(b"defg") + b"0\r\n\r\n", "ok"),
 "ok:upper-hex": (b"A\r\n0123456789\r\n0\r\n\r\n", "ok"), "ok:ext": (chunk(b"x", b";a=b") + b"0\r\n\r\n", "ok"),
 "ok:ext-quoted": (chunk(b"x", b';a="b;c"') + b"0\r\n\r\n", "ok"), "ok:ext-bws": (chunk(b"x", b" ; a = b") + b"0\r\n\r\n", "ok"),
 "ok:trailer": (chunk(b"x") + b"0\r\nX-T: v\r\n\r\n", "ok"), "ok:last-ext": (chunk(b"x") + b"0;e=1\r\n\r\n", "ok"),
 "ok:leading-zeros": (b"0005\r\nhello\r\n0\r\n\r\n", "ok"), "ok:zero-only": (b"0\r\n\r\n", "ok"),
 "ok:binary": (chunk(bytes(range(256))) + b"0\r\n\r\n", "ok"),
 "ok:data-has-crlf": (chunk(b"a\r\nb") + b"0\r\n\r\n", "ok"),
 "err:bare-lf-size": (b"5\nhello\r\n0\r\n\r\n", "err"), "err:bare-lf-end": (b"5\r\nhello\n0\r\n\r\n", "err"),
 "err:bad-hex": (b"g\r\nx\r\n0\r\n\r\n", "err"), "err:neg": (b"-1\r\nx\r\n0\r\n\r\n", "err"), "err:plus": (b"+1\r\nx\r\n0\r\n\r\n", "err"),
 "err:0x": (b"0x1\r\nx\r\n0\r\n\r\n", "err"), "err:space-size": (b" 1\r\nx\r\n0\r\n\r\n", "err"), "err:empty-size": (b"\r\nx\r\n0\r\n\r\n", "err"),
 "err:size-overflow": (b"ffffffffffffffffffff\r\nx\r\n0\r\n\r\n", "err"), "err:size-mismatch-long": (b"3\r\nabcd\r\n0\r\n\r\n", "err"),
 "err:missing-chunk-crlf": (b"3\r\nabcXX0\r\n\r\n", "err"), "err:ext-ctl": (b"1;a=\x01\r\nx\r\n0\r\n\r\n", "err"), "err:ext-nul": (b"1;a=\x00\r\nx\r\n0\r\n\r\n", "err"),
 "err:ext-bare-lf": (b"1;a=b\nc\r\nx\r\n0\r\n\r\n", "err"), "err:ext-bare-cr": (b"1;a=b\rc\r\nx\r\n0\r\n\r\n", "err"),
 "err:trailer-bad": (b"1\r\nx\r\n0\r\nbad trailer\r\n\r\n", "err"), "err:trailer-fold": (b"1\r\nx\r\n0\r\nX: a\r\n b\r\n\r\n", "err"),
 "err:trailer-bare-lf": (b"1\r\nx\r\n0\r\nX: a\n\r\n", "err"), "err:no-final-crlf-is-incomplete": (b"1\r\nx\r\n0\r\n", "inc"),
 "inc:empty": (b"", "inc"), "inc:size-only": (b"5", "inc"), "inc:data-short": (b"5\r\nhel", "inc"), "inc:no-last-chunk": (chunk(b"abc"), "inc"),
 "err:smuggle-size-ext": (b"1;\r\nx\r\n0\r\n\r\n", "err"),
}
names = list(CORPUS); blobs = [CORPUS[n][0] for n in names]; seeds = [b for b in blobs if b]
TOK = [b"\r\n", b"\r", b"\n", b"0", b"f", b";", b"=", b'"', b" ", b"\t", b"\x00", b"x", b"0\r\n\r\n", b"ffffffff", b"-", b":"]
def mutate(b):
    b = bytearray(b)
    for _ in range(R.randint(1, 3)):
        if not b: b = bytearray(R.choice(seeds))
        k = R.random(); i = R.randrange(len(b))
        if k < .3: b[i] = R.randrange(256)
        elif k < .5: del b[i:i + R.randint(1, 4)]
        elif k < .85: b[i:i] = R.choice(TOK)
        else: b = b[:i]
    return bytes(b)
muts = [mutate(R.choice(seeds)) for _ in range(count)]
allin = blobs + muts
inp = "".join(b.hex() + "\n" for b in allin)
sw = subprocess.run(["swift-h1/.build/release/chunkdiff"], input=inp, capture_output=True, text=True).stdout.splitlines()
al = subprocess.run(["al-chunk/runner"], input=inp, capture_output=True, text=True).stdout.splitlines()
assert len(sw) == len(al) == len(allin), (len(sw), len(al), len(allin))
import re
def cls(x): return x.split()[0]
def oversize(b):
    # al's decoder is proven for bodies <= 1_000_000 B (a policy bound); AemiHTTP waits for the data up to maxBodySize. Not grammar.
    return any(int(h, 16) > 1_000_000 for h in re.findall(rb"(?:^|\r\n)([0-9a-fA-F]{1,20})(?=[;\r \t])", b))
bad = 0
for i, (n) in enumerate(names):
    exp = CORPUS[n][1]
    if cls(sw[i]) != exp or cls(al[i]) != exp:
        print(f"  corpus {n:34s} want={exp} swift={cls(sw[i])} al={cls(al[i])}"); bad += 1
fz = 0
for b, s, a in zip(muts, sw[len(names):], al[len(names):]):
    # Verdict = does the buffer hold exactly one complete, valid chunked body? `inc` vs `err` on a buffer that is not (yet) a valid body is
    # early-vs-late error detection on a stream (AemiHTTP scans a line only once its CRLF arrived; al validates digits eagerly): same outcome.
    if s != a and not oversize(b) and (cls(s) == "ok" or cls(a) == "ok"):
        fz += 1
        if fz <= 5: print("  FUZZ MISMATCH", b[:80], "\n     swift:", s[:90], "\n     al   :", a[:90])
print(f"seed {seed}: corpus {len(names)} cases ({len(names)-bad} match RFC expectation on both sides), fuzz {count} mutated bodies, {fz} mismatches")
sys.exit(1 if (bad or fz) else 0)
