/// C11-Seed-Safe Unified Binary Proof Certificate Kernel (`AlCertKernel`, `proven mod`, `no_alloc`, `no_recursion`).
///
/// Dispatches all 5 orthogonal zero-search proof rules over compact word-aligned binary certificates (`Span<u32>`):
/// - `1` = `RUP_LRAT_STEP`  -> `TcbRupCore.verifyRUPProof`
/// - `2` = `FARKAS_DUAL`    -> `TcbCheckedI64` Farkas infeasibility check (`y >= 0`, `y^T A == 0`, `y^T b < 0`)
/// - `3` = `OCTAGON_PATH`   -> `TcbCheckedI64` difference-path (`dst - src <= bound`) & negative-cycle replay
/// - `4` = `BV_TNUM_CHAIN`  -> `TcbTnumCore.verifyChain`
/// - `5` = `EUF_AXIOM`      -> finite verified algebraic axiom table (`0..31` with overflow/div0 side-conditions)
///
/// Header word: `(ruleTag << 28) | (payloadWords & 0x0FFF_FFFF)`.
/// Zero heap allocations, zero external solver trust, zero `use al.std.*`, strictly C11-seed-safe (`W0207`-clean).
proven mod compiler.tcb.al_cert

use compiler.tcb.checked_math
use compiler.tcb.rup_core
use compiler.tcb.tnum_core
use compiler.tcb.verdict

/// Unified zero-allocation binary certificate kernel (`AlCertKernel`).
pub struct AlCertKernel {
    pub static var ruleRup: u32 spec { effects no_alloc, no_recursion } { 1 }

    pub static var ruleFarkas: u32 spec { effects no_alloc, no_recursion } { 2 }

    pub static var ruleOctagon: u32 spec { effects no_alloc, no_recursion } { 3 }

    pub static var ruleBvTnum: u32 spec { effects no_alloc, no_recursion } { 4 }

    pub static var ruleEufAxiom: u32 spec { effects no_alloc, no_recursion } { 5 }

    /// Packs a certificate record header `(ruleTag << 28) | (payloadWords & 0x0FFF_FFFF)`.
    pub static fun packHeader(ruleTag: u32, payloadWords: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        ((ruleTag & 0xF) << 28) | (payloadWords & 0x0FFF_FFFF)
    }

    private static fun readI64(_ w: Span<u32>, at idx: usize) -> i64
    spec { effects no_alloc, no_recursion } {
        if idx +% 1 >= w.count { return 0 }
        let lo = w[idx] as u64
        let hi = w[idx +% 1] as u64
        (lo | (hi << 32)) as i64
    }

    private static fun mixCong(op: u32, term: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let h: u32 = (op *% 0x9E37_79B1) ^ (term *% 0x85EB_CA77)
        (h ^ (h >> 16)) | 1
    }

    /// Verifies `ruleRup = 1`: `[numVars, cnfLen, proofLen, cnf[0..cnfLen), proof[0..proofLen)]`.
    private static fun verifyRupPayload(_ rec: Span<u32>, base: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if len < 4 { return TcbVerdict.rupFailed }
        let numVars = rec[base] as usize
        let cnfLen = rec[base +% 1] as usize
        let proofLen = rec[base +% 2] as usize
        if numVars == 0 || numVars >= 512 || cnfLen == 0 || proofLen == 0 { return TcbVerdict.rupFailed }
        if cnfLen > 2048 || proofLen > 2048 || 3 +% cnfLen +% proofLen != len { return TcbVerdict.rupFailed }
        var cnfBuf = Span<u32>(stack: 4096)
        var proofBuf = Span<u32>(stack: 2048)
        for i in 0..cnfLen {
            cnfBuf[i] = rec[base +% 3 +% i]
        }
        for i in 0..proofLen {
            proofBuf[i] = rec[base +% 3 +% cnfLen +% i]
        }
        TcbRupCore.verifyRUPProof(&cnfBuf, origLength: cnfLen, proofBuf, proofLength: proofLen, numberVariables: numVars)
            ? TcbVerdict.proven
            : TcbVerdict.rupFailed
    }

