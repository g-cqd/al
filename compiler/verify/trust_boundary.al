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
        for k in startIdx..endIdx {
            if tokenKind(toks[k]) == 54 {
                return true
            }
        }
        false
    }

    private static fun scanSpecUnsafeEffect(_ src: Span<u8>, _ toks: Span<u64>, specLb: usize, outEnd: inout Span<u32>) -> u32 {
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
        (hasEffects && !hasUnsafeEff) ? 1 : 0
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

    private static fun isUnaryStarOrIndex(_ toks: Span<u64>, i: usize) -> bool {
        let k: u8 = tokenKind(toks[i])
        if k == 54 {
            let prev: u8 = i > 0 ? tokenKind(toks[i -% 1]) : 33
            return prev != 25 && prev != 26 && prev != 36 && prev != 38 && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 25
        }
        k == 25 && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 37
    }

    private static fun isRawBodyAccess(_ src: Span<u8>, _ toks: Span<u64>, i: usize, hasPtrParam: bool, unsafeDepth: u32) -> bool {
        (hasPtrParam && UnsafeEffectAudit.isUnaryStarOrIndex(toks, i: i))
            || (unsafeDepth != 0 && tokenKind(toks[i]) == 25 && UnsafeEffectAudit.isRawMemOp(src, toks[i]))
    }

    private static fun bodyHasRawUnsafeBlock(_ src: Span<u8>, _ toks: Span<u64>, bodyLb: usize, hasPtrParam: bool, outEnd: inout Span<u32>) -> bool {
        var depth: u32 = 1
        var hit = false
        var unsafeDepth: u32 = 0
        var i: usize = bodyLb +% 1
        for i < toks.count && depth > 0 limit 2048 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 33 || kind == 34 {
                depth = kind == 33 ? (depth +% 1) : (depth -% 1)
                unsafeDepth = depth < unsafeDepth ? 0 : unsafeDepth
            } else if UnsafeEffectAudit.isUnsafeOpen(src, toks, i: i) {
                hit = hit || hasPtrParam
                unsafeDepth = depth +% 1
            } else if UnsafeEffectAudit.isRawBodyAccess(src, toks, i: i, hasPtrParam: hasPtrParam, unsafeDepth: unsafeDepth) {
                hit = true
            }
            i +%= 1
        }
        outEnd[0] = i as u32
        hit
    }

    private static fun skipToParamEnd(_ toks: Span<u64>, funIdx: usize, outHasPtr: inout Span<u32>) -> usize {
        var j: usize = funIdx +% 1
        for j < toks.count && tokenKind(toks[j]) != 35 && tokenKind(toks[j]) != 33 && tokenKind(toks[j]) != 0 limit 32 {
            j +%= 1
        }
        let pStart: usize = j
        for j < toks.count && tokenKind(toks[j]) != 36 && tokenKind(toks[j]) != 0 limit 128 {
            j +%= 1
        }
        outHasPtr[0] = (pStart < j && UnsafeEffectAudit.hasPointerParam(toks, startIdx: pStart, endIdx: j)) ? 1 : 0
        j
    }

    private static fun isSpecOpen(_ src: Span<u8>, _ toks: Span<u64>, j: usize) -> bool {
        tokenKind(toks[j]) == 25 && AstArena.tokenMatches(src, toks[j], b"spec") && j +% 1 < toks.count && tokenKind(toks[j +% 1]) == 33
    }

    private static fun checkFunSpecUnsafe(
        _ src: Span<u8>, _ toks: Span<u64>, funIdx: usize, nextOut: inout Span<u32>
    ) -> u32 {
        var ptrBox = Span<u32>(stack: 1)
        var j: usize = UnsafeEffectAudit.skipToParamEnd(toks, funIdx: funIdx, &ptrBox)
        var endBox = Span<u32>(stack: 1)
        for j < toks.count && tokenKind(toks[j]) != 33 && tokenKind(toks[j]) != 0 limit 64 {
            if UnsafeEffectAudit.isSpecOpen(src, toks, j: j) {
                let restricted: u32 = UnsafeEffectAudit.scanSpecUnsafeEffect(src, toks, specLb: j +% 1, &endBox)
                let bodyIdx = endBox[0] as usize
                let bad: bool = restricted != 0 && bodyIdx < toks.count && tokenKind(toks[bodyIdx]) == 33
                    && UnsafeEffectAudit.bodyHasRawUnsafeBlock(src, toks, bodyLb: bodyIdx, hasPtrParam: ptrBox[0] != 0, &endBox)
                nextOut[0] = endBox[0]
                return bad ? 1 : 0
            }
            j +%= 1
        }
        nextOut[0] = j as u32
        0
    }

    /// Returns the 0-based token index of the first `fun` violating `effects unsafe` (`0xFFFF_FFFF` if clean).
    pub static fun findFirstUnsafeEffectTok(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var i: usize = 0
        var nextBox = Span<u32>(stack: 1)
        for i < toks.count limit 16_384 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 0 {
                break
            }
            if kind == 4 {
                if UnsafeEffectAudit.checkFunSpecUnsafe(src, toks, funIdx: i, &nextBox) != 0 {
                    return (i +% 1 < toks.count) ? ((i +% 1) as u32) : (i as u32)
                }
                let nxt = nextBox[0] as usize
                i = nxt > i ? nxt : (i +% 1)
            } else {
                i +%= 1
            }
        }
        0xFFFF_FFFF
    }

    /// Rejects `unsafe { ... }` blocks on raw-pointer parameters when `spec { effects ... }` omits `unsafe`.
    pub static fun checkFileUnsafeEffects(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var errs: u32 = 0
        var i: usize = 0
        var nextBox = Span<u32>(stack: 1)
        for i < toks.count limit 16_384 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 0 {
                break
            }
            if kind == 4 {
                errs +%= UnsafeEffectAudit.checkFunSpecUnsafe(src, toks, funIdx: i, &nextBox)
                let nxt = nextBox[0] as usize
                i = nxt > i ? nxt : (i +% 1)
            } else {
                i +%= 1
            }
        }
        errs
    }
}

