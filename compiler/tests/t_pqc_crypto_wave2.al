/// Wave 58 (`t888`): Canonical Post-Quantum Cryptography Wave 2 Integration & Security Gate
/// (`MLKEM1024` FIPS 203, `XWing` Hybrid KEM, `SLHDSA128s` FIPS 205, GoFetch `DmpSecretSlot` wiring & `std/crypto/mod.al`).
sealed mod compiler.tests.t_pqc_crypto_wave2

use al.std.crypto.constant_time
use al.std.crypto.dmp_slot
use al.std.crypto.ed25519
use al.std.crypto.ml_dsa
use al.std.crypto.ml_kem
use al.std.crypto.protocols
use al.std.crypto.slh_dsa
use al.std.crypto.x25519
use al.std.crypto.xwing

test "Wave2-1: FIPS 203 MLKEM1024 roundtrip, deterministic CT implicit rejection & keypair separation" {
    expect(MLKEM1024.publicKeyBytes == 1568 && MLKEM1024.secretKeyBytes == 3168)
    expect(MLKEM1024.ciphertextBytes == 1568 && MLKEM1024.sharedSecretBytes == 32)
    var seed = Span<u8>(stack: 64)
    var rand = Span<u8>(stack: 32)
    for i in 0..64 { seed[i] = (i *% 29 +% 7) as u8 }
    for i in 0..32 { rand[i] = (i *% 41 +% 3) as u8 }
    var pk = Span<u8>(stack: 1568)
    var sk = Span<u8>(stack: 3168)
    var ct = Span<u8>(stack: 1568)
    var ssEnc = Span<u8>(stack: 32)
    var ssDec = Span<u8>(stack: 32)
    var ssRej1 = Span<u8>(stack: 32)
    var ssRej2 = Span<u8>(stack: 32)
    MLKEM1024.keyGen(seed, &pk, &sk)
    MLKEM1024.encapsulate(pk, rand, &ct, &ssEnc)
    MLKEM1024.decapsulate(sk, ct, &ssDec)
    expect(ConstantTime.equalBytes(ssEnc, ssDec))

    // 1-bit ciphertext flip -> deterministic implicit rejection != valid shared secret
    ct[0] = ct[0] ^ 0x01
    MLKEM1024.decapsulate(sk, ct, &ssRej1)
    MLKEM1024.decapsulate(sk, ct, &ssRej2)
    expect(!ConstantTime.equalBytes(ssEnc, ssRej1))
    expect(ConstantTime.equalBytes(ssRej1, ssRej2))

    // Distinct ciphertext flip yields distinct implicit rejection secret
    ct[1567] = ct[1567] ^ 0x80
    var ssRej3 = Span<u8>(stack: 32)
    MLKEM1024.decapsulate(sk, ct, &ssRej3)
    expect(!ConstantTime.equalBytes(ssRej1, ssRej3))
}

test "Wave2-2: QROM-proven XWing hybrid KEM (ML-KEM-1024 + X25519) roundtrip & dual-component tamper rejection" {
    expect(XWing.publicKeyBytes == 1600 && XWing.secretKeyBytes == 3232)
    expect(XWing.ciphertextBytes == 1600 && XWing.sharedSecretBytes == 32)
    var seed = Span<u8>(stack: 32)
    var rand = Span<u8>(stack: 64)
    for i in 0..32 { seed[i] = (i *% 17 +% 0x42) as u8 }
    for i in 0..64 { rand[i] = (i *% 37 +% 0x19) as u8 }
    var pk = Span<u8>(stack: 1600)
    var sk = Span<u8>(stack: 3232)
    var ct = Span<u8>(stack: 1600)
    var ssEnc = Span<u8>(stack: 32)
    var ssDec = Span<u8>(stack: 32)
    var ssBadM = Span<u8>(stack: 32)
    var ssBadX = Span<u8>(stack: 32)
    XWing.keyGen(seed, &pk, &sk)
    XWing.encapsulate(pk, rand, &ct, &ssEnc)
    XWing.decapsulate(sk, ct, &ssDec)
    expect(ConstantTime.equalBytes(ssEnc, ssDec))

    // Tamper ML-KEM component -> different combined secret
    ct[512] = ct[512] ^ 0x10
    XWing.decapsulate(sk, ct, &ssBadM)
    expect(!ConstantTime.equalBytes(ssEnc, ssBadM))
    ct[512] = ct[512] ^ 0x10

    // Tamper X25519 component -> different combined secret
    ct[1575] = ct[1575] ^ 0x08
    XWing.decapsulate(sk, ct, &ssBadX)
    expect(!ConstantTime.equalBytes(ssEnc, ssBadX))
}