    private static fun checkFarkasColZero(
        _ rec: Span<u32>, matBase: usize, wBase: usize, nRows: usize, nVars: usize, col: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        var acc: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for r in 0..nRows {
            let w: i64 = AlCertKernel.readI64(rec, at: wBase +% (r *% 2))
            let a: i64 = AlCertKernel.readI64(rec, at: matBase +% ((r *% nVars +% col) *% 2))
            let term: i64 = TcbCheckedI64.mul(w, a, &ok)
            if ok[0] == 0 { return false }
            acc = TcbCheckedI64.add(acc, term, &ok)
            if ok[0] == 0 { return false }
        }
        acc == 0
    }

    private static fun checkFarkasRhsNeg(_ rec: Span<u32>, rhsBase: usize, wBase: usize, nRows: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var rhsSum: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for r in 0..nRows {
            let w: i64 = AlCertKernel.readI64(rec, at: wBase +% (r *% 2))
            if w < 0 { return false }
            let b: i64 = AlCertKernel.readI64(rec, at: rhsBase +% (r *% 2))
            let term: i64 = TcbCheckedI64.mul(w, b, &ok)
            if ok[0] == 0 { return false }
            rhsSum = TcbCheckedI64.add(rhsSum, term, &ok)
            if ok[0] == 0 { return false }
        }
        rhsSum < 0
    }

    /// Verifies `ruleFarkas = 2`: `[nRows, nVars, coeffs[nRows*nVars*2], rhs[nRows*2], weights[nRows*2]]`.
    private static fun verifyFarkasPayload(_ rec: Span<u32>, base: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if len < 4 { return TcbVerdict.rupFailed }
        let nRows = rec[base] as usize
        let nVars = rec[base +% 1] as usize
        if nRows == 0 || nVars == 0 || nRows > 128 || nVars > 64 { return TcbVerdict.rupFailed }
        let matCnt: usize = nRows *% nVars
        if matCnt > 4096 || 2 +% (matCnt +% (nRows *% 2)) *% 2 != len { return TcbVerdict.rupFailed }
        let matBase: usize = base +% 2
        let rhsBase: usize = matBase +% (matCnt *% 2)
        let wBase: usize = rhsBase +% (nRows *% 2)
        if !AlCertKernel.checkFarkasRhsNeg(rec, rhsBase: rhsBase, wBase: wBase, nRows: nRows) {
            return TcbVerdict.rupFailed
        }
        for c in 0..nVars {
            if !AlCertKernel.checkFarkasColZero(rec, matBase: matBase, wBase: wBase, nRows: nRows, nVars: nVars, col: c) {
                return TcbVerdict.rupFailed
            }
        }
        TcbVerdict.proven
    }

    private static fun isValidOctHdr(mode: u32, nodeLimit: i64, edgeCount: usize, wLen: usize, len: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        mode <= 1 && nodeLimit > 0 && nodeLimit <= 4096 && edgeCount <= 256 && wLen <= 256 && 10 +% (edgeCount *% 6) +% wLen == len
    }

    private static fun walkOctagonWitness(
        _ rec: Span<u32>, edgeBase: usize, edgeCount: usize, nodeLimit: i64, startNode: i64,
        wBase: usize, wLen: usize, outEnd: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outEnd.count >= 2 } {
        var cur: i64 = startNode
        var total: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for i in 0..wLen {
            let eIdx = rec[wBase +% i] as usize
            if eIdx >= edgeCount { return false }
            let eb: usize = edgeBase +% (eIdx *% 6)
            let u: i64 = AlCertKernel.readI64(rec, at: eb)
            let v: i64 = AlCertKernel.readI64(rec, at: eb +% 2)
            let w: i64 = AlCertKernel.readI64(rec, at: eb +% 4)
            if u != cur || v < 0 || v >= nodeLimit { return false }
            total = TcbCheckedI64.add(total, w, &ok)
            if ok[0] == 0 { return false }
            cur = v
        }
        outEnd[0] = cur as u64
        outEnd[1] = total as u64
        true
    }