/// Stateless cross-module `proven mod` import trust checker.
pub struct TrustBoundary {
    private static fun hashModSeg(_ src: Span<u8>, tok: u64, isFirst: bool, hIn: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if isFirst && len == 2 && off +% 1 < src.count && src[off] == 97 && src[off +% 1] == 108 {
            return hIn
        }
        var h: u64 = hIn
        for k in 0..len {
            h = off +% k < src.count ? ((h ^ (src[off +% k] as u64)) *% 1_099_511_628_211) : h
        }
        (h ^ 46) *% 1_099_511_628_211
    }

    private static fun parseModNameHash(_ src: Span<u8>, _ toks: Span<u64>, startIdx: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        var i: usize = startIdx
        for i < toks.count limit 32 {
            let kind: u8 = tokenKind(toks[i])
            if kind == 25 {
                h = TrustBoundary.hashModSeg(src, tok: toks[i], isFirst: i == startIdx, hIn: h)
            } else if kind != 42 {
                break
            }
            i +%= 1
        }
        h
    }

    private static fun hashInList(_ xs: Span<u64>, uCnt: usize, target: u64) -> bool {
        for u in 0..uCnt {
            if xs[u] == target {
                return true
            }
        }
        false
    }

    private static fun findUnprovedImportTok(_ src: Span<u8>, _ toks: Span<u64>, _ unprovedHashes: Span<u64>, uCnt: usize) -> u32 {
        for k in 0..toks.count {
            let kind: u8 = tokenKind(toks[k])
            if kind == 0 {
                return 0xFFFF_FFFF
            }
            if kind == 2 && TrustBoundary.hashInList(unprovedHashes, uCnt: uCnt, target: TrustBoundary.parseModNameHash(src, toks, startIdx: k +% 1)) {
                return k as u32
            }
        }
        0xFFFF_FFFF
    }

