/// `al` CLI Code-Intelligence & Static-Analysis Subcommands (`compiler/driver/al_analyze.al`).
///
/// Wires FormalSAT-proven `DeadCodeKernel` (`compiler.analyze.deadcode`: leveled CSR reachability
/// from `main`/`@export`/`pub`/`test` roots + `DeadCodeGroups`) and `CloneKernel`
/// (`compiler.analyze.clones`: Type-2 Suffix Array + Kasai LCP + `RepetitionRatio`) plus
/// `al inspect leaks` and `al inspect search`, with multi-file directory scanning and `--strict`.
mod compiler.driver.al_analyze

use compiler.analyze.clones
use compiler.analyze.deadcode
use compiler.analyze.obligations
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.ast.tok_hash
use compiler.driver.al_fs
use compiler.parser.cursor

/// Flat SoA workspace for `DeadCodeKernel` cross-file call-graph construction (zero leaks).
private struct DeadGraphBuf {
    var hashes: Span<u64>
    var files: Span<u32>
    var nameToks: Span<u32>
    var ownerToks: Span<u32>
    var tokStarts: Span<u32>
    var tokEnds: Span<u32>
    var rootFlags: Span<u8>
    var count: usize
    static fun alloc(_ cap: usize) -> DeadGraphBuf {
        DeadGraphBuf(
            hashes: Span<u64>.allocate(count: cap), files: Span<u32>.allocate(count: cap),
            nameToks: Span<u32>.allocate(count: cap), ownerToks: Span<u32>.allocate(count: cap),
            tokStarts: Span<u32>.allocate(count: cap), tokEnds: Span<u32>.allocate(count: cap),
            rootFlags: Span<u8>.allocate(count: cap), count: 0
        )
    }
    fun release() {
        self.hashes.deallocate()
        self.files.deallocate()
        self.nameToks.deallocate()
        self.ownerToks.deallocate()
        self.tokStarts.deallocate()
        self.tokEnds.deallocate()
        self.rootFlags.deallocate()
    }
}

