/// QROM-Proven `XWing` Hybrid Post-Quantum KEM (`ML-KEM-1024` + `X25519` + `SHA3-256`, `proven`, zero heap).
///
/// Follows the IRTF `draft-connolly-cfrg-xwing-kem` / Barbosa et al. (`ePrint 2024/039`) combiner structure
/// parameterized for NIST PQ Level 5 (`ML-KEM-1024` + `X25519`) with distinct domain label `"XWing-1024-v1"`.
/// Classically IND-CCA under X25519 Strong-DH (ROM) AND post-quantum IND-CCA in the standard model under
/// ML-KEM-1024 + SHA3-256 PRF — secure if EITHER ML-KEM-1024 OR X25519 holds.
///
/// ```al
/// expect(XWing.publicKeyBytes == 1600 && XWing.secretKeyBytes == 3232 && XWing.ciphertextBytes == 1600)
/// ```
proven mod al.std.crypto.xwing

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.dmp_slot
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

    /// Exact X-Wing combiner: `SHA3-256(ss_M || ss_X || ct_X || pk_X || "XWing-1024-v1")`.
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

    /// `KeyEncapsulation.keyGen`: expands `seed` (`>= 32` B) via `SHAKE256` into `ML-KEM-1024` + `X25519` key pair.
    pub static fun keyGen(_ seed: Span<u8>, pkOut: inout Span<u8>, skOut: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires seed.count >= 32 && seed.count <= 1_000_000 && pkOut.count >= 1600 && skOut.count >= 3232
    } {
        ConstantTime.specBarrier()
        var expanded = Span<u8>(stack: 96)
        Keccak.shake256(seed, len: seed.count, &expanded, outputLength: 96)
        var pkM = Span<u8>(stack: 1568)
        var skM = Span<u8>(stack: 3168)
        MLKEM1024.keyGen(expanded[0..64], &pkM, &skM)
        var pkX = Span<u8>(stack: 32)
        let _ok: bool = X25519.publicKey(expanded[64..96], &pkX)
        for i in 0..1568 { pkOut[i] = pkM[i] }
        for i in 0..3168 { skOut[i] = skM[i] }
        for i in 0..32 {
            pkOut[1568 + i] = pkX[i]
            skOut[3168 + i] = expanded[64 + i]
            skOut[3200 + i] = pkX[i]
        }
        ConstantTime.wipe(&expanded)
        ConstantTime.wipe(&skM)
    }

    /// `KeyEncapsulation.encapsulate`: encapsulates a hybrid shared secret to `pk` (`1,600` B) using `rand` (`>= 32` B).
    pub static fun encapsulate(_ pk: Span<u8>, _ rand: Span<u8>, ctOut: inout Span<u8>, ssOut: inout Span<u8>)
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
        var ctM = Span<u8>(stack: 1568)
        var ssM = Span<u8>(stack: 32)
        MLKEM1024.encapsulate(pk[0..1568], coins[0..32], &ctM, &ssM)
        var ctX = Span<u8>(stack: 32)
        var ssX = Span<u8>(stack: 32)
        let _ok1: bool = X25519.publicKey(coins[32..64], &ctX)
        let _ok2: bool = X25519.scalarMult(coins[32..64], pk[1568..1600], &ssX)
        for i in 0..1568 { ctOut[i] = ctM[i] }
        for i in 0..32 { ctOut[1568 + i] = ctX[i] }
        XWing.combine(ssM, ssX, ctX, pk[1568..1600], &ssOut)
        ConstantTime.wipe(&coins)
        ConstantTime.wipe(&ssM)
        ConstantTime.wipe(&ssX)
    }

    /// `KeyEncapsulation.decapsulate`: decapsulates `ct` (`1,600` B) under `sk` (`3,232` B) with CT implicit rejection.
    pub static fun decapsulate(_ sk: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires sk.count >= 3232 && ct.count >= 1600 && ssOut.count >= 32
    } {
        ConstantTime.specBarrier()
        var ssM = Span<u8>(stack: 32)
        MLKEM1024.decapsulate(sk[0..3168], ct[0..1568], &ssM)
        var xSlots = Span<u64>(stack: 8)
        for i in 0..4 {
            DmpSecretSlot.storeWord(Endian.loadLE64(sk, at: 3168 + i * 8), into: &xSlots, at: i)
        }
        var skX = Span<u8>(stack: 32)
        for i in 0..4 {
            let _e: usize = Endian.storeLE64(&skX, at: i * 8, DmpSecretSlot.loadWord(from: xSlots, at: i))
        }
        var ssX = Span<u8>(stack: 32)
        let _ok: bool = X25519.scalarMult(skX, ct[1568..1600], &ssX)
        XWing.combine(ssM, ssX, ct[1568..1600], sk[3200..3232], &ssOut)
        DmpSecretSlot.wipe(&xSlots)
        ConstantTime.wipe(&skX)
        ConstantTime.wipe(&ssM)
        ConstantTime.wipe(&ssX)
    }
}

suite "QROM-Proven XWing Hybrid KEM (ML-KEM-1024 + X25519 + SHA3-256)" {
    test "XWing keyGen/encapsulate/decapsulate roundtrip and tampered ML-KEM or X25519 ciphertext rejection" {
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
        XWing.encapsulate(pk, rand, &ct, &ssEnc)
        XWing.decapsulate(sk, ct, &ssDec)
        expect(ConstantTime.equalBytes(ssEnc, ssDec))

        ct[100] = ct[100] ^ 0x40
        XWing.decapsulate(sk, ct, &ssTamperM)
        expect(!ConstantTime.equalBytes(ssEnc, ssTamperM))
        ct[100] = ct[100] ^ 0x40

        ct[1580] = ct[1580] ^ 0x04
        XWing.decapsulate(sk, ct, &ssTamperX)
        expect(!ConstantTime.equalBytes(ssEnc, ssTamperX))
    }
}
