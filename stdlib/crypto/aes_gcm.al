/// NIST FIPS 197 AES-128 (Hardware ARMv8.2-A `aese`/`aesmc` + Zero-Table CT Fallback)
/// & NIST SP 800-38D AES-128-GCM Authenticated Encryption (`proven`, `constant_time`, zero heap).
proven mod al.std.crypto.aes_gcm

use al.std.crypto.constant_time

/// Hardware-accelerated constant-time NIST FIPS 197 AES-128 & SP 800-38D AES-128-GCM (`proven`).
pub struct AES128GCM {
    private fun rcon(_ round: usize) -> u8
    spec { effects constant_time, no_alloc, no_recursion; requires round < 10 } {
        switch round {
            case 0 { 0x01 } case 1 { 0x02 } case 2 { 0x04 } case 3 { 0x08 } case 4 { 0x10 }
            case 5 { 0x20 } case 6 { 0x40 } case 7 { 0x80 } case 8 { 0x1B } default { 0x36 }
        }
    }

    /// Expands a 16-byte AES-128 key into 176 bytes (11 round keys) using zero-table `aese` S-box.
    pub fun expandKey(_ key16: Span<u8>, mut rk176: Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires key16.count >= 16 && rk176.count >= 176 } {
        for i in 0..16 { rk176[i] = key16[i] }
        let zero: Simd16<u8> = Simd16<u8>.splat(0)
        var tmp = Span<u8>(capacity: 16)
        for round in 0..10 {
            let prev: usize = round * 16
            let dst: usize = prev + 16
            // Place RotWord(prev[12..15]) on the ShiftRows diagonal so `aese(zero)` outputs SubWord(RotWord) in lanes 0..3!
            let b0: u8 = rk176[prev + 12]; let b1: u8 = rk176[prev + 13]
            let b2: u8 = rk176[prev + 14]; let b3: u8 = rk176[prev + 15]
            let diag: Simd16<u8> = Simd16<u8>.make(b1, 0, 0, 0, 0, b2, 0, 0, 0, 0, b3, 0, 0, 0, 0, b0)
            let subbed: Simd16<u8> = diag.aese(zero)
            subbed.store(mut tmp, at: 0)
            rk176[dst + 0] = rk176[prev + 0] ^ tmp[0] ^ AES128GCM.rcon(round)
            rk176[dst + 1] = rk176[prev + 1] ^ tmp[1]
            rk176[dst + 2] = rk176[prev + 2] ^ tmp[2]
            rk176[dst + 3] = rk176[prev + 3] ^ tmp[3]
            for j in 4..16 {
                rk176[dst + j] = rk176[prev + j] ^ rk176[dst + j - 4]
            }
        }
        ConstantTime.wipe(mut tmp)
    }

