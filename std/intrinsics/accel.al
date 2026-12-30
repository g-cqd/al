/// Single Transparent Multi-ISA Acceleration Proxy (`proven mod al.std.intrinsics.accel`).
///
/// Consumers call **one canonical entry point** (`AlAccel.dotF32`, `AlAccel.sumF32`, `AlAccel.addF32`,
/// `AlAccel.mulF32`, `AlAccel.scaleF32`, `AlAccel.fmaF32`, `AlAccel.argmaxF32`, `AlAccel.xorBytes`,
/// `AlAccel.isAscii`, `AlAccel.memchr`, `AlAccel.findByte`, `AlAccel.countByte`, `AlAccel.lut64`,
/// `AlAccel.crc32c`, `AlAccel.detectedCluster`) without ever checking CPU ISA flags.
///
/// Multi-target `@target(neon|avx2|wasm_simd|scalar)` overloads compile directly to the fastest target ISA
/// with zero `unsafe`, zero heap allocations, and identical formally proved `spec` contracts.
///
/// ```al
/// let crc: u32 = AlAccel.crc32c(b"123456789")
/// crc == 0xE306_9283
/// ```
proven mod al.std.intrinsics.accel

use al.std.intrinsics.cpu_caps
use al.std.intrinsics.crc32c

/// Single transparent proxy for hardware-accelerated slice primitives across all `al` domains and `CAlBasalt`.
pub struct AlAccel: Sendable {
    /// Returns the best canonical `IsaCluster` detected for the host CPU via `CpuCaps.detect()`.
    pub static fun detectedCluster() -> IsaCluster { CpuCaps.detect().bestCluster() }

    // MARK: - 1. F32 Reductions (`dotF32`, `sumF32`)

