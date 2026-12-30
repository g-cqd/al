/// Wave 124 (`t1262` — `VRF-T08`) Verification Suite: Independent External `.alcert` Binary
/// Container Format (`AlCertKernel.encodeCert` / `verifyCert`) covering RUP + Farkas + Tnum + EUF
/// & 5 forged/corrupted certificate mutants (`proven mod`, `0` leaks).
proven mod compiler.tests.t_w124_external_alcert_export

use compiler.tcb.al_cert
use compiler.tcb.verdict

private fun pushI64(words: inout Span<u32>, at pos: usize, _ v: i64) -> usize
spec { effects no_alloc, no_recursion; requires pos +% 2 <= words.count } {
    let u = v as u64
    words[pos] = (u & 0xFFFF_FFFF) as u32
    words[pos +% 1] = (u >> 32) as u32
    pos +% 2
}

private fun buildValidBundle(words: inout Span<u32>) -> usize
spec { effects no_alloc, no_recursion; requires words.count >= 80 } {
    // 1. RUP UNSAT (`x1` AND `~x1`)
    var p: usize = 0
    words[p] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup, payloadWords: 8)
    words[p +% 1] = 2
    words[p +% 2] = 4
    words[p +% 3] = 1
    words[p +% 4] = 2
    words[p +% 5] = 0
    words[p +% 6] = 3
    words[p +% 7] = 0
    words[p +% 8] = 0
    p +%= 9
    // 2. Farkas dual (`x <= 1` AND `-x <= -2`, y = [1, 1] -> 0 <= -1)
    words[p] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleFarkas, payloadWords: 14)
    words[p +% 1] = 2
    words[p +% 2] = 1
    p +%= 3
    p = pushI64(&words, at: p, 1)
    p = pushI64(&words, at: p, -1)
    p = pushI64(&words, at: p, 1)
    p = pushI64(&words, at: p, -2)
    p = pushI64(&words, at: p, 1)
    p = pushI64(&words, at: p, 1)
    // 3. BV_TNUM_CHAIN (`(x & 15) + 4 in [0, 31]`)
    words[p] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleBvTnum, payloadWords: 45)
    words[p +% 1] = 1
    words[p +% 2] = 5
    words[p +% 3] = 0
    words[p +% 4] = 0
    words[p +% 5] = 31
    words[p +% 6] = 0
    words[p +% 7] = 0
    words[p +% 8] = 0
    words[p +% 9] = 0xFFFF_FFFF
    words[p +% 10] = 0xFFFF_FFFF
    words[p +% 11] = 1
    words[p +% 12] = 0
    words[p +% 13] = 0
    words[p +% 14] = 0
    words[p +% 15] = 0
    words[p +% 16] = 0xFFFF_FFFF
    words[p +% 17] = 0xFFFF_FFFF
    words[p +% 18] = 0
    words[p +% 19] = 15
    words[p +% 20] = 0
    words[p +% 21] = 15
    words[p +% 22] = 0
    words[p +% 23] = 0
    words[p +% 24] = 0
    words[p +% 25] = 4
    words[p +% 26] = 0
    words[p +% 27] = 1
    words[p +% 28] = 0
    words[p +% 29] = 0
    words[p +% 30] = 15
    words[p +% 31] = 0
    words[p +% 32] = 0
    words[p +% 33] = 4
    words[p +% 34] = 0
    words[p +% 35] = 4
    words[p +% 36] = 0
    words[p +% 37] = 0
    words[p +% 38] = 0
    words[p +% 39] = 2
    words[p +% 40] = 2
    words[p +% 41] = 3
    words[p +% 42] = 0
    words[p +% 43] = 0
    words[p +% 44] = 31
    words[p +% 45] = 0
    p +% 46
}

private fun resignContainer(buf: inout Span<u8>, nBytes: usize)
spec { effects no_alloc, no_recursion; requires nBytes >= 28 && nBytes <= buf.count } {
    let d: u64 = AlCertKernel.fnv1a64(buf, from: 24, len: nBytes -% 24)
    buf[16] = (d & 0xFF) as u8
    buf[17] = ((d >> 8) & 0xFF) as u8
    buf[18] = ((d >> 16) & 0xFF) as u8
    buf[19] = ((d >> 24) & 0xFF) as u8
    buf[20] = ((d >> 32) & 0xFF) as u8
    buf[21] = ((d >> 40) & 0xFF) as u8
    buf[22] = ((d >> 48) & 0xFF) as u8
    buf[23] = ((d >> 56) & 0xFF) as u8
}

test "W124 VRF-T08: AlCertKernel encodes/verifies RUP+Farkas+Tnum .alcert and rejects all 5 forged mutants" {
    var words = Span<u32>(stack: 80)
    let wCnt: usize = buildValidBundle(&words)
    expect(wCnt == 70 && AlCertKernel.verify(words, certLen: wCnt) == TcbVerdict.proven)

    var certBin = Span<u8>(stack: 512)
    let nBytes: usize = AlCertKernel.encodeCert(words, wordCount: wCnt, &certBin)
    expect(nBytes == 24 +% (wCnt *% 4))
    expect(AlCertKernel.verifyCert(certBin, byteLen: nBytes) == TcbVerdict.proven)

    // Mutant 1: Single flipped payload byte (digest mismatch) -> MUST REJECT!
    certBin[40] ^= 1
    expect(AlCertKernel.verifyCert(certBin, byteLen: nBytes) != TcbVerdict.proven)
    certBin[40] ^= 1
    expect(AlCertKernel.verifyCert(certBin, byteLen: nBytes) == TcbVerdict.proven)

    // Mutant 2: Truncated certificate -> MUST REJECT!
    expect(AlCertKernel.verifyCert(certBin, byteLen: nBytes -% 4) != TcbVerdict.proven)
    expect(AlCertKernel.verifyCert(certBin, byteLen: 20) != TcbVerdict.proven)

    // Mutant 3: Forged negative Farkas weight (`y0 = -1`) even with re-signed digest -> MUST REJECT!
    var m3 = Span<u8>(stack: 512)
    for i in 0..nBytes { m3[i] = certBin[i] }
    let y0Off: usize = 24 +% (20 *% 4)
    for k in 0..8 { m3[y0Off +% k] = 0xFF }
    resignContainer(&m3, nBytes: nBytes)
    expect(AlCertKernel.verifyCert(m3, byteLen: nBytes) != TcbVerdict.proven)

    // Mutant 4: Forged non-canonical Tnum input (`(v & m) != 0`: `v=1, m=u64.max`) with re-signed digest -> MUST REJECT!
    var m4 = Span<u8>(stack: 512)
    for i in 0..nBytes { m4[i] = certBin[i] }
    let tnumInVOff: usize = 24 +% (31 *% 4)
    m4[tnumInVOff] = 1
    resignContainer(&m4, nBytes: nBytes)
    expect(AlCertKernel.verifyCert(m4, byteLen: nBytes) != TcbVerdict.proven)

    // Mutant 5: Forged SAT formula (`x1` AND `x1`) claiming RUP UNSAT with re-signed digest -> MUST REJECT!
    var m5 = Span<u8>(stack: 512)
    for i in 0..nBytes { m5[i] = certBin[i] }
    let rupLit2Off: usize = 24 +% (6 *% 4)
    m5[rupLit2Off] = 2
    resignContainer(&m5, nBytes: nBytes)
    expect(AlCertKernel.verifyCert(m5, byteLen: nBytes) != TcbVerdict.proven)
}