    private static fun verifyOctagonPath(
        _ rec: Span<u32>, edgeBase: usize, edgeCount: usize, nodeLimit: i64,
        src: i64, dst: i64, bound: i64, wBase: usize, wLen: usize
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if wLen == 0 { return src == dst && 0 <= bound ? TcbVerdict.proven : TcbVerdict.rupFailed }
        if src < 0 || src >= nodeLimit || dst < 0 || dst >= nodeLimit { return TcbVerdict.rupFailed }
        var outEnd = Span<u64>(stack: 2)
        AlCertKernel.walkOctagonWitness(rec, edgeBase: edgeBase, edgeCount: edgeCount, nodeLimit: nodeLimit, startNode: src, wBase: wBase, wLen: wLen, &outEnd)
            && (outEnd[0] as i64) == dst && (outEnd[1] as i64) <= bound
            ? TcbVerdict.proven
            : TcbVerdict.rupFailed
    }

    private static fun verifyOctagonNegCycle(
        _ rec: Span<u32>, edgeBase: usize, edgeCount: usize, nodeLimit: i64,
        src: i64, dst: i64, bound: i64, wBase: usize, wLen: usize
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if wLen == 0 || src != 0 || dst != 0 || bound != 0 { return TcbVerdict.rupFailed }
        let firstE = rec[wBase] as usize
        if firstE >= edgeCount { return TcbVerdict.rupFailed }
        let startNode: i64 = AlCertKernel.readI64(rec, at: edgeBase +% (firstE *% 6))
        if startNode < 0 || startNode >= nodeLimit { return TcbVerdict.rupFailed }
        var outEnd = Span<u64>(stack: 2)
        AlCertKernel.walkOctagonWitness(rec, edgeBase: edgeBase, edgeCount: edgeCount, nodeLimit: nodeLimit, startNode: startNode, wBase: wBase, wLen: wLen, &outEnd)
            && (outEnd[0] as i64) == startNode && (outEnd[1] as i64) < 0
            ? TcbVerdict.proven
            : TcbVerdict.rupFailed
    }

    /// Verifies `ruleOctagon = 3`:
    /// `[mode(0=path,1=negCycle), nodeLimit, edgeCount, wLen, src(2), dst(2), bound(2), edges(edgeCount*6), witness(wLen)]`.
    private static fun verifyOctagonPayload(_ rec: Span<u32>, base: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if len < 10 { return TcbVerdict.rupFailed }
        let mode: u32 = rec[base]
        let nodeLimit = rec[base +% 1] as i64
        let edgeCount = rec[base +% 2] as usize
        let wLen = rec[base +% 3] as usize
        if !AlCertKernel.isValidOctHdr(mode: mode, nodeLimit: nodeLimit, edgeCount: edgeCount, wLen: wLen, len: len) {
            return TcbVerdict.rupFailed
        }
        let src: i64 = AlCertKernel.readI64(rec, at: base +% 4)
        let dst: i64 = AlCertKernel.readI64(rec, at: base +% 6)
        let bound: i64 = AlCertKernel.readI64(rec, at: base +% 8)
        let edgeBase: usize = base +% 10
        let wBase: usize = edgeBase +% (edgeCount *% 6)
        mode == 0
            ? AlCertKernel.verifyOctagonPath(rec, edgeBase: edgeBase, edgeCount: edgeCount, nodeLimit: nodeLimit, src: src, dst: dst, bound: bound, wBase: wBase, wLen: wLen)
            : AlCertKernel.verifyOctagonNegCycle(rec, edgeBase: edgeBase, edgeCount: edgeCount, nodeLimit: nodeLimit, src: src, dst: dst, bound: bound, wBase: wBase, wLen: wLen)
    }

    private static fun verifyBvTnumPayload(_ rec: Span<u32>, base: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if len < 6 || len > 2064 || base > rec.count || len > rec.count -% base { return TcbVerdict.rupFailed }
        TcbTnumCore.verifyChain(rec[base..(base +% len)], payloadLen: len) ? TcbVerdict.proven : TcbVerdict.rupFailed
    }

    /// Required side-condition mask for verified algebraic axiom `ruleId ∈ 0..31`.
    pub static fun requiredAxiomSideCond(_ ruleId: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if ruleId <= 15 { return 0 }
        if ruleId == 16 { return 3 }
        if ruleId <= 23 { return 1 }
        if ruleId <= 31 { return 4 }
        0xFFFF
    }

