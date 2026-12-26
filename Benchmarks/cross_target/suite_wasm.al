/// Cross-target WebAssembly SIMD128 (`--target wasm32 -O3`) 7-workload benchmark suite (`proven mod`, `no_alloc`).
///
/// Exports 7 deterministic, exact-checksum benchmarks callable directly from Node.js / V8:
///   1. `benchJsonSimd(iters)`   — 4 KiB `JsonBitmaskScanner.scanBitmask64` (`v128` LUT + bitmask)
///   2. `benchChaCha20(iters)`   — 16 KiB RFC 8439 `ChaCha20.xorStreamSimd` (4-block SOA `target(simd)`)
///   3. `benchSha512(iters)`     — 16 KiB FIPS 180-4 `SHA512.hash`
///   4. `benchUtf8(iters)`       — 4 KiB multi-byte RFC 3629 `UTF8.isValid`
///   5. `benchDotF32(iters)`     — 1024-elem `f32` `dotF32` (`target(wasm_simd)`)
///   6. `benchBsearch(iters)`    — 100k branchless binary searches over 4096 sorted `u32` keys
///   7. `benchSumCompute(iters)` — tight integer/bitwise mixing loop (100k steps per iter)
proven mod al.benchmarks.cross_target.suite_wasm

use al.std.crypto.chacha20
use al.std.crypto.sha512
use al.std.ml.dequant
use al.std.text.json_simd
use al.std.text.utf8

/// Pure-`al` deterministic 7-kernel WASM32 SIMD128 benchmark helpers (`proven`, `no_alloc`).
pub struct WasmBench: Sendable {
    /// Fills `buf[0..4096)` with a deterministic 4 KiB JSON document.
    pub static fun fillJson4k(buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires buf.count >= 4096 } {
        let row: Span<u8> = b"{\"id\":1029384,\"name\":\"svc-alpha\",\"ok\":true,\"val\":3.14,\"tags\":[\"a\",\"b\"]},"
        buf[0] = '['
        var p: usize = 1
        for _ in 0..64 {
            if p +% row.count +% 2 > 4096 { break }
            for i in 0..row.count { buf[p +% i] = row[i] }
            p +%= row.count
        }
        buf[p -% 1] = ']'
        for p < 4096 limit 4096 {
            buf[p] = ' '
            p +%= 1
        }
    }

    /// Fills `buf[0..4096)` with deterministic valid multi-byte UTF-8 (ASCII + 2B + 3B + 4B sequences).
    pub static fun fillUtf84k(buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires buf.count >= 4096 } {
        let pat: Span<u8> = [
            0x61, 0x6C, 0x2D, 0x63, 0x61, 0x66, 0xC3, 0xA9,
            0x2D, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x9A, 0x80
        ]
        for b in 0..256 {
            let base: usize = b *% 16
            for k in 0..16 { buf[base +% k] = pat[k] }
        }
    }

    /// Branchless lower-bound binary search over 4096 sorted `u32` keys.
    @inline(always)
    pub static fun bsearch4096(_ arr: Span<u32>, target: u32) -> usize
    spec { effects no_alloc, no_recursion; requires arr.count >= 4096 } {
        var base: usize = 0
        var half: usize = 2048
        for _ in 0..12 {
            let mid: usize = base +% half
            base = arr[mid] <= target ? mid : base
            half = half >> 1
        }
        base
    }
}

/// 1. 4 KiB JSON SIMD structural scan (`JsonBitmaskScanner.scanBitmask64`).
@export("C")
pub fun benchJsonSimd(_ iters: i32) -> u64 {
    var buf = Span<u8>(stack: 4096)
    WasmBench.fillJson4k(&buf)
    var acc: u64 = 0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        acc ^= JsonBitmaskScanner.scanBitmask64(buf, salt: i as u64)
    }
    acc
}

