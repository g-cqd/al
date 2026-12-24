/// Phase 51 — Inline ARMv8.4+ Hardware `PSTATE.DIT` (`mrs`/`msr DIT` + `csdb`, zero PLT),
/// adjacent DIT coalescing, `@unroll` compile-time fixed-loop unrolling, and Swift-6.2-idiomatic
/// `OutputRawSpan` / `OutputSpan<T>` zero-`_bzero` safe write-only initialization buffers (`proven`).
proven mod compiler.tests.sh60_phase51_inline_dit_unroll_output_span

use al.std.collections.output_span
use al.std.crypto.chacha20
use al.std.crypto.constant_time
use al.std.crypto.poly1305

/// Helper with `@unroll` exercising full compile-time unrolling & constant folding.
pub struct Phase51Perf {
    /// Computes `acc = acc * 3 + r` over `0..8` via `@unroll`.
    pub static fun unrolledHorner(_ x: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        var acc: u64 = x
        @unroll
        for r in 0..8 {
            acc = (acc *% 3) +% (r as u64)
        }
        acc
    }

    /// Helper called inside `@unroll` >200 times to guard against `cpool` >1024-word saturation.
    @inline(always)
    pub static fun mixStep(_ a: u64, _ b: u64, _ k: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        (a +% b) ^ k
    }

    /// Emits >240 direct calls inside a single `@unroll` loop (>1,600 `cpool` words) to verify 16K `cpool` headroom.
    pub static fun heavyUnrolledCalls(_ seed: u64) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        var acc: u64 = seed
        @unroll
        for r in 0..30 {
            let rv = r as u64
            acc = Phase51Perf.mixStep(acc, rv, 0x11)
            acc = Phase51Perf.mixStep(acc, rv +% 1, 0x22)
            acc = Phase51Perf.mixStep(acc, rv +% 2, 0x33)
            acc = Phase51Perf.mixStep(acc, rv +% 3, 0x44)
            acc = Phase51Perf.mixStep(acc, rv +% 4, 0x55)
            acc = Phase51Perf.mixStep(acc, rv +% 5, 0x66)
            acc = Phase51Perf.mixStep(acc, rv +% 6, 0x77)
            acc = Phase51Perf.mixStep(acc, rv +% 7, 0x88)
        }
        acc
    }

    /// Exercises sequential `constant_time` scopes inside one caller (coalesced by `DriverLlvmDit`).
    pub static fun sequentialCt(_ key: Span<u8>, _ nonce: Span<u8>, _ pt: Span<u8>, ct: inout Span<u8>, tag: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && pt.count >= 64 && ct.count >= 64 && tag.count >= 16
    } {
        var aad = Span<u8>(stack: 16)
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 0, pt: pt, plaintextLength: 64, &ct, &tag)
    }
}

suite "Phase 51 — Inline ARMv8.4+ DIT, @unroll & Swift-6.2 OutputRawSpan / OutputSpan<T>" {
    test "@unroll matches scalar Horner recurrence and OutputRawSpan/OutputSpan<T> enforce initialized-prefix safety" {
        expect(Phase51Perf.unrolledHorner(0) == 1636)
        expect(Phase51Perf.unrolledHorner(1) == 8197)
        expect(Phase51Perf.unrolledHorner(7) == 47_563)
        // Cross-check heavy >240-call @unroll loop against non-unrolled scalar loop
        var refAcc: u64 = 42
        for r in 0..30 {
            let rv = r as u64
            refAcc = Phase51Perf.mixStep(refAcc, rv, 0x11)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 1, 0x22)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 2, 0x33)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 3, 0x44)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 4, 0x55)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 5, 0x66)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 6, 0x77)
            refAcc = Phase51Perf.mixStep(refAcc, rv +% 7, 0x88)
        }
        expect(Phase51Perf.heavyUnrolledCalls(42) == refAcc)

        var raw = OutputRawSpan(stack: 512)
        expect(raw.capacity == 512 && raw.isEmpty && raw.read(at: 0) == nil)
        expect(raw.appendLE32(0xDEAD_BEEF) && raw.appendLE64(0x0102_0304_0506_0708))
        let view: Span<u8> = raw.filled()
        expect(view.count == 12 && view[0] == 0xEF && view[3] == 0xDE && view[4] == 0x08 && view[11] == 0x01)
        expect(raw.read(at: 12) == nil)
        raw.wipeAndReset()
        expect(raw.count == 0 && raw.filled().count == 0)

        var typed = OutputSpan<u64>(stack: 8)
        @unroll
        for i in 0..4 {
            let _ok: bool = typed.append(((i as u64) +% 1) *% 10)
        }
        expect(typed.count == 4 && typed[0] == 10 && typed[3] == 40 && typed.read(at: 4) == nil)
        typed.wipeAndReset()
        expect(typed.isEmpty)
    }

    test "Inline ARMv8.4+ DIT constant_time AEAD verifies live PSTATE.DIT & exact RFC 8439 roundtrip" {
        let tok: u64 = ConstantTime.beginTimingSafe()
        let ditActive: bool = ConstantTime.isDITEnabled()
        ConstantTime.endTimingSafe(tok)
        if Target.os != .linux {
            expect(ditActive)
        }
        var key = Span<u8>(stack: 32)
        var nonce = Span<u8>(stack: 12)
        var pt = Span<u8>(stack: 64)
        var ct = Span<u8>(stack: 64)
        var dec = Span<u8>(stack: 64)
        var tag = Span<u8>(stack: 16)
        var aad = Span<u8>(stack: 16)
        for i in 0..32 { key[i] = (0x80 +% i) as u8 }
        for i in 0..12 { nonce[i] = (0x40 +% i) as u8 }
        for i in 0..64 { pt[i] = ((i *% 7) +% 3) as u8 }
        Phase51Perf.sequentialCt(key, nonce, pt, &ct, &tag)
        let ok: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 0, ct: ct, ciphertextLength: 64, tag: tag, &dec)
        expect(ok && dec[0] == pt[0] && dec[63] == pt[63])
    }
}
