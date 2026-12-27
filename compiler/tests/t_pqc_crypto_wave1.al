/// Wave 57 (`t885`): Post-Quantum & Protocol-Factored Cryptography Wave 1 Integration & Official KAT Gate
/// (`std/crypto/protocols.al`, `TurboSHAKE256`/`KT256`/`HopMAC256`, `AEGIS256`/`AEGIS256CMT4`, `ShamirSecretSharing`/`PQVSS`).
sealed mod compiler.tests.t_pqc_crypto_wave1

use al.std.crypto.aegis256
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.shamir
use al.std.crypto.turboshake

/// Decodes an ASCII hex string `hex` (`2 * n` chars) into `out[0..n)`.
fun decodeHex(_ hex: Span<u8>, out: inout Span<u8>)
spec {
    effects no_alloc, no_recursion
    requires hex.count % 2 == 0 && (hex.count / 2) <= out.count
} {
    let n: usize = hex.count / 2
    for i in 0..n {
        let hi: u8 = hex[i * 2]
        let lo: u8 = hex[i * 2 + 1]
        let h: u8 = hi >= 0x61 ? (hi - 0x57) : (hi >= 0x41 ? (hi - 0x37) : (hi - 0x30))
        let l: u8 = lo >= 0x61 ? (lo - 0x57) : (lo >= 0x41 ? (lo - 0x37) : (lo - 0x30))
        out[i] = (h << 4) | l
    }
}

/// Checks byte-for-byte equality between `actual` and hex-encoded `expectedHex`.
fun eqHex(_ actual: Span<u8>, _ expectedHex: Span<u8>) -> bool
spec {
    effects no_alloc, no_recursion
    requires expectedHex.count == actual.count * 2 && actual.count <= 128
} {
    var exp = Span<u8>(stack: 128)
    decodeHex(expectedHex, &exp)
    ConstantTime.equalBytes(actual, exp[0..actual.count])
}

/// Fills `buf` with RFC 9861 `ptn(n)` repeating `0x00 .. 0xFA` (mod 251).
fun fillPtn(buf: inout Span<u8>)
spec { effects no_alloc, no_recursion } {
    for i in 0..buf.count {
        buf[i] = (i % 251) as u8
    }
}

/// Typed algorithm suite selector for non-CT framing-layer dispatch (zero vtables, zero heap).
enum HashSuite: u8 {
    case turboShake256
    case kt256
}

/// Typed AEAD suite selector for non-CT framing-layer dispatch (zero vtables, zero heap).
enum AEADSuite: u8 {
    case aegis256
    case aegis256Cmt4
}

/// Framing-layer hash dispatch across `CryptographicHash`-conforming types.
fun dispatchDigest(_ suite: HashSuite, _ msg: Span<u8>, out: inout Span<u8>)
spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000 && out.count <= 1_000_000 } {
    switch suite {
        case .turboShake256 { TurboSHAKE256.digest(msg, &out) }
        case .kt256 { KT256.digest(msg, &out) }
    }
}

/// Framing-layer AEAD roundtrip across `AEADCipher`-conforming types.
fun dispatchAeadRoundtrip(
    _ suite: AEADSuite, _ key: Span<u8>, _ nonce: Span<u8>, _ ad: Span<u8>, _ msg: Span<u8>
) -> bool
spec {
    effects no_alloc, no_recursion
    requires key.count >= 32 && nonce.count >= 32 && ad.count <= 64 && msg.count <= 64
} {
    var sealed = Span<u8>(stack: 96)
    var plain = Span<u8>(stack: 64)
    switch suite {
        case .aegis256 {
            let n: usize = AEGIS256.seal(key, nonce: nonce, ad: ad, msg, &sealed)
            return n == msg.count + AEGIS256.tagBytes
                && AEGIS256.open(key, nonce: nonce, ad: ad, sealed[0..n], &plain)
                && ConstantTime.equalBytes(msg, plain[0..msg.count])
        }
        case .aegis256Cmt4 {
            let n: usize = AEGIS256CMT4.seal(key, nonce: nonce, ad: ad, msg, &sealed)
            return n == msg.count + AEGIS256CMT4.tagBytes
                && AEGIS256CMT4.open(key, nonce: nonce, ad: ad, sealed[0..n], &plain)
                && ConstantTime.equalBytes(msg, plain[0..msg.count])
        }
    }
}

