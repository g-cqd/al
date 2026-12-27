/// QROM-Proven `XWing` Hybrid Post-Quantum KEM (`ML-KEM-1024` + `X25519` + `SHA3-256`, `proven`, zero heap).
///
/// Implements the IRTF `draft-connolly-cfrg-xwing-kem` / Barbosa et al. (`ePrint 2024/039`) combiner order
/// `SHA3-256(ss_M || ss_X || ct_X || pk_X || label)` at NIST PQ Level 5 (`ML-KEM-1024` + `X25519`) using
/// domain label `"XWing-1024-v1"` (explicitly separated from the IRTF `ML-KEM-768` label `0x5c2e2f2f5e5c` `\./^/`).
/// Enforces FIPS 203 §7.2/§7.3 key checks, RFC 7748 §6.1 all-zero X25519 low-order point rejection,
/// direct-to-output keygen/encaps (eliminating 6.3 KB of stack copies), and DMP-safe decapsulation.
///
/// ```al
/// expect(XWing.publicKeyBytes == 1600 && XWing.secretKeyBytes == 3232 && XWing.ciphertextBytes == 1600)
/// ```
proven mod al.std.crypto.xwing

use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.ml_kem
use al.std.crypto.protocols
use al.std.crypto.x25519

/// Hybrid Post-Quantum Key Encapsulation Mechanism (`ML-KEM-1024` + `X25519` + `SHA3-256`) conforming to `KeyEncapsulation`.
pub struct XWing: KeyEncapsulation, Sendable {
    /// Encoded hybrid public key size (`1,568` ML-KEM-1024 pk + `32` X25519 pk = `1,600` bytes).
    pub static var publicKeyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 1600 } { 1600 }
    /// Encoded hybrid secret key size (`3,168` ML-KEM-1024 sk + `32` X25519 sk + `32` X25519 pk = `3,232` bytes).
    pub static var secretKeyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 3232 } { 3232 }
    /// Encoded hybrid ciphertext size (`1,568` ML-KEM-1024 ct + `32` X25519 ephemeral pk = `1,600` bytes).
    pub static var ciphertextBytes: usize spec { effects no_alloc, no_recursion; ensures result == 1600 } { 1600 }
    /// Combined shared secret size (`32` bytes).
    pub static var sharedSecretBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }

    /// Exact X-Wing combiner order: `SHA3-256(ss_M || ss_X || ct_X || pk_X || "XWing-1024-v1")`.
    private static fun combine(
        _ ssM: Span<u8>, _ ssX: Span<u8>, _ ctX: Span<u8>, _ pkX: Span<u8>, out32: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires ssM.count >= 32 && ssX.count >= 32 && ctX.count >= 32 && pkX.count >= 32 && out32.count >= 32
    } {
        let label: Span<u8> = b"XWing-1024-v1"
        var buf = Span<u8>(stack: 141)
        for i in 0..32 {
            buf[i] = ssM[i]
            buf[32 + i] = ssX[i]
            buf[64 + i] = ctX[i]
            buf[96 + i] = pkX[i]
        }
        for i in 0..13 { buf[128 + i] = label[i] }
        Keccak.digest256(buf, len: 141, &out32)
        ConstantTime.wipe(&buf)
    }

    /// `KeyEncapsulation.keyGen`: expands `seed` (`>= 32` B) via `SHAKE256` directly into `pkOut`/`skOut` (zero 4.7 KB copy).
    pub static fun keyGen(_ seed: Span<u8>, pkOut: inout Span<u8>, skOut: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires seed.count >= 32 && seed.count <= 1_000_000 && pkOut.count >= 1600 && skOut.count >= 3232
    } {
        ConstantTime.specBarrier()
        var expanded = Span<u8>(stack: 96)
        Keccak.shake256(seed, len: seed.count, &expanded, outputLength: 96)
        MLKEM1024.keyGen(expanded[0..64], &pkOut, &skOut)
        var pkX = Span<u8>(stack: 32)
        let _ok: bool = X25519.publicKey(expanded[64..96], &pkX)
        for i in 0..32 {
            pkOut[1568 + i] = pkX[i]
            skOut[3168 + i] = expanded[64 + i]
            skOut[3200 + i] = pkX[i]
        }
        ConstantTime.wipe(&expanded)
    }

    /// Checked hybrid encapsulation: enforces FIPS 203 §7.2 `ek` check AND RFC 7748 §6.1 non-zero X25519 check.
    /// Returns `false` and wipes `ctOut`/`ssOut` if `pk` is malformed or has a low-order X25519 public key.
    pub static fun encapsulateChecked(_ pk: Span<u8>, _ rand: Span<u8>, ctOut: inout Span<u8>, ssOut: inout Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires pk.count >= 1600 && rand.count >= 32 && rand.count <= 1_000_000
        requires ctOut.count >= 1600 && ssOut.count >= 32
    } {
        ConstantTime.specBarrier()
        var coins = Span<u8>(stack: 64)
        if rand.count >= 64 {
            for i in 0..64 { coins[i] = rand[i] }
        } else {
            Keccak.shake256(rand, len: rand.count, &coins, outputLength: 64)
        }
        var ssM = Span<u8>(stack: 32)
        let okM: bool = MLKEM1024.encapsulateChecked(pk[0..1568], coins[0..32], &ctOut, &ssM)
        var ctX = Span<u8>(stack: 32)
        var ssX = Span<u8>(stack: 32)
        let ok1: bool = X25519.publicKey(coins[32..64], &ctX)
        let ok2: bool = X25519.scalarMult(coins[32..64], pk[1568..1600], &ssX)
        let ok: bool = okM && ok1 && ok2
        if !ok {
            ConstantTime.wipe(&ctOut)
            ConstantTime.wipe(&ssOut)
        } else {
            for i in 0..32 { ctOut[1568 + i] = ctX[i] }
            XWing.combine(ssM, ssX, ctX, pk[1568..1600], &ssOut)
        }
        ConstantTime.wipe(&coins)
        ConstantTime.wipe(&ssM)
        ConstantTime.wipe(&ssX)
        ok
    }

    /// `KeyEncapsulation.encapsulate`: encapsulates a hybrid shared secret (wipes outputs on invalid `pk` or low-order X25519).
    pub static fun encapsulate(_ pk: Span<u8>, _ rand: Span<u8>, ctOut: inout Span<u8>, ssOut: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires pk.count >= 1600 && rand.count >= 32 && rand.count <= 1_000_000
        requires ctOut.count >= 1600 && ssOut.count >= 32
    } {
        let _ok: bool = XWing.encapsulateChecked(pk, rand, &ctOut, &ssOut)
    }

    /// Checked hybrid decapsulation: enforces FIPS 203 §7.3 `dk` check AND RFC 7748 §6.1 all-zero X25519 rejection.
    /// Returns `false` and wipes `ssOut` if `sk` is malformed or `ct_X` is a low-order X25519 point.
    pub static fun decapsulateChecked(_ sk: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires sk.count >= 3232 && ct.count >= 1600 && ssOut.count >= 32
    } {
        ConstantTime.specBarrier()
        var ssM = Span<u8>(stack: 32)
        let okM: bool = MLKEM1024.decapsulateChecked(sk[0..3168], ct[0..1568], &ssM)
        var ssX = Span<u8>(stack: 32)
        let okX: bool = X25519.scalarMult(sk[3168..3200], ct[1568..1600], &ssX)
        let ok: bool = okM && okX
        if !ok {
            ConstantTime.wipe(&ssOut)
        } else {
            XWing.combine(ssM, ssX, ct[1568..1600], sk[3200..3232], &ssOut)
        }
        ConstantTime.wipe(&ssM)
        ConstantTime.wipe(&ssX)
        ok
    }

    /// DMP-safe hybrid decapsulation taking `X25519` secret scalar directly in `DmpSecretSlot` tagged-half slots (`skXSlots8`).
    pub static fun decapsulateDmp(
        _ skMlKem: Span<u8>, _ skXSlots8: Span<u64>, _ pkX32: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires skMlKem.count >= 3168 && skXSlots8.count >= 8 && pkX32.count >= 32
        requires ct.count >= 1600 && ssOut.count >= 32
    } {
        ConstantTime.specBarrier()
        var ssM = Span<u8>(stack: 32)
        let okM: bool = MLKEM1024.decapsulateChecked(skMlKem[0..3168], ct[0..1568], &ssM)
        var ssX = Span<u8>(stack: 32)
        let okX: bool = X25519.scalarMultDmp(skXSlots8, ct[1568..1600], &ssX)
        let ok: bool = okM && okX
        if !ok {
            ConstantTime.wipe(&ssOut)
        } else {
            XWing.combine(ssM, ssX, ct[1568..1600], pkX32[0..32], &ssOut)
        }
        ConstantTime.wipe(&ssM)
        ConstantTime.wipe(&ssX)
        ok
    }

    /// `KeyEncapsulation.decapsulate`: decapsulates `ct` (`1,600` B) under `sk` (`3,232` B) with CT implicit rejection & low-order check.
    pub static fun decapsulate(_ sk: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires sk.count >= 3232 && ct.count >= 1600 && ssOut.count >= 32
    } {
        let _ok: bool = XWing.decapsulateChecked(sk, ct, &ssOut)
    }
}

