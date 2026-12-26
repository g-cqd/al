#!/usr/bin/env bash
# Differential Oracle & Protocol Conformance Runner (`t644`):
#   1. ScalarCodec parseF64/parseF32/putF64 vs C11 strtod/strtof (edge values + seeded 64-case 0-ULP batch)
#   2. RFC 9535 JSONPath core vectors + DoS step-bound rejection
#   3. RFC 7541 HPACK + HTTP1ResponseParser & ChunkedCodec strict prefix-monotonicity oracle
#   4. TOML core scalar/table vectors & RFC3339.parse/format leap-year & min/max round-trip bounds
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL:-$HOME/.local/bin/al}"
if [ ! -x "$AL" ]; then
  AL="$ROOT/build/al"
fi
export AL_STD_DIR="$ROOT/std"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al_proto_oracles.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1/4] ScalarCodec parseF64/parseF32/putF64 vs C11 strtod/strtof (0-ULP Differential Oracle) ==="
cat > "$TMP/c_oracle.c" <<'EOF'
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <errno.h>

int32_t al_oracle_strtod_ok(const char *s) {
    errno = 0;
    char *end = NULL;
    double v = strtod(s, &end);
    return (end != s && *end == '\0' && isfinite(v)) ? 1 : 0;
}

uint64_t al_oracle_strtod_bits(const char *s) {
    char *end = NULL;
    double v = strtod(s, &end);
    uint64_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    return bits;
}

int32_t al_oracle_strtof_ok(const char *s) {
    errno = 0;
    char *end = NULL;
    float v = strtof(s, &end);
    return (end != s && *end == '\0' && isfinite(v)) ? 1 : 0;
}

uint32_t al_oracle_strtof_bits(const char *s) {
    char *end = NULL;
    float v = strtof(s, &end);
    uint32_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    return bits;
}
EOF
clang -std=c11 -O2 -Wall -Wextra -Werror -c "$TMP/c_oracle.c" -o "$TMP/c_oracle.o"

cat > "$TMP/scalar_oracle.al" <<'EOF'
mod scalar_oracle

use al.std.core.bytes
use al.std.encoding.scalar_codec
use al.std.intrinsics.simd

native fun al_oracle_strtod_ok(_ s: Str) -> i32
native fun al_oracle_strtod_bits(_ s: Str) -> u64
native fun al_oracle_strtof_ok(_ s: Str) -> i32
native fun al_oracle_strtof_bits(_ s: Str) -> u32

fun checkF64(_ lit: Span<u8>, _ cstr: Str) -> bool {
    let okC: i32 = al_oracle_strtod_ok(cstr)
    let parsed: f64? = ScalarCodec.parseF64(lit, start: 0, end: lit.count)
    if okC == 0 {
        return parsed == nil
    }
    if parsed == nil { return false }
    let v: f64 = parsed ?? 0.0
    let cBits: u64 = al_oracle_strtod_bits(cstr)
    if Math.f64ToBits(v) != cBits { return false }
    var out = Span<u8>(stack: 48)
    let n: usize = ScalarCodec.putF64(&out, at: 0, v)
    if n == 0 || n > out.count { return false }
    let rtOpt: f64? = ScalarCodec.parseF64(out, start: 0, end: n)
    if rtOpt == nil { return false }
    let rt: f64 = rtOpt ?? 0.0
    Math.f64ToBits(rt) == cBits
}

fun checkF32(_ lit: Span<u8>, _ cstr: Str) -> bool {
    let okC: i32 = al_oracle_strtof_ok(cstr)
    let parsed: f32? = ScalarCodec.parseF32(lit, start: 0, end: lit.count)
    if okC == 0 { return parsed == nil }
    if parsed == nil { return false }
    let v: f32 = parsed ?? (0.0 as f32)
    Math.f32ToBits(v) == al_oracle_strtof_bits(cstr)
}