test "AC-1: RFC 9861 TurboSHAKE256, KT256 & HopMAC256 official KATs + generic CryptographicHash dispatch" {
    var out = Span<u8>(stack: 64)
    var empty = Span<u8>(stack: 1)

    // TurboSHAKE256(M=ptn(17^3=4913), D=0x1F, 64) via CryptographicHash-conforming suite
    var p4913 = Span<u8>(stack: 4913)
    fillPtn(&p4913)
    dispatchDigest(.turboShake256, p4913, &out)
    expect(eqHex(
        out,
        b"c74ebc919a5b3b0dd1228185ba02d29ef442d69d3d4276a93efe0bf9a16a7dc0cd4eabadab8cd7a5edd96695f5d360abe09e2c6511a3ec397da3b76b9e1674fb"
    ))

    let ff1: Span<u8> = [0xFF]
    TurboSHAKE256.hash(ff1, domain: 0x06, &out)
    expect(eqHex(
        out,
        b"738d7b4e37d18b7f22ad1b5313e357e3dd7d07056a26a303c433fa3533455280f4f5a7d4f700efb437fe6d281405e07be32a0a972e22e63adc1b090daefe004b"
    ))
    let ff7: Span<u8> = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
    TurboSHAKE256.hash(ff7, domain: 0x0B, &out)
    expect(eqHex(
        out,
        b"bb36764951ec97e9d85f7ee9a67a7718fc005cf42556be79ce12c0bde50e5736d6632b0d0dfb202d1bbb8ffe3dd74cb00834fa756cb03471bab13a1e2c16b3c0"
    ))

    // KT256 via CryptographicHash-conforming suite & direct xof
    dispatchDigest(.kt256, empty[0..0], &out)
    expect(eqHex(
        out,
        b"b23d2e9cea9f4904e02bec06817fc10ce38ce8e93ef4c89e6537076af8646404e3e8b68107b8833a5d30490aa33482353fd4adc7148ecb782855003aaebde4a9"
    ))
    KT256.xof(p4913, custom: empty[0..0], &out)
    expect(eqHex(
        out,
        b"647efb49fe9d717500171b41e7f11bd491544443209997ce1c2530d15eb1ffbb598935ef954528ffc152b1e4d731ee2683680674365cd191d562bae753b84aa5"
    ))

    // KT256(M=FF, C=ptn(41), 64) & tree boundary M=ptn(8192), C=ptn(8190)
    var c41 = Span<u8>(stack: 41)
    fillPtn(&c41)
    KT256.xof(ff1, custom: c41, &out)
    expect(eqHex(
        out,
        b"47ef96dd616f200937aa7847e34ec2feae8087e3761dc0f8c1a154f51dc9ccf845d7adbce57ff64b639722c6a1672e3bf5372d87e00aff89be97240756998853"
    ))
    var m8192 = Span<u8>(stack: 8192)
    fillPtn(&m8192)
    KT256.xof(m8192, custom: m8192[0..8190], &out)
    expect(eqHex(
        out,
        b"f4b5908b929ffe01e0f79ec2f21243d41a396b2e7303a6af1d6399cd6c7a0a2dd7c4f607e8277f9c9b1cb4ab9ddc59d4b92d1fc7558441f1832c3279a4241b8b"
    ))

    var k32 = Span<u8>(stack: 32)
    for i in 0..32 { k32[i] = (i *% 7 +% 1) as u8 }
    var d1 = Span<u8>(stack: 32)
    var d2 = Span<u8>(stack: 32)
    TurboSHAKE256.deriveKey(k32, context: b"enc", &d1)
    TurboSHAKE256.deriveKey(k32, context: b"mac", &d2)
    expect(!ConstantTime.equalBytes(d1, d2))
}