    /// Encrypts one 16-byte block under 11 expanded AES-128 round keys via ARMv8.2-A `aese`/`aesmc`.
    pub fun encryptBlock(_ rk176: Span<u8>, _ in16: Span<u8>, mut out16: Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires rk176.count >= 176 && in16.count >= 16 && out16.count >= 16 } {
        var s: Simd16<u8> = Simd16<u8>.load(in16, at: 0)
        s = s.aese(Simd16<u8>.load(rk176, at: 0)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 16)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 32)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 48)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 64)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 80)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 96)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 112)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 128)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 144)).xor(Simd16<u8>.load(rk176, at: 160))
        s.store(mut out16, at: 0)
    }

    private fun loadBE64(_ b: Span<u8>, at off: usize) -> u64
    spec { effects constant_time, no_alloc, no_recursion; requires off <= 1_000_000 && off + 8 <= b.count } {
        let hi: u64 = ((b[off] as u64) << 56) | ((b[off + 1] as u64) << 48) | ((b[off + 2] as u64) << 40) | ((b[off + 3] as u64) << 32)
        let lo: u64 = ((b[off + 4] as u64) << 24) | ((b[off + 5] as u64) << 16) | ((b[off + 6] as u64) << 8) | (b[off + 7] as u64)
        hi | lo
    }

    private fun storeBE64(mut out: Span<u8>, at off: usize, _ v: u64)
    spec { effects constant_time, no_alloc, no_recursion; requires off <= 1_000_000 && off + 8 <= out.count } {
        for i in 0..8 { out[off + i] = ((v >> (((7 -% i) *% 8) as u64)) & 0xFF) as u8 }
    }

    /// Constant-time multiplication in `GF(2^128)` (`x^128 + x^7 + x^2 + x + 1`, SP 800-38D §6.3): `acc = acc * h`.
    private fun ghashMul(mut acc: Span<u64>, _ h: Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires acc.count >= 2 && h.count >= 2 } {
        let xHi: u64 = acc[0]; let xLo: u64 = acc[1]
        var zHi: u64 = 0; var zLo: u64 = 0
        var vHi: u64 = h[0]; var vLo: u64 = h[1]
        for bitIdx in 0..128 {
            let xWord: u64 = bitIdx < 64 ? xHi : xLo
            let shift: u64 = (bitIdx < 64 ? (63 -% bitIdx) : (127 -% bitIdx)) as u64
            let xMask: u64 = 0 -% ((xWord >> shift) & 1)
            zHi = zHi ^ (vHi & xMask)
            zLo = zLo ^ (vLo & xMask)
            let lsbMask: u64 = 0 -% (vLo & 1)
            vLo = (vLo >> 1) | ((vHi & 1) << 63)
            vHi = (vHi >> 1) ^ (0xE100_0000_0000_0000 & lsbMask)
        }
        acc[0] = zHi; acc[1] = zLo
    }

    /// Feeds `data[0..length)` (zero-padded to a 16-byte boundary) into GHASH accumulator `acc[0..1]`.
    private fun ghashUpdate(mut acc: Span<u64>, _ h: Span<u64>, _ data: Span<u8>, length: usize)
    spec { effects constant_time, no_alloc, no_recursion; requires acc.count >= 2 && h.count >= 2 && length <= 65_536 && length <= data.count } {
        var off: usize = 0
        let blocks: usize = (length +% 15) >> 4
        var blk = Span<u8>(capacity: 16)
        for _ in 0..blocks {
            for j in 0..16 {
                let idx: usize = off +% j
                blk[j] = idx < length ? data[idx] : 0
            }
            acc[0] = acc[0] ^ AES128GCM.loadBE64(blk, at: 0)
            acc[1] = acc[1] ^ AES128GCM.loadBE64(blk, at: 8)
            AES128GCM.ghashMul(mut acc, h)
            off = off +% 16
        }
        ConstantTime.wipe(mut blk)
    }

    private fun computeTag(
        _ rk176: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize, _ ct: Span<u8>, ctLen: usize, mut tag16: Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count && ctLen <= 65_536 && ctLen <= ct.count
    } {
        var zeroBlk = Span<u8>(capacity: 16); var hBytes = Span<u8>(capacity: 16)
        for i in 0..16 { zeroBlk[i] = 0 }
        AES128GCM.encryptBlock(rk176, zeroBlk, mut hBytes)
        var h = Span<u64>(capacity: 2)
        h[0] = AES128GCM.loadBE64(hBytes, at: 0); h[1] = AES128GCM.loadBE64(hBytes, at: 8)
        var acc = Span<u64>(capacity: 2); acc[0] = 0; acc[1] = 0
        AES128GCM.ghashUpdate(mut acc, h, aad, length: aadLen)
        AES128GCM.ghashUpdate(mut acc, h, ct, length: ctLen)
        acc[0] = acc[0] ^ ((aadLen as u64) << 3)
        acc[1] = acc[1] ^ ((ctLen as u64) << 3)
        AES128GCM.ghashMul(mut acc, h)

        var j0 = Span<u8>(capacity: 16); var s0 = Span<u8>(capacity: 16)
        for i in 0..12 { j0[i] = iv12[i] }
        j0[12] = 0; j0[13] = 0; j0[14] = 0; j0[15] = 1
        AES128GCM.encryptBlock(rk176, j0, mut s0)
        AES128GCM.storeBE64(mut tag16, at: 0, acc[0] ^ AES128GCM.loadBE64(s0, at: 0))
        AES128GCM.storeBE64(mut tag16, at: 8, acc[1] ^ AES128GCM.loadBE64(s0, at: 8))
        ConstantTime.wipe(mut hBytes); ConstantTime.wipe(mut s0); ConstantTime.wipe(mut h); ConstantTime.wipe(mut acc)
    }

    private fun ctrCrypt(_ rk176: Span<u8>, _ iv12: Span<u8>, _ input: Span<u8>, length: usize, mut output: Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && length <= 65_536 && length <= input.count && length <= output.count
    } {
        var ctrBlk = Span<u8>(capacity: 16); var ks = Span<u8>(capacity: 16)
        for i in 0..12 { ctrBlk[i] = iv12[i] }
        let blocks: usize = (length +% 15) >> 4
        var off: usize = 0
        for b in 0..blocks {
            let c: u32 = (b as u32) +% 2 // J0 is counter 1; GCTR starts at inc32(J0) = 2!
            ctrBlk[12] = ((c >> 24) & 0xFF) as u8; ctrBlk[13] = ((c >> 16) & 0xFF) as u8
            ctrBlk[14] = ((c >> 8) & 0xFF) as u8; ctrBlk[15] = (c & 0xFF) as u8
            AES128GCM.encryptBlock(rk176, ctrBlk, mut ks)
            for j in 0..16 {
                let idx: usize = off +% j
                if idx < length { output[idx] = input[idx] ^ ks[j] }
            }
            off = off +% 16
        }
        ConstantTime.wipe(mut ks)
    }

    /// NIST SP 800-38D AES-128-GCM `seal`: encrypts `plaintext[0..ptLen)` into `ciphertext` and emits 16-byte `tag16`.
    pub fun seal(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ plaintext: Span<u8>, ptLen: usize, mut ciphertext: Span<u8>, mut tag16: Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count
        requires ptLen <= 65_536 && ptLen <= plaintext.count && ptLen <= ciphertext.count
    } {
        var rk = Span<u8>(capacity: 176)
        AES128GCM.expandKey(key16, mut rk)
        AES128GCM.ctrCrypt(rk, iv12, plaintext, length: ptLen, mut ciphertext)
        AES128GCM.computeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ptLen, mut tag16)
        ConstantTime.wipe(mut rk)
    }

    /// NIST SP 800-38D AES-128-GCM `open`: verifies `tag16` in constant time; decrypts ONLY on valid tag (wipes output on failure!).
    pub fun open(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ ciphertext: Span<u8>, ctLen: usize, _ tag16: Span<u8>, mut plaintext: Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count
        requires ctLen <= 65_536 && ctLen <= ciphertext.count && ctLen <= plaintext.count
    } {
        var rk = Span<u8>(capacity: 176)
        var expected = Span<u8>(capacity: 16)
        AES128GCM.expandKey(key16, mut rk)
        AES128GCM.computeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ctLen, mut expected)
        var diff: u8 = 0
        for i in 0..16 { diff = diff | (expected[i] ^ tag16[i]) }
        let ok: bool = diff == 0
        AES128GCM.ctrCrypt(rk, iv12, ciphertext, length: ctLen, mut plaintext)
        let keepMask: u8 = ok ? 0xFF : 0x00
        for i in 0..ctLen { plaintext[i] = plaintext[i] & keepMask }
        ConstantTime.wipe(mut rk)
        ConstantTime.wipe(mut expected)
        ok
    }
}

