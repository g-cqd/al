/// Hardware-Accelerated Castagnoli CRC32C (`0x82F63B78`, `proven mod al.std.intrinsics.crc32c`).
///
/// Combines 4-way 64-byte `PMULL`/`PMULL2`/`EOR3` (`PCLMULQDQ`) folding for `>= 64 B` inputs with
/// 1-cycle hardware `Bits.crc32cU64` / `Bits.crc32cU32` / `Bits.crc32cU8` instructions (`crc32cx`/`crc32q`)
/// on tails and small buffers, with an exact RFC 3720 bit-by-bit portable reference fallback and a
/// zero-allocation streaming `Crc32cHasher` (`Equatable`, `Hashable`, `TextOutputStreamable`, `Sendable`).
///
/// ```al
/// var h = Crc32cHasher()
/// h.update(b"12345")
/// h.update(b"6789")
/// expect(h.value == 0xE306_9283 && h.toHexString().utf8 == b"e3069283")
/// ```
proven mod al.std.intrinsics.crc32c

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Hardware & portable Castagnoli CRC32C kernels backing `AlAccel.crc32c`.
pub struct Crc32c: Sendable {
    /// Single-byte reflected Castagnoli step (portable reference).
    pub static fun byteStep(_ crcIn: u32, _ byte: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        var crc: u32 = crcIn ^ (byte as u32)
        var bit: u32 = 0
        while bit < 8 limit 8 {
            crc = (crc >> 1) ^ (0x82F6_3B78 & (0 -% (crc & 1)))
            bit +%= 1
        }
        crc
    }

    /// Exact portable bit-by-bit Castagnoli CRC32C reference.
    pub static fun computeScalar(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } {
        var crc: u32 = seed ^ 0xFFFF_FFFF
        var i: usize = 0
        while i < bytes.count limit 1_048_576 {
            crc = Crc32c.byteStep(crc, bytes[i])
            i +%= 1
        }
        crc ^ 0xFFFF_FFFF
    }

    private static fun readLe64(_ b: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off +% 8 <= b.count } {
        let lo: u64 = (b[off] as u64) | ((b[off +% 1] as u64) << 8) | ((b[off +% 2] as u64) << 16) | ((b[off +% 3] as u64) << 24)
        let hi: u64 = (b[off +% 4] as u64) | ((b[off +% 5] as u64) << 8) | ((b[off +% 6] as u64) << 16) | ((b[off +% 7] as u64) << 24)
        lo | (hi << 32)
    }

    private static fun stepHardwareTail(_ crcIn: u32, _ bytes: Span<u8>, from off0: usize) -> u32
    spec { effects no_alloc, no_recursion; requires off0 <= bytes.count } {
        var crc: u32 = crcIn
        var off: usize = off0
        while off +% 8 <= bytes.count limit 131_072 {
            crc = Bits.crc32cU64(crc, Crc32c.readLe64(bytes, at: off))
            off +%= 8
        }
        while off < bytes.count limit 8 {
            crc = Bits.crc32cU8(crc, bytes[off])
            off +%= 1
        }
        crc
    }

    private static fun foldVec128(_ v: Simd2<u64>, _ k: Simd2<u64>, _ nxt: Simd2<u64>) -> Simd2<u64>
    spec { effects no_alloc, no_recursion } {
        switch Target.arch {
            case .arm64, .x86_64 { nxt.eor3(v.pmull(k), v.pmullHi(k)) }
            default { nxt }
        }
    }

    /// 4-way 64-byte `PMULL`/`PCLMULQDQ` folding + hardware `Bits.crc32c*` tail.
    private static fun computePmull(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } {
        let n: usize = bytes.count
        if n < 64 { return Crc32c.stepHardwareTail(seed ^ 0xFFFF_FFFF, bytes, from: 0) ^ 0xFFFF_FFFF }
        let k64 = Simd2<u64>.make(0x740E_EF02, 0x9E4A_DDF8)
        let k16 = Simd2<u64>.make(0xF20C_0DFE, 0x493C_7D27)
        let seedVec = Simd2<u64>.make((seed ^ 0xFFFF_FFFF) as u64, 0)
        var v0: Simd2<u64> = Simd16<u8>.load(bytes, at: 0).asSimd4().asSimd2().xor(seedVec)
        var v1: Simd2<u64> = Simd16<u8>.load(bytes, at: 16).asSimd4().asSimd2()
        var v2: Simd2<u64> = Simd16<u8>.load(bytes, at: 32).asSimd4().asSimd2()
        var v3: Simd2<u64> = Simd16<u8>.load(bytes, at: 48).asSimd4().asSimd2()
        var off: usize = 64
        while off +% 64 <= n limit 16_384 {
            v0 = Crc32c.foldVec128(v0, k64, Simd16<u8>.load(bytes, at: off).asSimd4().asSimd2())
            v1 = Crc32c.foldVec128(v1, k64, Simd16<u8>.load(bytes, at: off +% 16).asSimd4().asSimd2())
            v2 = Crc32c.foldVec128(v2, k64, Simd16<u8>.load(bytes, at: off +% 32).asSimd4().asSimd2())
            v3 = Crc32c.foldVec128(v3, k64, Simd16<u8>.load(bytes, at: off +% 48).asSimd4().asSimd2())
            off +%= 64
        }
        v1 = Crc32c.foldVec128(v0, k16, v1)
        v2 = Crc32c.foldVec128(v1, k16, v2)
        var acc: Simd2<u64> = Crc32c.foldVec128(v2, k16, v3)
        while off +% 16 <= n limit 4 {
            acc = Crc32c.foldVec128(acc, k16, Simd16<u8>.load(bytes, at: off).asSimd4().asSimd2())
            off +%= 16
        }
        var tail = Span<u8>(stack: 16)
        acc.asSimd4().asSimd16().store(&tail, at: 0)
        var crc: u32 = Bits.crc32cU64(0, Crc32c.readLe64(tail, at: 0))
        crc = Bits.crc32cU64(crc, Crc32c.readLe64(tail, at: 8))
        Crc32c.stepHardwareTail(crc, bytes, from: off) ^ 0xFFFF_FFFF
    }

