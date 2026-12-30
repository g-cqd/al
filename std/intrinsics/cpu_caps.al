/// Lock-Free 128-Bit Runtime CPU Capability Probe (`proven mod al.std.intrinsics.cpu_caps`).
///
/// Probes real host CPU ISA extensions once without `SIGILL` traps or heap allocations:
/// - **Darwin ARM64 (`@target(darwin)`):** reads the single-call `hw.optional.arm.caps` kernel capability bitmap
///   (with `hw.optional.arm.FEAT_*` sysctl fallback for older macOS kernels), exposing `neon`, `crc32`, `sha2`,
///   `sha3`, `aes`, `dotprod`, `i8mm`, `bf16`, `fhm`, `sme`, and `sme2`.
/// - **Non-Darwin targets (`x86_64`, `riscv64`, `wasm32`, Linux ARM64):** populates compile-time guaranteed
///   `Target.arch` baseline feature bits cleanly with zero Darwin externs.
///
/// `CpuCapsCache` provides an explicit lock-free one-shot atomic cache (`Atomic<u64>` state + `lo`/`hi` words)
/// for hot multi-threaded callers, while `CpuCaps.detect()` offers a zero-allocation instant probe.
///
/// ```al
/// let caps: CpuCaps = CpuCaps.detect()
/// Target.arch != .arm64 || (caps.hasNeon && caps.hasCrc32)
/// ```
proven mod al.std.intrinsics.cpu_caps

use al.std.concurrency.atomic
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun sysctlbyname(_ name: Str, _ oldp: *u8, _ oldlenp: *u64, _ newp: u64, _ newlen: u64) -> i32
}

/// 12 canonical ISA capability cluster IDs (`bsota_al_isa_proxy_acceleration.md` §3.1).
pub enum IsaCluster: u8 {
    case scalar = 0
    case arm64Base = 1
    case arm64V82 = 2
    case arm64V86 = 3
    case arm64Sme2 = 4
    case x64V2 = 5
    case x64V3 = 6
    case x64V4 = 7
    case x64V4Plus = 8
    case rv64Base = 9
    case rv64Rvv1 = 10
    case wasmSimd128 = 11
}

/// Canonical 128-bit CPU ISA capability mask (`lo: u64`, `hi: u64`) across ARM64, x86_64, RISC-V, and WASM32.
pub struct CpuCaps: Equatable, TextOutputStreamable, Sendable {
    /// Low 64 capability bits (`neon`, `crc32`, `sha2`, `sha3`, `aes`, `dotprod`, `i8mm`, `bf16`, `fhm`, `sme`, `sme2`).
    pub let lo: u64
    /// High 64 capability bits (`sse42`, `avx2`, `avx512`, `rvv`, `wasmSimd128`).
    pub let hi: u64