/// 2. 16 KiB RFC 8439 ChaCha20 encryption (`ChaCha20.xorStreamSimd`, 4-block SOA `target(simd)`).
@export("C")
pub fun benchChaCha20(_ iters: i32) -> u64 {
    var key = Span<u8>(stack: 32)
    var nonce = Span<u8>(stack: 12)
    var pt = Span<u8>(stack: 16_384)
    var ct = Span<u8>(stack: 16_384)
    for i in 0..32 { key[i] = i as u8 }
    for i in 0..12 { nonce[i] = (i +% 1) as u8 }
    for i in 0..16_384 { pt[i] = ((i *% 13 +% 7) & 0xFF) as u8 }
    var acc: u64 = 0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        ChaCha20.xorStreamSimd(key, counter: (i as u32) +% 1, nonce, pt, len: 16_384, &ct)
        acc +%= (ct[0] as u64) +% ((ct[8191] as u64) << 8) +% ((ct[16_383] as u64) << 16)
    }
    acc
}

/// 3. 16 KiB FIPS 180-4 SHA-512 hash (`SHA512.hash`).
@export("C")
pub fun benchSha512(_ iters: i32) -> u64 {
    var msg = Span<u8>(stack: 16_384)
    var dig = Span<u8>(stack: 64)
    for i in 0..16_384 { msg[i] = ((i *% 31 +% 5) & 0xFF) as u8 }
    var acc: u64 = 0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        msg[0] = (i & 0xFF) as u8
        SHA512.hash(msg, len: 16_384, &dig)
        acc ^= (dig[0] as u64) | ((dig[1] as u64) << 8) | ((dig[2] as u64) << 16) | ((dig[63] as u64) << 24)
    }
    acc
}

/// 4. 4 KiB multi-byte RFC 3629 UTF-8 validation (`UTF8.isValid`).
@export("C")
pub fun benchUtf8(_ iters: i32) -> u64 {
    var buf = Span<u8>(stack: 4096)
    WasmBench.fillUtf84k(&buf)
    var acc: u64 = 0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        buf[0] = 0x61 +% ((i & 15) as u8)
        acc +%= UTF8.isValid(buf) ? 1 : 0
    }
    acc
}

/// 5. 1024-element `f32` dot product (`dotF32` `target(wasm_simd)`).
@export("C")
pub fun benchDotF32(_ iters: i32) -> u64 {
    var a = Span<f32>(stack: 1024)
    var b = Span<f32>(stack: 1024)
    for i in 0..1024 {
        a[i] = (((i & 15) +% 1) as f32) * 0.25
        b[i] = ((((i *% 3) & 15) +% 1) as f32) * 0.125
    }
    var sum: f32 = 0.0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        a[0] = (((i & 7) +% 1) as f32) * 0.25
        sum += dotF32(a, b, count: 1024)
    }
    (sum * 16.0 + 0.5) as u64
}

/// 6. 100k branchless binary searches per iter over 4096 sorted `u32` keys.
@export("C")
pub fun benchBsearch(_ iters: i32) -> u64 {
    var arr = Span<u32>(stack: 4096)
    for i in 0..4096 { arr[i] = (i as u32) *% 3 }
    var acc: u64 = 0
    var x: u32 = 0x1234_5678
    let n: usize = iters > 0 ? (iters as usize) : 1
    for _ in 0..n {
        for _q in 0..100_000 {
            x ^= x << 13
            x ^= x >> 17
            x ^= x << 5
            let target: u32 = x % 12_288
            acc +%= WasmBench.bsearch4096(arr, target: target) as u64
        }
    }
    acc
}

/// 7. Tight integer/bitwise mixing compute loop (100k steps per iter).
@export("C")
pub fun benchSumCompute(_ iters: i32) -> u64 {
    var acc: u64 = 0x9E37_79B9_7F4A_7C15
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        var s: u64 = acc ^ (i as u64)
        for k in 0..100_000 {
            let v = k as u64
            s = (s +% v *% 0xBF58_476D_1CE4_E5B9) ^ (s >> 27)
            s = s *% 0x94D0_49BB_1331_11EB
        }
        acc ^= s
    }
    acc
}
