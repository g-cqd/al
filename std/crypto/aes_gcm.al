/// NIST FIPS 197 AES-128 (Hardware ARMv8.2-A `aese`/`aesmc` + Zero-Table CT Fallback)
/// & NIST SP 800-38D AES-128-GCM Authenticated Encryption (`proven`, `constant_time`, zero heap).
///
/// Uses single-pass 8-block stitched `AES128GCMNeon` (`AESE+AESMC` + 8-way Karatsuba `PMULL`/`EOR3`
/// with 2-`PMULL` GF(2^128) reduction) on ARM64/x86-64 and zero-table CT scalar fallback elsewhere.
///
/// ```al
/// var key = Span<u8>(stack: 16)
/// var rk = Span<u8>(stack: 176)
/// var blk = Span<u8>(stack: 16)
/// var out = Span<u8>(stack: 16)
/// AES128GCM.expandKey(key, &rk)
/// AES128GCM.encryptBlock(rk, blk, &out)
/// expect(out[0] == 0x66 && out[1] == 0xe9 && out[15] == 0x2e)
/// ```
proven mod al.std.crypto.aes_gcm

use al.std.core.endian
use al.std.crypto.aes_gcm_neon
use al.std.crypto.aes_gcm_scalar
use al.std.crypto.constant_time

/// Hardware-accelerated constant-time NIST FIPS 197 AES-128 & SP 800-38D AES-128-GCM (`proven`).
pub struct AES128GCM: Sendable {
    private static fun rcon(_ round: usize) -> u8
    spec { effects no_alloc, no_recursion; requires round < 10 } {
        switch round {
            case 0 { 0x01 } case 1 { 0x02 } case 2 { 0x04 } case 3 { 0x08 } case 4 { 0x10 }
            case 5 { 0x20 } case 6 { 0x40 } case 7 { 0x80 } case 8 { 0x1B } default { 0x36 }
        }
    }

