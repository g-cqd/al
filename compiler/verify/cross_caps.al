/// Cross-Module Transitive `effects io.*` Capability Enforcer (`proven mod`).
///
/// Propagates declared `effects io.{stdio,fs,net,clock,env,rng,process,window,gpu,mmap}` capabilities
/// across `--auto` multi-file compilation graphs during `al check` and `al verify`, failing closed
/// whenever a non-entry function calls an imported capability-bearing function without declaring
/// the same `effects io.*` capability itself.
proven mod compiler.verify.cross_caps

use compiler.ast.arena
use compiler.emit.synth_core
use compiler.parser.cursor
use compiler.verify.effect_caps

/// Stateless cross-module `effects io.*` capability collector and call-site auditor.
pub struct CrossCaps {
    private static fun hashSlice(_ src: Span<u8>, lo: usize, hi: usize, seed: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = seed
        let end: usize = hi <= src.count ? hi : src.count
        var i: usize = lo
        for i < end limit 256 {
            h = (h ^ (src[i] as u64)) *% 1_099_511_628_211
            i +%= 1
        }
        h
    }

    private static fun hashIdentTok(_ src: Span<u8>, tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let lo: usize = tokenOffset(tok)
        CrossCaps.hashSlice(src, lo: lo, hi: lo +% tokenLength(tok), seed: 14_695_981_039_346_656_037)
    }

    private static fun hashQualToks(_ src: Span<u8>, ownerTok: u64, fnTok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let oLo: usize = tokenOffset(ownerTok)
        let h1: u64 = CrossCaps.hashSlice(src, lo: oLo, hi: oLo +% tokenLength(ownerTok), seed: 14_695_981_039_346_656_037)
        let h2: u64 = (h1 ^ 46) *% 1_099_511_628_211
        let fLo: usize = tokenOffset(fnTok)
        CrossCaps.hashSlice(src, lo: fLo, hi: fLo +% tokenLength(fnTok), seed: h2)
    }

    private static fun recordCap(
        h: u64, mask: u64, fileIdx: u32,
        hashes: inout Span<u64>, masks: inout Span<u64>, files: inout Span<u32>, cnt: inout Span<usize>
    ) {
        let n: usize = cnt[0]
        for i in 0..n {
            if hashes[i] == h {
                masks[i] |= mask
                return
            }
        }
        if n < hashes.count {
            hashes[n] = h
            masks[n] = mask
            files[n] = fileIdx
            cnt[0] = n +% 1
        }
    }

