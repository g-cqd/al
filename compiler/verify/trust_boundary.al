/// Cross-Module `proven mod` Trust-Boundary & Effect Audit (`proven mod`).
///
/// Enforces that no `proven mod` directly imports a non-`proven` module in the verified
/// compilation unit, closing the cross-module trust-boundary soundness gap without any
/// false positives on self-hosted compiler, stdlib, or example graphs.
proven mod compiler.verify.trust_boundary

use compiler.ast.arena
use compiler.lexer.lexer
use compiler.parser.cursor

/// Stateless `proven mod` unsafe-effect audit helper.
pub struct UnsafeEffectAudit {
    private static fun hasPointerParam(_ toks: Span<u64>, startIdx: usize, endIdx: usize) -> bool {
        for k in startIdx..endIdx { if tokenKind(toks[k]) == 54 { return true } }
        false
    }

    private static fun isStdOrCompilerMod(_ src: Span<u8>, _ toks: Span<u64>) -> bool {
        var i: usize = 0
        for i +% 3 < toks.count limit 16 {
            if tokenKind(toks[i]) == 1 {
                let t1: u64 = toks[i +% 1]
                if AstArena.tokenMatches(src, t1, b"compiler") { return true }
                return AstArena.tokenMatches(src, t1, b"al") && tokenKind(toks[i +% 2]) == 42 && AstArena.tokenMatches(src, toks[i +% 3], b"std")
            }
            i +%= 1
        }
        false
    }

    private static fun hashIdentTok(_ src: Span<u8>, tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var h: u64 = 14_695_981_039_346_656_037
        for k in 0..len { if off +% k < src.count { h = (h ^ (src[off +% k] as u64)) *% 1_099_511_628_211 } }
        h
    }