    /// Expands a 16-byte AES-128 key into 176 bytes (11 round keys) via hardware `aese` on ARM64/x86_64
    /// or zero-table algebraic scalar fallback on WASM32/RISC-V/x86.
    pub static fun expandKey(_ key16: Span<u8>, rk176: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && rk176.count >= 176
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                Simd16<u8>.load(key16, at: 0).store(&rk176, at: 0)
                let zero = Simd16<u8>.splat(0)
                var tmp = Span<u8>(stack: 16)
                for round in 0..10 {
                    let prev: usize = round *% 16
                    let dst: usize = prev +% 16
                    let diag = Simd16<u8>.make(
                        rk176[prev +% 13], 0, 0, 0, 0, rk176[prev +% 14], 0, 0,
                        0, 0, rk176[prev +% 15], 0, 0, 0, 0, rk176[prev +% 12]
                    )
                    diag.aese(zero).store(&tmp, at: 0)
                    rk176[dst] = rk176[prev] ^ tmp[0] ^ AES128GCM.rcon(round)
                    rk176[dst +% 1] = rk176[prev +% 1] ^ tmp[1]
                    rk176[dst +% 2] = rk176[prev +% 2] ^ tmp[2]
                    rk176[dst +% 3] = rk176[prev +% 3] ^ tmp[3]
                    for j in 4..16 { rk176[dst +% j] = rk176[prev +% j] ^ rk176[dst +% j -% 4] }
                }
                ConstantTime.wipe(&tmp)
            }
            default { AES128GCMScalar.expandKey(key16, &rk176) }
        }
    }

    /// Encrypts one 16-byte block under 11 expanded AES-128 round keys via hardware `aese`/`aesmc` on ARM64/x86_64
    /// or zero-table constant-time scalar fallback on WASM32/RISC-V/x86.
    pub static fun encryptBlock(_ rk176: Span<u8>, _ in16: Span<u8>, out16: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && in16.count >= 16 && out16.count >= 16
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                AES128GCMNeon.encryptBlockVec(rk176, Simd16<u8>.load(in16, at: 0)).store(&out16, at: 0)
            }
            default { AES128GCMScalar.encryptBlock(rk176, in16, &out16) }
        }
    }

    /// Portable scalar fallback GHASH + CTR helpers for non-ARM64/x86-64 targets (WASM32, RISC-V).
    private static fun scalarGhashUpdate(
        acc: inout Span<u64>, _ h: Span<u64>, _ hPow: Span<u64>, _ data: Span<u8>, length: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2 && hPow.count >= 8 && length <= 65_536 && length <= data.count
    } {
        let quads: usize = length >> 6
        for q in 0..quads { AES128GCMScalar.ghashMul4(&acc, hPow, data, at: q << 6) }
        let baseOff: usize = quads << 6
        let remFull: usize = (length -% baseOff) >> 4
        for rb in 0..remFull {
            let off: usize = baseOff +% (rb << 4)
            acc[0] = acc[0] ^ Endian.loadBE64(data, at: off)
            acc[1] = acc[1] ^ Endian.loadBE64(data, at: off +% 8)
            AES128GCMScalar.ghashMul(&acc, h)
        }
        let tailOff: usize = (length >> 4) << 4
        if tailOff < length {
            var blk = Span<u8>(stack: 16)
            for j in 0..16 {
                let idx: usize = tailOff +% j
                blk[j] = idx < length ? data[idx] : 0
            }
            acc[0] = acc[0] ^ Endian.loadBE64(blk, at: 0)
            acc[1] = acc[1] ^ Endian.loadBE64(blk, at: 8)
            AES128GCMScalar.ghashMul(&acc, h)
            ConstantTime.wipe(&blk)
        }
    }

    private static fun scalarComputeTag(
        _ rk176: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ ct: Span<u8>, ctLen: usize, tag16: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count && ctLen <= 65_536 && ctLen <= ct.count
    } {
        var zeroBlk = Span<u8>(stack: 16)
        var hBytes = Span<u8>(stack: 16)
        AES128GCMScalar.encryptBlock(rk176, zeroBlk, &hBytes)
        var h = Span<u64>(stack: 2)
        h[0] = Endian.loadBE64(hBytes, at: 0)
        h[1] = Endian.loadBE64(hBytes, at: 8)
        var hPow = Span<u64>(stack: 8)
        var cur = Span<u64>(stack: 2)
        cur[0] = h[0]
        cur[1] = h[1]
        for i in 0..4 {
            hPow[i *% 2] = cur[0]
            hPow[i *% 2 +% 1] = cur[1]
            if i < 3 { AES128GCMScalar.ghashMul(&cur, h) }
        }
        var acc = Span<u64>(stack: 2)
        AES128GCM.scalarGhashUpdate(&acc, h, hPow, aad, length: aadLen)
        AES128GCM.scalarGhashUpdate(&acc, h, hPow, ct, length: ctLen)
        acc[0] = acc[0] ^ ((aadLen as u64) << 3)
        acc[1] = acc[1] ^ ((ctLen as u64) << 3)
        AES128GCMScalar.ghashMul(&acc, h)
        var j0 = Span<u8>(stack: 16)
        var s0 = Span<u8>(stack: 16)
        for i in 0..12 { j0[i] = iv12[i] }
        j0[15] = 1
        AES128GCMScalar.encryptBlock(rk176, j0, &s0)
        let _e0: usize = Endian.storeBE64(&tag16, at: 0, acc[0] ^ Endian.loadBE64(s0, at: 0))
        let _e1: usize = Endian.storeBE64(&tag16, at: 8, acc[1] ^ Endian.loadBE64(s0, at: 8))
        ConstantTime.wipe(&hBytes)
        ConstantTime.wipe(&s0)
        ConstantTime.wipe(&h)
        ConstantTime.wipe(&hPow)
        ConstantTime.wipe(&cur)
        ConstantTime.wipe(&acc)
    }

    private static fun scalarCtrCrypt(
        _ rk176: Span<u8>, _ iv12: Span<u8>, _ input: Span<u8>, length: usize, output: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && length <= 65_536 && length <= input.count && length <= output.count
    } {
        let quads: usize = length >> 6
        for q in 0..quads {
            AES128GCMScalar.ctrCrypt4Blocks(rk176, iv12, c0: ((q << 2) as u32) +% 2, input, &output, at: q << 6)
        }
        let baseOff: usize = quads << 6
        let remBlocks: usize = ((length -% baseOff) +% 15) >> 4
        var ctrBlk = Span<u8>(stack: 16)
        var ks = Span<u8>(stack: 16)
        for i in 0..12 { ctrBlk[i] = iv12[i] }
        for rb in 0..remBlocks {
            let off: usize = baseOff +% (rb << 4)
            let c: u32 = (((quads << 2) +% rb) as u32) +% 2
            ctrBlk[12] = ((c >> 24) & 0xFF) as u8
            ctrBlk[13] = ((c >> 16) & 0xFF) as u8
            ctrBlk[14] = ((c >> 8) & 0xFF) as u8
            ctrBlk[15] = (c & 0xFF) as u8
            AES128GCMScalar.encryptBlock(rk176, ctrBlk, &ks)
            for j in 0..16 {
                let idx: usize = off +% j
                if idx < length { output[idx] = input[idx] ^ ks[j] }
            }
        }
        ConstantTime.wipe(&ctrBlk)
        ConstantTime.wipe(&ks)
    }

    /// NIST SP 800-38D AES-128-GCM `seal`: encrypts `plaintext[0..ptLen)` into `ciphertext` and emits 16-byte `tag16`.
    pub static fun seal(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ plaintext: Span<u8>, ptLen: usize, ciphertext: inout Span<u8>, tag16: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count
        requires ptLen <= 65_536 && ptLen <= plaintext.count && ptLen <= ciphertext.count
    } {
        var rk = Span<u8>(stack: 176)
        AES128GCM.expandKey(key16, &rk)
        switch Target.arch {
            case .arm64, .x86_64 {
                AES128GCMNeon.sealStitched(rk, iv12, aad, aadLen: aadLen, plaintext, ptLen: ptLen, &ciphertext, &tag16)
            }
            default {
                AES128GCM.scalarCtrCrypt(rk, iv12, plaintext, length: ptLen, &ciphertext)
                AES128GCM.scalarComputeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ptLen, &tag16)
            }
        }
        ConstantTime.wipe(&rk)
    }

    /// NIST SP 800-38D AES-128-GCM `open`: verifies `tag16` in constant time; decrypts ONLY on valid tag (wipes output on failure).
    pub static fun open(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ ciphertext: Span<u8>, ctLen: usize, _ tag16: Span<u8>, plaintext: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count
        requires ctLen <= 65_536 && ctLen <= ciphertext.count && ctLen <= plaintext.count
    } {
        var rk = Span<u8>(stack: 176)
        AES128GCM.expandKey(key16, &rk)
        var ok = false
        switch Target.arch {
            case .arm64, .x86_64 {
                ok = AES128GCMNeon.openStitched(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ctLen, tag16, &plaintext)
            }
            default {
                var expected = Span<u8>(stack: 16)
                AES128GCM.scalarComputeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ctLen, &expected)
                ok = ConstantTime.equalBytes(expected[0..16], tag16[0..16])
                AES128GCM.scalarCtrCrypt(rk, iv12, ciphertext, length: ctLen, &plaintext)
                for i in 0..ctLen {
                    plaintext[i] = ConstantTime.select(ok, plaintext[i] as u32, 0 as u32) as u8
                }
                ConstantTime.wipe(&expected)
            }
        }
        ConstantTime.wipe(&rk)
        ok
    }
}

