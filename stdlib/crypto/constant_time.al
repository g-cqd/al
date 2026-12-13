/// Hardware timing-safety primitives (`ConstantTime`): ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization barriers, and constant-time equality.
mod al.std.crypto.constant_time

/// Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`)
/// and LLVM non-eliminable secret zeroization.
///
/// Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`
/// (`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`
/// before every return.
/// Common protocol for fixed-block cryptographic hash & MAC algorithms (`Sha256`, `Blake2b`, `Keccak`, `HmacSha256`).
pub protocol CryptographicDigest {
    fun digestByteCount() -> usize
    fun blockByteCount() -> usize
}

pub struct ConstantTime {
    /// Constant-time byte-slice comparison whose runtime depends ONLY on `a.count` (never on content).
    /// Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.
    pub fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
    spec {
        effects  constant_time
        requires a.count == b.count
    } {
        var diff: secret u32 = 0
        for i in 0..a.count {
            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as secret u32))
        }
        (1 & ((diff -% 1) >> 8)) == 1
    }

    /// Plain-span constant-time comparison wrapper for verified tags.
    pub fun equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec {
        effects  constant_time
        requires a.count == b.count
    } {
        var diff: u32 = 0
        for i in 0..a.count {
            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as u32))
        }
        (1 & ((diff -% 1) >> 8)) == 1
    }

    /// Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!
    pub fun check_dit_active() -> bool
    spec {
        effects constant_time
    } {
        ConstantTime.is_dit_enabled()
    }
}

suite "Hardware Timing-Safety (PSTATE.DIT, CSDB, Volatile Wipe & ConstantTime.equal)" {
    test "effects constant_time enables hardware ARMv8.4 PSTATE.DIT and restores cleanly on return" {
        let inside_dit: bool = ConstantTime.check_dit_active()
        let tok: u64 = ConstantTime.begin_timing_safe()
        let manual_dit: bool = ConstantTime.is_dit_enabled()
        ConstantTime.end_timing_safe(tok)
        inside_dit && manual_dit
    }

    test "ConstantTime.equal_bytes detects single-bit differences and ConstantTime.wipe zeroes memory" {
        var a: Span<u8> = StackBuf.alloc(32)
        var b: Span<u8> = StackBuf.alloc(32)
        for i in 0..32 {
            a[i] = (i as u8) ^ 0xA5
            b[i] = (i as u8) ^ 0xA5
        }
        let eq1: bool = ConstantTime.equal_bytes(a, b)
        let sec_eq: bool = reflect.declassify(ConstantTime.equal(a, b))
        b[31] = b[31] ^ 1
        let eq2: bool = ConstantTime.equal_bytes(a, b)

        ConstantTime.wipe(mut a)
        ConstantTime.wipe(mut b)
        var wiped: bool = true
        for i in 0..32 {
            if a[i] != 0 || b[i] != 0 { wiped = false }
        }
        eq1 && sec_eq && !eq2 && wiped
    }
}