    private static fun collectOwnerMemberCaps(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        decl: u32, oTok: u64, fileIdx: u32,
        hashes: inout Span<u64>, masks: inout Span<u64>, files: inout Span<u32>, cnt: inout Span<usize>
    ) {
        let mOff = AstArena.nodeA(ast, decl) as usize
        let mCnt = AstArena.nodeB(ast, decl) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let mem: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, mem) == AstKind.funDeclaration() {
                let m: u64 = EffectCaps.declaredIoMaskForFn(src, toks, ast, fnNode: mem)
                let fTokIdx = AstArena.nodeToken(ast, mem) as usize
                if m != 0 && fTokIdx < toks.count {
                    CrossCaps.recordCap(h: CrossCaps.hashQualToks(src, ownerTok: oTok, fnTok: toks[fTokIdx]), mask: m, fileIdx: fileIdx, &hashes, &masks, &files, &cnt)
                }
            }
        }
    }

    private static fun collectDeclCaps(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        decl: u32, fileIdx: u32,
        hashes: inout Span<u64>, masks: inout Span<u64>, files: inout Span<u32>, cnt: inout Span<usize>
    ) {
        let k: u32 = AstArena.nodeKind(ast, decl)
        if k == AstKind.funDeclaration() {
            let m: u64 = EffectCaps.declaredIoMaskForFn(src, toks, ast, fnNode: decl)
            let tIdx = AstArena.nodeToken(ast, decl) as usize
            if m != 0 && tIdx < toks.count {
                CrossCaps.recordCap(h: CrossCaps.hashIdentTok(src, tok: toks[tIdx]), mask: m, fileIdx: fileIdx, &hashes, &masks, &files, &cnt)
            }
            return
        }
        if k != AstKind.structDeclaration() && k != AstKind.conformanceDeclaration() {
            return
        }
        let oTokIdx = AstArena.nodeToken(ast, decl) as usize
        if oTokIdx < toks.count {
            CrossCaps.collectOwnerMemberCaps(src, toks, ast, extra, decl: decl, oTok: toks[oTokIdx], fileIdx: fileIdx, &hashes, &masks, &files, &cnt)
        }
    }

    private static fun lookupCap(_ hashes: Span<u64>, _ masks: Span<u64>, _ files: Span<u32>, cnt: usize, h: u64, selfFile: u32) -> u64 {
        for i in 0..cnt {
            if hashes[i] == h && files[i] != selfFile {
                return masks[i]
            }
        }
        0
    }

    private static fun checkCallTokAt(
        _ src: Span<u8>, _ toks: Span<u64>, i: usize, bStart: usize, callerMask: u64, fileIdx: u32,
        _ hashes: Span<u64>, _ masks: Span<u64>, _ files: Span<u32>, cnt: usize, stepOut: inout Span<usize>
    ) -> u32 {
        stepOut[0] = 1
        if i +% 1 >= toks.count {
            return 0
        }
        if tokenKind(toks[i +% 1]) == 42 && i +% 3 < toks.count && tokenKind(toks[i +% 2]) == 25 && tokenKind(toks[i +% 3]) == 35 {
            stepOut[0] = 3
            let req: u64 = CrossCaps.lookupCap(hashes, masks, files, cnt: cnt, h: CrossCaps.hashQualToks(src, ownerTok: toks[i], fnTok: toks[i +% 2]), selfFile: fileIdx)
            return (req & (~callerMask)) != 0 ? 1 : 0
        }
        if tokenKind(toks[i +% 1]) == 35 && (i == bStart +% 1 || tokenKind(toks[i -% 1]) != 42) {
            let req: u64 = CrossCaps.lookupCap(hashes, masks, files, cnt: cnt, h: CrossCaps.hashIdentTok(src, tok: toks[i]), selfFile: fileIdx)
            return (req & (~callerMask)) != 0 ? 1 : 0
        }
        0
    }

    private static fun scanBodyCallsForMissingCaps(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, fnNode: u32, fileIdx: u32,
        _ hashes: Span<u64>, _ masks: Span<u64>, _ files: Span<u32>, cnt: usize
    ) -> u32 {
        let fnTokIdx = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTokIdx >= toks.count || bodyNode == 0 || AstArena.tokenMatches(src, toks[fnTokIdx], b"main") {
            return 0
        }
        let callerMask: u64 = EffectCaps.declaredIoMaskForFn(src, toks, ast, fnNode: fnNode)
        let bStart = AstArena.nodeToken(ast, bodyNode) as usize
        if bStart >= toks.count || tokenKind(toks[bStart]) != 33 {
            return 0
        }
        var depth: u32 = 1
        var i: usize = bStart +% 1
        var errs: u32 = 0
        var step = Span<usize>(stack: 1)
        for i < toks.count && depth > 0 limit 8192 {
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 {
                depth +%= 1
                i +%= 1
            } else if tk == 34 {
                depth -%= 1
                i +%= 1
            } else if tk == 25 {
                errs +%= CrossCaps.checkCallTokAt(src, toks, i: i, bStart: bStart, callerMask: callerMask, fileIdx: fileIdx, hashes, masks, files, cnt: cnt, &step)
                i +%= step[0]
            } else {
                i +%= 1
            }
        }
        errs
    }

    private static fun auditDeclMissingCaps(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        decl: u32, fileIdx: u32,
        _ hashes: Span<u64>, _ masks: Span<u64>, _ files: Span<u32>, cnt: usize
    ) -> u32 {
        let k: u32 = AstArena.nodeKind(ast, decl)
        if k == AstKind.funDeclaration() {
            return CrossCaps.scanBodyCallsForMissingCaps(src, toks, ast, fnNode: decl, fileIdx: fileIdx, hashes, masks, files, cnt: cnt)
        }
        if k != AstKind.structDeclaration() && k != AstKind.conformanceDeclaration() {
            return 0
        }
        let mOff = AstArena.nodeA(ast, decl) as usize
        let mCnt = AstArena.nodeB(ast, decl) as usize
        var errs: u32 = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let mem: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, mem) == AstKind.funDeclaration() {
                errs +%= CrossCaps.scanBodyCallsForMissingCaps(src, toks, ast, fnNode: mem, fileIdx: fileIdx, hashes, masks, files, cnt: cnt)
            }
        }
        errs
    }

    private static fun callCapAt(
        _ src: Span<u8>, _ toks: Span<u64>, i: usize, bStart: usize, fileIdx: u32,
        _ hashes: Span<u64>, _ masks: Span<u64>, _ files: Span<u32>, cnt: usize, stepOut: inout Span<usize>
    ) -> u64 {
        stepOut[0] = 1
        if i +% 1 >= toks.count {
            return 0
        }
        if tokenKind(toks[i +% 1]) == 42 && i +% 3 < toks.count && tokenKind(toks[i +% 2]) == 25 && tokenKind(toks[i +% 3]) == 35 {
            stepOut[0] = 3
            return CrossCaps.lookupCap(hashes, masks, files, cnt: cnt, h: CrossCaps.hashQualToks(src, ownerTok: toks[i], fnTok: toks[i +% 2]), selfFile: fileIdx)
        }
        if tokenKind(toks[i +% 1]) == 35 && (i == bStart +% 1 || tokenKind(toks[i -% 1]) != 42) {
            return CrossCaps.lookupCap(hashes, masks, files, cnt: cnt, h: CrossCaps.hashIdentTok(src, tok: toks[i]), selfFile: fileIdx)
        }
        0
    }

    private static fun bodyRequiredCaps(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, fnNode: u32, fileIdx: u32,
        _ hashes: Span<u64>, _ masks: Span<u64>, _ files: Span<u32>, cnt: usize
    ) -> u64 {
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if bodyNode == 0 {
            return 0
        }
        let bStart = AstArena.nodeToken(ast, bodyNode) as usize
        if bStart >= toks.count || tokenKind(toks[bStart]) != 33 {
            return 0
        }
        var depth: u32 = 1
        var i: usize = bStart +% 1
        var reqMask: u64 = 0
        var step = Span<usize>(stack: 1)
        for i < toks.count && depth > 0 limit 8192 {
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 {
                depth +%= 1
                i +%= 1
            } else if tk == 34 {
                depth -%= 1
                i +%= 1
            } else if tk == 25 {
                reqMask |= CrossCaps.callCapAt(src, toks, i: i, bStart: bStart, fileIdx: fileIdx, hashes, masks, files, cnt: cnt, &step)
                i +%= step[0]
            } else {
                i +%= 1
            }
        }
        reqMask
    }

    private static fun mergePropagatedCap(
        h: u64, req: u64, fileIdx: u32,
        hashes: inout Span<u64>, masks: inout Span<u64>, files: inout Span<u32>, cnt: inout Span<usize>,
        changed: inout Span<u32>
    ) {
        if req == 0 {
            return
        }
        let prev: u64 = CrossCaps.lookupAny(hashes, masks, cnt: cnt[0], h: h)
        if (req & (~prev)) != 0 {
            CrossCaps.recordCap(h: h, mask: req, fileIdx: fileIdx, &hashes, &masks, &files, &cnt)
            changed[0] = 1
        }
    }

    private static fun propagateDeclCaps(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        decl: u32, fileIdx: u32,
        hashes: inout Span<u64>, masks: inout Span<u64>, files: inout Span<u32>, cnt: inout Span<usize>,
        changed: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, decl)
        if k == AstKind.funDeclaration() {
            let tIdx = AstArena.nodeToken(ast, decl) as usize
            if tIdx < toks.count {
                let req: u64 = CrossCaps.bodyRequiredCaps(src, toks, ast, fnNode: decl, fileIdx: fileIdx, hashes, masks, files, cnt: cnt[0])
                CrossCaps.mergePropagatedCap(h: CrossCaps.hashIdentTok(src, tok: toks[tIdx]), req: req, fileIdx: fileIdx, &hashes, &masks, &files, &cnt, &changed)
            }
            return
        }
        if k != AstKind.structDeclaration() && k != AstKind.conformanceDeclaration() {
            return
        }
        let oTokIdx = AstArena.nodeToken(ast, decl) as usize
        if oTokIdx >= toks.count {
            return
        }
        let oTok: u64 = toks[oTokIdx]
        let mOff = AstArena.nodeA(ast, decl) as usize
        let mCnt = AstArena.nodeB(ast, decl) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let mem: u32 = extra[mOff +% j]
            let fTokIdx = AstArena.nodeToken(ast, mem) as usize
            if AstArena.nodeKind(ast, mem) == AstKind.funDeclaration() && fTokIdx < toks.count {
                let req: u64 = CrossCaps.bodyRequiredCaps(src, toks, ast, fnNode: mem, fileIdx: fileIdx, hashes, masks, files, cnt: cnt[0])
                CrossCaps.mergePropagatedCap(h: CrossCaps.hashQualToks(src, ownerTok: oTok, fnTok: toks[fTokIdx]), req: req, fileIdx: fileIdx, &hashes, &masks, &files, &cnt, &changed)
            }
        }
    }

    private static fun lookupAny(_ hashes: Span<u64>, _ masks: Span<u64>, cnt: usize, h: u64) -> u64 {
        for i in 0..cnt {
            if hashes[i] == h {
                return masks[i]
            }
        }
        0
    }

    private static fun runFixedPointPass(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        hashes: inout Span<u64>, masks: inout Span<u64>, files: inout Span<u32>, cnt: inout Span<usize>
    ) {
        var changed = Span<u32>(stack: 1)
        for _iter in 0..4 {
            changed[0] = 0
            for idx in 0..fileCount {
                let fi = order[idx] as usize
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let mBase: usize = idx *% 8
                let root: u32 = fileMeta[mBase +% 6]
                if root == 0 {
                    continue
                }
                let src: Span<u8> = srcPool[sOff..(sOff +% sLen)]
                let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
                let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
                let extra: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
                let dOff = AstArena.nodeA(ast, root) as usize
                let dCnt = AstArena.nodeB(ast, root) as usize
                for d in 0..dCnt {
                    if dOff +% d >= extra.count {
                        break
                    }
                    CrossCaps.propagateDeclCaps(src, toks, ast, extra, decl: extra[dOff +% d], fileIdx: idx as u32, &hashes, &masks, &files, &cnt, &changed)
                }
            }
            if changed[0] == 0 {
                break
            }
        }
    }

    /// Audits multi-hop cross-module transitive `effects io.*` capability propagation across all `fileCount` parsed files.
    /// Returns the number of cross-module capability violations (`0` when all callers declare required `io.*` effects).
    pub static fun checkCrossModuleIoCaps(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>
    ) -> u32 {
        if fileCount <= 1 {
            return 0
        }
        var hashes = Span<u64>(stack: 1024)
        var masks = Span<u64>(stack: 1024)
        var files = Span<u32>(stack: 1024)
        var cnt = Span<usize>(stack: 1)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let mBase: usize = idx *% 8
            let root: u32 = fileMeta[mBase +% 6]
            if root == 0 {
                continue
            }
            let src: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
            let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
            let extra: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
            let dOff = AstArena.nodeA(ast, root) as usize
            let dCnt = AstArena.nodeB(ast, root) as usize
            for d in 0..dCnt {
                if dOff +% d >= extra.count {
                    break
                }
                CrossCaps.collectDeclCaps(src, toks, ast, extra, decl: extra[dOff +% d], fileIdx: idx as u32, &hashes, &masks, &files, &cnt)
            }
        }
        if cnt[0] == 0 {
            return 0
        }
        CrossCaps.runFixedPointPass(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, &hashes, &masks, &files, &cnt)
        var errs: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let mBase: usize = idx *% 8
            let root: u32 = fileMeta[mBase +% 6]
            if root == 0 {
                continue
            }
            let src: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
            let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
            let extra: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
            let dOff = AstArena.nodeA(ast, root) as usize
            let dCnt = AstArena.nodeB(ast, root) as usize
            for d in 0..dCnt {
                if dOff +% d >= extra.count {
                    break
                }
                errs +%= CrossCaps.auditDeclMissingCaps(src, toks, ast, extra, decl: extra[dOff +% d], fileIdx: idx as u32, hashes, masks, files, cnt: cnt[0])
            }
        }
        errs
    }
}

test "CrossCaps hashes qualified & bare capability symbols deterministically" {
    let a: Span<u8> = b"NetClient"
    let b: Span<u8> = b"connect"
    let h1: u64 = CrossCaps.hashSlice(a, lo: 0, hi: 9, seed: 14_695_981_039_346_656_037)
    let h2: u64 = CrossCaps.hashSlice(b, lo: 0, hi: 7, seed: 14_695_981_039_346_656_037)
    expect(h1 != 0 && h2 != 0 && h1 != h2)
}
