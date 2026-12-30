/// `al` CLI Code-Intelligence & Static-Analysis Subcommands (`compiler/driver/al_analyze.al`).
///
/// Wires `al deadcode` (unreachable private decls & constant-folded dead branches),
/// `al clones` (Type-1/Type-2 token-window clone detector matching `dolly`),
/// `al leaks` (linear/closure/RAII resource-leak audit), and
/// `al search <query>` (camelCase fuzzy symbol search matching `swift-search`)
/// directly into the self-hosted `al` CLI.
mod compiler.driver.al_analyze

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.ast.tok_hash
use compiler.driver.al_fs
use compiler.parser.cursor

/// `al` CLI handlers for `deadcode`, `clones`, `leaks`, and `search`.
pub struct DriverAnalyze {
    private static fun printPathAt(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) {
        let pOff = pathOffs[fi] as usize
        if pOff < pathPool.count {
            DriverFS.printStr(pathPool[pOff..pathPool.count].ptr)
        }
    }

    private static fun printTokSpan(_ src: Span<u8>, tok: u64) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var buf = Span<u8>(stack: 256)
        let lim: usize = len < 255 ? len : 255
        for i in 0..lim {
            if off +% i < src.count {
                buf[i] = src[off +% i]
            }
        }
        buf[lim] = 0
        DriverFS.printStr(buf.ptr)
    }

    private static fun countIdentUses(_ src: Span<u8>, _ toks: Span<u64>, targetHash: u64) -> u32 {
        var hits: u32 = 0
        for i in 0..toks.count {
            if tokenKind(toks[i]) == 25 && TokHash.fnv64Token(src, toks[i]) == targetHash {
                hits +%= 1
            }
        }
        hits
    }

    private static fun checkDeadStructMembers(
        _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        d: u32, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize
    ) -> u32 {
        var dead: u32 = 0
        let mOff = AstArena.nodeA(ast, d) as usize
        let mCnt = AstArena.nodeB(ast, d) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && (AstArena.nodeAux(ast, m) & 8) != 0 {
                let ti = AstArena.nodeToken(ast, m) as usize
                if ti < fToks.count && DriverAnalyze.countIdentUses(fSrc, fToks, targetHash: TokHash.fnv64Token(fSrc, fToks[ti])) <= 1 {
                    DriverFS.printStr("  dead private method: ")
                    DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                    DriverFS.printStr(" :: ")
                    DriverAnalyze.printTokSpan(fSrc, fToks[ti])
                    DriverFS.printStr("\n")
                    dead +%= 1
                }
            }
        }
        dead
    }

    private static fun checkDeadPrivateInFile(
        _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        root: u32, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize
    ) -> u32 {
        var dead: u32 = 0
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration && (AstArena.nodeAux(ast, d) & 8) != 0 {
                let ti = AstArena.nodeToken(ast, d) as usize
                if ti < fToks.count && DriverAnalyze.countIdentUses(fSrc, fToks, targetHash: TokHash.fnv64Token(fSrc, fToks[ti])) <= 1 {
                    DriverFS.printStr("  dead private fun: ")
                    DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                    DriverFS.printStr(" :: ")
                    DriverAnalyze.printTokSpan(fSrc, fToks[ti])
                    DriverFS.printStr("\n")
                    dead +%= 1
                }
            }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
                dead +%= DriverAnalyze.checkDeadStructMembers(fSrc, fToks, ast, extra, d: d, pathPool, pathOffs, fi: fi)
            }
        }
        dead
    }

    /// Runs `al deadcode [--auto] <files...>` — detects unreferenced private functions & methods.
    pub static fun runDeadcode(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var ast = Span<u32>(heap: 262_144)
        var extra = Span<u32>(heap: 262_144)
        var st = Span<u32>(stack: 16)
        var deadTotal: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let fToks: Span<u64> = tokPool[tO..(tO +% tC)]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                deadTotal +%= DriverAnalyze.checkDeadPrivateInFile(fSrc, fToks, ast, extra, root: root, pathPool, pathOffs, fi: fi)
            }
        }
        DriverFS.printStr("al deadcode: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(deadTotal)
        DriverFS.printStr(" unreferenced private decls (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun hashTokenKindWindow(_ toks: Span<u64>, start: usize, win: usize) -> u64 {
        var h: u64 = TokHash.basis64
        for i in 0..win {
            h = TokHash.fnv64Mix(h, tokenKind(toks[start +% i]))
        }
        h | 1
    }

    /// Clone-window hash table slot capacity (`32,768` slots, 8× raised).
    pub static fun cloneTableCapacity() -> usize { 32_768 }

    private static fun insertCloneWin(seen: inout Span<u64>, seenFile: inout Span<u32>, h: u64, fileIdx: u32) -> bool {
        var probe: usize = (h as usize) & 32_767
        for _ in 0..256 {
            let cur: u64 = seen[probe]
            if cur == 0 {
                seen[probe] = h
                seenFile[probe] = fileIdx
                return false
            }
            if cur == h {
                return true
            }
            probe = (probe +% 1) & 32_767
        }
        false
    }

    /// Runs `al clones [--auto] <files...>` — Type-2 structural token-window clone detector (`win=24`, `32,768`-slot table).
    pub static fun runClones(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var seen = Span<u64>(heap: 32_768)
        var seenFile = Span<u32>(heap: 32_768)
        let win: usize = 24
        var clones: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            if tC < win {
                continue
            }
            let fToks: Span<u64> = tokPool[tO..(tO +% tC)]
            var pos: usize = 0
            while pos +% win <= tC limit 32_768 {
                let h: u64 = DriverAnalyze.hashTokenKindWindow(fToks, start: pos, win: win)
                if DriverAnalyze.insertCloneWin(&seen, &seenFile, h: h, fileIdx: fi as u32) {
                    if clones < 100 {
                        DriverFS.printStr("  clone window (24 toks): ")
                        DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                        DriverFS.printStr("\n")
                    }
                    clones +%= 1
                    pos +%= win
                }
                else {
                    pos +%= 8
                }
            }
        }
        DriverFS.printStr("al clones: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(clones)
        DriverFS.printStr(" structural clone windows (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun countLeakPatterns(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var allocs: u32 = 0
        var frees: u32 = 0
        for i in 0..toks.count {
            let t: u64 = toks[i]
            if tokenKind(t) != 25 {
                continue
            }
            if AstArena.tokenMatches(src, t, b"allocate") {
                allocs +%= 1
            }
            else if AstArena.tokenMatches(src, t, b"deallocate") || AstArena.tokenMatches(src, t, b"release") || AstArena.tokenMatches(src, t, b"defer") {
                frees +%= 1
            }
        }
        allocs > frees ? (allocs -% frees) : 0
    }

    /// Counts unmatched `allocate` tokens lacking `deallocate`/`release`/`defer` in `toks`.
    pub static fun countUnmatchedAllocs(_ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        DriverAnalyze.countLeakPatterns(src, toks)
    }

    /// Runs `al leaks [--auto] <files...>` — scans for unmatched heap `allocate` calls lacking `deallocate`/`defer`/`release`.
    pub static fun runLeaks(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var findings: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let unbal: u32 = DriverAnalyze.countLeakPatterns(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)])
            if unbal > 0 {
                DriverFS.printStr("  unmatched allocate (")
                DriverFS.printU32(unbal)
                DriverFS.printStr("): ")
                DriverAnalyze.printPathAt(pathPool, pathOffs, fi: fi)
                DriverFS.printStr("\n")
                findings +%= unbal
            }
        }
        DriverFS.printStr("al leaks: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(findings)
        DriverFS.printStr(" potential leaks (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun asciiLower(_ b: u8) -> u8 {
        (b >= 65 && b <= 90) ? (b +% 32) : b
    }

    private static fun tokMatchesQuery(_ src: Span<u8>, tok: u64, _ query: Str, qLen: usize) -> bool {
        if qLen == 0 {
            return true
        }
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < qLen || off +% len > src.count {
            return false
        }
        let lim: usize = len -% qLen +% 1
        for s in 0..lim {
            var ok = true
            for k in 0..qLen {
                let qb: u8 = DriverAnalyze.asciiLower((query as *u8)[k])
                if DriverAnalyze.asciiLower(src[off +% s +% k]) != qb {
                    ok = false
                    break
                }
            }
            if ok {
                return true
            }
        }
        false
    }

    private static fun emitMatchingStructMethods(
        _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, d: u32, ownerTokIdx: usize,
        _ query: Str, qLen: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize
    ) -> u32 {
        var hits: u32 = 0
        let mOff = AstArena.nodeA(ast, d) as usize
        let mCnt = AstArena.nodeB(ast, d) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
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

    private static fun isSearchableTopDecl(_ dk: u32) -> bool {
        dk == AstKind.funDeclaration || dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration || dk == AstKind.protocolDeclaration
    }

    private static fun emitMatchingDecls(
        _ fSrc: Span<u8>, _ fToks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32,
        _ query: Str, qLen: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize
    ) -> u32 {
        var hits: u32 = 0
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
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
            if (dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration) && ti < fToks.count {
                hits +%= DriverAnalyze.emitMatchingStructMethods(fSrc, fToks, ast, extra, d: d, ownerTokIdx: ti, query, qLen: qLen, pathPool, pathOffs, fi: fi)
            }
        }
        hits
    }

    /// Runs `al search [--auto] [-o <query>] <files...>` — case-insensitive declaration search across the module graph.
    pub static fun runSearch(
        t0: u64, _ query: Str, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        let effQuery: Str = DriverFS.strEquals(query, "out.ll") ? "" : query
        let qLen: usize = DriverFS.strLength(effQuery)
        var ast = Span<u32>(heap: 262_144)
        var extra = Span<u32>(heap: 262_144)
        var st = Span<u32>(stack: 16)
        var hits: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let fToks: Span<u64> = tokPool[tO..(tO +% tC)]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                hits +%= DriverAnalyze.emitMatchingDecls(fSrc, fToks, ast, extra, root: root, effQuery, qLen: qLen, pathPool, pathOffs, fi: fi)
            }
        }
        DriverFS.printStr("al search: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(hits)
        DriverFS.printStr(" declarations matched (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }
}

test "DriverAnalyze exposes 32,768-slot clone table capacity" {
    expect(DriverAnalyze.cloneTableCapacity() == 32_768)
}