    private static fun dotF32Simd(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } {
        var v0 = Simd4<f32>.splat(0.0)
        var v1 = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            v0 = Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), v0)
            v1 = Simd4<f32>.load(a, at: i +% 4).fma(Simd4<f32>.load(b, at: i +% 4), v1)
            i +%= 8
        }
        var vAcc: Simd4<f32> = v0.add(v1)
        while i +% 4 <= count limit 2 {
            vAcc = Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), vAcc)
            i +%= 4
        }
        var acc: f32 = vAcc.reduceAdd()
        while i < count limit 4 {
            acc = Math.fma32(a[i], b[i], acc)
            i +%= 1
        }
        acc
    }

    pub @target(neon) static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } { AlAccel.dotF32Simd(a, b, count: count) }
    pub @target(avx2) static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } { AlAccel.dotF32Simd(a, b, count: count) }
    pub @target(wasm_simd) static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } { AlAccel.dotF32Simd(a, b, count: count) }
    pub @target(scalar) static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } {
        var acc: f32 = 0.0
        var i: usize = 0
        while i < count limit 1_048_576 { acc = Math.fma32(a[i], b[i], acc)
            i +%= 1 }
        acc
    }

    private static fun sumF32Simd(_ a: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count } {
        var v0 = Simd4<f32>.splat(0.0)
        var v1 = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            v0 = v0.add(Simd4<f32>.load(a, at: i))
            v1 = v1.add(Simd4<f32>.load(a, at: i +% 4))
            i +%= 8
        }
        var vAcc: Simd4<f32> = v0.add(v1)
        while i +% 4 <= count limit 2 {
            vAcc = vAcc.add(Simd4<f32>.load(a, at: i))
            i +%= 4
        }
        var acc: f32 = vAcc.reduceAdd()
        while i < count limit 4 {
            acc = acc + a[i]
            i +%= 1
        }
        acc
    }

    /// Dual-accumulator 8-wide sum of `a[0..<count]` (`NEON`).
    pub @target(neon) static fun sumF32(_ a: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count } { AlAccel.sumF32Simd(a, count: count) }

    /// Dual-accumulator 8-wide sum (`AVX2`).
    pub @target(avx2) static fun sumF32(_ a: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count } { AlAccel.sumF32Simd(a, count: count) }

    /// Dual-accumulator 8-wide sum (`WASM SIMD`).
    pub @target(wasm_simd) static fun sumF32(_ a: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count } { AlAccel.sumF32Simd(a, count: count) }

    /// Portable scalar sum fallback.
    pub @target(scalar) static fun sumF32(_ a: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count } {
        var acc: f32 = 0.0
        var i: usize = 0
        while i < count limit 1_048_576 { acc = acc + a[i]
            i +%= 1 }
        acc
    }

    // MARK: - 2. Fail-Closed 4-Accumulator Argmax (`argmaxF32`, returns `-1` on empty or all-NaN/all-`-inf`)

    private static fun blockMax256Simd(_ logits: Span<f32>, at blk: usize, _ vNegInf: Simd4<f32>) -> f32
    spec { effects no_alloc, no_recursion; requires blk <= logits.count && logits.count -% blk >= 256 } {
        var m0: Simd4<f32> = vNegInf
        var m1: Simd4<f32> = vNegInf
        var m2: Simd4<f32> = vNegInf
        var m3: Simd4<f32> = vNegInf
        var j: usize = blk
        let end: usize = blk +% 256
        while j < end limit 16 {
            m0 = m0.max(Simd4<f32>.load(logits, at: j))
            m1 = m1.max(Simd4<f32>.load(logits, at: j +% 4))
            m2 = m2.max(Simd4<f32>.load(logits, at: j +% 8))
            m3 = m3.max(Simd4<f32>.load(logits, at: j +% 12))
            j +%= 16
        }
        let mAll: Simd4<f32> = m0.max(m1).max(m2.max(m3))
        let a01: f32 = mAll.lane(1) > mAll.lane(0) ? mAll.lane(1) : mAll.lane(0)
        let a23: f32 = mAll.lane(3) > mAll.lane(2) ? mAll.lane(3) : mAll.lane(2)
        a23 > a01 ? a23 : a01
    }

    private static fun scanBlockMatch(_ logits: Span<f32>, from start: usize, target: f32) -> i64
    spec { effects no_alloc, no_recursion; requires start <= logits.count && logits.count -% start >= 256 } {
        var scan: usize = start
        let scanEnd: usize = start +% 256
        while scan < scanEnd limit 256 {
            if logits[scan] == target { return scan as i64 }
            scan +%= 1
        }
        -1
    }

    private static fun argmaxF32Simd(_ logits: Span<f32>, count: usize) -> i64
    spec { effects no_alloc, no_recursion; requires count <= logits.count } {
        if count == 0 || count > 1_048_576 { return -1 }
        let negInf: f32 = Math.bitsToF32(0xFF80_0000)
        let vNegInf = Simd4<f32>.splat(negInf)
        var bestVal: f32 = negInf
        var bestBlock: usize = 0
        var hasFinite = false
        var blk: usize = 0
        while blk +% 256 <= count limit 4096 {
            let blkMax: f32 = AlAccel.blockMax256Simd(logits, at: blk, vNegInf)
            if blkMax > negInf && (!hasFinite || blkMax > bestVal) {
                bestVal = blkMax
                bestBlock = blk
                hasFinite = true
            }
            blk +%= 256
        }
        var tailBestIdx: i64 = -1
        var tailIdx: usize = blk
        while tailIdx < count limit 256 {
            let v: f32 = logits[tailIdx]
            if v == v && v > negInf && (!hasFinite || v > bestVal) {
                bestVal = v
                tailBestIdx = tailIdx as i64
                hasFinite = true
            }
            tailIdx +%= 1
        }
        if !hasFinite { return -1 }
        tailBestIdx >= 0 ? tailBestIdx : AlAccel.scanBlockMatch(logits, from: bestBlock, target: bestVal)
    }

    pub @target(neon) static fun argmaxF32(_ logits: Span<f32>, count: usize) -> i64
    spec { effects no_alloc, no_recursion; requires count <= logits.count } { AlAccel.argmaxF32Simd(logits, count: count) }

    pub @target(avx2) static fun argmaxF32(_ logits: Span<f32>, count: usize) -> i64
    spec { effects no_alloc, no_recursion; requires count <= logits.count } { AlAccel.argmaxF32Simd(logits, count: count) }

    pub @target(wasm_simd) static fun argmaxF32(_ logits: Span<f32>, count: usize) -> i64
    spec { effects no_alloc, no_recursion; requires count <= logits.count } { AlAccel.argmaxF32Simd(logits, count: count) }

    pub @target(scalar) static fun argmaxF32(_ logits: Span<f32>, count: usize) -> i64
    spec { effects no_alloc, no_recursion; requires count <= logits.count } {
        if count == 0 || count > 1_048_576 { return -1 }
        let negInf: f32 = Math.bitsToF32(0xFF80_0000)
        var bestVal: f32 = negInf
        var bestIdx: i64 = -1
        var i: usize = 0
        while i < count limit 1_048_576 {
            let v: f32 = logits[i]
            if v == v && v > negInf && (bestIdx < 0 || v > bestVal) {
                bestVal = v
                bestIdx = i as i64
            }
            i +%= 1
        }
        bestIdx
    }

    // MARK: - 3. Contiguous Vector Elementwise Ops (`addF32`, `mulF32`, `scaleF32`, `fmaF32`)

    private static fun addF32Simd(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } {
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            let r0: Simd4<f32> = Simd4<f32>.load(a, at: i).add(Simd4<f32>.load(b, at: i))
            let r1: Simd4<f32> = Simd4<f32>.load(a, at: i +% 4).add(Simd4<f32>.load(b, at: i +% 4))
            r0.store(&out, at: i)
            r1.store(&out, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 { Simd4<f32>.load(a, at: i).add(Simd4<f32>.load(b, at: i)).store(&out, at: i)
            i +%= 4 }
        while i < count limit 4 { out[i] = a[i] + b[i]
            i +%= 1 }
    }

    pub @target(neon) static fun addF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.addF32Simd(a, b, count: count, &out) }
    pub @target(avx2) static fun addF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.addF32Simd(a, b, count: count, &out) }
    pub @target(wasm_simd) static fun addF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.addF32Simd(a, b, count: count, &out) }
    pub @target(scalar) static fun addF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } {
        var i: usize = 0
        while i < count limit 1_048_576 { out[i] = a[i] + b[i]
            i +%= 1 }
    }

    private static fun mulF32Simd(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } {
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            let r0: Simd4<f32> = Simd4<f32>.load(a, at: i).mul(Simd4<f32>.load(b, at: i))
            let r1: Simd4<f32> = Simd4<f32>.load(a, at: i +% 4).mul(Simd4<f32>.load(b, at: i +% 4))
            r0.store(&out, at: i)
            r1.store(&out, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 { Simd4<f32>.load(a, at: i).mul(Simd4<f32>.load(b, at: i)).store(&out, at: i)
            i +%= 4 }
        while i < count limit 4 { out[i] = a[i] * b[i]
            i +%= 1 }
    }

    pub @target(neon) static fun mulF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.mulF32Simd(a, b, count: count, &out) }

    pub @target(avx2) static fun mulF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.mulF32Simd(a, b, count: count, &out) }

    pub @target(wasm_simd) static fun mulF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.mulF32Simd(a, b, count: count, &out) }

    pub @target(scalar) static fun mulF32(_ a: Span<f32>, _ b: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } {
        var i: usize = 0
        while i < count limit 1_048_576 { out[i] = a[i] * b[i]
            i +%= 1 }
    }

    private static fun scaleF32Simd(_ a: Span<f32>, factor: f32, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= out.count } {
        let vf = Simd4<f32>.splat(factor)
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            let r0: Simd4<f32> = Simd4<f32>.load(a, at: i).mul(vf)
            let r1: Simd4<f32> = Simd4<f32>.load(a, at: i +% 4).mul(vf)
            r0.store(&out, at: i)
            r1.store(&out, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 { Simd4<f32>.load(a, at: i).mul(vf).store(&out, at: i)
            i +%= 4 }
        while i < count limit 4 { out[i] = a[i] * factor
            i +%= 1 }
    }

    pub @target(neon) static fun scaleF32(_ a: Span<f32>, factor: f32, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= out.count } { AlAccel.scaleF32Simd(a, factor: factor, count: count, &out) }

    pub @target(avx2) static fun scaleF32(_ a: Span<f32>, factor: f32, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= out.count } { AlAccel.scaleF32Simd(a, factor: factor, count: count, &out) }

    pub @target(wasm_simd) static fun scaleF32(_ a: Span<f32>, factor: f32, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= out.count } { AlAccel.scaleF32Simd(a, factor: factor, count: count, &out) }

    pub @target(scalar) static fun scaleF32(_ a: Span<f32>, factor: f32, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= out.count } {
        var i: usize = 0
        while i < count limit 1_048_576 { out[i] = a[i] * factor
            i +%= 1 }
    }

    private static fun fmaF32Simd(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= c.count && count <= out.count } {
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            let r0: Simd4<f32> = Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), Simd4<f32>.load(c, at: i))
            let r1: Simd4<f32> = Simd4<f32>.load(a, at: i +% 4).fma(Simd4<f32>.load(b, at: i +% 4), Simd4<f32>.load(c, at: i +% 4))
            r0.store(&out, at: i)
            r1.store(&out, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 { Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), Simd4<f32>.load(c, at: i)).store(&out, at: i)
            i +%= 4 }
        while i < count limit 4 { out[i] = Math.fma32(a[i], b[i], c[i])
            i +%= 1 }
    }

    pub @target(neon) static fun fmaF32(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= c.count && count <= out.count } { AlAccel.fmaF32Simd(a, b, c, count: count, &out) }

    pub @target(avx2) static fun fmaF32(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= c.count && count <= out.count } { AlAccel.fmaF32Simd(a, b, c, count: count, &out) }

    pub @target(wasm_simd) static fun fmaF32(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= c.count && count <= out.count } { AlAccel.fmaF32Simd(a, b, c, count: count, &out) }

    pub @target(scalar) static fun fmaF32(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, count: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= c.count && count <= out.count } {
        var i: usize = 0
        while i < count limit 1_048_576 { out[i] = Math.fma32(a[i], b[i], c[i])
            i +%= 1 }
    }

    // MARK: - 4. Byte-Level Bulk Primitives (`xorBytes`, `isAscii`, `memchr`/`findByte`, `countByte`, `PMULL` `crc32c`)

    private static fun xorBytesSimd(_ a: Span<u8>, _ b: Span<u8>, count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } {
        var i: usize = 0
        while i +% 16 <= count limit 65_536 { Simd16<u8>.load(a, at: i).xor(Simd16<u8>.load(b, at: i)).store(&out, at: i)
            i +%= 16 }
        while i < count limit 16 { out[i] = a[i] ^ b[i]
            i +%= 1 }
    }

    pub @target(neon) static fun xorBytes(_ a: Span<u8>, _ b: Span<u8>, count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.xorBytesSimd(a, b, count: count, &out) }

    pub @target(avx2) static fun xorBytes(_ a: Span<u8>, _ b: Span<u8>, count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.xorBytesSimd(a, b, count: count, &out) }

    pub @target(wasm_simd) static fun xorBytes(_ a: Span<u8>, _ b: Span<u8>, count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } { AlAccel.xorBytesSimd(a, b, count: count, &out) }

    pub @target(scalar) static fun xorBytes(_ a: Span<u8>, _ b: Span<u8>, count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= out.count } {
        var i: usize = 0
        while i < count limit 1_048_576 { out[i] = a[i] ^ b[i]
            i +%= 1 }
    }

    private static fun isAsciiSimd(_ bytes: Span<u8>, count: usize) -> bool
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        let mask = Simd16<u8>.splat(0x80)
        var acc = Simd16<u8>.splat(0)
        var i: usize = 0
        while i +% 16 <= count limit 65_536 { acc = acc.or(Simd16<u8>.load(bytes, at: i))
            i +%= 16 }
        if acc.and(mask).anyNonzero() { return false }
        while i < count limit 16 { if (bytes[i] & 0x80) != 0 { return false }
            i +%= 1 }
        true
    }

    pub @target(neon) static fun isAscii(_ bytes: Span<u8>, count: usize) -> bool
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.isAsciiSimd(bytes, count: count) }

    pub @target(avx2) static fun isAscii(_ bytes: Span<u8>, count: usize) -> bool
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.isAsciiSimd(bytes, count: count) }

    pub @target(wasm_simd) static fun isAscii(_ bytes: Span<u8>, count: usize) -> bool
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.isAsciiSimd(bytes, count: count) }

    pub @target(scalar) static fun isAscii(_ bytes: Span<u8>, count: usize) -> bool
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        var i: usize = 0
        while i < count limit 1_048_576 { if (bytes[i] & 0x80) != 0 { return false }
            i +%= 1 }
        true
    }

    private static fun findByteSimd(_ bytes: Span<u8>, count: usize, needle: u8) -> i64
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        let vNeedle = Simd16<u8>.splat(needle)
        var i: usize = 0
        while i +% 16 <= count limit 65_536 {
            let mask: u32 = Simd16<u8>.load(bytes, at: i).eqMask(vNeedle).movemask() & 0xFFFF
            if mask != 0 { return (i +% (Bits.trailingZeros32(mask) as usize)) as i64 }
            i +%= 16
        }
        while i < count limit 16 {
            if bytes[i] == needle { return i as i64 }
            i +%= 1
        }
        -1
    }

    /// Finds the first index of `needle` in `bytes[0..<count]`, or `-1` if absent (`NEON` 16B `CMEQ.16B`).
    pub @target(neon) static fun findByte(_ bytes: Span<u8>, count: usize, needle: u8) -> i64
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.findByteSimd(bytes, count: count, needle: needle) }

    /// Finds the first index of `needle` (`AVX2`).
    pub @target(avx2) static fun findByte(_ bytes: Span<u8>, count: usize, needle: u8) -> i64
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.findByteSimd(bytes, count: count, needle: needle) }

    /// Finds the first index of `needle` (`WASM SIMD`).
    pub @target(wasm_simd) static fun findByte(_ bytes: Span<u8>, count: usize, needle: u8) -> i64
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.findByteSimd(bytes, count: count, needle: needle) }

    /// Portable scalar fallback for `findByte`.
    pub @target(scalar) static fun findByte(_ bytes: Span<u8>, count: usize, needle: u8) -> i64
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        var i: usize = 0
        while i < count limit 1_048_576 {
            if bytes[i] == needle { return i as i64 }
            i +%= 1
        }
        -1
    }

    /// Alias for `findByte` (`memchr` semantics: first matching index in `bytes[0..<count]`, or `-1`).
    pub static fun memchr(_ bytes: Span<u8>, count: usize, needle: u8) -> i64
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        AlAccel.findByte(bytes, count: count, needle: needle)
    }

    private static fun countByteSimd(_ bytes: Span<u8>, count: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        let vNeedle = Simd16<u8>.splat(needle)
        var total: usize = 0
        var i: usize = 0
        while i +% 16 <= count limit 65_536 {
            let mask: u32 = Simd16<u8>.load(bytes, at: i).eqMask(vNeedle).movemask() & 0xFFFF
            total +%= Bits.popcount32(mask) as usize
            i +%= 16
        }
        while i < count limit 16 {
            if bytes[i] == needle { total +%= 1 }
            i +%= 1
        }
        total
    }

    /// Counts occurrences of `needle` in `bytes[0..<count]` (`NEON` 16B `CMEQ.16B` + `POPCNT`).
    pub @target(neon) static fun countByte(_ bytes: Span<u8>, count: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.countByteSimd(bytes, count: count, needle: needle) }

    /// Counts occurrences of `needle` (`AVX2`).
    pub @target(avx2) static fun countByte(_ bytes: Span<u8>, count: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.countByteSimd(bytes, count: count, needle: needle) }

    /// Counts occurrences of `needle` (`WASM SIMD`).
    pub @target(wasm_simd) static fun countByte(_ bytes: Span<u8>, count: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } { AlAccel.countByteSimd(bytes, count: count, needle: needle) }

    /// Portable scalar fallback for `countByte`.
    pub @target(scalar) static fun countByte(_ bytes: Span<u8>, count: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires count <= bytes.count } {
        var total: usize = 0
        var i: usize = 0
        while i < count limit 1_048_576 {
            if bytes[i] == needle { total +%= 1 }
            i +%= 1
        }
        total
    }

    /// Hardware 64-byte table lookup (`t0..t3`, indices `0..63`, OOB `>= 64 -> 0`) via `Simd16<u8>.tbl4`
    /// (1-insn ARM64 `tbl.16b`, `4x vpshufb` on x86-64, `4x i8x16.swizzle` on WASM32; zero caller ISA checks).
    @inline(always)
    pub static fun lut64(_ t0: Simd16<u8>, _ t1: Simd16<u8>, _ t2: Simd16<u8>, _ t3: Simd16<u8>, _ idx: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { Simd16<u8>.tbl4(t0, t1, t2, t3, idx) }

    /// Castagnoli CRC32C (`0x82F63B78`, delegates to `Crc32c.compute`: 4-way 64B `PMULL`/`PCLMULQDQ` + hardware `crc32c`).
    pub static fun crc32c(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } { Crc32c.compute(bytes, seed: seed) }

    /// Exact portable scalar Castagnoli CRC32C reference.
    pub static fun crc32cScalar(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } { Crc32c.computeScalar(bytes, seed: seed) }
}

test "AlAccel proxy smoke: F32 ops, argmax, byte ops & hardware crc32c" {
    var a: Span<f32> = [1.0, 2.0, 3.0, 4.0, 5.0]
    var b: Span<f32> = [2.0, 1.0, 0.5, 0.25, 1.0]
    var out = Span<f32>(stack: 5)
    expect(Math.abs32(AlAccel.dotF32(a, b, count: 5) - 11.5) < 0.001 && Math.abs32(AlAccel.sumF32(a, count: 5) - 15.0) < 0.001)
    AlAccel.addF32(a, b, count: 5, &out)
    expect(out[0] == 3.0 && out[4] == 6.0 && AlAccel.argmaxF32(a, count: 5) == 4)
    expect(AlAccel.isAscii(b"hello!", count: 6) && AlAccel.memchr(b"hello!", count: 6, needle: 'o') == 4 && AlAccel.countByte(b"hello!", count: 6, needle: 'l') == 2)
    expect(AlAccel.crc32c(b"123456789") == 0xE306_9283 && AlAccel.crc32c(b"123456789", seed: 7) == AlAccel.crc32cScalar(b"123456789", seed: 7))
}