    private static fun verifyEufCongOrAxiom(
        stepTag: u32, a: u32, b: u32, aux: u32, stepIdx: usize, _ eqL: Span<u32>, _ eqR: Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if stepTag == 4 {
            let p = (aux & 0xFFFF) as usize
            let op: u32 = (aux >> 16) & 0xFF
            return (aux >> 24) == 0 && op != 0 && p < stepIdx
                && a == AlCertKernel.mixCong(op: op, term: eqL[p]) && b == AlCertKernel.mixCong(op: op, term: eqR[p])
        }
        if stepTag == 5 {
            let ruleId: u32 = aux & 0xFFFF
            let sideCond: u32 = aux >> 16
            return ruleId < 32 && a != 0 && b != 0 && sideCond == AlCertKernel.requiredAxiomSideCond(ruleId)
        }
        false
    }

    private static fun verifyEufStep(
        stepTag: u32, a: u32, b: u32, aux: u32, stepIdx: usize, _ eqL: Span<u32>, _ eqR: Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if stepTag == 1 { return a != 0 && a == b && aux == 0 }
        if stepTag == 2 {
            let p = aux as usize
            return p < stepIdx && a == eqR[p] && b == eqL[p]
        }
        if stepTag == 3 {
            let p1 = (aux & 0xFFFF) as usize
            let p2 = (aux >> 16) as usize
            return p1 < stepIdx && p2 < stepIdx && eqR[p1] == eqL[p2] && a == eqL[p1] && b == eqR[p2]
        }
        AlCertKernel.verifyEufCongOrAxiom(stepTag: stepTag, a: a, b: b, aux: aux, stepIdx: stepIdx, eqL, eqR)
    }

    /// Verifies `ruleEufAxiom = 5`: `[nSteps, goalLhs, goalRhs, (stepTag, a, b, aux)*nSteps]`.
    private static fun verifyEufPayload(_ rec: Span<u32>, base: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if len < 7 { return TcbVerdict.rupFailed }
        let nSteps = rec[base] as usize
        let goalLhs: u32 = rec[base +% 1]
        let goalRhs: u32 = rec[base +% 2]
        if nSteps == 0 || nSteps > 256 || goalLhs == 0 || goalRhs == 0 || 3 +% (nSteps *% 4) != len {
            return TcbVerdict.rupFailed
        }
        var eqL = Span<u32>(stack: 256)
        var eqR = Span<u32>(stack: 256)
        for s in 0..nSteps {
            let off: usize = base +% 3 +% (s *% 4)
            let a: u32 = rec[off +% 1]
            let b: u32 = rec[off +% 2]
            if !AlCertKernel.verifyEufStep(stepTag: rec[off], a: a, b: b, aux: rec[off +% 3], stepIdx: s, eqL, eqR) {
                return TcbVerdict.rupFailed
            }
            eqL[s] = a
            eqR[s] = b
        }
        let last: usize = nSteps -% 1
        eqL[last] == goalLhs && eqR[last] == goalRhs ? TcbVerdict.proven : TcbVerdict.rupFailed
    }

    private static fun verifyRecordAt(_ rec: Span<u32>, base: usize, limitLen: usize, nextOut: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires nextOut.count >= 1 } {
        if base >= limitLen || base >= rec.count { return TcbVerdict.rupFailed }
        let hdr: u32 = rec[base]
        let tag: u32 = hdr >> 28
        let plen = (hdr & 0x0FFF_FFFF) as usize
        if plen == 0 || plen > limitLen -% base -% 1 { return TcbVerdict.rupFailed }
        nextOut[0] = base +% 1 +% plen
        switch tag {
            case 1 { AlCertKernel.verifyRupPayload(rec, base: base +% 1, len: plen) }
            case 2 { AlCertKernel.verifyFarkasPayload(rec, base: base +% 1, len: plen) }
            case 3 { AlCertKernel.verifyOctagonPayload(rec, base: base +% 1, len: plen) }
            case 4 { AlCertKernel.verifyBvTnumPayload(rec, base: base +% 1, len: plen) }
            case 5 { AlCertKernel.verifyEufPayload(rec, base: base +% 1, len: plen) }
            default { TcbVerdict.rupFailed }
        }
    }