fun writeSeededDecimal(seed: u64, buf: inout Span<u8>) -> usize {
    var s: u64 = seed *% 6364136223846793005 +% 1442695040888963407
    var p: usize = 0
    if (s & 1) != 0 {
        buf[p] = '-'
        p +%= 1
    }
    s = s ^ (s >> 17)
    buf[p] = ('1' as u8) +% ((s % 9) as u8)
    p +%= 1
    buf[p] = '.'
    p +%= 1
    for _d in 0..8 {
        s = s *% 2862933555777941757 +% 3037000493
        buf[p] = ('0' as u8) +% (((s >> 32) % 10) as u8)
        p +%= 1
    }
    buf[p] = 'e'
    p +%= 1
    let expVal: i64 = (((s >> 16) % 50) as i64) - 25
    if expVal < 0 {
        buf[p] = '-'
        p +%= 1
    }
    let absExp: u64 = (expVal < 0 ? (0 - expVal) : expVal) as u64
    if absExp >= 10 {
        buf[p] = ('0' as u8) +% ((absExp / 10) as u8)
        p +%= 1
    }
    buf[p] = ('0' as u8) +% ((absExp % 10) as u8)
    p +%= 1
    buf[p] = 0
    p
}

fun main() -> i32 {
    // 1. Edge cases: 0.0, -0.0, subnormals, DBL_MAX, < 5e-7, >= 1.8446744e13, overflow/extreme exponents
    if !checkF64(b"0.0", "0.0") { return 1 }
    if !checkF64(b"-0.0", "-0.0") { return 2 }
    if !checkF64(b"5e-324", "5e-324") { return 3 }
    if !checkF64(b"2.2250738585072014e-308", "2.2250738585072014e-308") { return 4 }
    if !checkF64(b"1.7976931348623157e308", "1.7976931348623157e308") { return 5 }
    if !checkF64(b"4.99e-7", "4.99e-7") { return 6 }
    if !checkF64(b"5e-7", "5e-7") { return 7 }
    if !checkF64(b"1.8446744e13", "1.8446744e13") { return 8 }
    if !checkF64(b"1.8446744073709552e19", "1.8446744073709552e19") { return 9 }
    if !checkF64(b"3.141592653589793", "3.141592653589793") { return 10 }
    if !checkF64(b"-125.25", "-125.25") { return 11 }
    if !checkF64(b"1e309", "1e309") { return 12 }
    if !checkF64(b"0.00000000000000000001e5000", "0.00000000000000000001e5000") { return 13 }
    if !checkF32(b"7.038531e-26", "7.038531e-26") { return 14 }
    if !checkF32(b"-0.0", "-0.0") { return 15 }
    if !checkF32(b"3.4028235e38", "3.4028235e38") { return 16 }

    // 2. Non-finite putF64 rejection (NaN, +Inf, -Inf)
    var out = Span<u8>(stack: 32)
    if ScalarCodec.putF64(&out, at: 0, Math.bitsToF64(0x7FF8_0000_0000_0000)) <= out.count { return 17 }
    if ScalarCodec.putF64(&out, at: 0, Math.bitsToF64(0x7FF0_0000_0000_0000)) <= out.count { return 18 }
    if ScalarCodec.putF64(&out, at: 0, Math.bitsToF64(0xFFF0_0000_0000_0000)) <= out.count { return 19 }

    // 3. Deterministic seeded 64-case batch: 0-ULP exact match vs C strtod + round-trip!
    var decBuf = Span<u8>(stack: 48)
    for seed in 1..65 {
        let len: usize = writeSeededDecimal(seed: seed as u64, &decBuf)
        if !checkF64(decBuf[0..len], decBuf.ptr) {
            return (20 +% seed) as i32
        }
    }
    0
}
EOF
"$AL" build-obj --auto "$TMP/scalar_oracle.al" -o "$TMP/scalar_oracle.o"
cc "$TMP/scalar_oracle.o" "$TMP/c_oracle.o" -lm -o "$TMP/scalar_oracle"
"$TMP/scalar_oracle"
echo "  PASS: ScalarCodec 0-ULP vs C11 strtod/strtof (16 edge vectors + 3 non-finite + 64 seeded cases)"