    /// Castagnoli CRC32C (`NEON` 4-way 64B `PMULL` + hardware `crc32cx`).
    pub @target(neon) static fun compute(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } { Crc32c.computePmull(bytes, seed: seed) }

    /// Castagnoli CRC32C (`AVX2` 4-way 64B `PCLMULQDQ` + hardware `crc32q`).
    pub @target(avx2) static fun compute(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } { Crc32c.computePmull(bytes, seed: seed) }

    /// Portable scalar Castagnoli CRC32C fallback.
    pub @target(scalar) static fun compute(_ bytes: Span<u8>, seed: u32 = 0) -> u32
    spec { effects no_alloc, no_recursion } { Crc32c.computeScalar(bytes, seed: seed) }
}

/// Zero-allocation streaming hardware Castagnoli CRC32C hasher (`Equatable`, `Hashable`, `TextOutputStreamable`, `Sendable`).
pub struct Crc32cHasher: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Current finalized CRC32C checksum state (`seed` initially, updated incrementally on each `update(_:)`).
    pub var state: u32
    /// Total number of bytes folded across all `update(_:)` calls.
    pub var bytesProcessed: usize

    /// Creates a streaming CRC32C hasher with optional initial checksum `seed` (default `0`).
    pub init(seed: u32 = 0)
    spec { effects no_alloc, no_recursion } {
        Crc32cHasher(state: seed, bytesProcessed: 0)
    }

    /// Streams `chunk` into the running hardware-accelerated CRC32C checksum (`0` heap allocs).
    pub mutating fun update(_ chunk: Span<u8>)
    spec { effects no_alloc, no_recursion } {
        if chunk.count == 0 { return }
        self.state = Crc32c.compute(chunk, seed: self.state)
        self.bytesProcessed +%= chunk.count
    }

    /// Current finalized 32-bit Castagnoli CRC32C checksum value.
    pub var value: u32
    spec { effects no_alloc, no_recursion } { self.state }

    private static fun hexNibble(_ v: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        let n = (v & 0x0F) as u8
        n < 10 ? ('0' +% n) : ('a' +% (n -% 10))
    }

    /// `TextOutputStreamable`: writes 8 lowercase hexadecimal characters (e.g. `"e3069283"`) into `out`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        var hex = Span<u8>(stack: 8)
        let v: u32 = self.state
        for i in 0..8 {
            let shift = ((7 -% i) *% 4) as u32
            hex[i] = Crc32cHasher.hexNibble(v >> shift)
        }
        out.write(text: hex)
    }

    /// Formats the 8-character lowercase hex digest into an inline-SSO `String` (`capacity == 16`, `0` heap allocs!).
    pub fun toHexString() -> String {
        var s = String(capacity: 16)
        _ = self.write(to: &s)
        s
    }
}

test "Crc32c hardware PMULL + crc32cx and streaming Crc32cHasher match RFC 3720 across 0..4097 bytes" {
    expect(Crc32c.compute(b"123456789") == 0xE306_9283)
    var h = Crc32cHasher()
    h.update(b"1234")
    h.update(b"56789")
    let hex: String = h.toHexString()
    expect(h.value == 0xE306_9283 && h.bytesProcessed == 9 && hex.isInlineSSO && hex.capacity == 16 && hex.utf8 == b"e3069283")
    var big = Span<u8>(stack: 4097)
    for i in 0..4097 { big[i] = ((i *% 131 +% 17) & 0xFF) as u8 }
    let lens: Span<usize> = [0, 1, 7, 8, 15, 16, 63, 64, 65, 128, 255, 1024, 4097]
    for li in 0..lens.count {
        let s: Span<u8> = big[0..lens[li]]
        expect(Crc32c.compute(s) == Crc32c.computeScalar(s, seed: 0))
        expect(Crc32c.compute(s, seed: 0x1234_5678) == Crc32c.computeScalar(s, seed: 0x1234_5678))
    }
}