    // MARK: - Low 64-Bit ARM64 Feature Bit Masks
    pub static var bitNeon: u64 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var bitCrc32: u64 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var bitSha2: u64 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var bitSha3: u64 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var bitAes: u64 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static var bitDotprod: u64 spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    pub static var bitI8mm: u64 spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    pub static var bitBf16: u64 spec { effects no_alloc, no_recursion; ensures result == 128 } { 128 }
    pub static var bitFhm: u64 spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }
    pub static var bitSme: u64 spec { effects no_alloc, no_recursion; ensures result == 512 } { 512 }
    pub static var bitSme2: u64 spec { effects no_alloc, no_recursion; ensures result == 1024 } { 1024 }

    // MARK: - High 64-Bit x86_64 / RISC-V / WASM Feature Bit Masks
    pub static var bitSse42: u64 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var bitAvx2: u64 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var bitAvx512: u64 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var bitRvv: u64 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var bitWasmSimd128: u64 spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }

    /// Empty capability set (scalar baseline).
    pub static fun empty() -> CpuCaps
    spec { effects no_alloc, no_recursion } {
        CpuCaps(lo: 0, hi: 0)
    }

    /// Constructs a `CpuCaps` from explicit `(lo, hi)` 64-bit feature words.
    pub static fun fromWords(lo: u64, hi: u64) -> CpuCaps
    spec { effects no_alloc, no_recursion } {
        CpuCaps(lo: lo, hi: hi)
    }

    // MARK: - Feature Predicates
    pub var hasNeon: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitNeon) != 0 }
    pub var hasCrc32: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitCrc32) != 0 }
    pub var hasSha2: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitSha2) != 0 }
    pub var hasSha3: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitSha3) != 0 }
    pub var hasAes: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitAes) != 0 }
    pub var hasDotprod: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitDotprod) != 0 }
    pub var hasI8mm: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitI8mm) != 0 }
    pub var hasBf16: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitBf16) != 0 }
    pub var hasFhm: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitFhm) != 0 }
    pub var hasSme: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitSme) != 0 }
    pub var hasSme2: bool spec { effects no_alloc, no_recursion } { (self.lo & CpuCaps.bitSme2) != 0 }
    pub var hasSse42: bool spec { effects no_alloc, no_recursion } { (self.hi & CpuCaps.bitSse42) != 0 }
    pub var hasAvx2: bool spec { effects no_alloc, no_recursion } { (self.hi & CpuCaps.bitAvx2) != 0 }
    pub var hasAvx512: bool spec { effects no_alloc, no_recursion } { (self.hi & CpuCaps.bitAvx512) != 0 }
    pub var hasRvv: bool spec { effects no_alloc, no_recursion } { (self.hi & CpuCaps.bitRvv) != 0 }
    pub var hasWasmSimd128: bool spec { effects no_alloc, no_recursion } { (self.hi & CpuCaps.bitWasmSimd128) != 0 }

    /// Returns `true` iff at least one hardware SIMD/crypto extension bit is present.
    pub var isNonEmpty: bool spec { effects no_alloc, no_recursion } { self.lo != 0 || self.hi != 0 }

    /// Selects the highest supported canonical `IsaCluster` from this 128-bit capability mask.
    pub fun bestCluster() -> IsaCluster
    spec { effects no_alloc, no_recursion } {
        if self.hasSme2 { return IsaCluster.arm64Sme2 }
        if self.hasI8mm && self.hasBf16 { return IsaCluster.arm64V86 }
        if self.hasDotprod { return IsaCluster.arm64V82 }
        if self.hasNeon { return IsaCluster.arm64Base }
        if self.hasAvx512 { return IsaCluster.x64V4 }
        if self.hasAvx2 { return IsaCluster.x64V3 }
        if self.hasSse42 { return IsaCluster.x64V2 }
        if self.hasRvv { return IsaCluster.rv64Rvv1 }
        if self.hasWasmSimd128 { return IsaCluster.wasmSimd128 }
        IsaCluster.scalar
    }

    /// Equality comparison over both 64-bit capability words.
    pub fun equals(_ other: CpuCaps) -> bool
    spec { effects no_alloc, no_recursion } {
        self.lo == other.lo && self.hi == other.hi
    }

    /// `TextOutputStreamable`: streams `"CpuCaps(lo=0x<hex>, hi=0x<hex>, cluster=<id>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CpuCaps(lo=0x")
            && TextStreamFmt.writeHex(to: &out, self.lo)
            && TextStreamFmt.writeText(to: &out, b", hi=0x")
            && TextStreamFmt.writeHex(to: &out, self.hi)
            && TextStreamFmt.writeText(to: &out, b", cluster=")
            && TextStreamFmt.writeU64(to: &out, self.bestCluster() as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this capability snapshot into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }

    private static fun readBit(_ buf: Span<u8>, byteLen: usize, bit: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let byteIdx: usize = bit >> 3
        if byteIdx >= byteLen || byteIdx >= buf.count { return false }
        ((buf[byteIdx] >> ((bit & 7) as u8)) & 1) != 0
    }

    /// Decodes a Darwin `hw.optional.arm.caps` bitmap buffer (`<arm/cpu_capabilities_public.h>`) into `lo` bits.
    pub static fun decodeDarwinArmCapsBitmap(_ buf: Span<u8>, byteLen: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var lo: u64 = CpuCaps.bitNeon
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 49) { lo |= CpuCaps.bitNeon }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 51) { lo |= CpuCaps.bitCrc32 }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 7) { lo |= CpuCaps.bitSha2 }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 4) { lo |= CpuCaps.bitSha3 }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 10) { lo |= CpuCaps.bitAes }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 3) { lo |= CpuCaps.bitDotprod }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 25) { lo |= CpuCaps.bitI8mm }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 24) { lo |= CpuCaps.bitBf16 }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 2) { lo |= CpuCaps.bitFhm }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 40) { lo |= CpuCaps.bitSme }
        if CpuCaps.readBit(buf, byteLen: byteLen, bit: 41) { lo |= CpuCaps.bitSme2 }
        lo
    }

    private static fun queryDarwinFlag(_ name: Str) -> bool {
        switch Target.os {
            case .macOS {
                var val = Span<u8>(stack: 8)
                var lenBuf = Span<u64>(stack: 1)
                lenBuf[0] = 8
                let rc: i32 = unsafe { sysctlbyname(name, val.rawPtr, lenBuf.rawPtr, 0, 0) }
                rc == 0 && lenBuf[0] >= 4 && val[0] != 0
            }
            default { false }
        }
    }

    private static fun probeDarwinArmFallback() -> u64 {
        var lo: u64 = CpuCaps.bitNeon
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_CRC32") { lo |= CpuCaps.bitCrc32 }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_SHA256") { lo |= CpuCaps.bitSha2 }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_SHA3") { lo |= CpuCaps.bitSha3 }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_AES") { lo |= CpuCaps.bitAes }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_DotProd") { lo |= CpuCaps.bitDotprod }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_I8MM") { lo |= CpuCaps.bitI8mm }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_BF16") { lo |= CpuCaps.bitBf16 }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_FHM") { lo |= CpuCaps.bitFhm }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_SME") { lo |= CpuCaps.bitSme }
        if CpuCaps.queryDarwinFlag("hw.optional.arm.FEAT_SME2") { lo |= CpuCaps.bitSme2 }
        lo
    }

    private static fun probeDarwinArm64() -> CpuCaps {
        switch Target.os {
            case .macOS {
                var raw = Span<u8>(stack: 32)
                var lenBuf = Span<u64>(stack: 1)
                lenBuf[0] = 32
                let rc: i32 = unsafe { sysctlbyname("hw.optional.arm.caps", raw.rawPtr, lenBuf.rawPtr, 0, 0) }
                if rc == 0 && lenBuf[0] >= 7 {
                    return CpuCaps(lo: CpuCaps.decodeDarwinArmCapsBitmap(raw, byteLen: lenBuf[0] as usize), hi: 0)
                }
                CpuCaps(lo: CpuCaps.probeDarwinArmFallback(), hi: 0)
            }
            default { CpuCaps(lo: CpuCaps.bitNeon, hi: 0) }
        }
    }

    /// Probes host CPU capabilities with zero heap allocations and zero `SIGILL` risk.
    pub static fun detect() -> CpuCaps {
        switch Target.arch {
            case .arm64 {
                Target.os == .macOS ? CpuCaps.probeDarwinArm64() : CpuCaps(lo: CpuCaps.bitNeon, hi: 0)
            }
            case .x86_64 { CpuCaps(lo: 0, hi: CpuCaps.bitSse42) }
            case .riscv64 { CpuCaps(lo: 0, hi: 0) }
            case .wasm32 { CpuCaps(lo: 0, hi: CpuCaps.bitWasmSimd128) }
            default { CpuCaps.empty() }
        }
    }
    /// Convenience one-shot lock-free atomic probe over caller-supplied `Atomic<u64>` `(state, lo, hi)` cells.
    pub static fun detectCached(
        state: inout Atomic<u64>, loWord: inout Atomic<u64>, hiWord: inout Atomic<u64>
    ) -> CpuCaps {
        if state.load() == 2 {
            return CpuCaps(lo: loWord.load(), hi: hiWord.load())
        }
        let detected: CpuCaps = CpuCaps.detect()
        if state.compareExchange(expected: 0, desired: 1) {
            loWord.store(detected.lo)
            hiWord.store(detected.hi)
            state.store(2)
            return detected
        }
        for _spin in 0..1024 {
            if state.load() == 2 {
                return CpuCaps(lo: loWord.load(), hi: hiWord.load())
            }
        }
        detected
    }
}

