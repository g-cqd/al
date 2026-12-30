/// `al` CLI Code-Intelligence & Static-Analysis Subcommands (`compiler/driver/al_analyze.al`).
///
/// Wires FormalSAT-proven `DeadCodeKernel`, `CloneKernel` (`@target` sibling exemption &
/// `// al:allow clones -- <reason>`), and `ObligationKernel` into `al inspect` & `al quality`.
mod compiler.driver.al_analyze

use compiler.analyze.clones
use compiler.analyze.deadcode
use compiler.analyze.obligations
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.ast.tok_hash
use compiler.driver.al_fs
use compiler.parser.cursor

/// Bundled immutable workspace view for multi-file `al inspect` & `al quality` passes.
pub struct AnalyzeBatch {
    pub let fileCount: usize
    pub let order: Span<u32>
    pub let pathPool: Span<u8>
    pub let pathOffs: Span<u32>
    pub let srcPool: Span<u8>
    pub let srcMeta: Span<u32>
    pub let tokPool: Span<u64>
    pub let fileMeta: Span<u32>
}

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
    fun release() { self.hashes.deallocate()
        self.files.deallocate()
        self.nameToks.deallocate()
        self.ownerToks.deallocate()
        self.tokStarts.deallocate()
        self.tokEnds.deallocate()
        self.rootFlags.deallocate() }
}