test "AC-2a: RFC 10032 AEGIS256 Update + Official Test Vectors 1..9 & generic AEADCipher dispatch" {
    var st = Span<u8>(stack: 96)
    var blkM = Span<u8>(stack: 16)
    decodeHex(b"1fa1207ed76c86f2c4bb40e8b395b43eb44c375e6c1e1978db64bcd12e9e332f0dab84bfa9f0226432ff630f233d4e5bd7ef65c9b93e8ee60c75161407b066e7a760bb3da073fbd92bdc24734b1f56fba828a18d6a964497ac6e7e53c5f55c73", &st)
    decodeHex(b"b165617ed04ab738afb2612c6d18a1ec", &blkM)
    AEGIS256.update(&st, blkM)
    expect(eqHex(st[0..16], b"e6bc643bae82dfa3d991b1b323839dcd"))
    expect(eqHex(st[80..96], b"a3240fceb68e32d5d114df1b5363ab67"))

    var key = Span<u8>(stack: 32)
    var nonce = Span<u8>(stack: 32)
    decodeHex(b"1001000000000000000000000000000000000000000000000000000000000000", &key)
    decodeHex(b"1000020000000000000000000000000000000000000000000000000000000000", &nonce)

    var empty = Span<u8>(stack: 1)
    var out32 = Span<u8>(stack: 32)
    let _n2: usize = AEGIS256.seal(key, nonce: nonce, ad: empty[0..0], empty[0..0], &out32)
    expect(eqHex(out32, b"6a348c930adbd654896e1666aad67de989ea75ebaa2b82fb588977b1ffec864a"))

    var ad8 = Span<u8>(stack: 8)
    var msg14 = Span<u8>(stack: 14)
    for i in 0..8 { ad8[i] = i as u8 }
    for i in 0..14 { msg14[i] = i as u8 }
    var out46 = Span<u8>(stack: 46)
    let _n4: usize = AEGIS256.seal(key, nonce: nonce, ad: ad8, msg14, &out46)
    expect(eqHex(out46[0..14], b"f373079ed84b2709faee37358458"))
    expect(eqHex(out46[14..46], b"8c1cc703c81281bee3f6d9966e14948b4a175b2efbdc31e61a98b4465235c2d9"))

    var dec14 = Span<u8>(stack: 14)
    expect(AEGIS256.open(key, nonce: nonce, ad: ad8, out46, &dec14) && ConstantTime.equalBytes(msg14, dec14))

    var ad42 = Span<u8>(stack: 42)
    var msg40 = Span<u8>(stack: 40)
    for i in 0..42 { ad42[i] = i as u8 }
    for i in 0..40 { msg40[i] = (i + 16) as u8 }
    var out72 = Span<u8>(stack: 72)
    let _n5: usize = AEGIS256.seal(key, nonce: nonce, ad: ad42, msg40, &out72)
    expect(eqHex(
        out72[0..40],
        b"57754a7d09963e7c787583a2e7b859bb24fa1e04d49fd550b2511a358e3bca252a9b1b8b30cc4a67"
    ))
    expect(eqHex(
        out72[40..72],
        b"a3aca270c006094d71c20e6910b5161c0826df233d08919a566ec2c05990f734"
    ))

    // TV6..TV9 tamper rejection + output wipe
    expect(!AEGIS256.open(nonce, nonce: key, ad: ad8, out46, &dec14) && dec14[0] == 0)
    out46[13] = out46[13] ^ 1
    expect(!AEGIS256.open(key, nonce: nonce, ad: ad8, out46, &dec14) && dec14[0] == 0)
    out46[13] = out46[13] ^ 1
    ad8[7] = ad8[7] ^ 1
    expect(!AEGIS256.open(key, nonce: nonce, ad: ad8, out46, &dec14) && dec14[0] == 0)
    ad8[7] = ad8[7] ^ 1
    out46[45] = out46[45] ^ 1
    expect(!AEGIS256.open(key, nonce: nonce, ad: ad8, out46, &dec14) && dec14[0] == 0)

    // Uniform AEADCipher API surface across both AEGIS256 and AEGIS256CMT4
    expect(dispatchAeadRoundtrip(.aegis256, key, nonce, ad8, msg14))
    expect(dispatchAeadRoundtrip(.aegis256Cmt4, key, nonce, ad8, msg14))
}

test "AC-2b: AEGIS256CMT4 commitment tamper checks & SIV nonce-misuse resistance" {
    var key = Span<u8>(stack: 32)
    var key2 = Span<u8>(stack: 32)
    var nonce = Span<u8>(stack: 32)
    for i in 0..32 {
        key[i] = (i *% 5 +% 1) as u8
        key2[i] = key[i]
        nonce[i] = (i *% 13 +% 9) as u8
    }
    key2[31] = key2[31] ^ 0x80

    let msg: Span<u8> = b"post-quantum cmt-4 committed message!"
    var sealed = Span<u8>(stack: 69)
    var plain = Span<u8>(stack: 37)
    expect(AEGIS256CMT4.seal(key, nonce: nonce, ad: b"domain-v1", msg, &sealed) == 69)
    expect(AEGIS256CMT4.open(key, nonce: nonce, ad: b"domain-v1", sealed, &plain))
    expect(ConstantTime.equalBytes(msg, plain))

    expect(!AEGIS256CMT4.open(key2, nonce: nonce, ad: b"domain-v1", sealed, &plain) && plain[0] == 0)
    expect(!AEGIS256CMT4.open(key, nonce: nonce, ad: b"domain-v2", sealed, &plain) && plain[0] == 0)
    nonce[0] = nonce[0] ^ 1
    expect(!AEGIS256CMT4.open(key, nonce: nonce, ad: b"domain-v1", sealed, &plain) && plain[0] == 0)

    var zeroNonce = Span<u8>(stack: 32)
    for i in 0..32 { zeroNonce[i] = 0 }
    var sivA = Span<u8>(stack: 101)
    var sivB = Span<u8>(stack: 101)
    let _sa: usize = AEGIS256CMT4.sealMisuseResistant(key, nonce: zeroNonce, ad: b"siv-ad", msg, &sivA)
    let _sb: usize = AEGIS256CMT4.sealMisuseResistant(
        key, nonce: zeroNonce, ad: b"siv-ad", b"post-quantum cmt-4 committed message?", &sivB
    )
    expect(!ConstantTime.equalBytes(sivA[0..32], sivB[0..32]))
    expect(!ConstantTime.equalBytes(sivA[32..69], sivB[32..69]))
    expect(AEGIS256CMT4.openMisuseResistant(key, nonce: zeroNonce, ad: b"siv-ad", sivA, &plain))
    expect(ConstantTime.equalBytes(msg, plain))
    zeroNonce[0] = 1
    expect(!AEGIS256CMT4.openMisuseResistant(key, nonce: zeroNonce, ad: b"siv-ad", sivA, &plain) && plain[0] == 0)
}