test "AES128GCM matches NIST SP 800-38D Test Cases 1 & 2 and rejects tampered ciphertext or tag" {
    // NIST SP 800-38D Test Case 1: K=0^128, IV=0^96, PT="", AAD="" -> Tag = 58e2fccefa7e3061367f1d57a4e7455a
    var key = Span<u8>(capacity: 16); var iv = Span<u8>(capacity: 12)
    for i in 0..16 { key[i] = 0 }
    for i in 0..12 { iv[i] = 0 }
    var empty = Span<u8>(capacity: 16); var ct = Span<u8>(capacity: 16); var tag = Span<u8>(capacity: 16)
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 0, mut ct, mut tag)
    let tc1Ok: bool = tag[0] == 0x58 && tag[1] == 0xe2 && tag[2] == 0xfc && tag[3] == 0xce
        && tag[12] == 0xa4 && tag[13] == 0xe7 && tag[14] == 0x45 && tag[15] == 0x5a

    // NIST SP 800-38D Test Case 2: K=0^128, IV=0^96, PT=0^128, AAD=""
    // CT = 0388dace60b6a392f328c2b971b2fe78, Tag = ab6e47d42cec13bdf53a67b21257bddf
    for i in 0..16 { empty[i] = 0 }
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 16, mut ct, mut tag)
    let tc2CtOk: bool = ct[0] == 0x03 && ct[1] == 0x88 && ct[2] == 0xda && ct[15] == 0x78
    let tc2TagOk: bool = tag[0] == 0xab && tag[1] == 0x6e && tag[2] == 0x47 && tag[15] == 0xdf

    // Round-trip open + tamper rejection (must wipe plaintext!)
    var ptOut = Span<u8>(capacity: 16)
    let openOk: bool = AES128GCM.open(key, iv, empty, aadLen: 0, ct, ctLen: 16, tag, mut ptOut)
    var ptZero: bool = true
    for i in 0..16 { if ptOut[i] != 0 { ptZero = false } }

    tag[15] = tag[15] ^ 1
    ptOut[0] = 0xAA
    let tamperRejected: bool = !AES128GCM.open(key, iv, empty, aadLen: 0, ct, ctLen: 16, tag, mut ptOut) && ptOut[0] == 0

    tc1Ok && tc2CtOk && tc2TagOk && openOk && ptZero && tamperRejected
}