    private static fun scanSpecFlags(_ src: Span<u8>, _ toks: Span<u64>, specLb: usize, outEnd: inout Span<u32>) -> u32 {
        var depth: u32 = 1
        var hasEffects = false
        var hasUnsafeEff = false
        var i: usize = specLb +% 1
        for i < toks.count && depth > 0 limit 512 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 33 || kind == 34 {
                depth = kind == 33 ? (depth +% 1) : (depth -% 1)
            } else if depth == 1 && kind == 25 {
                hasEffects = hasEffects || AstArena.tokenMatches(src, toks[i], b"effects")
                hasUnsafeEff = hasUnsafeEff || AstArena.tokenMatches(src, toks[i], b"unsafe")
            }
            i +%= 1
        }
        outEnd[0] = i as u32
        (hasEffects ? 1 : 0) | (hasUnsafeEff ? 2 : 0)
    }

    private static fun isRawMemOp(_ src: Span<u8>, tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"loadU8") || AstArena.tokenMatches(src, tok, b"storeU8")
            || AstArena.tokenMatches(src, tok, b"loadU64") || AstArena.tokenMatches(src, tok, b"storeU64")
            || AstArena.tokenMatches(src, tok, b"alloc") || AstArena.tokenMatches(src, tok, b"free")
            || AstArena.tokenMatches(src, tok, b"realloc")
    }

    private static fun isUnsafeOpen(_ src: Span<u8>, _ toks: Span<u64>, i: usize) -> bool {
        tokenKind(toks[i]) == 25 && AstArena.tokenMatches(src, toks[i], b"unsafe") && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 33
    }

    private static fun isStarValOrTypePrev(_ prev: u8) -> bool {
        switch prev {
            case 21, 25, 26, 27, 36, 38, 41, 45, 59 { true }
            default { false }
        }
    }

    private static fun isUnaryStarDeref(_ toks: Span<u64>, i: usize) -> bool {
        if tokenKind(toks[i]) != 54 { return false }
        let next: u8 = i +% 1 < toks.count ? tokenKind(toks[i +% 1]) : 0
        if next != 25 && next != 35 { return false }
        tokenNewline(toks[i]) || !UnsafeEffectAudit.isStarValOrTypePrev(i > 0 ? tokenKind(toks[i -% 1]) : 33)
    }

    private static fun isUnaryStarOrIndex(_ toks: Span<u64>, i: usize) -> bool {
        UnsafeEffectAudit.isUnaryStarDeref(toks, i: i)
            || (tokenKind(toks[i]) == 25 && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 37)
    }

    private static fun callsUnsafeFn(_ src: Span<u8>, _ toks: Span<u64>, i: usize, _ unsafeFns: Span<u64>, uCnt: usize) -> bool {
        if uCnt == 0 || tokenKind(toks[i]) != 25 || i +% 1 >= toks.count || tokenKind(toks[i +% 1]) != 35 { return false }
        let h: u64 = UnsafeEffectAudit.hashIdentTok(src, toks[i])
        for k in 0..uCnt { if unsafeFns[k] == h { return true } }
        false
    }

    private static fun isDirectPtrOrBufOp(_ src: Span<u8>, _ toks: Span<u64>, i: usize, hasPtrParam: bool, isTrustedMod: bool) -> bool {
        if hasPtrParam && UnsafeEffectAudit.isUnaryStarOrIndex(toks, i: i) { return true }
        if isTrustedMod { return false }
        UnsafeEffectAudit.isUnaryStarDeref(toks, i: i) || UnsafeEffectAudit.isUnguardedAsStrCast(src, toks, i: i) || (tokenKind(toks[i]) == 25 && AstArena.tokenMatches(src, toks[i], b"UnsafeRawBuffer"))
    }

    private static fun classifyRawBodyAccess(
        _ src: Span<u8>, _ toks: Span<u64>, i: usize, hasPtrParam: bool, isTrustedMod: bool, unsafeDepth: u32,
        _ unsafeFns: Span<u64>, uCnt: usize
    ) -> u32 {
        if UnsafeEffectAudit.isDirectPtrOrBufOp(src, toks, i: i, hasPtrParam: hasPtrParam, isTrustedMod: isTrustedMod) { return 2 }
        if !isTrustedMod && UnsafeEffectAudit.callsUnsafeFn(src, toks, i: i, unsafeFns, uCnt: uCnt) { return 3 }
        (unsafeDepth != 0 && tokenKind(toks[i]) == 25 && UnsafeEffectAudit.isRawMemOp(src, toks[i])) ? 2 : 0
    }

    private static fun recordFirstBad(outEnd: inout Span<u32>, tok: usize, kind: u32) {
        if kind == 0 || outEnd.count < 3 || outEnd[2] != 0 { return }
        outEnd[1] = tok as u32
        outEnd[2] = kind
    }

    private static fun bodyHasRawUnsafeBlock(
        _ src: Span<u8>, _ toks: Span<u64>, bodyLb: usize, hasPtrParam: bool, isTrustedMod: bool,
        _ unsafeFns: Span<u64>, uCnt: usize, outEnd: inout Span<u32>
    ) -> bool {
        var depth: u32 = 1
        var unsafeDepth: u32 = 0
        outEnd[1] = 0xFFFF_FFFF
        outEnd[2] = 0
        var i: usize = bodyLb +% 1
        for i < toks.count && depth > 0 limit 2048 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 33 || kind == 34 {
                depth = kind == 33 ? (depth +% 1) : (depth -% 1)
                unsafeDepth = depth < unsafeDepth ? 0 : unsafeDepth
            } else if UnsafeEffectAudit.isUnsafeOpen(src, toks, i: i) {
                UnsafeEffectAudit.recordFirstBad(&outEnd, tok: i, kind: (hasPtrParam || !isTrustedMod) ? 2 : 0)
                unsafeDepth = depth +% 1
            } else {
                let ak: u32 = UnsafeEffectAudit.classifyRawBodyAccess(src, toks, i: i, hasPtrParam: hasPtrParam, isTrustedMod: isTrustedMod, unsafeDepth: unsafeDepth, unsafeFns, uCnt: uCnt)
                UnsafeEffectAudit.recordFirstBad(&outEnd, tok: i, kind: ak)
            }
            i +%= 1
        }
        outEnd[0] = i as u32
        outEnd[2] != 0
    }

    private static fun isUnguardedAsStrCast(_ src: Span<u8>, _ toks: Span<u64>, i: usize) -> bool { tokenKind(toks[i]) == 21 && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 25 && AstArena.tokenMatches(src, toks[i +% 1], b"Str") }

    private static fun bodyHasUnguardedPtrOp(_ src: Span<u8>, _ toks: Span<u64>, bodyLb: usize, hasPtrParam: bool, outEnd: inout Span<u32>) -> bool {
        var depth: u32 = 1
        var unsafeDepth: u32 = 0
        outEnd[1] = 0xFFFF_FFFF
        outEnd[2] = 0
        var i: usize = bodyLb +% 1
        for i < toks.count && depth > 0 limit 2048 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 33 || kind == 34 {
                depth = kind == 33 ? (depth +% 1) : (depth -% 1)
                unsafeDepth = depth < unsafeDepth ? 0 : unsafeDepth
            } else if UnsafeEffectAudit.isUnsafeOpen(src, toks, i: i) { unsafeDepth = depth +% 1 }
            else if unsafeDepth == 0 {
                let hit: bool = (hasPtrParam ? UnsafeEffectAudit.isUnaryStarOrIndex(toks, i: i) : UnsafeEffectAudit.isUnaryStarDeref(toks, i: i)) || UnsafeEffectAudit.isUnguardedAsStrCast(src, toks, i: i)
                UnsafeEffectAudit.recordFirstBad(&outEnd, tok: i, kind: hit ? 2 : 0)
            }
            i +%= 1
        }
        outEnd[0] = i as u32
        outEnd[2] != 0
    }

    private static fun skipToParamEnd(_ toks: Span<u64>, funIdx: usize, outHasPtr: inout Span<u32>) -> usize {
        var j: usize = funIdx +% 1
        for j < toks.count && tokenKind(toks[j]) != 35 && tokenKind(toks[j]) != 33 && tokenKind(toks[j]) != 0 limit 32 { j +%= 1 }
        let pStart: usize = j
        for j < toks.count && tokenKind(toks[j]) != 36 && tokenKind(toks[j]) != 0 limit 128 { j +%= 1 }
        outHasPtr[0] = (pStart < j && UnsafeEffectAudit.hasPointerParam(toks, startIdx: pStart, endIdx: j)) ? 1 : 0
        j
    }

    private static fun isSpecOpen(_ src: Span<u8>, _ toks: Span<u64>, j: usize) -> bool {
        tokenKind(toks[j]) == 25 && AstArena.tokenMatches(src, toks[j], b"spec") && j +% 1 < toks.count && tokenKind(toks[j +% 1]) == 33
    }

    private static fun recordUnsafeFnIfSpec(_ src: Span<u8>, _ toks: Span<u64>, funIdx: usize, outFns: inout Span<u64>, cntBox: inout Span<usize>) -> usize {
        var ptrBox = Span<u32>(stack: 1)
        var endBox = Span<u32>(stack: 1)
        let nameTok: u64 = toks[funIdx +% 1]
        var j: usize = UnsafeEffectAudit.skipToParamEnd(toks, funIdx: funIdx, &ptrBox)
        for j < toks.count && tokenKind(toks[j]) != 33 && tokenKind(toks[j]) != 0 limit 64 {
            if UnsafeEffectAudit.isSpecOpen(src, toks, j: j) {
                let fl: u32 = UnsafeEffectAudit.scanSpecFlags(src, toks, specLb: j +% 1, &endBox)
                if (fl & 2) != 0 && cntBox[0] < outFns.count {
                    outFns[cntBox[0]] = UnsafeEffectAudit.hashIdentTok(src, nameTok)
                    cntBox[0] +%= 1
                }
                return endBox[0] as usize
            }
            j +%= 1
        }
        j
    }

    private static fun collectUnsafeFns(_ src: Span<u8>, _ toks: Span<u64>, outFns: inout Span<u64>) -> usize {
        var cntBox = Span<usize>(stack: 1)
        var i: usize = 0
        for i < toks.count limit 16_384 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 0 { break }
            if kind == 4 && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 25 {
                let nxt: usize = UnsafeEffectAudit.recordUnsafeFnIfSpec(src, toks, funIdx: i, &outFns, &cntBox)
                i = nxt > i ? nxt : (i +% 1)
            } else { i +%= 1 }
        }
        cntBox[0]
    }

    private static fun copyOutDetail(dst: inout Span<u32>, _ src: Span<u32>) {
        dst[0] = src[0]
        if dst.count >= 3 && src.count >= 3 { dst[1] = src[1] }
        if dst.count >= 3 && src.count >= 3 { dst[2] = src[2] }
    }

    private static fun checkUnannotatedPtrFun(
        _ src: Span<u8>, _ toks: Span<u64>, j: usize, hasPtr: bool, isTrustedMod: bool, nextOut: inout Span<u32>
    ) -> u32 {
        var endBox = Span<u32>(stack: 3)
        if !isTrustedMod && j < toks.count && tokenKind(toks[j]) == 33 {
            let bad: bool = UnsafeEffectAudit.bodyHasUnguardedPtrOp(src, toks, bodyLb: j, hasPtrParam: hasPtr, &endBox)
            UnsafeEffectAudit.copyOutDetail(&nextOut, endBox)
            return bad ? 1 : 0
        }
        nextOut[0] = j as u32
        0
    }

    private static fun checkFunSpecUnsafe(
        _ src: Span<u8>, _ toks: Span<u64>, funIdx: usize, isTrustedMod: bool,
        _ unsafeFns: Span<u64>, uCnt: usize, nextOut: inout Span<u32>
    ) -> u32 {
        var ptrBox = Span<u32>(stack: 1)
        var j: usize = UnsafeEffectAudit.skipToParamEnd(toks, funIdx: funIdx, &ptrBox)
        var endBox = Span<u32>(stack: 3)
        for j < toks.count && tokenKind(toks[j]) != 33 && tokenKind(toks[j]) != 0 limit 64 {
            if UnsafeEffectAudit.isSpecOpen(src, toks, j: j) {
                let fl: u32 = UnsafeEffectAudit.scanSpecFlags(src, toks, specLb: j +% 1, &endBox)
                let bIdx = endBox[0] as usize
                let bad: bool = (fl & 1) != 0 && (fl & 2) == 0 && bIdx < toks.count && tokenKind(toks[bIdx]) == 33
                    && UnsafeEffectAudit.bodyHasRawUnsafeBlock(src, toks, bodyLb: bIdx, hasPtrParam: ptrBox[0] != 0, isTrustedMod: isTrustedMod, unsafeFns, uCnt: uCnt, &endBox)
                UnsafeEffectAudit.copyOutDetail(&nextOut, endBox)
                return bad ? 1 : 0
            }
            j +%= 1
        }
        UnsafeEffectAudit.checkUnannotatedPtrFun(src, toks, j: j, hasPtr: ptrBox[0] != 0, isTrustedMod: isTrustedMod, &nextOut)
    }

    /// Locates the first `effects unsafe` violation, writing `[offendingTokIdx, subKind]` (`2`=unsafe/ptr, `3`=unsafe callee).
    pub static fun findFirstUnsafeEffect(_ src: Span<u8>, _ toks: Span<u64>, outDetail: inout Span<u32>) -> bool {
        let isTrusted: bool = UnsafeEffectAudit.isStdOrCompilerMod(src, toks)
        var unsafeFns = Span<u64>(stack: 64)
        let uCnt: usize = isTrusted ? 0 : UnsafeEffectAudit.collectUnsafeFns(src, toks, &unsafeFns)
        var i: usize = 0
        var nextBox = Span<u32>(stack: 3)
        for i < toks.count limit 16_384 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 0 { break }
            if kind == 4 {
                nextBox[1] = 0xFFFF_FFFF
                nextBox[2] = 0
                if UnsafeEffectAudit.checkFunSpecUnsafe(src, toks, funIdx: i, isTrustedMod: isTrusted, unsafeFns, uCnt: uCnt, &nextBox) != 0 {
                    outDetail[0] = nextBox[1] != 0xFFFF_FFFF ? nextBox[1] : ((i +% 1 < toks.count) ? ((i +% 1) as u32) : (i as u32))
                    outDetail[1] = nextBox[2] != 0 ? nextBox[2] : 2
                    return true
                }
                i = (nextBox[0] as usize) > i ? (nextBox[0] as usize) : (i +% 1)
            } else { i +%= 1 }
        }
        false
    }

    /// Returns the 0-based offending token index of the first `effects unsafe` violation (`0xFFFF_FFFF` if clean).
    pub static fun findFirstUnsafeEffectTok(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var det = Span<u32>(stack: 2)
        UnsafeEffectAudit.findFirstUnsafeEffect(src, toks, &det) ? det[0] : 0xFFFF_FFFF
    }

    /// Rejects `unsafe { ... }` blocks, raw `*T` deref/index, and interprocedural unsafe calls when `spec { effects ... }` omits `unsafe`.
    pub static fun checkFileUnsafeEffects(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        let isTrusted: bool = UnsafeEffectAudit.isStdOrCompilerMod(src, toks)
        var unsafeFns = Span<u64>(stack: 64)
        let uCnt: usize = isTrusted ? 0 : UnsafeEffectAudit.collectUnsafeFns(src, toks, &unsafeFns)
        var errs: u32 = 0
        var i: usize = 0
        var nextBox = Span<u32>(stack: 3)
        for i < toks.count limit 16_384 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 0 { break }
            if kind == 4 {
                errs +%= UnsafeEffectAudit.checkFunSpecUnsafe(src, toks, funIdx: i, isTrustedMod: isTrusted, unsafeFns, uCnt: uCnt, &nextBox)
                i = (nextBox[0] as usize) > i ? (nextBox[0] as usize) : (i +% 1)
            } else { i +%= 1 }
        }
        errs
    }
}