suite "QROM-Proven XWing Hybrid KEM (ML-KEM-1024 + X25519 + SHA3-256)" {
    test "XWing roundtrip, tamper rejection, and RFC 7748 all-zero X25519 low-order rejection" {
        var seed = Span<u8>(stack: 32)
        var rand = Span<u8>(stack: 64)
        for i in 0..32 { seed[i] = (i *% 23 +% 5) as u8 }
        for i in 0..64 { rand[i] = (i *% 19 +% 11) as u8 }
        var pk = Span<u8>(stack: 1600)
        var sk = Span<u8>(stack: 3232)
        var ct = Span<u8>(stack: 1600)
        var ssEnc = Span<u8>(stack: 32)
        var ssDec = Span<u8>(stack: 32)
        var ssTamperM = Span<u8>(stack: 32)
        var ssTamperX = Span<u8>(stack: 32)
        XWing.keyGen(seed, &pk, &sk)
        expect(XWing.encapsulateChecked(pk, rand, &ct, &ssEnc))
        expect(XWing.decapsulateChecked(sk, ct, &ssDec) && ConstantTime.equalBytes(ssEnc, ssDec))

        ct[100] = ct[100] ^ 0x40
        expect(XWing.decapsulateChecked(sk, ct, &ssTamperM) && !ConstantTime.equalBytes(ssEnc, ssTamperM))
        ct[100] = ct[100] ^ 0x40

        ct[1580] = ct[1580] ^ 0x04
        expect(XWing.decapsulateChecked(sk, ct, &ssTamperX) && !ConstantTime.equalBytes(ssEnc, ssTamperX))
        ct[1580] = ct[1580] ^ 0x04

        // All-zero low-order X25519 ephemeral point MUST be rejected!
        for i in 0..32 { ct[1568 + i] = 0 }
        expect(!XWing.decapsulateChecked(sk, ct, &ssTamperX) && ssTamperX[0] == 0)
    }
}
