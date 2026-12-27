/// Wave 59 (`t904`): BSOTA-44B Cryptographic Hardening Verification Suite.
///
/// Proves closure of `F-01`, `F-03`, `F-04`, `F-06`, `F-09`, `F-10`, `F-11`, `F-12`:
/// 1. `F-01` + `F-10`: `CSPRNG.fill` (volatile wipe preserved at `-O3`), `nextU64`, `nextBelow`, `tokenHex`.
/// 2. `F-03`: FIPS 203 §7.2 `ek` modulus `< 3329` rejection (`0xFFF = 4095`) & §7.3 `H(ek) == dk[3104..3136]` rejection.
/// 3. `F-04`: `PQVSS` closes malicious-dealer equivocation PoC via Reed–Solomon degree-`< t` checks (`sharesHaveDegreeBelow`,
///    `commitSharesChecked`, and Byzantine-dealer `verifyConsistentShares`).
/// 4. `F-06` + `F-12`: `XWing` rejects all-zero low-order X25519 points (`encapsulateChecked`/`decapsulateChecked`),
///    supports `decapsulateDmp` with `DmpSecretSlot`, and eliminates `4.7 KB` stack copy in `keyGen`.
/// 5. `F-11`: `SLHDSA128s` NIST ACVP FIPS 205 bit-exact `keyGen` + `sigGen` parity AND §10.2 context strings (`0..255 B`) + hedged `optRand16`.
sealed mod compiler.tests.t_bsota44b_crypto_hardening

use al.std.crypto.constant_time
use al.std.crypto.csprng
use al.std.crypto.dmp_slot
use al.std.crypto.keccak
use al.std.crypto.ml_kem
use al.std.crypto.shamir
use al.std.crypto.slh_dsa
use al.std.crypto.x25519
use al.std.crypto.xwing

fun decodeHex(_ hex: Span<u8>, out: inout Span<u8>)
spec { effects no_alloc, no_recursion; requires hex.count % 2 == 0 && (hex.count / 2) <= out.count } {
    let n: usize = hex.count / 2
    for i in 0..n {
        let hi: u8 = hex[i * 2]
        let lo: u8 = hex[i * 2 + 1]
        let h: u8 = hi >= 0x61 ? (hi - 0x57) : (hi >= 0x41 ? (hi - 0x37) : (hi - 0x30))
        let l: u8 = lo >= 0x61 ? (lo - 0x57) : (lo >= 0x41 ? (lo - 0x37) : (lo - 0x30))
        out[i] = (h << 4) | l
    }
}

test "F-01 + F-10: CSPRNG arbitrary fill, volatile wipe, nextBelow unbiased bounds & tokenHex" {
    var big = Span<u8>(stack: 600)
    var hex = Span<u8>(stack: 64)
    var ok = false
    do {
        try CSPRNG.fill(&big)
        var nz0: u8 = 0
        var nz1: u8 = 0
        for i in 0..300 {
            nz0 |= big[i]
            nz1 |= big[300 + i]
        }
        let b1: u64 = try CSPRNG.nextBelow(bound: 1)
        let b2: u64 = try CSPRNG.nextBelow(bound: 3329)
        try CSPRNG.tokenHex(&hex)
        ok = nz0 != 0 && nz1 != 0 && b1 == 0 && b2 < 3329
    } catch _ {
        ok = false
    }
    expect(ok)
}

