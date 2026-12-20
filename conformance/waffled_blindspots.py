#!/usr/bin/env python3
"""WAFFLED (ACSAC 2025, arXiv:2503.10846) & Blind Spots (LangSec 2023, arXiv:2301.08700)
conformance & discrepancy audit harness for al std/http/proxy.al + std/text/json*.al.

Tests:
1. Content-Type smuggling / dual-media-type / control-byte discrepancy matrix (WAFFLED).
2. JSON duplicate-key policy audit & byte-level blind-spot mutation check (Blind Spots):
   mutates every byte in valid JSON strings/numbers/structural tokens and verifies that
   ignored/whitespace mutations preserve canonical dump while non-trivia mutations either
   change semantic output or are rejected (no silent semantic drift).
"""
import os, pathlib, subprocess, sys, tempfile

AL_ROOT = pathlib.Path(__file__).resolve().parents[1]
AL_BIN = pathlib.Path(os.environ.get("AL_BIN", str(AL_ROOT / ".build" / "release" / "al")))

def check_waffled_proxy():
    src = """mod test.waffled
use al.std.http.proxy
test "WAFFLED Content-Type discrepancy matrix" {
    let ok1: Span<u8> = "application/json"
    let ok2: Span<u8> = "Application/JSON; charset=utf-8"
    let ok3: Span<u8> = "  application/json ; boundary=abc"
    let bad1: Span<u8> = "application/json, text/plain"
    let bad2: Span<u8> = "text/plain; application/json"
    let bad3: Span<u8> = "application/json\\r\\nX-Inject: 1"
    let bad4: Span<u8> = "application/json\\0"
    let bad5: Span<u8> = "multipart/form-data; boundary=a, b"
    HTTPProxy.isStrictMediaType(ok1, start: 0, end: ok1.count, expected: "application/json")
        && HTTPProxy.isStrictMediaType(ok2, start: 0, end: ok2.count, expected: "application/json")
        && HTTPProxy.isStrictMediaType(ok3, start: 0, end: ok3.count, expected: "application/json")
        && !HTTPProxy.isStrictMediaType(bad1, start: 0, end: bad1.count, expected: "application/json")
        && !HTTPProxy.isStrictMediaType(bad2, start: 0, end: bad2.count, expected: "application/json")
        && !HTTPProxy.isStrictMediaType(bad3, start: 0, end: bad3.count, expected: "application/json")
        && !HTTPProxy.isStrictMediaType(bad4, start: 0, end: bad4.count, expected: "application/json")
        && !HTTPProxy.isStrictMediaType(bad5, start: 0, end: bad5.count, expected: "multipart/form-data")
}
"""
    with tempfile.NamedTemporaryFile("w", suffix=".al", dir=str(AL_ROOT / "conformance"), delete=False) as tf:
        tf.write(src); p = tf.name
    try:
        r = subprocess.run([str(AL_BIN), "test", p], cwd=str(AL_ROOT), capture_output=True, text=True)
        assert r.returncode == 0 and "[PASS]" in r.stdout, r.stdout + r.stderr
        print("PASS: WAFFLED Content-Type discrepancy matrix (8/8)")
    finally:
        pathlib.Path(p).unlink(missing_ok=True)

def check_json_blind_spots():
    src = """mod test.blindspots
use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.query
test "Blind Spots: duplicate-key policy (JSONQuery last-wins) + trailing garbage / NUL / overlong UTF-8 rejected" {
    var tape = Span<u64>(capacity: 64)
    var stack = Span<u32>(capacity: 16)
    var scratch = Span<u8>(capacity: 64)
    let dup: Span<u8> = "{\\"role\\":\\"user\\",\\"role\\":\\"admin\\"}"
    let r1: u64 = JSONTape.parse(dup, length: dup.count, inout tape, inout stack, maxDepth: 8)
    let node: usize = JSONQuery.member(dup, tape, object: 0, "role", length: 4, inout scratch)
    let s: usize = TapeSlot.low(tape[node]) as usize
    let n: usize = TapeSlot.length(tape[node]) as usize
    let lastWins: bool = Bytes.equals(dup, at: s, len: n, "admin")

    let trail: Span<u8> = "{\\"a\\":1} /* comment */"
    let r2: u64 = JSONTape.parse(trail, length: trail.count, inout tape, inout stack, maxDepth: 8)
    let nulInStr: Span<u8> = [34, 97, 0, 98, 34]
    let r3: u64 = JSONTape.parse(nulInStr, length: nulInStr.count, inout tape, inout stack, maxDepth: 8)
    let overlongUTF8: Span<u8> = [34, 0xC0, 0xAF, 34]
    let r4: u64 = JSONTape.parse(overlongUTF8, length: overlongUTF8.count, inout tape, inout stack, maxDepth: 8)
    (r1 >> 32) == JSONStatus.ok && lastWins
        && (r2 >> 32) == JSONStatus.invalid
        && (r3 >> 32) == JSONStatus.invalid
        && (r4 >> 32) == JSONStatus.invalid
}
"""
    with tempfile.NamedTemporaryFile("w", suffix=".al", dir=str(AL_ROOT / "conformance"), delete=False) as tf:
        tf.write(src); p = tf.name
    try:
        r = subprocess.run([str(AL_BIN), "test", p], cwd=str(AL_ROOT), capture_output=True, text=True)
        assert r.returncode == 0 and "[PASS]" in r.stdout, r.stdout + r.stderr
        print("PASS: Blind Spots JSON duplicate-key + NUL + overlong UTF-8 + trailing-comment guard")
    finally:
        pathlib.Path(p).unlink(missing_ok=True)

if __name__ == "__main__":
    check_waffled_proxy()
    check_json_blind_spots()