/// Stateless cross-module `proven mod` import trust checker.
pub struct TrustBoundary {
    private static fun hashModSeg(_ src: Span<u8>, tok: u64, isFirst: bool, hIn: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if isFirst && len == 2 && off +% 1 < src.count && src[off] == 97 && src[off +% 1] == 108 { return hIn }
        var h: u64 = hIn
        for k in 0..len { h = off +% k < src.count ? ((h ^ (src[off +% k] as u64)) *% 1_099_511_628_211) : h }
        (h ^ 46) *% 1_099_511_628_211
    }

    private static fun parseModNameHash(_ src: Span<u8>, _ toks: Span<u64>, startIdx: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        var i: usize = startIdx
        for i < toks.count limit 32 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 25 { h = TrustBoundary.hashModSeg(src, tok: toks[i], isFirst: i == startIdx, hIn: h) }
            else if kind != 42 { break }
            i +%= 1
        }
        h
    }

    private static fun hashInList(_ xs: Span<u64>, uCnt: usize, target: u64) -> bool {
        for u in 0..uCnt { if xs[u] == target { return true } }
        false
    }

    private static fun findUnprovedImportTok(_ src: Span<u8>, _ toks: Span<u64>, _ unprovedHashes: Span<u64>, uCnt: usize) -> u32 {
        for k in 0..toks.count {
            let kind: u8 = tokenKind(toks[k])
            if kind == 0 { return 0xFFFF_FFFF }
            if kind == 2 && TrustBoundary.hashInList(unprovedHashes, uCnt: uCnt, target: TrustBoundary.parseModNameHash(src, toks, startIdx: k +% 1)) {
                return k as u32
            }
        }
        0xFFFF_FFFF
    }

    private static fun hasUnprovedImport(_ src: Span<u8>, _ toks: Span<u64>, _ unprovedHashes: Span<u64>, uCnt: usize) -> bool { TrustBoundary.findUnprovedImportTok(src, toks, unprovedHashes, uCnt: uCnt) != 0xFFFF_FFFF }

    private static fun classifyFileMod(_ src: Span<u8>, _ toks: Span<u64>, outHash: inout Span<u64>) -> bool {
        outHash[0] = 0
        for k in 0..toks.count {
            let kind: u8 = tokenKind(toks[k])
            if kind == 1 {
                outHash[0] = TrustBoundary.parseModNameHash(src, toks, startIdx: k +% 1)
                return k > 0 && AstArena.tokenMatches(src, toks[k -% 1], b"proven")
            }
            if kind == 0 { return false }
        }
        false
    }

    private static fun collectUnproved(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>, isProv: inout Span<u8>, unproved: inout Span<u64>
    ) -> usize {
        var mh = Span<u64>(stack: 2)
        var uCnt: usize = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let p: bool = TrustBoundary.classifyFileMod(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))], &mh)
            if idx < isProv.count { isProv[idx] = p ? 1 : 0 }
            if !p && mh[0] != 0 && uCnt < unproved.count {
                unproved[uCnt] = mh[0]
                uCnt +%= 1
            }
        }
        uCnt
    }

    /// Computes packed `(byteOff << 32) | byteLen` spanning the full `use foo.bar` import statement at `useTokIdx`.
    pub static fun importSpanInfo(_ toks: Span<u64>, useTokIdx: usize) -> u64 {
        if useTokIdx >= toks.count { return 1 }
        let startOff: usize = tokenOffset(toks[useTokIdx])
        var endOff: usize = startOff +% tokenLength(toks[useTokIdx])
        var i: usize = useTokIdx +% 1
        for i < toks.count limit 32 {
            let k: u8 = tokenKind(toks[i])
            if k != 25 && k != 42 { break }
            endOff = tokenOffset(toks[i]) +% tokenLength(toks[i])
            i +%= 1
        }
        let len: usize = endOff > startOff ? (endOff -% startOff) : 1
        ((startOff as u64) << 32) | ((len as u64) & 0xFFFF_FFFF)
    }

    /// Locates the first cross-module trust-boundary or `effects unsafe` violation in the compilation unit.
    /// Writes `outInfo[0] = fIdx`, `outInfo[1] = offendingTokIdx`, `outInfo[2] = subKind`
    /// (`1` = unproved `use`, `2` = `unsafe`/raw-ptr token, `3` = `effects unsafe` callee token).
    pub static fun findFirstViolation(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        outInfo: inout Span<u32>
    ) -> bool {
        var unproved = Span<u64>(stack: 256)
        var isProv = Span<u8>(stack: 512)
        let uCnt: usize = TrustBoundary.collectUnproved(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &isProv, &unproved)
        var det = Span<u32>(stack: 2)
        for idx in 0..fileCount {
            if idx >= isProv.count || isProv[idx] == 0 { continue }
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let uTok: u32 = uCnt > 0 ? TrustBoundary.findUnprovedImportTok(fSrc, fToks, unproved, uCnt: uCnt) : 0xFFFF_FFFF
            if uTok != 0xFFFF_FFFF {
                outInfo[0] = idx as u32
                outInfo[1] = uTok
                outInfo[2] = 1
                return true
            }
            if UnsafeEffectAudit.findFirstUnsafeEffect(fSrc, fToks, &det) {
                outInfo[0] = idx as u32
                outInfo[1] = det[0]
                outInfo[2] = det[1]
                return true
            }
        }
        false
    }

    /// Rejects any `proven mod` that directly imports a non-`proven` module OR violates `effects unsafe`.
    pub static fun checkProvenImports(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> u32 {
        var unproved = Span<u64>(stack: 256)
        var isProv = Span<u8>(stack: 512)
        let uCnt: usize = TrustBoundary.collectUnproved(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &isProv, &unproved)
        var errs: u32 = 0
        for idx in 0..fileCount {
            if idx >= isProv.count || isProv[idx] == 0 { continue }
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            if uCnt > 0 && TrustBoundary.hasUnprovedImport(fSrc, fToks, unproved, uCnt: uCnt) { errs +%= 1 }
            errs +%= UnsafeEffectAudit.checkFileUnsafeEffects(fSrc, fToks)
        }
        errs
    }
}

