/// `al.std.core.spectre` — Branchless Spectre-v1 (CVE-2017-5753) array-index clamping & speculative
/// bounds-check hardening primitives (`proven`, `no_alloc`, `no_recursion`).
///
/// Mirrors the Linux kernel `array_index_nospec` / ARM64 `CMP + CSEL + CSDB` pattern:
/// even if a CPU mispredicts a bounds check `index < count`, the data-dependent branchless bitmask
/// combined with `ConstantTime.barrier` forces the speculative index to `0` (`result < count`).
///
/// ```al
/// expect(Spectre.clampIndex(3, count: 8) == 3 && Spectre.clampIndex(99, count: 8) == 0)
/// ```
proven mod al.std.core.spectre

use al.std.crypto.constant_time

/// Branchless Spectre-v1 index-clamping & speculative load-hardening helpers (`proven`, `no_alloc`, `no_recursion`).
pub struct Spectre: Sendable {
    /// Applies `ConstantTime.barrier` across both 32-bit halves of a 64-bit word (prevents LLVM branch folding).
    @inline(always)
    private static fun barrierU64(_ value: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let lo: u32 = ConstantTime.barrier(value as u32)
        let hi: u32 = ConstantTime.barrier((value >> 32) as u32)
        (lo as u64) | ((hi as u64) << 32)
    }

    /// Returns all-ones (`~0`) when `index < count` and `0` otherwise, using pure branchless arithmetic
    /// and a compiler optimization barrier (prevents LLVM from folding back into a predictable branch).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun inBoundsMask(_ index: usize, count: usize) -> usize
    spec {
        effects no_alloc, no_recursion
    } {
        let inRange: u32 = (index < count) ? 1 : 0
        let rawMask32: u32 = ConstantTime.barrier(0 -% inRange)
        let m64: u64 = (rawMask32 as u64) | ((rawMask32 as u64) << 32)
        m64 as usize
    }

    /// Branchlessly clamps `index` into `0..<count` (`index` if `index < count`, else `0`), hardened with
    /// `ConstantTime.barrier` so speculative execution past a mispredicted bounds check cannot index OOB.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun clampIndex(_ index: usize, count: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count > 0
        ensures result < count
    } {
        let mask: usize = Spectre.inBoundsMask(index, count: count)
        let masked = Spectre.barrierU64((index & mask) as u64) as usize
        masked < count ? masked : 0
    }

    /// Branchlessly clamps a 32-bit index into `0..<count` (`index` if `index < count`, else `0`).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun clampIndexU32(_ index: u32, count: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires count > 0
        ensures result < count
    } {
        let inRange: u32 = (index < count) ? 1 : 0
        let mask: u32 = ConstantTime.barrier(0 -% inRange)
        let masked: u32 = ConstantTime.barrier(index & mask)
        masked < count ? masked : 0
    }

    /// Speculatively safe byte load: returns `buf[index]` when `index < buf.count`, or `fallback` otherwise,
    /// using branchless Spectre-v1 index clamping on the load address.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadU8(_ buf: Span<u8>, at index: usize, fallback: u8 = 0) -> u8
    spec {
        effects no_alloc, no_recursion
    } {
        if buf.count == 0 {
            return fallback
        }
        let safeIdx: usize = Spectre.clampIndex(index, count: buf.count)
        let loaded = buf[safeIdx] as u32
        let ok: u32 = (index < buf.count) ? 1 : 0
        let m: u32 = ConstantTime.barrier(0 -% ok)
        (((loaded & m) | ((fallback as u32) & (~m))) & 0xFF) as u8
    }

    /// Speculatively safe 64-bit word load: returns `buf[index]` when `index < buf.count`, or `fallback` otherwise.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadU64(_ buf: Span<u64>, at index: usize, fallback: u64 = 0) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if buf.count == 0 {
            return fallback
        }
        let safeIdx: usize = Spectre.clampIndex(index, count: buf.count)
        let loaded: u64 = buf[safeIdx]
        let m = Spectre.inBoundsMask(index, count: buf.count) as u64
        (loaded & m) | (fallback & (~m))
    }

    /// Returns `true` when `index < count`, while also writing the branchlessly clamped index into `outIdx[0]`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun checkedClamp(_ index: usize, count: usize, outIdx: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count > 0 && outIdx.count >= 1
    } {
        outIdx[0] = Spectre.clampIndex(index, count: count)
        index < count
    }
}

suite "al.std.core.spectre — Branchless Spectre-v1 Index Clamping & Safe Loads" {
    test "clampIndex & inBoundsMask return exact index in-bounds and 0 out-of-bounds" {
        expect(Spectre.inBoundsMask(0, count: 4) != 0)
        expect(Spectre.inBoundsMask(3, count: 4) != 0)
        expect(Spectre.inBoundsMask(4, count: 4) == 0)
        expect(Spectre.inBoundsMask(999_999, count: 4) == 0)

        expect(Spectre.clampIndex(0, count: 1) == 0)
        expect(Spectre.clampIndex(1, count: 1) == 0)
        expect(Spectre.clampIndex(5, count: 8) == 5)
        expect(Spectre.clampIndex(8, count: 8) == 0)
        expect(Spectre.clampIndex(0xFFFF_FFFF, count: 8) == 0)

        expect(Spectre.clampIndexU32(7, count: 16) == 7)
        expect(Spectre.clampIndexU32(16, count: 16) == 0)
        expect(Spectre.clampIndexU32(0xFFFF_FFFF, count: 16) == 0)
    }

    test "Spectre.loadU8, loadU64 & checkedClamp handle boundaries and empty spans without OOB" {
        let bytes: Span<u8> = [10, 20, 30, 40]
        expect(Spectre.loadU8(bytes, at: 0, fallback: 0xFF) == 10)
        expect(Spectre.loadU8(bytes, at: 3, fallback: 0xFF) == 40)
        expect(Spectre.loadU8(bytes, at: 4, fallback: 0xFF) == 0xFF)
        expect(Spectre.loadU8(bytes, at: 10_000, fallback: 0xAB) == 0xAB)

        let words: Span<u64> = [0x1111, 0x2222, 0x3333]
        expect(Spectre.loadU64(words, at: 1, fallback: 99) == 0x2222)
        expect(Spectre.loadU64(words, at: 3, fallback: 99) == 99)

        let emptyU8: Span<u8> = []
        expect(Spectre.loadU8(emptyU8, at: 0, fallback: 7) == 7)

        var clamped = Span<usize>(stack: 1)
        expect(Spectre.checkedClamp(2, count: 4, &clamped) && clamped[0] == 2)
        expect(!Spectre.checkedClamp(4, count: 4, &clamped) && clamped[0] == 0)
    }
}
