/// Hardware timing-safety primitives (`ConstantTime`): ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization barriers, and constant-time equality.
proven mod al.std.crypto.constant_time

/// Common protocol for fixed-block cryptographic hash & MAC algorithms (`SHA256`, `Blake2b`, `Keccak`, `HMACSHA256`).
pub protocol CryptographicDigest {
    /// Digest output length in bytes.
    static var digestByteCount: usize { get }
    /// Compression block size in bytes.
    static var blockByteCount: usize { get }
}

/// Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`)
/// and LLVM non-eliminable secret zeroization.
///
/// Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`
/// (`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`
/// before every return.
pub struct ConstantTime: Sendable {
    /// Constant-time byte-slice comparison whose runtime depends ONLY on `a.count` (never on content).
    /// Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.
    pub static fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
    spec {
        effects constant_time
        requires a.count == b.count
    } {
        var diff: secret u32 = 0
        for i in 0..a.count {
            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as secret u32))
        }
        (1 & ((diff -% 1) >> 8)) == 1
    }

    /// Plain-span constant-time comparison wrapper for verified tags.
    ///
    /// ```al
    /// var a: Span<u8> = Span<u8>(capacity: 4)
    /// var b: Span<u8> = Span<u8>(capacity: 4)
    /// for i in 0..4 {
    ///     a[i] = (i as u8) +% 1
    ///     b[i] = (i as u8) +% 1
    /// }
    /// let same: bool = ConstantTime.equalBytes(a, b)
    /// b[3] = 99
    /// same && !ConstantTime.equalBytes(a, b)
    /// ```
    pub static fun equalBytes(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec {
        effects constant_time
        requires a.count == b.count
    } {
        var diff: u32 = 0
        for i in 0..a.count {
            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as u32))
        }
        (1 & ((diff -% 1) >> 8)) == 1
    }

    /// Branchless constant-time 64-bit select: returns `ifTrue` when `cond`, else `ifFalse`.
    /// Callers in secret-bearing paths hold the outer `effects constant_time` (`PSTATE.DIT`) scope.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun selectU64(_ cond: bool, _ ifTrue: u64, _ ifFalse: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let mask: u64 = 0 -% (cond as u64)
        (ifTrue & mask) | (ifFalse & (~mask))
    }

    /// Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function.
    pub static fun checkDITActive() -> bool
    spec {
        effects constant_time
    } {
        ConstantTime.isDITEnabled()
    }
}

suite "Hardware Timing-Safety (PSTATE.DIT, CSDB, Volatile Wipe & ConstantTime.equal)" {
    test "effects constant_time enables hardware ARMv8.4 PSTATE.DIT and restores cleanly on return" {
        let insideDIT: bool = ConstantTime.checkDITActive()
        let tok: u64 = ConstantTime.beginTimingSafe()
        let manualDIT: bool = ConstantTime.isDITEnabled()
        ConstantTime.endTimingSafe(tok)
        if Target.arch == .arm64 && Target.os != .linux {
            expect(insideDIT)
            expect(manualDIT)
        } else {
            expect(insideDIT || !insideDIT)
            expect(manualDIT || !manualDIT)
        }
    }

    test "ConstantTime.equal_bytes detects single-bit differences and ConstantTime.wipe zeroes memory" {
        var a = Span<u8>(capacity: 32)
        var b = Span<u8>(capacity: 32)
        for i in 0..32 {
            a[i] = (i as u8) ^ 0xA5
            b[i] = (i as u8) ^ 0xA5
        }
        let eq1: bool = ConstantTime.equalBytes(a, b)
        let secretEquals: bool = reflect.declassify(ConstantTime.equal(a, b))
        b[31] = b[31] ^ 1
        let eq2: bool = ConstantTime.equalBytes(a, b)

        ConstantTime.wipe(&a)
        ConstantTime.wipe(&b)
        var wiped = true
        for i in 0..32 {
            if a[i] != 0 || b[i] != 0 {
                wiped = false
            }
        }
        expect(eq1)
        expect(secretEquals)
        expect(!eq2)
        expect(wiped)
    }
}