test "Wave2-3: FIPS 205 SLHDSA128s hash-only stateless signature roundtrip & 1-bit tamper rejection" {
    expect(SLHDSA128s.publicKeyBytes == 32 && SLHDSA128s.secretKeyBytes == 64 && SLHDSA128s.signatureBytes == 7856)
    var seed = Span<u8>(stack: 48)
    for i in 0..48 { seed[i] = (i *% 53 +% 0x0B) as u8 }
    var pk = Span<u8>(stack: 32)
    var sk = Span<u8>(stack: 64)
    var sig = Span<u8>(stack: 7856)
    SLHDSA128s.keyGen(seed, &pk, &sk)
    let msg: Span<u8> = b"aemi-pqc-wave2-slh-dsa-root-bundle"
    let n: usize = SLHDSA128s.sign(sk, msg, &sig)
    expect(n == 7856 && SLHDSA128s.verify(pk, msg, sig))

    // 1-bit tampered message rejected
    expect(!SLHDSA128s.verify(pk, b"aemi-pqc-wave2-slh-dsa-root-bundlE", sig))

    // 1-bit tampered FORS signature rejected
    sig[100] = sig[100] ^ 0x02
    expect(!SLHDSA128s.verify(pk, msg, sig))
    sig[100] = sig[100] ^ 0x02

    // 1-bit tampered hypertree WOTS+/auth path rejected
    sig[5000] = sig[5000] ^ 0x04
    expect(!SLHDSA128s.verify(pk, msg, sig))
}

test "Wave2-4: Apple Silicon GoFetch DmpSecretSlot wiring across X25519, Ed25519 & MLDSA" {
    // Use adversarial canonical EL0 pointer-like byte patterns in secret keys/seeds
    let secret32: Span<u8> = [
        0x20, 0x40, 0xD8, 0x6F, 0x01, 0x00, 0x00, 0x00,
        0x00, 0x8F, 0xA1, 0x03, 0x00, 0x60, 0x00, 0x00,
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x00, 0x00,
        0xAA, 0xBB, 0xCC, 0xDD, 0x01, 0x00, 0x00, 0x00
    ]

    // X25519 DMP wiring
    var xSlots = Span<u64>(stack: 8)
    X25519.storeSecretKeyDmp(secret32, &xSlots)
    expect(DmpSecretSlot.isCanonicalVaFree(xSlots, wordCount: 8))
    var base = Span<u8>(stack: 32)
    for i in 0..32 { base[i] = 0 }
    base[0] = 9
    var xRaw = Span<u8>(stack: 32)
    var xDmp = Span<u8>(stack: 32)
    expect(X25519.scalarMult(secret32, base, &xRaw) && X25519.scalarMultDmp(xSlots, base, &xDmp))
    expect(ConstantTime.equalBytes(xRaw, xDmp))
    DmpSecretSlot.wipe(&xSlots)

    // Ed25519 DMP wiring
    var edSlots = Span<u64>(stack: 8)
    Ed25519.storeSeedDmp(secret32, &edSlots)
    expect(DmpSecretSlot.isCanonicalVaFree(edSlots, wordCount: 8))
    var sigRaw = Span<u8>(stack: 64)
    var sigDmp = Span<u8>(stack: 64)
    Ed25519.sign(secret32, b"dmp-ed25519", len: 11, &sigRaw)
    Ed25519.signDmp(edSlots, b"dmp-ed25519", len: 11, &sigDmp)
    expect(ConstantTime.equalBytes(sigRaw, sigDmp))
    DmpSecretSlot.wipe(&edSlots)

    // ML-DSA-44 DMP wiring
    var dsaSlots = Span<u64>(stack: 8)
    MLDSA.storeSeedDmp(secret32, &dsaSlots)
    expect(DmpSecretSlot.isCanonicalVaFree(dsaSlots, wordCount: 8))
    var pkRaw = Span<u8>(stack: 1312)
    var skRaw = Span<u8>(stack: 2560)
    var pkDmp = Span<u8>(stack: 1312)
    var skDmp = Span<u8>(stack: 2560)
    MLDSA.keyGen(level: 44, secret32, &pkRaw, &skRaw)
    MLDSA.keyGenDmp(level: 44, dsaSlots, &pkDmp, &skDmp)
    expect(ConstantTime.equalBytes(pkRaw, pkDmp) && ConstantTime.equalBytes(skRaw, skDmp))
    DmpSecretSlot.wipe(&dsaSlots)
}