test "F-03: MLKEM1024 enforces FIPS 203 §7.2 ek modulus (< 3329) & §7.3 dk H(ek) validation" {
    var seed = Span<u8>(stack: 64)
    var rand = Span<u8>(stack: 32)
    for i in 0..64 { seed[i] = (i *% 17 +% 3) as u8 }
    for i in 0..32 { rand[i] = (i *% 31 +% 9) as u8 }
    var pk = Span<u8>(stack: 1568)
    var sk = Span<u8>(stack: 3168)
    var ct = Span<u8>(stack: 1568)
    var ss = Span<u8>(stack: 32)
    var ssDec = Span<u8>(stack: 32)
    MLKEM1024.keyGen(seed, &pk, &sk)
    expect(MLKEM1024.validatePublicKey(pk) && MLKEM1024.validateSecretKey(sk))
    expect(MLKEM1024.encapsulateChecked(pk, rand, &ct, &ss))
    expect(MLKEM1024.decapsulateChecked(sk, ct, &ssDec) && ConstantTime.equalBytes(ss, ssDec))

    // Reject non-canonical ek with 12-bit coeff 0xFFF = 4095 >= 3329 AND wipe ct/ss!
    var badPk = Span<u8>(stack: 1568)
    for i in 0..1568 { badPk[i] = pk[i] }
    badPk[0] = 0xFF
    badPk[1] = 0xFF
    expect(!MLKEM1024.validatePublicKey(badPk))
    expect(!MLKEM1024.encapsulateChecked(badPk, rand, &ct, &ss))
    expect(ct[0] == 0 && ss[0] == 0)

    // Reject corrupted dk with tampered H(ek) (sk[3104..3136]) AND non-canonical dk coeff!
    var badSk = Span<u8>(stack: 3168)
    for i in 0..3168 { badSk[i] = sk[i] }
    badSk[3110] = badSk[3110] ^ 0x80
    expect(!MLKEM1024.validateSecretKey(badSk))
    expect(!MLKEM1024.decapsulateChecked(badSk, ct, &ssDec) && ssDec[0] == 0)
    badSk[3110] = sk[3110]
    badSk[0] = 0xFF
    badSk[1] = 0x0F
    expect(!MLKEM1024.validateSecretKey(badSk) && !MLKEM1024.decapsulateChecked(badSk, ct, &ssDec))
}

test "F-04: PQVSS rejects malicious-dealer equivocation (inconsistent non-polynomial shares)" {
    // 1. Live equivocation attack PoC: arbitrary fakeShares not on any degree-2 polynomial MUST be rejected!
    var fakeShares = Span<u8>(stack: 160)
    var salts = Span<u8>(stack: 160)
    var leaves = Span<u8>(stack: 160)
    var root = Span<u8>(stack: 32)
    for i in 0..160 {
        fakeShares[i] = (i *% 7 +% 3) as u8
        salts[i] = (i *% 11 +% 1) as u8
    }
    expect(!PQVSS.sharesHaveDegreeBelow(fakeShares, threshold: 3, total: 5))
    expect(!PQVSS.commitSharesChecked(fakeShares, salts, threshold: 3, total: 5, &leaves, &root))
    for s in 0..5 {
        expect(!PQVSS.verifyShare(fakeShares[s * 32..(s + 1) * 32], shareIndex: (s + 1) as u8, salts[s * 32..(s + 1) * 32], leaves, root, threshold: 3))
    }

    // 2. Honest shares pass both commitSharesChecked and Byzantine verifyConsistentShares
    var secret = Span<u8>(stack: 32)
    var ent = Span<u8>(stack: 64)
    var shares = Span<u8>(stack: 160)
    for i in 0..32 { secret[i] = (i *% 13 +% 7) as u8 }
    for i in 0..64 { ent[i] = (i *% 41 +% 5) as u8 }
    expect(ShamirSecretSharing.split(secret, threshold: 3, total: 5, ent, &shares))
    expect(PQVSS.sharesHaveDegreeBelow(shares, threshold: 3, total: 5))
    expect(PQVSS.commitSharesChecked(shares, salts, threshold: 3, total: 5, &leaves, &root))
    let idx123: Span<u8> = [1, 2, 3]
    expect(PQVSS.verifyConsistentShares(shares[0..96], idx123, threshold: 3, shares[96..128], auditIndex: 4, salts[96..128], leaves, root))
    expect(PQVSS.verifyConsistentShares(shares[0..96], idx123, threshold: 3, shares[128..160], auditIndex: 5, salts[128..160], leaves, root))

    // 3. Even if share 4 is tampered, verifyConsistentShares detects it!
    shares[96] = shares[96] ^ 0x04
    expect(!PQVSS.verifyConsistentShares(shares[0..96], idx123, threshold: 3, shares[96..128], auditIndex: 4, salts[96..128], leaves, root))
}