test "AC-3: (3, 5) ShamirSecretSharing arbitrary 3-of-5 subsets, PQVSS tamper detection & proactive refresh" {
    var secret = Span<u8>(stack: 32)
    var ent = Span<u8>(stack: 64)
    var shares = Span<u8>(stack: 160)
    var salts = Span<u8>(stack: 160)
    var leaves = Span<u8>(stack: 160)
    var root = Span<u8>(stack: 32)
    for i in 0..32 { secret[i] = (i *% 19 +% 0x2A) as u8 }
    for i in 0..64 { ent[i] = (i *% 43 +% 0x71) as u8 }
    for i in 0..160 { salts[i] = (i *% 23 +% 0x11) as u8 }

    expect(ShamirSecretSharing.split(secret, threshold: 3, total: 5, ent, &shares))
    PQVSS.commitShares(shares, salts, threshold: 3, total: 5, &leaves, &root)
    for s in 0..5 {
        let off: usize = s * 32
        expect(PQVSS.verifyShare(shares[off..off + 32], shareIndex: (s + 1) as u8, salts[off..off + 32], leaves, root, threshold: 3))
    }

    let subsets: Span<u8> = [
        1, 2, 3,  1, 2, 4,  1, 2, 5,  1, 3, 4,  1, 3, 5,
        1, 4, 5,  2, 3, 4,  2, 3, 5,  2, 4, 5,  3, 4, 5
    ]
    var sub = Span<u8>(stack: 96)
    var rec = Span<u8>(stack: 32)
    for k in 0..10 {
        let i0: usize = (subsets[k * 3] as usize) - 1
        let i1: usize = (subsets[k * 3 + 1] as usize) - 1
        let i2: usize = (subsets[k * 3 + 2] as usize) - 1
        for b in 0..32 {
            sub[b] = shares[i0 * 32 + b]
            sub[32 + b] = shares[i1 * 32 + b]
            sub[64 + b] = shares[i2 * 32 + b]
        }
        expect(ShamirSecretSharing.combine(sub, subsets[k * 3..k * 3 + 3], threshold: 3, &rec))
        expect(ConstantTime.equalBytes(secret, rec))
    }

    let dupIdx: Span<u8> = [1, 2, 2]
    let zeroIdx: Span<u8> = [0, 2, 3]
    expect(!ShamirSecretSharing.combine(sub, dupIdx, threshold: 3, &rec) && rec[0] == 0)
    expect(!ShamirSecretSharing.combine(sub, zeroIdx, threshold: 3, &rec) && rec[0] == 0)

    var oldShare0 = Span<u8>(stack: 32)
    for b in 0..32 { oldShare0[b] = shares[b] }
    var deltas = Span<u8>(stack: 160)
    var ent2 = Span<u8>(stack: 64)
    for i in 0..64 { ent2[i] = (i *% 61 +% 0x55) as u8 }
    ShamirSecretSharing.generateRefreshDeltas(secretLen: 32, threshold: 3, total: 5, ent2, &deltas)
    ShamirSecretSharing.refresh(&shares, deltas)
    expect(!ConstantTime.equalBytes(oldShare0, shares[0..32]))

    for b in 0..32 {
        sub[b] = shares[b]
        sub[32 + b] = shares[64 + b]
        sub[64 + b] = shares[128 + b]
    }
    let idx135: Span<u8> = [1, 3, 5]
    expect(ShamirSecretSharing.combine(sub, idx135, threshold: 3, &rec) && ConstantTime.equalBytes(secret, rec))

    for b in 0..32 { sub[b] = oldShare0[b] }
    expect(ShamirSecretSharing.combine(sub, idx135, threshold: 3, &rec) && !ConstantTime.equalBytes(secret, rec))

    shares[32] = shares[32] ^ 0x40
    expect(!PQVSS.verifyShare(shares[32..64], shareIndex: 2, salts[32..64], leaves, root, threshold: 3))
}