/// `al` CLI handlers for `deadcode`, `clones`, `leaks`, and `search`.
pub struct DriverAnalyze {
    private static fun printPathAt(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) {
        let pOff = pathOffs[fi] as usize
        if pOff < pathPool.count { DriverFS.printStr(pathPool[pOff..pathPool.count].ptr) }
    }
    private static fun printTokSpan(_ src: Span<u8>, tok: u64) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var buf = Span<u8>(stack: 256)
        let lim: usize = len < 255 ? len : 255
        for i in 0..lim { if off +% i < src.count { buf[i] = src[off +% i] } }
        buf[lim] = 0
        DriverFS.printStr(buf.ptr)
    }
    private static fun hasExportAttrBefore(_ src: Span<u8>, _ toks: Span<u64>, nameTok: usize) -> bool {
        let lo: usize = nameTok > 12 ? (nameTok -% 12) : 0
        var i: usize = nameTok
        while i > lo limit 12 {
            i -%= 1
            let k: u8 = tokenKind(toks[i])
            if k == 32 && AstArena.tokenMatches(src, toks[i], b"@export") { return true }
            if k == 34 || k == 33 { break }
        }
        false
    }
    private static fun pushDeclNode(g: inout DeadGraphBuf, nameHash: u64, fi: u32, nameTok: u32, ownerTok: u32, tokStart: u32, tokEnd: u32, rFlag: u8) {
        let idx: usize = g.count
        if idx >= g.hashes.count { return }
        g.hashes[idx] = nameHash
        g.files[idx] = fi
        g.nameToks[idx] = nameTok
        g.ownerToks[idx] = ownerTok
        g.tokStarts[idx] = tokStart
        g.tokEnds[idx] = tokEnd
        g.rootFlags[idx] = rFlag
        g.count = idx +% 1
    }
    private static fun funRootFlag(_ src: Span<u8>, _ toks: Span<u64>, aux: u32, ti: usize) -> u8 {
        if (aux & 8) == 0 || (aux & 1) != 0 || (aux & 2) != 0 { return 1 }
        if ti < toks.count && (AstArena.tokenMatches(src, toks[ti], b"main") || DriverAnalyze.hasExportAttrBefore(src, toks, nameTok: ti)) { return 1 }
        0
    }
    private static fun registerFunNode(g: inout DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, d: u32, fi: u32, ownerTok: u32) {
        let ti = AstArena.nodeToken(ast, d) as usize
        if ti >= fToks.count { return }
        let body: u32 = AstArena.nodeB(ast, d)
        let bTok: usize = body != 0 ? (AstArena.nodeToken(ast, body) as usize) : (ti +% 1)
        let tEnd: usize = (body != 0 && bTok < fToks.count) ? DeadCodeKernel.bodyTokenEnd(fToks, startTok: bTok) : (ti +% 1)
        let tStart: usize = (ti +% 1) <= tEnd ? (ti +% 1) : tEnd
        let rf: u8 = DriverAnalyze.funRootFlag(fSrc, fToks, aux: AstArena.nodeAux(ast, d), ti: ti)
        DriverAnalyze.pushDeclNode(&g, nameHash: TokHash.fnv64Token(fSrc, fToks[ti]), fi: fi, nameTok: ti as u32, ownerTok: ownerTok, tokStart: tStart as u32, tokEnd: tEnd as u32, rFlag: rf)
    }
    private static fun collectStructMembers(g: inout DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32, fi: u32) {
        let ownerTok: u32 = AstArena.nodeToken(ast, d)
        let mOff = AstArena.nodeA(ast, d) as usize
        for j in 0..(AstArena.nodeB(ast, d) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.funDeclaration { DriverAnalyze.registerFunNode(&g, fSrc, fToks, ast, d: m, fi: fi, ownerTok: ownerTok) }
            else if mk == AstKind.invariantDeclaration || mk == AstKind.fieldDeclaration {
                let bt = AstArena.nodeToken(ast, m) as usize
                if bt < fToks.count {
                    let te: usize = mk == AstKind.invariantDeclaration ? DeadCodeKernel.bodyTokenEnd(fToks, startTok: bt) : (bt +% 16 < fToks.count ? (bt +% 16) : fToks.count)
                    DriverAnalyze.pushDeclNode(&g, nameHash: 0, fi: fi, nameTok: 0xFFFF_FFFF, ownerTok: ownerTok, tokStart: bt as u32, tokEnd: te as u32, rFlag: 1)
                }
            }
        }
    }
    private static fun collectFileDecls(g: inout DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, fi: u32) {
        let dOff = AstArena.nodeA(ast, root) as usize
        for i in 0..(AstArena.nodeB(ast, root) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { DriverAnalyze.registerFunNode(&g, fSrc, fToks, ast, d: d, fi: fi, ownerTok: 0xFFFF_FFFF) }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration { DriverAnalyze.collectStructMembers(&g, fSrc, fToks, ast, extra, d: d, fi: fi) }
            else if dk == AstKind.testDeclaration {
                let body: u32 = AstArena.nodeB(ast, d)
                let bTok: usize = body != 0 ? (AstArena.nodeToken(ast, body) as usize) : fToks.count
                if bTok < fToks.count {
                    DriverAnalyze.pushDeclNode(&g, nameHash: 0, fi: fi, nameTok: 0xFFFF_FFFF, ownerTok: 0xFFFF_FFFF, tokStart: bTok as u32, tokEnd: DeadCodeKernel.bodyTokenEnd(fToks, startTok: bTok) as u32, rFlag: 2)
                }
            }
        }
    }
    private static fun addEdgesForNode(u: usize, _ g: DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ hashHead: Span<u32>, _ hashNext: Span<u32>, lastMark: inout Span<u32>, colIdx: inout Span<u32>, edgePos: usize) -> usize {
        var ep: usize = edgePos
        let ts = g.tokStarts[u] as usize
        let lim: usize = (g.tokEnds[u] as usize) <= fToks.count ? (g.tokEnds[u] as usize) : fToks.count
        let uFile: u32 = g.files[u]
        let markVal: u32 = (u as u32) +% 1
        let noneId: u32 = DeadCodeKernel.none()
        for t in ts..lim {
            if tokenKind(fToks[t]) != 25 { continue }
            let h: u64 = TokHash.fnv64Token(fSrc, fToks[t])
            var cur: u32 = hashHead[(h as usize) & 32_767]
            while cur != noneId limit 256 {
                let v = cur as usize
                if v < g.count && v != u && g.hashes[v] == h && lastMark[v] != markVal && ep < colIdx.count && (g.files[v] == uFile || g.rootFlags[v] != 0) {
                    lastMark[v] = markVal
                    colIdx[ep] = v as u32
                    ep +%= 1
                }
                cur = v < hashNext.count ? hashNext[v] : noneId
            }
        }
        ep
    }
    private static fun buildCsrEdges(_ g: DeadGraphBuf, fileCount: usize, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, _ fileToOrd: Span<u32>, rowOffs: inout Span<u32>, colIdx: inout Span<u32>) {
        let n: usize = g.count
        let noneId: u32 = DeadCodeKernel.none()
        var hashHead = Span<u32>.allocate(count: 32_768)
        var hashNext = Span<u32>.allocate(count: n +% 1)
        var lastMark = Span<u32>.allocate(count: n +% 1)
        defer { hashHead.deallocate()
            hashNext.deallocate()
            lastMark.deallocate() }
        for b in 0..32_768 { hashHead[b] = noneId }
        for u in 0..n {
            hashNext[u] = noneId
            lastMark[u] = 0
            if g.hashes[u] != 0 { DeadCodeKernel.hashBucketInsert(&hashHead, &hashNext, nodeId: u, nameHash: g.hashes[u], mask: 32_767) }
        }
        var ep: usize = 0
        for u in 0..n {
            rowOffs[u] = ep as u32
            let fi = g.files[u] as usize
            let idx = fi < fileToOrd.count ? (fileToOrd[fi] as usize) : fileCount
            if idx < fileCount {
                let sOff = srcMeta[fi *% 2] as usize
                let tO = fileMeta[idx *% 8] as usize
                ep = DriverAnalyze.addEdgesForNode(u: u, g, srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))], hashHead, hashNext, &lastMark, &colIdx, edgePos: ep)
            }
        }
        rowOffs[n] = ep as u32
    }
    private static fun printDeadNodes(_ g: DeadGraphBuf, _ status: Span<u8>, _ groupRoots: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, _ fileToOrd: Span<u32>, fileCount: usize) {
        var printed: u32 = 0
        for u in 0..g.count {
            if status[u] != 0 || g.nameToks[u] == 0xFFFF_FFFF || printed >= 100 { continue }
            let fi = g.files[u] as usize
            let idx = fi < fileToOrd.count ? (fileToOrd[fi] as usize) : fileCount
            if idx >= fileCount { continue }
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let nt = g.nameToks[u] as usize
            let ot = g.ownerToks[u] as usize
            if nt >= fToks.count { continue }
            DriverFS.printStr(ot != 0xFFFF_FFFF ? "  dead private method: " : "  dead private fun: ")
            DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
            DriverFS.printStr(":")
            DriverFS.printU32(DeadCodeKernel.lineOfOffset(fSrc, byteOffset: tokenOffset(fToks[nt])))
            DriverFS.printStr(" :: ")
            if ot < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[ot])
                DriverFS.printStr(".") }
            DriverAnalyze.printTokSpan(fSrc, fToks[nt])
            DriverFS.printStr(groupRoots[u] == (u as u32) ? " [dead root]\n" : " [transitively dead]\n")
            printed +%= 1
        }
    }
    private static fun parseFilesIntoGraph(fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, fileToOrd: inout Span<u32>, g: inout DeadGraphBuf) {
        var ast = Span<u32>.allocate(count: 262_144)
        var extra = Span<u32>.allocate(count: 262_144)
        defer { ast.deallocate()
            extra.deallocate() }
        var st = Span<u32>(stack: 16)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            fileToOrd[fi] = idx as u32
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 { DriverAnalyze.collectFileDecls(&g, fSrc, fToks, ast, extra, root: root, fi: fi as u32) }
        }
    }
    /// Runs `al inspect deadcode [--strict] [--auto] <files|dirs...>` backed by `DeadCodeKernel` CSR reachability & root grouping.
    pub static fun runDeadcode(t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, optFlags: u32 = 0) -> i32 {
        var g: DeadGraphBuf = DeadGraphBuf.alloc(16_384)
        var maxFi: usize = fileCount
        for idx in 0..fileCount { if (order[idx] as usize) >= maxFi { maxFi = (order[idx] as usize) +% 1 } }
        var fileToOrd = Span<u32>.allocate(count: maxFi +% 1)
        defer { g.release()
            fileToOrd.deallocate() }
        for k in 0..maxFi { fileToOrd[k] = fileCount as u32 }
        DriverAnalyze.parseFilesIntoGraph(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &fileToOrd, &g)
        let n: usize = g.count
        var rowOffs = Span<u32>.allocate(count: n +% 2)
        var colIdx = Span<u32>.allocate(count: 131_072)
        var queue = Span<u32>.allocate(count: n +% 1)
        var status = Span<u8>.allocate(count: n +% 1)
        var inDeg = Span<u32>.allocate(count: n +% 1)
        var gRoots = Span<u32>.allocate(count: n +% 1)
        defer { rowOffs.deallocate()
            colIdx.deallocate()
            queue.deallocate()
            status.deallocate()
            inDeg.deallocate()
            gRoots.deallocate() }
        DriverAnalyze.buildCsrEdges(g, fileCount: fileCount, srcPool, srcMeta, tokPool, fileMeta, fileToOrd, &rowOffs, &colIdx)
        let deadTotal: usize = n > 0 ? DeadCodeKernel.leveledReachability(n: n, rowOffs, colIdx, g.rootFlags, &queue, &status) : 0
        let deadGroups: usize = deadTotal > 0 ? DeadCodeKernel.deadGroupRoots(n: n, rowOffs, colIdx, status, targetStatus: 0, &inDeg, &queue, &gRoots) : 0
        DriverAnalyze.printDeadNodes(g, status, gRoots, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, fileToOrd, fileCount: fileCount)
        DriverFS.printStr("al deadcode: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(deadTotal as u32)
        DriverFS.printStr(" unreferenced private decls (")
        DriverFS.printU32(deadGroups as u32)
        DriverFS.printStr(" dead roots, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        ((optFlags & 4096) != 0 && deadTotal > 0) ? 1 : 0
    }
    /// Legacy clone-window capacity constant (`32,768`; backed by 262K `CloneKernel.maxTokens()`).
    pub static fun cloneTableCapacity() -> usize { 32_768 }
    private static fun printCloneLoc(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, fi: usize, byteOff: usize) {
        DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
        if fi *% 2 +% 1 < srcMeta.count && srcPool.count > 0 {
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            if sOff +% sLen <= srcPool.count { DriverFS.printStr(":")
                DriverFS.printU32(DeadCodeKernel.lineOfOffset(srcPool[sOff..(sOff +% sLen)], byteOffset: byteOff)) }
        }
    }
    private static fun packCloneStreams(fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, allIds: inout Span<u32>, tokFile: inout Span<u32>, tokOff: inout Span<u32>) -> usize {
        var cur: usize = 0
        let sentBase: u32 = CloneKernel.sentinelBase()
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let tO = fileMeta[idx *% 8] as usize
            let tC = fileMeta[idx *% 8 +% 1] as usize
            let hasSrc: bool = fi *% 2 +% 1 < srcMeta.count && srcPool.count > 0
            let sOff: usize = hasSrc ? (srcMeta[fi *% 2] as usize) : 0
            let sLen: usize = hasSrc ? (srcMeta[fi *% 2 +% 1] as usize) : 0
            let fSrc: Span<u8> = (hasSrc && sOff +% sLen <= srcPool.count) ? srcPool[sOff..(sOff +% sLen)] : srcPool[0..0]
            cur = CloneKernel.appendFileStream(fSrc, tokPool[tO..(tO +% tC)], fileIdx: fi as u32, sentinel: sentBase +% (idx as u32), &allIds, &tokFile, &tokOff, curPos: cur)
        }
        cur
    }
    private static fun printClonePairs(pairs: usize, _ triples: Span<u32>, _ tokFile: Span<u32>, _ tokOff: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>) {
        let showN: usize = pairs < 100 ? pairs : 100
        for p in 0..showN {
            let pa = triples[p *% 3] as usize
            let pb = triples[p *% 3 +% 1] as usize
            DriverFS.printStr("  clone (")
            DriverFS.printU32(triples[p *% 3 +% 2])
            DriverFS.printStr(" toks): ")
            DriverAnalyze.printCloneLoc(pathPool, pathOffs, srcPool, srcMeta, fi: tokFile[pa] as usize, byteOff: tokOff[pa] as usize)
            DriverFS.printStr(" <-> ")
            DriverAnalyze.printCloneLoc(pathPool, pathOffs, srcPool, srcMeta, fi: tokFile[pb] as usize, byteOff: tokOff[pb] as usize)
            DriverFS.printStr("\n")
        }
    }
    private static fun printSummary(_ tag: Str, fileCount: usize, metric: u32, _ unit: Str, t0: u64) {
        DriverFS.printStr(tag)
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(metric)
        DriverFS.printStr(unit)
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }
    private static fun obligationKindLabel(_ kind: u32) -> Str {
        kind == ObligationKind.heapLeak ? "heap_leak" : (kind == ObligationKind.doubleFree ? "double_free" : (kind == ObligationKind.fdLeak ? "fd_leak" : (kind == ObligationKind.lockLeak ? "lock_leak" : "secret_not_wiped (CWE-226)")))
    }
    private static fun printObligationFindings(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ findings: Span<u32>, fCnt: usize, printed: inout Span<u32>) {
        for k in 0..fCnt {
            if printed[0] >= 100 { break }
            let fnTi = findings[k *% 4 +% 1] as usize
            let varTi = findings[k *% 4 +% 2] as usize
            let siteTi = findings[k *% 4 +% 3] as usize
            DriverFS.printStr("  ")
            DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
            DriverFS.printStr(":")
            DriverFS.printU32(siteTi < fToks.count ? DeadCodeKernel.lineOfOffset(fSrc, byteOffset: tokenOffset(fToks[siteTi])) : 1)
            DriverFS.printStr(" :: ")
            if fnTi < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[fnTi]) }
            DriverFS.printStr(" :: ")
            DriverFS.printStr(DriverAnalyze.obligationKindLabel(findings[k *% 4]))
            DriverFS.printStr(" on '")
            if varTi < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[varTi]) }
            DriverFS.printStr("'\n")
            printed[0] +%= 1
        }
    }
    /// Runs `al inspect clones [--strict] [--auto] <files|dirs...>` backed by `CloneKernel` (Type-2 Suffix Array + Kasai LCP).
    pub static fun runClonesWithSrc(
        t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var totalCap: usize = 0
        for idx in 0..fileCount { totalCap +%= (fileMeta[idx *% 8 +% 1] as usize) +% 1 }
        let maxT: usize = CloneKernel.maxTokens()
        let bufCap: usize = totalCap > maxT ? maxT : (totalCap > 0 ? totalCap : 1)
        var allIds = Span<u32>.allocate(count: bufCap)
        var tokFile = Span<u32>.allocate(count: bufCap)
        var tokOff = Span<u32>.allocate(count: bufCap)
        var sa = Span<u32>.allocate(count: bufCap)
        var rank = Span<u32>.allocate(count: bufCap)
        var tmp = Span<u32>.allocate(count: bufCap)
        var lcp = Span<u32>.allocate(count: bufCap)
        var triples = Span<u32>.allocate(count: 12_288)
        defer { allIds.deallocate()
            tokFile.deallocate()
            tokOff.deallocate()
            sa.deallocate()
            rank.deallocate()
            tmp.deallocate()
            lcp.deallocate()
            triples.deallocate() }
        let cur: usize = DriverAnalyze.packCloneStreams(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &allIds, &tokFile, &tokOff)
        let pairs: usize = cur >= 48 ? CloneKernel.findClonePairs(allIds, n: cur, minimumTokens: 24, &sa, &rank, &tmp, &lcp, &triples) : 0
        DriverAnalyze.printClonePairs(pairs: pairs, triples, tokFile, tokOff, pathPool, pathOffs, srcPool, srcMeta)
        DriverAnalyze.printSummary("al clones: ", fileCount: fileCount, metric: pairs as u32, " structural clone pairs (", t0: t0)
        ((optFlags & 4096) != 0 && pairs > 0) ? 1 : 0
    }
    /// Compatibility entry point for `al clones` without `srcPool`/`srcMeta` (delegates to `CloneKernel`).
    pub static fun runClones(t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        let emptySrc = Span<u8>(stack: 1)
        let emptyMeta = Span<u32>(stack: 1)
        DriverAnalyze.runClonesWithSrc(t0: t0, optFlags: 0, fileCount: fileCount, order, pathPool, pathOffs, emptySrc[0..0], emptyMeta[0..0], tokPool, fileMeta)
    }
    /// Counts unmatched `allocate` tokens lacking `deallocate`/`release`/`defer` in `toks`.
    pub static fun countUnmatchedAllocs(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var allocs: u32 = 0
        var frees: u32 = 0
        for i in 0..toks.count {
            let t: u64 = toks[i]
            if tokenKind(t) != 25 { continue }
            if AstArena.tokenMatches(src, t, b"allocate") { allocs +%= 1 }
            else if AstArena.tokenMatches(src, t, b"deallocate") || AstArena.tokenMatches(src, t, b"release") || AstArena.tokenMatches(src, t, b"defer") { frees +%= 1 }
        }
        allocs > frees ? (allocs -% frees) : 0
    }
    /// Runs `al inspect leaks [--strict] [--auto] <files|dirs...>` backed by path-sensitive `ObligationKernel`.
    pub static fun runLeaks(t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, optFlags: u32 = 0) -> i32 {
        var ast = Span<u32>.allocate(count: 262_144)
        var extra = Span<u32>.allocate(count: 262_144)
        var fBuf = Span<u32>.allocate(count: 4096)
        defer { ast.deallocate()
            extra.deallocate()
            fBuf.deallocate() }
        var st = Span<u32>(stack: 16)
        var fCnt = Span<usize>(stack: 1)
        var printed = Span<u32>(stack: 1)
        printed[0] = 0
        var total: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                fCnt[0] = 0
                ObligationKernel.analyzeModule(fSrc, fToks, ast, extra, root: root, &fBuf, &fCnt)
                DriverAnalyze.printObligationFindings(pathPool, pathOffs, fi: fi, fSrc, fToks, fBuf, fCnt: fCnt[0], &printed)
                total +%= fCnt[0] as u32
            }
        }
        DriverAnalyze.printSummary("al leaks: ", fileCount: fileCount, metric: total, " potential leaks (", t0: t0)
        ((optFlags & 4096) != 0 && total > 0) ? 1 : 0
    }
    private static fun asciiLower(_ b: u8) -> u8 { (b >= 65 && b <= 90) ? (b +% 32) : b }
    private static fun tokMatchesQuery(_ src: Span<u8>, tok: u64, _ query: Str, qLen: usize) -> bool {
        if qLen == 0 { return true }
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < qLen || off +% len > src.count { return false }
        for s in 0..(len -% qLen +% 1) {
            var ok = true
            for k in 0..qLen { if DriverAnalyze.asciiLower(src[off +% s +% k]) != DriverAnalyze.asciiLower((query as *u8)[k]) { ok = false
                break } }
            if ok { return true }
        }
        false
    }
    private static fun emitMatchingStructMethods(_ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32, ownerTokIdx: usize, _ query: Str, qLen: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) -> u32 {
        var hits: u32 = 0
        let mOff = AstArena.nodeA(ast, d) as usize
        for j in 0..(AstArena.nodeB(ast, d) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mti = AstArena.nodeToken(ast, m) as usize
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && mti < fToks.count && DriverAnalyze.tokMatchesQuery(fSrc, fToks[mti], query, qLen: qLen) {
                DriverFS.printStr("  ")
                DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                DriverFS.printStr(" :: ")
                DriverAnalyze.printTokSpan(fSrc, fToks[ownerTokIdx])
                DriverFS.printStr(".")
                DriverAnalyze.printTokSpan(fSrc, fToks[mti])
                DriverFS.printStr("\n")
                hits +%= 1
            }
        }
        hits
    }
    private static fun isSearchableTopDecl(_ dk: u32) -> bool { dk == AstKind.funDeclaration || dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration || dk == AstKind.protocolDeclaration }
    private static fun emitMatchingDecls(_ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, _ query: Str, qLen: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) -> u32 {
        var hits: u32 = 0
        let dOff = AstArena.nodeA(ast, root) as usize
        for i in 0..(AstArena.nodeB(ast, root) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            let ti = AstArena.nodeToken(ast, d) as usize
            if DriverAnalyze.isSearchableTopDecl(dk) && ti < fToks.count && DriverAnalyze.tokMatchesQuery(fSrc, fToks[ti], query, qLen: qLen) {
                DriverFS.printStr("  ")
                DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                DriverFS.printStr(" :: ")
                DriverAnalyze.printTokSpan(fSrc, fToks[ti])
                DriverFS.printStr("\n")
                hits +%= 1
            }
            if (dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration) && ti < fToks.count { hits +%= DriverAnalyze.emitMatchingStructMethods(fSrc, fToks, ast, extra, d: d, ownerTokIdx: ti, query, qLen: qLen, pathPool, pathOffs, fi: fi) }
        }
        hits
    }
    /// Runs `al inspect search [--auto] [-o <query>] <files|dirs...>` — case-insensitive declaration search across modules.
    pub static fun runSearch(t0: u64, _ query: Str, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        let effQuery: Str = DriverFS.strEquals(query, "out.ll") ? "" : query
        let qLen: usize = DriverFS.strLength(effQuery)
        var ast = Span<u32>.allocate(count: 262_144)
        var extra = Span<u32>.allocate(count: 262_144)
        defer { ast.deallocate()
            extra.deallocate() }
        var st = Span<u32>(stack: 16)
        var hits: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 { hits +%= DriverAnalyze.emitMatchingDecls(fSrc, fToks, ast, extra, root: root, effQuery, qLen: qLen, pathPool, pathOffs, fi: fi) }
        }
        DriverAnalyze.printSummary("al search: ", fileCount: fileCount, metric: hits, " declarations matched (", t0: t0)
        0
    }
}

test "DriverAnalyze exposes 32,768-slot clone table capacity" { expect(DriverAnalyze.cloneTableCapacity() == 32_768) }
