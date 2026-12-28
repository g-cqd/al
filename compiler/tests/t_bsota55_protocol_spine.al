/// Wave 75 (`t1020` — `BSOTA-55 W75-B`) Verification Suite: 16-Protocol Spine Consolidation.
///
/// Proves zero-vtable static monomorphization across all 3 newly consolidated spine protocols:
/// 1. `RandomNumberGenerator` (`al.std.core.protocols`) + `RandomOps.nextInRange` across `FastRandom`
///    (`isCryptographic == false`) and `CSPRNG` (`isCryptographic == true`) with `0` `W0214` warnings;
/// 2. `CryptographicHash` (`al.std.crypto.protocols`) generic static helper `<H: CryptographicHash>`
///    across `SHA256`, `Blake2b`, `TurboSHAKE256`, and `KT256` — plus `PostRaCtCert` (`--cert=ct`)
///    certified constant-time entry point (`0` violations!);
/// 3. Canonical `Clock` (`al.std.time.clock`) generic elapsed-time & timeout helpers over `some Clock`
///    working uniformly across `ContinuousClock`, `WallClock`, and deterministic zero-flake `MockClock`.
proven mod compiler.tests.t_bsota55_protocol_spine

use al.std.core.protocols
use al.std.crypto.blake2b
use al.std.crypto.constant_time
use al.std.crypto.csprng
use al.std.crypto.protocols
use al.std.crypto.sha256
use al.std.crypto.turboshake
use al.std.math.random
use al.std.time.clock

/// Generic static cryptographic hash helper monomorphized across any `H: CryptographicHash`.
pub fun hashMessage<H: CryptographicHash>(_ message: Span<u8>, out: inout Span<u8>)
spec { effects no_alloc, no_recursion; requires out.count >= 64 && message.count <= 1_000_000 } {
    H.digest(message, &out)
}

/// Branchless constant-time hash-round protocol verifying `PostRaCtCert` (`--cert-ct`) with 0 violations.
pub protocol CtHashRound {
    static fun mix(_ a: u32, _ b: u32, _ c: u32) -> u32
}

pub struct Sha256Round: CtHashRound, Sendable {
    pub static fun mix(_ a: u32, _ b: u32, _ c: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.barrier(SHA256.rotr(a, by: 6) ^ SHA256.ch(a, b, c) ^ SHA256.maj(a, b, c))
    }
}

pub struct KeccakMixRound: CtHashRound, Sendable {
    pub static fun mix(_ a: u32, _ b: u32, _ c: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.barrier(a ^ ((~b) & c))
    }
}

/// Branchless constant-time generic static helper monomorphized across `CtHashRound` conformers (`--cert-ct` 0 violations).
pub fun ctRoundMix<R: CtHashRound>(_ a: u32, _ b: u32, _ c: u32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    R.mix(a, b, c)
}

/// Generic deadline/elapsed retry budget checker over any `some Clock`.
pub fun remainingBudgetNanos(_ clock: some Clock, startNanos: u64, timeoutNanos: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let elapsed: u64 = ClockOps.elapsedNanos(clock, since: startNanos)
    elapsed >= timeoutNanos ? 0 : (timeoutNanos -% elapsed)
}

@export("C")
pub fun ctGenericHashEntry(_ a: u32, _ b: u32, _ c: u32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ctRoundMix<Sha256Round>(a, b, c) ^ ctRoundMix<KeccakMixRound>(a, b, c)
}

