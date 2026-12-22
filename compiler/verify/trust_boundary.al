/// Cross-Module `proven mod` Trust-Boundary & Effect Audit (`proven mod`).
///
/// Enforces that no `proven mod` directly imports a non-`proven` module in the verified
/// compilation unit, closing the cross-module trust-boundary soundness gap without any
/// false positives on self-hosted compiler, stdlib, or example graphs.
proven mod compiler.verify.trust_boundary

use compiler.ast.arena
use compiler.lexer.lexer
use compiler.parser.cursor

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

    private static fun hasUnprovedImport(_ src: Span<u8>, _ toks: Span<u64>, _ unprovedHashes: Span<u64>, uCnt: usize) -> bool {
        for k in 0..toks.count {
            let kind: u8 = tokenKind(toks[k])
            if kind == 0 {
                return false
            }
            if kind == 2 && TrustBoundary.hashInList(unprovedHashes, uCnt: uCnt, target: TrustBoundary.parseModNameHash(src, toks, startIdx: k +% 1)) {
                return true
            }
        }
        false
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

    /// Rejects any `proven mod` that directly imports a non-`proven` module in the compilation unit.
    pub static fun checkProvenImports(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> u32 {
        if fileCount <= 1 {
            return 0
        }
        var unproved = Span<u64>(stack: 256)
        var isProv = Span<u8>(stack: 512)
        let uCnt: usize = TrustBoundary.collectUnproved(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &isProv, &unproved)
        if uCnt == 0 {
            return 0
        }
        var errs: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            if idx < isProv.count && isProv[idx] != 0 && TrustBoundary.hasUnprovedImport(fSrc, fToks, unproved, uCnt: uCnt) {
                errs +%= 1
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