/// `al` CLI handlers for `deadcode`, `clones`, `leaks`, `search`, and `al quality` record collectors.
pub struct DriverAnalyze {
    /// Public path printer shared with `DriverQuality`.
    pub static fun printPathAt(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) { let pOff = pathOffs[fi] as usize
        if pOff < pathPool.count { DriverFS.printStr(pathPool[pOff..pathPool.count].ptr) } }
    /// Public token-text printer shared with `DriverQuality`.
    pub static fun printTokSpan(_ src: Span<u8>, tok: u64) {
        let off: usize = tokenOffset(tok)
        let lim: usize = tokenLength(tok) < 255 ? tokenLength(tok) : 255
        var buf = Span<u8>(stack: 256)
        for i in 0..lim { if off +% i < src.count { buf[i] = src[off +% i] } }
        buf[lim] = 0
        DriverFS.printStr(buf.ptr)
    }
    /// Public finding record pusher shared with `DriverQuality`.
    pub static fun pushRec(outRecs: inout Span<u32>, recCnt: inout Span<u32>, rule: u32, fi: u32, line: u32, aux: u32) {
        if recCnt.count == 0 { return }
        let idx = recCnt[0] as usize
        if idx *% 4 +% 3 >= outRecs.count { return }
        outRecs[idx *% 4] = rule
        outRecs[idx *% 4 +% 1] = fi
        outRecs[idx *% 4 +% 2] = line
        outRecs[idx *% 4 +% 3] = aux
        recCnt[0] = (idx +% 1) as u32
    }
    /// Public file source slice accessor shared with `DriverQuality`.
    pub static fun fileSrcSlice(_ b: AnalyzeBatch, fi: usize) -> Span<u8> {
        if fi *% 2 +% 1 < b.srcMeta.count && b.srcPool.count > 0 && (b.srcMeta[fi *% 2] as usize) +% (b.srcMeta[fi *% 2 +% 1] as usize) <= b.srcPool.count {
            return b.srcPool[(b.srcMeta[fi *% 2] as usize)..((b.srcMeta[fi *% 2] as usize) +% (b.srcMeta[fi *% 2 +% 1] as usize))]
        }
        b.srcPool[0..0]
    }
    /// Public file token slice accessor shared with `DriverQuality`.
    pub static fun fileTokSlice(_ b: AnalyzeBatch, _ fileToOrd: Span<u32>, fi: usize) -> Span<u64> {
        let idx = fi < fileToOrd.count ? (fileToOrd[fi] as usize) : b.fileCount
        if idx < b.fileCount && (b.fileMeta[idx *% 8] as usize) +% (b.fileMeta[idx *% 8 +% 1] as usize) <= b.tokPool.count {
            return b.tokPool[(b.fileMeta[idx *% 8] as usize)..((b.fileMeta[idx *% 8] as usize) +% (b.fileMeta[idx *% 8 +% 1] as usize))]
        }
        b.tokPool[0..0]
    }
    private static fun printSummary(_ tag: Str, fileCount: usize, metric: u32, _ unit: Str, t0: u64) { DriverFS.printStr(tag)
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(metric)
        DriverFS.printStr(unit)
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n") }
    private static fun hasExportAttrBefore(_ src: Span<u8>, _ toks: Span<u64>, nameTok: usize) -> bool {
        var i: usize = nameTok
        while i > (nameTok > 12 ? (nameTok -% 12) : 0) limit 12 {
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
    private static fun funRootFlag(_ src: Span<u8>, _ toks: Span<u64>, aux: u32, ti: usize, islandsOnly: bool, isEntryFile: bool) -> u8 {
        if ti < toks.count && (AstArena.tokenMatches(src, toks[ti], b"main") || DriverAnalyze.hasExportAttrBefore(src, toks, nameTok: ti)) { return 1 }
        if islandsOnly { return (isEntryFile && (aux & 8) == 0) ? 1 : 0 }
        ((aux & 8) == 0 || (aux & 1) != 0 || (aux & 2) != 0) ? 1 : 0
    }
    private static fun registerFunNode(g: inout DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, d: u32, fi: u32, ownerTok: u32, islandsOnly: bool, isEntryFile: bool) {
        let ti = AstArena.nodeToken(ast, d) as usize
        if ti >= fToks.count { return }
        let body: u32 = AstArena.nodeB(ast, d)
        let bTok: usize = body != 0 ? (AstArena.nodeToken(ast, body) as usize) : (ti +% 1)
        let tEnd: usize = (body != 0 && bTok < fToks.count) ? DeadCodeKernel.bodyTokenEnd(fToks, startTok: bTok) : (ti +% 1)
        let tStart: usize = (ti +% 1) <= tEnd ? (ti +% 1) : tEnd
        let aux: u32 = AstArena.nodeAux(ast, d)
        let rf: u8 = DriverAnalyze.funRootFlag(fSrc, fToks, aux: aux, ti: ti, islandsOnly: islandsOnly, isEntryFile: isEntryFile)
        let rWithVis: u8 = rf | ((aux & 8) == 0 ? 4 : 0)
        DriverAnalyze.pushDeclNode(&g, nameHash: TokHash.fnv64Token(fSrc, fToks[ti]), fi: fi, nameTok: ti as u32, ownerTok: ownerTok, tokStart: tStart as u32, tokEnd: tEnd as u32, rFlag: rWithVis)
    }
    private static fun collectStructMembers(g: inout DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32, fi: u32, islandsOnly: bool, isEntryFile: bool) {
        let ownerTok: u32 = AstArena.nodeToken(ast, d)
        let mOff = AstArena.nodeA(ast, d) as usize
        for j in 0..(AstArena.nodeB(ast, d) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.funDeclaration { DriverAnalyze.registerFunNode(&g, fSrc, fToks, ast, d: m, fi: fi, ownerTok: ownerTok, islandsOnly: islandsOnly, isEntryFile: isEntryFile) }
            else if mk == AstKind.invariantDeclaration || mk == AstKind.fieldDeclaration {
                let bt = AstArena.nodeToken(ast, m) as usize
                if bt < fToks.count {
                    let te: usize = mk == AstKind.invariantDeclaration ? DeadCodeKernel.bodyTokenEnd(fToks, startTok: bt) : (bt +% 16 < fToks.count ? (bt +% 16) : fToks.count)
                    DriverAnalyze.pushDeclNode(&g, nameHash: 0, fi: fi, nameTok: 0xFFFF_FFFF, ownerTok: ownerTok, tokStart: bt as u32, tokEnd: te as u32, rFlag: islandsOnly ? 0 : 1)
                }
            }
        }
    }
    private static fun collectFileDecls(g: inout DeadGraphBuf, _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, fi: u32, islandsOnly: bool, isEntryFile: bool) {
        let dOff = AstArena.nodeA(ast, root) as usize
        for i in 0..(AstArena.nodeB(ast, root) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { DriverAnalyze.registerFunNode(&g, fSrc, fToks, ast, d: d, fi: fi, ownerTok: 0xFFFF_FFFF, islandsOnly: islandsOnly, isEntryFile: isEntryFile) }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration { DriverAnalyze.collectStructMembers(&g, fSrc, fToks, ast, extra, d: d, fi: fi, islandsOnly: islandsOnly, isEntryFile: isEntryFile) }
            else if dk == AstKind.testDeclaration {
                let body: u32 = AstArena.nodeB(ast, d)
                let bTok: usize = body != 0 ? (AstArena.nodeToken(ast, body) as usize) : fToks.count
                if bTok < fToks.count { DriverAnalyze.pushDeclNode(&g, nameHash: 0, fi: fi, nameTok: 0xFFFF_FFFF, ownerTok: 0xFFFF_FFFF, tokStart: bTok as u32, tokEnd: DeadCodeKernel.bodyTokenEnd(fToks, startTok: bTok) as u32, rFlag: 2) }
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
                if v < g.count && v != u && g.hashes[v] == h && lastMark[v] != markVal && ep < colIdx.count && (g.files[v] == uFile || (g.rootFlags[v] & 5) != 0) {
                    lastMark[v] = markVal
                    colIdx[ep] = v as u32
                    ep +%= 1
                }
                cur = v < hashNext.count ? hashNext[v] : noneId
            }
        }
        ep
    }
    private static fun buildCsrEdges(_ g: DeadGraphBuf, _ b: AnalyzeBatch, _ fileToOrd: Span<u32>, rowOffs: inout Span<u32>, colIdx: inout Span<u32>) {
        let n: usize = g.count
        let noneId: u32 = DeadCodeKernel.none()
        var hashHead = Span<u32>.allocate(count: 32_768)
        var hashNext = Span<u32>.allocate(count: n +% 1)
        var lastMark = Span<u32>.allocate(count: n +% 1)
        defer { hashHead.deallocate()
            hashNext.deallocate()
            lastMark.deallocate() }
        for k in 0..32_768 { hashHead[k] = noneId }
        for u in 0..n {
            hashNext[u] = noneId
            lastMark[u] = 0
            if g.hashes[u] != 0 { DeadCodeKernel.hashBucketInsert(&hashHead, &hashNext, nodeId: u, nameHash: g.hashes[u], mask: 32_767) }
        }
        var ep: usize = 0
        for u in 0..n {
            rowOffs[u] = ep as u32
            let fi = g.files[u] as usize
            let fSrc: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fi)
            let fToks: Span<u64> = DriverAnalyze.fileTokSlice(b, fileToOrd, fi: fi)
            if fToks.count > 0 { ep = DriverAnalyze.addEdgesForNode(u: u, g, fSrc, fToks, hashHead, hashNext, &lastMark, &colIdx, edgePos: ep) }
        }
        rowOffs[n] = ep as u32
    }
    private static fun printOneDeadNode(_ b: AnalyzeBatch, fi: usize, line: u32, _ fSrc: Span<u8>, _ fToks: Span<u64>, nt: usize, ot: usize, tagCode: u32) {
        DriverFS.printStr(tagCode == 2 ? "  dead island: " : (ot != 0xFFFF_FFFF ? "  dead private method: " : "  dead private fun: "))
        DriverAnalyze.printPathAt(b.pathPool, b.pathOffs, fi: fi)
        DriverFS.printStr(":")
        DriverFS.printU32(line)
        DriverFS.printStr(" :: ")
        if ot < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[ot])
            DriverFS.printStr(".") }
        DriverAnalyze.printTokSpan(fSrc, fToks[nt])
        DriverFS.printStr(tagCode == 2 ? " [dead island]\n" : (tagCode != 0 ? " [dead root]\n" : " [transitively dead]\n"))
    }
    private static fun emitDeadNodes(_ g: DeadGraphBuf, _ status: Span<u8>, _ groupRoots: Span<u32>, _ b: AnalyzeBatch, _ fileToOrd: Span<u32>, printLines: bool, islandsOnly: bool, outRecs: inout Span<u32>, recCnt: inout Span<u32>) {
        var printed: u32 = 0
        for u in 0..g.count {
            if status[u] != 0 || g.nameToks[u] == 0xFFFF_FFFF { continue }
            let fi = g.files[u] as usize
            let fSrc: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fi)
            let fToks: Span<u64> = DriverAnalyze.fileTokSlice(b, fileToOrd, fi: fi)
            let nt = g.nameToks[u] as usize
            if nt >= fToks.count { continue }
            let line: u32 = DeadCodeKernel.lineOfOffset(fSrc, byteOffset: tokenOffset(fToks[nt]))
            let tagCode: u32 = (islandsOnly && (g.rootFlags[u] & 4) != 0) ? 2 : (groupRoots[u] == (u as u32) ? 1 : 0)
            DriverAnalyze.pushRec(&outRecs, &recCnt, rule: 2, fi: fi as u32, line: line, aux: tagCode)
            if printLines && printed < 100 { DriverAnalyze.printOneDeadNode(b, fi: fi, line: line, fSrc, fToks, nt: nt, ot: g.ownerToks[u] as usize, tagCode: tagCode)
                printed +%= 1 }
        }
    }
    private static fun parseFilesIntoGraph(_ b: AnalyzeBatch, islandsOnly: bool, fileToOrd: inout Span<u32>, g: inout DeadGraphBuf) {
        var ast = Span<u32>.allocate(count: 262_144)
        var extra = Span<u32>.allocate(count: 262_144)
        defer { ast.deallocate()
            extra.deallocate() }
        var st = Span<u32>(stack: 16)
        for idx in 0..b.fileCount {
            let fi = b.order[idx] as usize
            fileToOrd[fi] = idx as u32
            let fSrc: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fi)
            let tO = b.fileMeta[idx *% 8] as usize
            let fToks: Span<u64> = b.tokPool[tO..(tO +% (b.fileMeta[idx *% 8 +% 1] as usize))]
            let isEntry: bool = islandsOnly && fi < b.pathOffs.count && DeadCodeKernel.isEntryPath(b.pathPool, pathOff: b.pathOffs[fi] as usize)
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 { DriverAnalyze.collectFileDecls(&g, fSrc, fToks, ast, extra, root: root, fi: fi as u32, islandsOnly: islandsOnly, isEntryFile: isEntry) }
        }
    }
    /// Collects dead-code (or whole-program `--islands`) findings via `DeadCodeKernel`; returns `(deadTotal << 32) | deadGroups`.
    pub static fun scanDeadcodeBatch(_ b: AnalyzeBatch, printLines: bool, islandsOnly: bool, outRecs: inout Span<u32>, recCnt: inout Span<u32>) -> u64 {
        var g: DeadGraphBuf = DeadGraphBuf.alloc(32_768)
        var maxFi: usize = b.fileCount
        for idx in 0..b.fileCount { if (b.order[idx] as usize) >= maxFi { maxFi = (b.order[idx] as usize) +% 1 } }
        var fileToOrd = Span<u32>.allocate(count: maxFi +% 1)
        defer { g.release()
            fileToOrd.deallocate() }
        for k in 0..maxFi { fileToOrd[k] = b.fileCount as u32 }
        DriverAnalyze.parseFilesIntoGraph(b, islandsOnly: islandsOnly, &fileToOrd, &g)
        let n: usize = g.count
        var rowOffs = Span<u32>.allocate(count: n +% 2)
        var colIdx = Span<u32>.allocate(count: 262_144)
        var queue = Span<u32>.allocate(count: n +% 1)
        var status = Span<u8>.allocate(count: n +% 1)
        var inDeg = Span<u32>.allocate(count: n +% 1)
        var gRoots = Span<u32>.allocate(count: n +% 1)
        var kernelRoots = Span<u8>.allocate(count: n +% 1)
        defer { rowOffs.deallocate()
            colIdx.deallocate()
            queue.deallocate()
            status.deallocate()
            inDeg.deallocate()
            gRoots.deallocate()
            kernelRoots.deallocate() }
        DriverAnalyze.buildCsrEdges(g, b, fileToOrd, &rowOffs, &colIdx)
        for u in 0..n { kernelRoots[u] = g.rootFlags[u] & 3 }
        let deadTotal: usize = n > 0 ? DeadCodeKernel.leveledReachability(n: n, rowOffs, colIdx, kernelRoots, &queue, &status) : 0
        let deadGroups: usize = deadTotal > 0 ? DeadCodeKernel.deadGroupRoots(n: n, rowOffs, colIdx, status, targetStatus: 0, &inDeg, &queue, &gRoots) : 0
        DriverAnalyze.emitDeadNodes(g, status, gRoots, b, fileToOrd, printLines: printLines, islandsOnly: islandsOnly, &outRecs, &recCnt)
        ((deadTotal as u64) << 32) | (deadGroups as u64)
    }
    /// Runs `al inspect deadcode [--islands] [--strict] [--auto] <files|dirs...>` backed by `DeadCodeKernel`.
    pub static fun runDeadcode(t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, optFlags: u32 = 0) -> i32 {
        let b = AnalyzeBatch(fileCount: fileCount, order: order, pathPool: pathPool, pathOffs: pathOffs, srcPool: srcPool, srcMeta: srcMeta, tokPool: tokPool, fileMeta: fileMeta)
        let islandsOnly: bool = (optFlags & 0x0040_0000) != 0
        var dummyRec = Span<u32>(stack: 1)
        var dummyCnt = Span<u32>(stack: 1)
        let deadTotal = (DriverAnalyze.scanDeadcodeBatch(b, printLines: true, islandsOnly: islandsOnly, &dummyRec, &dummyCnt) >> 32) as u32
        DriverAnalyze.printSummary("al deadcode: ", fileCount: fileCount, metric: deadTotal, islandsOnly ? " unreachable island decls (" : " unreferenced private decls (", t0: t0)
        ((optFlags & 4096) != 0 && deadTotal > 0) ? 1 : 0
    }
    /// Legacy clone-window capacity constant (`32,768`; backed by 262K `CloneKernel.maxTokens()`).
    pub static fun cloneTableCapacity() -> usize { 32_768 }
    private static fun printCloneLoc(_ b: AnalyzeBatch, fi: usize, line: u32) { DriverAnalyze.printPathAt(b.pathPool, b.pathOffs, fi: fi)
        if line > 0 { DriverFS.printStr(":")
            DriverFS.printU32(line) } }
    private static fun emitFilteredClones(pairs: usize, _ triples: Span<u32>, _ tokFile: Span<u32>, _ tokOff: Span<u32>, _ b: AnalyzeBatch, _ fileToOrd: Span<u32>, printLines: bool, outRecs: inout Span<u32>, recCnt: inout Span<u32>) -> u32 {
        var kept: u32 = 0
        for p in 0..pairs {
            let pa = triples[p *% 3] as usize
            let pb = triples[p *% 3 +% 1] as usize
            let fiA = tokFile[pa] as usize
            let fiB = tokFile[pb] as usize
            let srcA: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fiA)
            let srcB: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fiB)
            if srcA.count > 0 && srcB.count > 0 && CloneKernel.isClonePairExempt(srcA, DriverAnalyze.fileTokSlice(b, fileToOrd, fi: fiA), offA: tokOff[pa] as usize, srcB, DriverAnalyze.fileTokSlice(b, fileToOrd, fi: fiB), offB: tokOff[pb] as usize) { continue }
            let lineA: u32 = srcA.count > 0 ? DeadCodeKernel.lineOfOffset(srcA, byteOffset: tokOff[pa] as usize) : 0
            let lineB: u32 = srcB.count > 0 ? DeadCodeKernel.lineOfOffset(srcB, byteOffset: tokOff[pb] as usize) : 0
            let mlen: u32 = triples[p *% 3 +% 2]
            DriverAnalyze.pushRec(&outRecs, &recCnt, rule: 3, fi: fiA as u32, line: lineA > 0 ? lineA : 1, aux: ((mlen & 0xFFFF) << 16) | (lineB & 0xFFFF))
            if printLines && kept < 100 { DriverFS.printStr("  clone (")
                DriverFS.printU32(mlen)
                DriverFS.printStr(" toks): ")
                DriverAnalyze.printCloneLoc(b, fi: fiA, line: lineA)
                DriverFS.printStr(" <-> ")
                DriverAnalyze.printCloneLoc(b, fi: fiB, line: lineB)
                DriverFS.printStr("\n") }
            kept +%= 1
        }
        kept
    }
    /// Collects `@target`-exempt & `al:allow`-filtered clone pairs via `CloneKernel`; returns kept count.
    pub static fun scanCloneBatch(_ b: AnalyzeBatch, printLines: bool, outRecs: inout Span<u32>, recCnt: inout Span<u32>) -> u32 {
        var totalCap: usize = 0
        var maxFi: usize = b.fileCount
        for idx in 0..b.fileCount {
            totalCap +%= (b.fileMeta[idx *% 8 +% 1] as usize) +% 1
            if (b.order[idx] as usize) >= maxFi { maxFi = (b.order[idx] as usize) +% 1 }
        }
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
        var fileToOrd = Span<u32>.allocate(count: maxFi +% 1)
        defer { allIds.deallocate()
            tokFile.deallocate()
            tokOff.deallocate()
            sa.deallocate()
            rank.deallocate()
            tmp.deallocate()
            lcp.deallocate()
            triples.deallocate()
            fileToOrd.deallocate() }
        for k in 0..maxFi { fileToOrd[k] = b.fileCount as u32 }
        var cur: usize = 0
        let sentBase: u32 = CloneKernel.sentinelBase()
        for idx in 0..b.fileCount {
            let fi = b.order[idx] as usize
            fileToOrd[fi] = idx as u32
            let tO = b.fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = DriverAnalyze.fileSrcSlice(b, fi: fi)
            cur = CloneKernel.appendFileStream(fSrc, b.tokPool[tO..(tO +% (b.fileMeta[idx *% 8 +% 1] as usize))], fileIdx: fi as u32, sentinel: sentBase +% (idx as u32), &allIds, &tokFile, &tokOff, curPos: cur)
        }
        let rawPairs: usize = cur >= 48 ? CloneKernel.findClonePairs(allIds, n: cur, minimumTokens: 24, &sa, &rank, &tmp, &lcp, &triples) : 0
        DriverAnalyze.emitFilteredClones(pairs: rawPairs, triples, tokFile, tokOff, b, fileToOrd, printLines: printLines, &outRecs, &recCnt)
    }
    /// Runs `al inspect clones [--strict] [--auto] <files|dirs...>` backed by `CloneKernel` with `@target` exemption.
    pub static fun runClonesWithSrc(t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        let b = AnalyzeBatch(fileCount: fileCount, order: order, pathPool: pathPool, pathOffs: pathOffs, srcPool: srcPool, srcMeta: srcMeta, tokPool: tokPool, fileMeta: fileMeta)
        var dummyRec = Span<u32>(stack: 1)
        var dummyCnt = Span<u32>(stack: 1)
        let pairs: u32 = DriverAnalyze.scanCloneBatch(b, printLines: true, &dummyRec, &dummyCnt)
        DriverAnalyze.printSummary("al clones: ", fileCount: fileCount, metric: pairs, " structural clone pairs (", t0: t0)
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
        var total: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let fSrc: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[(fileMeta[idx *% 8] as usize)..((fileMeta[idx *% 8] as usize) +% (fileMeta[idx *% 8 +% 1] as usize))]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                fCnt[0] = 0
                ObligationKernel.analyzeModule(fSrc, fToks, ast, extra, root: root, &fBuf, &fCnt)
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
    private static fun printDeclHit(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize, _ fSrc: Span<u8>, _ fToks: Span<u64>, ownerTi: usize, nameTi: usize) { DriverFS.printStr("  ")
        DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
        DriverFS.printStr(" :: ")
        if ownerTi < fToks.count { DriverAnalyze.printTokSpan(fSrc, fToks[ownerTi])
            DriverFS.printStr(".") }
        DriverAnalyze.printTokSpan(fSrc, fToks[nameTi])
        DriverFS.printStr("\n") }
    private static fun emitMatchingMembers(_ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32, ownerTi: usize, _ query: Str, qLen: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) -> u32 {
        var hits: u32 = 0
        let mOff = AstArena.nodeA(ast, d) as usize
        for j in 0..(AstArena.nodeB(ast, d) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mti = AstArena.nodeToken(ast, m) as usize
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && mti < fToks.count && DriverAnalyze.tokMatchesQuery(fSrc, fToks[mti], query, qLen: qLen) { DriverAnalyze.printDeclHit(pathPool, pathOffs, fi: fi, fSrc, fToks, ownerTi: ownerTi, nameTi: mti)
                hits +%= 1 }
        }
        hits
    }
    private static fun isSearchableDecl(_ dk: u32) -> bool { dk == AstKind.funDeclaration || dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration || dk == AstKind.protocolDeclaration }
    private static fun emitMatchingDecls(_ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, _ query: Str, qLen: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) -> u32 {
        var hits: u32 = 0
        let dOff = AstArena.nodeA(ast, root) as usize
        for i in 0..(AstArena.nodeB(ast, root) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            let ti = AstArena.nodeToken(ast, d) as usize
            if DriverAnalyze.isSearchableDecl(dk) && ti < fToks.count && DriverAnalyze.tokMatchesQuery(fSrc, fToks[ti], query, qLen: qLen) { DriverAnalyze.printDeclHit(pathPool, pathOffs, fi: fi, fSrc, fToks, ownerTi: fToks.count, nameTi: ti)
                hits +%= 1 }
            if (dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration) && ti < fToks.count { hits +%= DriverAnalyze.emitMatchingMembers(fSrc, fToks, ast, extra, d: d, ownerTi: ti, query, qLen: qLen, pathPool, pathOffs, fi: fi) }
        }
        hits
    }
    /// Runs `al inspect search [--auto] [-o <query>] <files|dirs...>` — case-insensitive declaration search.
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
            let fSrc: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[(fileMeta[idx *% 8] as usize)..((fileMeta[idx *% 8] as usize) +% (fileMeta[idx *% 8 +% 1] as usize))]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 { hits +%= DriverAnalyze.emitMatchingDecls(fSrc, fToks, ast, extra, root: root, effQuery, qLen: qLen, pathPool, pathOffs, fi: fi) }
        }
        DriverAnalyze.printSummary("al search: ", fileCount: fileCount, metric: hits, " declarations matched (", t0: t0)
        0
    }
}
test "DriverAnalyze exposes 32,768-slot clone table capacity" { expect(DriverAnalyze.cloneTableCapacity() == 32_768) }
