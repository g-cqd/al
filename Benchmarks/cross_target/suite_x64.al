/// Cross-target `x86_64` 7-workload benchmark suite (`proven mod`, `no_alloc`).
///
/// Mirrors `suite_wasm.al` with bit-for-bit identical deterministic checksums and a self-timed CLI
/// (`main`) for native Linux `x86_64` AND macOS Rosetta `arch -x86_64` execution, plus exported
/// symbols for `llvm-objdump` instruction counts and `llvm-mca -mcpu=skylake` static IPC analysis.
proven mod al.benchmarks.cross_target.suite_x64

use al.std.core.bytes
use al.std.crypto.chacha20
use al.std.crypto.sha512
use al.std.io.stdio
use al.std.text.json_simd
use al.std.text.utf8
use al.std.time.clock

/// Deterministic 7-kernel `x86_64` benchmark helpers (`proven`, `no_alloc`).
pub struct X64Bench: Sendable {
    /// 4-wide SIMD `f32` dot product (2-way unrolled `Simd4<f32>` mul+add).
    pub static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } {
        var v0 = Simd4<f32>.splat(0.0)
        var v1 = Simd4<f32>.splat(0.0)
        var i: usize = 0
        for i +% 8 <= count limit 131_072 {
            v0 = v0.add(Simd4<f32>.load(a, at: i).mul(Simd4<f32>.load(b, at: i)))
            v1 = v1.add(Simd4<f32>.load(a, at: i +% 4).mul(Simd4<f32>.load(b, at: i +% 4)))
            i +%= 8
        }
        var acc: f32 = v0.add(v1).reduce_add()
        for i < count limit 8 {
            acc += a[i] * b[i]
            i +%= 1
        }
        acc
    }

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

    /// Fills `buf[0..4096)` with deterministic valid multi-byte UTF-8.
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

    /// Writes `name ns checksum\n` to stdout.
    pub static fun report(_ name: Span<u8>, ns: u64, csum: u64) {
        var num = Span<u8>(stack: 32)
        let _a: bool = FDStream.writeAll(fd: 1, name, len: name.count)
        let _b: bool = FDStream.writeAll(fd: 1, b" ", len: 1)
        let n1: usize = Bytes.putDecimal(&num, at: 0, ns)
        let _c: bool = FDStream.writeAll(fd: 1, num, len: n1)
        let _d: bool = FDStream.writeAll(fd: 1, b" ", len: 1)
        let n2: usize = Bytes.putDecimal(&num, at: 0, csum)
        let _e: bool = FDStream.writeAll(fd: 1, num, len: n2)
        let _f: bool = FDStream.writeAll(fd: 1, b"\n", len: 1)
    }
}

/// 1. 4 KiB JSON SIMD structural scan (`JsonBitmaskScanner.scanBitmask64`).
@export("C")
pub fun benchJsonSimd(_ iters: i32) -> u64 {
    var buf = Span<u8>(stack: 4096)
    X64Bench.fillJson4k(&buf)
    var acc: u64 = 0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n { acc ^= JsonBitmaskScanner.scanBitmask64(buf, salt: i as u64) }
    acc
}

/// 2. 16 KiB RFC 8439 ChaCha20 encryption (`ChaCha20.xorStreamSimd`).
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
    X64Bench.fillUtf84k(&buf)
    var acc: u64 = 0
    let n: usize = iters > 0 ? (iters as usize) : 1
    for i in 0..n {
        buf[0] = 0x61 +% ((i & 15) as u8)
        acc +%= UTF8.isValid(buf) ? 1 : 0
    }
    acc
}

/// 5. 1024-element `f32` dot product (`dotF32`).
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
        sum += X64Bench.dotF32(a, b, count: 1024)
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
            acc +%= X64Bench.bsearch4096(arr, target: x % 12_288) as u64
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

/// Executes all 7 workloads with calibrated iteration counts and emits `NAME NS CHECKSUM` lines.
pub fun main() -> i32 {
    let t0: u64 = Clock.nowNanoseconds()
    let c0: u64 = benchJsonSimd(5000)
    let t1: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"JSON_SIMD", ns: t1 -% t0, csum: c0)

    let t2: u64 = Clock.nowNanoseconds()
    let c1: u64 = benchChaCha20(1000)
    let t3: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"CHACHA20", ns: t3 -% t2, csum: c1)

    let t4: u64 = Clock.nowNanoseconds()
    let c2: u64 = benchSha512(500)
    let t5: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"SHA512", ns: t5 -% t4, csum: c2)

    let t6: u64 = Clock.nowNanoseconds()
    let c3: u64 = benchUtf8(5000)
    let t7: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"UTF8", ns: t7 -% t6, csum: c3)

    let t8: u64 = Clock.nowNanoseconds()
    let c4: u64 = benchDotF32(50_000)
    let t9: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"DOT_F32", ns: t9 -% t8, csum: c4)

    let t10: u64 = Clock.nowNanoseconds()
    let c5: u64 = benchBsearch(10)
    let t11: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"BSEARCH", ns: t11 -% t10, csum: c5)

    let t12: u64 = Clock.nowNanoseconds()
    let c6: u64 = benchSumCompute(50)
    let t13: u64 = Clock.nowNanoseconds()
    X64Bench.report(b"SUM_COMPUTE", ns: t13 -% t12, csum: c6)
    0
}