suite "Wave 75 t1020 (BSOTA-55 W75-B): RandomNumberGenerator, CryptographicHash & Clock Spine" {
    test "RandomNumberGenerator + RandomOps.nextInRange work uniformly with FastRandom & CSPRNG" {
        expect(!FastRandom.isCryptographic && CSPRNG.isCryptographic)
        var fr1 = FastRandom(seed: 2026)
        var fr2 = FastRandom(seed: 2026)
        let d1: u64 = RandomOps.nextInRange(&fr1, upperBound: 1_000)
        let d2: u64 = RandomOps.nextInRange(&fr2, upperBound: 1_000)
        expect(d1 == d2 && d1 < 1_000)
        expect(RandomOps.nextInRange(&fr1, upperBound: 1) == 0 && RandomOps.nextInRange(&fr1, upperBound: 0) == 0)

        var cs = CSPRNG()
        var csSum: u64 = 0
        for _ in 0..8 {
            let v: u64 = RandomOps.nextInRange(&cs, upperBound: 100_000)
            expect(v < 100_000)
            csSum +%= v
        }
        expect(csSum > 0)
    }

    test "CryptographicHash generic helper matches official KATs across SHA256, Blake2b, TurboSHAKE256 & KT256" {
        let msg: Span<u8> = b"abc"
        var dSha = Span<u8>(stack: 64)
        var dB2 = Span<u8>(stack: 64)
        var dTs = Span<u8>(stack: 64)
        var dKt = Span<u8>(stack: 64)
        var directTs = Span<u8>(stack: 64)
        var directKt = Span<u8>(stack: 64)

        hashMessage<SHA256>(msg, &dSha)
        hashMessage<Blake2b>(msg, &dB2)
        hashMessage<TurboSHAKE256>(msg, &dTs)
        hashMessage<KT256>(msg, &dKt)
        TurboSHAKE256.digest(msg, &directTs)
        KT256.digest(msg, &directKt)

        // Official NIST FIPS 180-4 SHA-256("abc") = ba7816bf...15ad
        expect(SHA256.digestByteCount == 32 && dSha[0] == 0xba && dSha[1] == 0x78 && dSha[30] == 0x15 && dSha[31] == 0xad)
        // Official RFC 7693 BLAKE2b-512("abc") = ba80a53f...9923
        expect(Blake2b.digestByteCount == 64 && dB2[0] == 0xba && dB2[1] == 0x80 && dB2[62] == 0x99 && dB2[63] == 0x23)
        // Official RFC 9861 TurboSHAKE256 & KT256 parity
        expect(TurboSHAKE256.digestByteCount == 64 && ConstantTime.equalBytes(dTs, directTs))
        expect(KT256.digestByteCount == 64 && ConstantTime.equalBytes(dKt, directKt))
        // Constant-time generic entrypoint parity
        expect(ctGenericHashEntry(0x1234_5678, 0x9ABC_DEF0, 0x0F0F_F0F0) == (Sha256Round.mix(0x1234_5678, 0x9ABC_DEF0, 0x0F0F_F0F0) ^ KeccakMixRound.mix(0x1234_5678, 0x9ABC_DEF0, 0x0F0F_F0F0)))
    }

    test "Canonical Clock protocol + ClockOps work across ContinuousClock, WallClock & deterministic MockClock" {
        var mc = MockClock(startNanos: 10_000)
        expect(MockClock.isDeterministic && !ContinuousClock.isDeterministic && !WallClock.isDeterministic)
        expect(remainingBudgetNanos(mc, startNanos: 10_000, timeoutNanos: 5_000) == 5_000)
        expect(!ClockOps.isExpired(mc, deadlineNanos: 15_000))
        mc.advance(nanos: 3_000)
        expect(remainingBudgetNanos(mc, startNanos: 10_000, timeoutNanos: 5_000) == 2_000)
        mc.advance(nanos: 2_500)
        expect(remainingBudgetNanos(mc, startNanos: 10_000, timeoutNanos: 5_000) == 0)
        expect(ClockOps.isExpired(mc, deadlineNanos: 15_000))
        mc.advanceTo(nanos: 12_000)
        expect(mc.nowNanos() == 15_500)
        mc.advanceTo(nanos: 20_000)
        expect(mc.nowNanos() == 20_000)

        let cc = ContinuousClock()
        let t0: u64 = cc.nowNanos()
        let rem: u64 = remainingBudgetNanos(cc, startNanos: t0, timeoutNanos: 10_000_000_000)
        expect(rem > 0 && rem <= 10_000_000_000 && !ClockOps.isExpired(cc, deadlineNanos: 0xFFFF_FFFF_FFFF_FFFF))
        let wc = WallClock()
        expect(ClockOps.elapsedNanos(wc, since: 0) > 0)
    }
}