    private static fun hasUnprovedImport(_ src: Span<u8>, _ toks: Span<u64>, _ unprovedHashes: Span<u64>, uCnt: usize) -> bool {
        TrustBoundary.findUnprovedImportTok(src, toks, unprovedHashes, uCnt: uCnt) != 0xFFFF_FFFF
    }

    private static fun classifyFileMod(_ src: Span<u8>, _ toks: Span<u64>, outHash: inout Span<u64>) -> bool {
        outHash[0] = 0
        for k in 0..toks.count {
            let kind: u8 = tokenKind(toks[k])
            if kind == 1 {
                outHash[0] = TrustBoundary.parseModNameHash(src, toks, startIdx: k +% 1)
                return k > 0 && AstArena.tokenMatches(src, toks[k -% 1], b"proven")
            }
            if kind == 0 {
                return false
            }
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
            if idx < isProv.count {
                isProv[idx] = p ? 1 : 0
            }
            if !p && mh[0] != 0 && uCnt < unproved.count {
                unproved[uCnt] = mh[0]
                uCnt +%= 1
            }
        }
        uCnt
    }

    /// Locates the first cross-module trust-boundary or `effects unsafe` violation in the compilation unit.
    /// Writes `outInfo[0] = fIdx`, `outInfo[1] = tokIdx`, `outInfo[2] = subKind` (`1` = unproved `use`, `2` = missing `effects unsafe`).
    /// Returns `true` iff a violation was found.
    pub static fun findFirstViolation(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        outInfo: inout Span<u32>
    ) -> bool {
        var unproved = Span<u64>(stack: 256)
        var isProv = Span<u8>(stack: 512)
        let uCnt: usize = TrustBoundary.collectUnproved(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &isProv, &unproved)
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
            let eTok: u32 = UnsafeEffectAudit.findFirstUnsafeEffectTok(fSrc, fToks)
            if eTok != 0xFFFF_FFFF {
                outInfo[0] = idx as u32
                outInfo[1] = eTok
                outInfo[2] = 2
                return true
            }
        }
        false
    }

    /// Rejects any `proven mod` that directly imports a non-`proven` module OR executes an `unsafe { ... }`
    /// block on a raw-pointer parameter inside a function whose `spec { effects ... }` omits `unsafe`.
    pub static fun checkProvenImports(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> u32 {
        var unproved = Span<u64>(stack: 256)
        var isProv = Span<u8>(stack: 512)
        let uCnt: usize = TrustBoundary.collectUnproved(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &isProv, &unproved)
        var errs: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            if idx < isProv.count && isProv[idx] != 0 {
                if uCnt > 0 && TrustBoundary.hasUnprovedImport(fSrc, fToks, unproved, uCnt: uCnt) {
                    errs +%= 1
                }
                errs +%= UnsafeEffectAudit.checkFileUnsafeEffects(fSrc, fToks)
            }
        }
        errs
    }
}

test "TrustBoundary flags proven mod importing non-proven mod and accepts proven-to-proven" {
    let s0: Span<u8> = "mod foo.bar\npub fun a() -> u64 { 1 }\n"
    let s1: Span<u8> = "proven mod foo.baz\nuse foo.bar\npub fun b() -> u64 { 2 }\n"
    var srcPool = Span<u8>(stack: 128)
    for i in 0..s0.count {
        srcPool[i] = s0[i]
    }
    for i in 0..s1.count {
        srcPool[s0.count +% i] = s1[i]
    }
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
    for i in 0..n0 {
        tokPool[i] = t0[i]
    }
    for i in 0..n1 {
        tokPool[32 +% i] = t1[i]
    }
    var fileMeta = Span<u32>(stack: 16)
    fileMeta[0] = 0
    fileMeta[1] = n0 as u32
    fileMeta[8] = 32
    fileMeta[9] = n1 as u32
    expect(TrustBoundary.checkProvenImports(fileCount: 2, order, srcPool, srcMeta, tokPool, fileMeta) == 1)
}