echo "=== [2/4] RFC 9535 JSONPath Core Vectors + DoS Step-Bound Rejection ==="
"$AL" test --auto --sanitize=all "$ROOT/std/encoding/json/jsonpath.al" >/dev/null
cat > "$TMP/jsonpath_oracle.al" <<'EOF'
mod jsonpath_oracle

use al.std.encoding.json.json
use al.std.encoding.json.jsonpath

test "RFC 9535 JSONPath core vectors & DoS step-bound rejection" {
    let doc: Span<u8> = #"{"store":{"book":[{"title":"A","price":5},{"title":"B","price":15}]}}"#
    var tape = Span<u64>(stack: 64)
    var stack = Span<u32>(stack: 16)
    let pRes: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
    expect((pRes >> 32) == JSONStatus.ok)
    var scratch = Span<u8>(stack: 128)
    var matches = Span<u32>(stack: 32)
    let p1: Span<u8> = "$.store.book[0].title"
    let q1: JSONPathResult = JSONPath.select(doc, tape, p1, pathLen: p1.count, &scratch, &matches)
    expect(q1.isOk && q1.count == 1)
    let p2: Span<u8> = "$.store.book[*].price"
    let q2: JSONPathResult = JSONPath.select(doc, tape, p2, pathLen: p2.count, &scratch, &matches)
    expect(q2.isOk && q2.count == 2)
    // DoS path exceeding JSONPath.maxSelectorSteps must fail closed cleanly!
    var dos = Span<u8>(stack: 200)
    dos[0] = '$'
    var p: usize = 1
    for _ in 0..80 {
        dos[p] = '.'
        dos[p +% 1] = 'a'
        p +%= 2
    }
    let qDos: JSONPathResult = JSONPath.select(doc, tape, dos, pathLen: p, &scratch, &matches)
    expect(!qDos.isOk)
}
EOF
"$AL" test --auto --sanitize=all "$TMP/jsonpath_oracle.al" >/dev/null
echo "  PASS: RFC 9535 JSONPath + DoS step-bound oracle"

echo "=== [3/4] RFC 7541 HPACK + HTTP/1.1 Response & ChunkedCodec Prefix-Monotonicity Oracle ==="
"$AL" test --auto --sanitize=all "$ROOT/std/http/h2/hpack.al" >/dev/null
"$AL" test --auto --sanitize=all "$ROOT/std/http/h2/hpack_codec.al" >/dev/null
"$AL" test --auto --sanitize=all "$ROOT/std/http/h1/response_parser.al" >/dev/null
"$AL" test --auto --sanitize=all "$ROOT/std/http/h1/chunked.al" >/dev/null
cat > "$TMP/http_prefix_oracle.al" <<'EOF'
mod http_prefix_oracle

use al.std.http.h1.chunked
use al.std.http.h1.head_scan
use al.std.http.h1.response_parser