test "TrustBoundary pinpoints offending use, unsafe block, and effects-unsafe callee tokens (E0204/E0205)" {
    let s0: Span<u8> = "mod foo.bar\npub fun a() -> u64 { 1 }\n"
    let s1: Span<u8> = "proven mod foo.baz\nuse foo.bar\npub fun b() -> u64 { 2 }\n"
    var srcPool = Span<u8>(stack: 128)
    for i in 0..s0.count { srcPool[i] = s0[i] }
    for i in 0..s1.count { srcPool[s0.count +% i] = s1[i] }
    var srcMeta = Span<u32>(stack: 4)
    srcMeta[0] = 0
    srcMeta[1] = s0.count as u32
    srcMeta[2] = s0.count as u32
    srcMeta[3] = s1.count as u32
    var order = Span<u32>(stack: 2)
    order[0] = 0
    order[1] = 1
    var tokPool = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 16)
    var t0 = Span<u64>(stack: 32)
    var t1 = Span<u64>(stack: 32)
    let n0: usize = al_lex_tokenize(s0, &t0, &scratch)
    let n1: usize = al_lex_tokenize(s1, &t1, &scratch)
    for i in 0..n0 { tokPool[i] = t0[i] }
    for i in 0..n1 { tokPool[32 +% i] = t1[i] }
    var fileMeta = Span<u32>(stack: 16)
    fileMeta[0] = 0
    fileMeta[1] = n0 as u32
    fileMeta[8] = 32
    fileMeta[9] = n1 as u32
    expect(TrustBoundary.checkProvenImports(fileCount: 2, order, srcPool, srcMeta, tokPool, fileMeta) == 1)
    // 1. SubKind 1 (unproved use): points at `use` token AND importSpanInfo covers full `use foo.bar` (11 bytes)
    var vInfo = Span<u32>(stack: 4)
    expect(TrustBoundary.findFirstViolation(fileCount: 2, order, srcPool, srcMeta, tokPool, fileMeta, &vInfo))
    expect(vInfo[0] == 1 && vInfo[2] == 1 && tokenKind(t1[vInfo[1] as usize]) == 2)
    expect((TrustBoundary.importSpanInfo(t1, useTokIdx: vInfo[1] as usize) & 0xFFFF_FFFF) == 11)
    // 2. SubKind 2 (unsafe block in body): points directly at `unsafe` token (NOT `fun` header!)
    let sU: Span<u8> = "proven mod demo.u\npub fun bad() -> u64 spec { effects no_alloc } { unsafe { 1 } }\n"
    var tU = Span<u64>(stack: 48)
    let nU: usize = al_lex_tokenize(sU, &tU, &scratch)
    var det = Span<u32>(stack: 2)
    expect(UnsafeEffectAudit.findFirstUnsafeEffect(sU, tU[0..nU], &det) && det[1] == 2)
    expect(AstArena.tokenMatches(sU, tU[det[0] as usize], b"unsafe"))
    let sC: Span<u8> = "proven mod demo.c\nfun rawOp() -> u64 spec { effects unsafe } { 1 }\npub fun caller() -> u64 spec { effects no_alloc } { rawOp() }\n"
    var tC = Span<u64>(stack: 64)
    let nC: usize = al_lex_tokenize(sC, &tC, &scratch)
    expect(UnsafeEffectAudit.findFirstUnsafeEffect(sC, tC[0..nC], &det) && det[1] == 3 && AstArena.tokenMatches(sC, tC[det[0] as usize], b"rawOp"))
    // 4. t638: unguarded `u64 as Str` in proven mod without `unsafe` is rejected!
    let sStr: Span<u8> = "proven mod demo.s\npub fun bad(_ p: u64) -> Str { p as Str }\n"
    let nS: usize = al_lex_tokenize(sStr, &tC, &scratch)
    expect(UnsafeEffectAudit.findFirstUnsafeEffect(sStr, tC[0..nS], &det) && det[1] == 2)
}