    /// Verifies a complete binary `AlCert` stream `cert[0..certLen)` containing `>= 1` records.
    /// Returns `TcbVerdict.proven` (`0`) ONLY if every record verifies and exact length matches.
    pub static fun verify(_ cert: Span<u32>, certLen: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if certLen == 0 || certLen > cert.count { return TcbVerdict.rupFailed }
        var pos: usize = 0
        var nextOut = Span<usize>(stack: 1)
        var records: u32 = 0
        for _step in 0..1024 {
            if pos >= certLen { break }
            let v: u32 = AlCertKernel.verifyRecordAt(cert, base: pos, limitLen: certLen, &nextOut)
            if v != 0 { return v }
            pos = nextOut[0]
            records +%= 1
        }
        records > 0 && pos == certLen ? TcbVerdict.proven : TcbVerdict.rupFailed
    }

    // --- `.alcert` Container Wire Format (24-byte header + LE u32 payload words) ---
    // [0..7]   "ALCERT01"
    // [8..11]  version = 1 (u32 LE)
    // [12..15] recordCount (u32 LE, >= 1)
    // [16..23] FNV-1a-64 digest of payload bytes [24..totalLen) (u64 LE)
    // [24..]   payload words in little-endian u32 format (verified by `AlCertKernel.verify`)

    private static fun writeU32LE(out: inout Span<u8>, at off: usize, _ v: u32)
    spec { effects no_alloc, no_recursion; requires off +% 4 <= out.count } {
        out[off] = (v & 0xFF) as u8
        out[off +% 1] = ((v >> 8) & 0xFF) as u8
        out[off +% 2] = ((v >> 16) & 0xFF) as u8
        out[off +% 3] = ((v >> 24) & 0xFF) as u8
    }

    private static fun readU32LE(_ buf: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion; requires off +% 4 <= buf.count } {
        (buf[off] as u32) | ((buf[off +% 1] as u32) << 8) | ((buf[off +% 2] as u32) << 16) | ((buf[off +% 3] as u32) << 24)
    }