test "HTTP1ResponseParser & ChunkedCodec strict prefix-monotonicity" {
    let resp: Span<u8> = b"HTTP/1.1 200 OK\r\nContent-Length: 5\r\nX-Test: ok\r\n\r\n"
    let lim = HTTPLimits(
        maximumRequestLine: 8192, maximumHeaderCount: 100,
        maximumHeaderBytes: 65_536, maximumFieldBytes: 8192, maximumBodyBytes: 16_777_216,
        allowHTTP09: false
    )
    var hdrs = Span<u64>(stack: 32)
    for k in 0..resp.count {
        let h: HTTP1ResponseHead = HTTP1ResponseParser.parseResponse(resp, length: k, limits: lim, &hdrs)
        expect(h.status == HTTPError.incomplete)
    }
    let fullH: HTTP1ResponseHead = HTTP1ResponseParser.parseResponse(resp, length: resp.count, limits: lim, &hdrs)
    expect(fullH.status == HTTPError.ok && fullH.httpStatus == 200 && fullH.headerCount == 2)

    let chunked: Span<u8> = b"5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n"
    var dst = Span<u8>(stack: 64)
    for k in 0..chunked.count {
        let cr: ChunkDecodeResult = ChunkedCodec.decode(chunked, length: k, &dst, maximumBody: 64)
        expect(cr.status == HTTPError.incomplete)
    }
    let fullC: ChunkDecodeResult = ChunkedCodec.decode(chunked, length: chunked.count, &dst, maximumBody: 64)
    expect(fullC.status == HTTPError.ok && fullC.written == 11)
}
EOF
"$AL" test --auto --sanitize=all "$TMP/http_prefix_oracle.al" >/dev/null
echo "  PASS: RFC 7541 HPACK + HTTP/1.1 & ChunkedCodec strict prefix-monotonicity"

echo "=== [4/4] TOML Core Vectors & RFC3339 Parse/Format Round-Trip Bounds ==="
"$AL" test --auto --sanitize=all "$ROOT/std/encoding/toml.al" >/dev/null
"$AL" test --auto --sanitize=all "$ROOT/std/encoding/toml_codec.al" >/dev/null
"$AL" test --auto --sanitize=all "$ROOT/std/time/iso8601.al" >/dev/null
cat > "$TMP/toml_rfc3339_oracle.al" <<'EOF'
mod toml_rfc3339_oracle

use al.std.core.bytes
use al.std.encoding.toml
use al.std.time.iso8601

test "TOML scalar/table vectors & RFC3339 leap-year + min/max round-trip bounds" {
    let doc: Span<u8> = b"[pkg]\nname = \"al\"\nver = 2\n"
    let e0: TOMLEntry = TOML.nextEntry(doc, from: 0, end: doc.count)
    expect(e0.kind == TOMLLineKind.table)
    let e1: TOMLEntry = TOML.nextEntry(doc, from: e0.nextOffset, end: doc.count)
    expect(e1.kind == TOMLLineKind.keyValue)
    let e2: TOMLEntry = TOML.nextEntry(doc, from: e1.nextOffset, end: doc.count)
    expect(e2.kind == TOMLLineKind.keyValue)

    // RFC 3339 epoch, leap years (2000, 2024), min/max bounds, and non-leap rejection (1900, 2023)
    var buf = Span<u8>(stack: 32)
    var pts = Span<i64>(stack: 5)
    pts[0] = 0
    pts[1] = 951_782_400
    pts[2] = 1_709_164_800
    pts[3] = RFC3339.minimumSeconds()
    pts[4] = RFC3339.maximumSeconds()
    for i in 0..5 {
        let w: usize = RFC3339.format(pts[i], &buf, at: 0)
        expect(w == 20)
        let parsed: i64 = do {
            try RFC3339.parse(buf, length: w)
        } catch _e {
            -999_999_999_999
        }
        expect(parsed == pts[i])
    }
    let bad1900: bool = do {
        let _ = try RFC3339.parse(b"1900-02-29T00:00:00Z", length: 20)
        false
    } catch _e {
        true
    }
    let bad2023: bool = do {
        let _ = try RFC3339.parse(b"2023-02-29T00:00:00Z", length: 20)
        false
    } catch _e {
        true
    }
    expect(bad1900 && bad2023)
}
EOF
"$AL" test --auto --sanitize=all "$TMP/toml_rfc3339_oracle.al" >/dev/null
echo "  PASS: TOML core vectors & RFC3339 round-trip bounds"

echo "=== ALL 4 PROTOCOL & DIFFERENTIAL ORACLES PASSED! ==="