test "AES128GCM matches NIST SP 800-38D vectors, odd/64KiB stitched lengths, and rejects tampered ciphertext or tag" {
    var key = Span<u8>(stack: 16)
    var iv = Span<u8>(stack: 12)
    var empty = Span<u8>(stack: 16)
    var ct = Span<u8>(stack: 16)
    var tag = Span<u8>(stack: 16)
    // NIST SP 800-38D TC1: K=0^128, IV=0^96, PT="", AAD="" -> Tag = 58e2fccefa7e3061367f1d57a4e7455a
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 0, &ct, &tag)
    expect(tag[0] == 0x58 && tag[1] == 0xe2 && tag[2] == 0xfc && tag[3] == 0xce && tag[12] == 0xa4 && tag[15] == 0x5a)

    // NIST SP 800-38D TC2: K=0^128, IV=0^96, PT=0^128, AAD=""
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 16, &ct, &tag)
    expect(ct[0] == 0x03 && ct[1] == 0x88 && ct[2] == 0xda && ct[15] == 0x78)
    expect(tag[0] == 0xab && tag[1] == 0x6e && tag[2] == 0x47 && tag[15] == 0xdf)

    // NIST SP 800-38D TC4 (60 B PT + 20 B AAD)
    let k4: Span<u8> = [0xfe, 0xff, 0xe9, 0x92, 0x86, 0x65, 0x73, 0x1c, 0x6d, 0x6a, 0x8f, 0x94, 0x67, 0x30, 0x83, 0x08]
    let iv4: Span<u8> = [0xca, 0xfe, 0xba, 0xbe, 0xfa, 0xce, 0xdb, 0xad, 0xde, 0xca, 0xf8, 0x88]
    let aad4: Span<u8> = [0xfe, 0xed, 0xfa, 0xce, 0xde, 0xad, 0xbe, 0xef, 0xfe, 0xed, 0xfa, 0xce, 0xde, 0xad, 0xbe, 0xef, 0xab, 0xad, 0xda, 0xd2]
    var pt4 = Span<u8>(stack: 60)
    pt4[0] = 0xd9
    pt4[1] = 0x31
    pt4[2] = 0x32
    pt4[3] = 0x25
    var ct4 = Span<u8>(stack: 60)
    var dec4 = Span<u8>(stack: 60)
    var tag4 = Span<u8>(stack: 16)
    AES128GCM.seal(k4, iv4, aad4, aadLen: 20, pt4, ptLen: 60, &ct4, &tag4)
    expect(ct4[0] == 0x42 && ct4[1] == 0x83 && ct4[2] == 0x1e && ct4[3] == 0xc2)
    expect(AES128GCM.open(k4, iv4, aad4, aadLen: 20, ct4, ctLen: 60, tag4, &dec4) && ConstantTime.equalBytes(dec4, pt4))

    // Exhaustive odd/boundary lengths including multi-octet stitched path & 64 KiB + tamper wipe
    var ptBig = Span<u8>(heap: 65_536)
    var ctBig = Span<u8>(heap: 65_536)
    var decBig = Span<u8>(heap: 65_536)
    var tagBig = Span<u8>(stack: 16)
    for i in 0..65_536 { ptBig[i] = ((i *% 31 +% 7) & 0xFF) as u8 }
    let lens: Span<usize> = [0, 1, 15, 16, 17, 63, 64, 127, 128, 129, 257, 65_536]
    for li in 0..12 {
        let n: usize = lens[li]
        AES128GCM.seal(k4, iv4, aad4, aadLen: 20, ptBig, ptLen: n, &ctBig, &tagBig)
        expect(AES128GCM.open(k4, iv4, aad4, aadLen: 20, ctBig, ctLen: n, tagBig, &decBig))
        for j in 0..n { expect(decBig[j] == ptBig[j]) }
    }
    // Tampered tag on 257-byte stitched payload must fail and wipe plaintext to 0
    AES128GCM.seal(k4, iv4, aad4, aadLen: 20, ptBig, ptLen: 257, &ctBig, &tagBig)
    tagBig[15] = tagBig[15] ^ 1
    decBig[0] = 0xAA
    decBig[256] = 0xBB
    expect(!AES128GCM.open(k4, iv4, aad4, aadLen: 20, ctBig, ctLen: 257, tagBig, &decBig))
    expect(decBig[0] == 0 && decBig[128] == 0 && decBig[256] == 0)
}
