/// Wave 113 (`t1211` — `W113-B`) Verification Suite: Lock-Free 128-Bit `CpuCaps` Probe & `AlAccel` Single Proxy.
///
/// Proves BSOTA-58 hardware capability probing and single-proxy acceleration parity with 0 leaks:
/// 1. `CpuCaps.detect()` idempotence, non-zero Apple Silicon ARM64 feature bits (`hasNeon`, `hasCrc32`,
///    `hasAes`, `hasSha2`), & `CpuCapsCache` lock-free atomic one-shot initialization;
/// 2. `CpuCaps` `TextOutputStreamable` formatting parity (`TextSpanSink` 0-alloc == `String.toString()`)
///    and `bestCluster()` cluster-ranking across ARM64/x86_64/RISC-V/WASM32 bit masks;
/// 3. `AlAccel` single-proxy primitives (`dotF32`, `argmaxF32`, `fmaF32`, `xorBytes`, `isAscii`, `crc32c`,
///    & `detectedCluster() == CpuCaps.detect().bestCluster()`) across multi-block + odd-tail lengths.
proven mod compiler.tests.t_w113_cpu_caps_al_accel

use al.std.core.protocols
use al.std.intrinsics.accel
use al.std.intrinsics.cpu_caps
use al.std.text.string
use al.std.text.text_stream

test "W113-B: CpuCaps.detect() idempotence, ARM64 features, and lock-free CpuCapsCache" {
    let c1: CpuCaps = CpuCaps.detect()
    let c2: CpuCaps = CpuCaps.detect()
    expect(c1.equals(c2))
    expect(AlAccel.detectedCluster() == c1.bestCluster())
    if Target.arch == .arm64 {
        expect(c1.isNonEmpty && c1.hasNeon)
        if Target.os == .macOS {
            expect(c1.hasCrc32 && c1.hasAes && c1.hasSha2)
            expect(c1.bestCluster() == IsaCluster.arm64Base || c1.bestCluster() == IsaCluster.arm64V82 || c1.bestCluster() == IsaCluster.arm64V86 || c1.bestCluster() == IsaCluster.arm64Sme2)
        }
    }

    var cache = CpuCapsCache()
    expect(!cache.isInitialized())
    let cached1: CpuCaps = cache.getOrDetect()
    expect(cache.isInitialized())
    let cached2: CpuCaps = cache.getOrDetect()
    expect(cached1.equals(c1) && cached2.equals(c1))
}

test "W113-B: CpuCaps TextOutputStreamable parity (TextSpanSink == String) & multi-ISA bestCluster()" {
    let armV86 = CpuCaps.fromWords(lo: CpuCaps.bitNeon | CpuCaps.bitCrc32 | CpuCaps.bitDotprod | CpuCaps.bitI8mm | CpuCaps.bitBf16, hi: 0)
    let x64V4 = CpuCaps.fromWords(lo: 0, hi: CpuCaps.bitSse42 | CpuCaps.bitAvx2 | CpuCaps.bitAvx512)
    let rvv = CpuCaps.fromWords(lo: 0, hi: CpuCaps.bitRvv)
    let wasm = CpuCaps.fromWords(lo: 0, hi: CpuCaps.bitWasmSimd128)
    let scalar = CpuCaps.empty()

    expect(armV86.bestCluster() == IsaCluster.arm64V86)
    expect(x64V4.bestCluster() == IsaCluster.x64V4)
    expect(rvv.bestCluster() == IsaCluster.rv64Rvv1)
    expect(wasm.bestCluster() == IsaCluster.wasmSimd128)
    expect(scalar.bestCluster() == IsaCluster.scalar)

    var sb = Span<u8>(stack: 128)
    var sink = TextSpanSink(buffer: sb)
    expect(armV86.write(to: &sink))
    let owned: String = armV86.toString()
    expect(sink.written == b"CpuCaps(lo=0xe3, hi=0x0, cluster=3)")
    expect(owned.utf8 == sink.written)

    let live: CpuCaps = CpuCaps.detect()
    var sb2 = Span<u8>(stack: 128)
    var sink2 = TextSpanSink(buffer: sb2)
    expect(live.write(to: &sink2))
    let ownedLive: String = live.toString()
    expect(ownedLive.utf8 == sink2.written)
}

test "W113-B: AlAccel dotF32, argmaxF32, fmaF32, xorBytes, isAscii, & crc32c full parity" {
    let n: usize = 533
    var a = Span<f32>.allocate(count: n)
    var b = Span<f32>.allocate(count: n)
    var c = Span<f32>.allocate(count: n)
    var out = Span<f32>.allocate(count: n)
    defer { a.deallocate() }
    defer { b.deallocate() }
    defer { c.deallocate() }
    defer { out.deallocate() }

    var refDot: f32 = 0.0
    for i in 0..n {
        a[i] = ((i % 17) as f32) * 0.25 - 2.0
        b[i] = ((i % 11) as f32) * 0.5 - 2.5
        c[i] = (i as f32) * 0.005
        refDot = Math.fma32(a[i], b[i], refDot)
    }
    let dotRes: f32 = AlAccel.dotF32(a, b, count: n)
    expect(Math.abs32(dotRes - refDot) < 0.005)

    AlAccel.fmaF32(a, b, c, count: n, &out)
    for i in 0..n {
        expect(out[i] == Math.fma32(a[i], b[i], c[i]))
    }

    // argmaxF32 across 2 full 256-elem blocks + 21-elem tail, tie-break & NaN handling
    let nanV: f32 = Math.bitsToF32(0x7FC0_0000)
    for i in 0..n { out[i] = nanV }
    expect(AlAccel.argmaxF32(out, count: n) == -1)
    out[260] = 42.5
    out[512] = 42.5
    expect(AlAccel.argmaxF32(out, count: n) == 260)
    out[532] = 99.0
    expect(AlAccel.argmaxF32(out, count: n) == 532)

    // xorBytes, isAscii, crc32c
    var bx = Span<u8>(stack: 67)
    var by = Span<u8>(stack: 67)
    var bz = Span<u8>(stack: 67)
    for i in 0..67 {
        bx[i] = (0x30 +% (i % 40)) as u8
        by[i] = (0x0F +% i) as u8
    }
    AlAccel.xorBytes(bx, by, count: 67, &bz)
    for i in 0..67 { expect(bz[i] == (bx[i] ^ by[i])) }
    expect(AlAccel.isAscii(bx, count: 67))
    bx[66] = 0xFE
    expect(!AlAccel.isAscii(bx, count: 67) && AlAccel.isAscii(bx, count: 66))
    expect(AlAccel.crc32c(b"123456789") == 0xE306_9283)
    expect(AlAccel.crc32c(b"") == 0)
}