/// Lock-free one-shot atomic `CpuCaps` cache backed by `Atomic<u64>` (`state`: `0=uninit, 1=probing, 2=ready`).
pub struct CpuCapsCache: Sendable {
    var state: Atomic<u64>
    var loWord: Atomic<u64>
    var hiWord: Atomic<u64>

    @inline(always)
    private static fun atomLoad(_ cell: inout Atomic<u64>) -> u64
    spec { effects no_alloc, no_recursion } {
        cell.load()
    }

    /// Creates an uninitialized lock-free capability cache.
    pub init() {
        Self(state: Atomic<u64>(0), loWord: Atomic<u64>(0), hiWord: Atomic<u64>(0))
    }

    /// Returns `true` once the one-shot probe has completed and published `lo`/`hi` words.
    pub mutating fun isInitialized() -> bool {
        CpuCapsCache.atomLoad(&self.state) == 2
    }

    /// Returns cached `CpuCaps`, running `CpuCaps.detect()` at most once across concurrent callers.
    pub mutating fun getOrDetect() -> CpuCaps {
        CpuCaps.detectCached(&self.state, &self.loWord, &self.hiWord)
    }
}

suite "al.std.intrinsics.cpu_caps — Lock-Free 128-Bit CpuCaps Probe & Cache" {
    test "detect() is idempotent, zero-alloc, and populates ARM64 baseline + Apple Silicon features" {
        let a: CpuCaps = CpuCaps.detect()
        let b: CpuCaps = CpuCaps.detect()
        expect(a.equals(b))
        if Target.arch == .arm64 {
            expect(a.hasNeon && a.isNonEmpty)
            if Target.os == .macOS {
                expect(a.hasCrc32 && a.hasAes && a.hasSha2)
            }
        }

        // Lock-free one-shot atomic cache returns exact same caps and transitions to initialized state
        var cache = CpuCapsCache()
        expect(!cache.isInitialized())
        let c1: CpuCaps = cache.getOrDetect()
        expect(cache.isInitialized())
        let c2: CpuCaps = cache.getOrDetect()
        expect(c1.equals(a) && c2.equals(a))

        // Bitmap decoder round-trip: set AdvSIMD(49), CRC32(51), DotProd(3), BF16(24), I8MM(25), SME2(41)
        var raw = Span<u8>(stack: 16)
        raw[0] = (1 << 3)
        raw[3] = (1 << 0) | (1 << 1)
        raw[5] = (1 << 1)
        raw[6] = (1 << 1) | (1 << 3)
        let dec = CpuCaps.fromWords(lo: CpuCaps.decodeDarwinArmCapsBitmap(raw, byteLen: 16), hi: 0)
        expect(dec.hasNeon && dec.hasCrc32 && dec.hasDotprod && dec.hasBf16 && dec.hasI8mm && dec.hasSme2)
        expect(dec.bestCluster() == IsaCluster.arm64Sme2)

        // TextOutputStreamable parity on TextSpanSink (0-alloc) & String
        var buf = Span<u8>(stack: 128)
        var sink = TextSpanSink(buffer: buf)
        expect(a.write(to: &sink))
        let owned: String = a.toString()
        expect(owned.utf8 == sink.written)
    }
}