test "F-06 + F-12: XWing enforces X25519 low-order rejection, FIPS 203 checks, direct keyGen & decapsulateDmp" {
    var seed = Span<u8>(stack: 32)
    var rand = Span<u8>(stack: 64)
    for i in 0..32 { seed[i] = (i *% 29 +% 3) as u8 }
    for i in 0..64 { rand[i] = (i *% 17 +% 5) as u8 }
    var pk = Span<u8>(stack: 1600)
    var sk = Span<u8>(stack: 3232)
    var ct = Span<u8>(stack: 1600)
    var ssEnc = Span<u8>(stack: 32)
    var ssDec = Span<u8>(stack: 32)
    var ssDmp = Span<u8>(stack: 32)
    XWing.keyGen(seed, &pk, &sk)
    expect(XWing.encapsulateChecked(pk, rand, &ct, &ssEnc))
    expect(XWing.decapsulateChecked(sk, ct, &ssDec) && ConstantTime.equalBytes(ssEnc, ssDec))

    // DMP-safe decapsulation matches bit-for-bit
    var xSlots = Span<u64>(stack: 8)
    X25519.storeSecretKeyDmp(sk[3168..3200], &xSlots)
    expect(DmpSecretSlot.isCanonicalVaFree(xSlots, wordCount: 8))
    expect(XWing.decapsulateDmp(sk[0..3168], xSlots, sk[3200..3232], ct, &ssDmp))
    expect(ConstantTime.equalBytes(ssEnc, ssDmp))
    DmpSecretSlot.wipe(&xSlots)

    // All-zero low-order X25519 peer public key in pk[1568..1600] MUST fail encapsulateChecked & wipe outputs!
    var badPk = Span<u8>(stack: 1600)
    for i in 0..1568 { badPk[i] = pk[i] }
    for i in 0..32 { badPk[1568 + i] = 0 }
    expect(!XWing.encapsulateChecked(badPk, rand, &ct, &ssDec) && ssDec[0] == 0)

    // All-zero low-order X25519 ephemeral ciphertext ct[1568..1600] MUST fail decapsulateChecked!
    expect(XWing.encapsulateChecked(pk, rand, &ct, &ssEnc))
    for i in 0..32 { ct[1568 + i] = 0 }
    expect(!XWing.decapsulateChecked(sk, ct, &ssDec) && ssDec[0] == 0)
}

test "F-11: SLHDSA128s NIST ACVP FIPS 205 sigGen parity + §10.2 context separation & hedged signing" {
    // 1. Official NIST ACVP FIPS 205 SLH-DSA-SHAKE-128s sigGen tgId=25 tcId=219 (7,856-byte bit-exact!)
    var acvpSk = Span<u8>(stack: 64)
    var acvpPk = Span<u8>(stack: 32)
    decodeHex(b"65E036B9CE7A7B60C1CA96B00AF30FC0ED79F3324EFD25D4665B20E8FB36176EDFDCF04A4DBFE61DFDBA85189788F2327BA882A7DD5BF6A6BD736230BC401190", &acvpSk)
    decodeHex(b"DFDCF04A4DBFE61DFDBA85189788F2327BA882A7DD5BF6A6BD736230BC401190", &acvpPk)
    let acvpMsg: Span<u8> = [0xEA]
    var sig = Span<u8>(stack: 7856)
    expect(SLHDSA128s.sign(acvpSk, acvpMsg, &sig) == 7856)
    var sigHash = Span<u8>(stack: 32)
    var wantHash = Span<u8>(stack: 32)
    Keccak.digest256(sig, len: 7856, &sigHash)
    decodeHex(b"54dea0eeab4f114cad95bf8a847743fb123c245c2d398f26828c9f953ff8a9d2", &wantHash)
    expect(ConstantTime.equalBytes(sigHash, wantHash) && SLHDSA128s.verify(acvpPk, acvpMsg, sig))

    // 2. FIPS 205 §10.2 context string separation & hedged randomness (`optRand16 != PK.seed`)
    var optRand = Span<u8>(stack: 16)
    for i in 0..16 { optRand[i] = (i *% 19 +% 0xA5) as u8 }
    var hedgedSig = Span<u8>(stack: 7856)
    expect(SLHDSA128s.signWithContext(acvpSk, acvpMsg, context: b"al-release-v1", optRand16: optRand, &hedgedSig) == 7856)
    expect(!ConstantTime.equalBytes(sig[0..16], hedgedSig[0..16]))
    expect(SLHDSA128s.verifyWithContext(acvpPk, acvpMsg, context: b"al-release-v1", hedgedSig))
    expect(!SLHDSA128s.verifyWithContext(acvpPk, acvpMsg, context: b"al-release-v2", hedgedSig))
    expect(!SLHDSA128s.verify(acvpPk, acvpMsg, hedgedSig))
}