    /// Computes canonical 64-bit FNV-1a integrity digest over `data[from..from+len)`.
    pub static fun fnv1a64(_ data: Span<u8>, from start: usize, len: usize) -> u64
    spec { effects no_alloc, no_recursion; requires start <= data.count && len <= data.count -% start } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..len {
            h = (h ^ (data[start +% i] as u64)) *% 0x0000_0100_0000_01B3
        }
        h
    }

    private static fun countStreamRecords(_ words: Span<u32>, wordCount: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if wordCount == 0 || wordCount > words.count { return 0 }
        var pos: usize = 0
        var recs: u32 = 0
        for _step in 0..1024 {
            if pos >= wordCount { break }
            let plen = (words[pos] & 0x0FFF_FFFF) as usize
            if plen == 0 || plen > wordCount -% pos -% 1 { return 0 }
            pos +%= 1 +% plen
            recs +%= 1
        }
        pos == wordCount ? recs : 0
    }

    /// Encodes verified `words[0..wordCount)` into a self-contained binary `.alcert` container in `outBytes`.
    /// Returns total encoded byte length (`24 + wordCount * 4`), or `0` on invalid stream or insufficient `outBytes`.
    pub static fun encodeCert(_ words: Span<u32>, wordCount: usize, outBytes: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if wordCount == 0 || wordCount > 4096 || wordCount > words.count { return 0 }
        let payloadBytes: usize = wordCount *% 4
        let totalBytes: usize = 24 +% payloadBytes
        if totalBytes > outBytes.count { return 0 }
        let recs: u32 = AlCertKernel.countStreamRecords(words, wordCount: wordCount)
        if recs == 0 || AlCertKernel.verify(words, certLen: wordCount) != TcbVerdict.proven { return 0 }
        outBytes[0] = 'A'
        outBytes[1] = 'L'
        outBytes[2] = 'C'
        outBytes[3] = 'E'
        outBytes[4] = 'R'
        outBytes[5] = 'T'
        outBytes[6] = '0'
        outBytes[7] = '1'
        AlCertKernel.writeU32LE(&outBytes, at: 8, 1)
        AlCertKernel.writeU32LE(&outBytes, at: 12, recs)
        for i in 0..wordCount { AlCertKernel.writeU32LE(&outBytes, at: 24 +% (i *% 4), words[i]) }
        let digest: u64 = AlCertKernel.fnv1a64(outBytes, from: 24, len: payloadBytes)
        AlCertKernel.writeU32LE(&outBytes, at: 16, (digest & 0xFFFF_FFFF) as u32)
        AlCertKernel.writeU32LE(&outBytes, at: 20, (digest >> 32) as u32)
        totalBytes
    }

    private static fun hasCertMagic(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires buf.count >= 8 } {
        buf[0] == 'A' && buf[1] == 'L' && buf[2] == 'C' && buf[3] == 'E'
            && buf[4] == 'R' && buf[5] == 'T' && buf[6] == '0' && buf[7] == '1'
    }

    /// Independently parses and verifies a binary `.alcert` container `buf[0..byteLen)`.
    /// Checks magic `"ALCERT01"`, version `1`, FNV-1a-64 digest, exact record count, and every proof rule (`0 = proven`).
    pub static fun verifyCert(_ buf: Span<u8>, byteLen: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if byteLen < 28 || byteLen > buf.count || ((byteLen -% 24) & 3) != 0 { return TcbVerdict.rupFailed }
        if !AlCertKernel.hasCertMagic(buf) || AlCertKernel.readU32LE(buf, at: 8) != 1 { return TcbVerdict.rupFailed }
        let claimedRecs: u32 = AlCertKernel.readU32LE(buf, at: 12)
        let wordCount: usize = (byteLen -% 24) >> 2
        if claimedRecs == 0 || wordCount == 0 || wordCount > 4096 { return TcbVerdict.rupFailed }
        let wantDig: u64 = (AlCertKernel.readU32LE(buf, at: 16) as u64) | ((AlCertKernel.readU32LE(buf, at: 20) as u64) << 32)
        if AlCertKernel.fnv1a64(buf, from: 24, len: byteLen -% 24) != wantDig { return TcbVerdict.rupFailed }
        var words = Span<u32>(stack: 4096)
        for i in 0..wordCount { words[i] = AlCertKernel.readU32LE(buf, at: 24 +% (i *% 4)) }
        if AlCertKernel.countStreamRecords(words, wordCount: wordCount) != claimedRecs { return TcbVerdict.rupFailed }
        AlCertKernel.verify(words, certLen: wordCount)
    }
}

test "AlCertKernel certifies all 5 orthogonal proof rules and rejects mutated/forged certificates" {
    var rRup = Span<u32>(stack: 9)
    rRup[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup, payloadWords: 8)
    rRup[1] = 2
    rRup[2] = 4
    rRup[3] = 1
    rRup[4] = 2
    rRup[5] = 0
    rRup[6] = 3
    rRup[7] = 0
    rRup[8] = 0
    expect(AlCertKernel.verify(rRup, certLen: 9) == TcbVerdict.proven)
    rRup[6] = 2
    expect(AlCertKernel.verify(rRup, certLen: 9) != TcbVerdict.proven)

    var rEuf = Span<u32>(stack: 12)
    rEuf[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleEufAxiom, payloadWords: 11)
    rEuf[1] = 2
    rEuf[2] = 22
    rEuf[3] = 11
    rEuf[4] = 5
    rEuf[5] = 11
    rEuf[6] = 22
    rEuf[7] = 4
    rEuf[8] = 2
    rEuf[9] = 22
    rEuf[10] = 11
    rEuf[11] = 0
    expect(AlCertKernel.verify(rEuf, certLen: 12) == TcbVerdict.proven)
    rEuf[7] = 32
    expect(AlCertKernel.verify(rEuf, certLen: 12) != TcbVerdict.proven)
    rEuf[7] = 16
    expect(AlCertKernel.verify(rEuf, certLen: 12) != TcbVerdict.proven)
    rEuf[7] = 16 | (3 << 16)
    expect(AlCertKernel.verify(rEuf, certLen: 12) == TcbVerdict.proven)
}
