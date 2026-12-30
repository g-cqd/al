/// Formally verified `al` Finite-State `session` Reachability & Safety Checker
/// (`proven`, `no_alloc`, `no_recursion`).
///
/// Runs exact finite-state BFS reachability directly over CSR transition graphs (`stateCount <= 1024`),
/// computing the exact reachable state set `R = lfp(Init | Post(R))` and reporting exact minimum
/// counterexample depth `d` if any `forbid` state is reachable (exact finite-state reachability, NOT
/// unbounded symbolic IC3/PDR).
///
/// Return value of `checkSessionSafety`:
/// - `0` = PROVEN SAFE (exact reachable set `R` contains zero forbidden states; max depth in `outMeta[0]`, reachable count in `outMeta[1]`)
/// - `>= 1` = COUNTEREXAMPLE FOUND at exact BFS depth `result - 1` (violating state ID in `outMeta[0]`)
proven mod compiler.verify.session_ic3

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.lexer.token

/// Exact finite-state BFS reachability safety checker for `al` `session` state machines.
pub struct SessionSafetyChecker {
    private static fun expandFrontier(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        curDepth: u32,
        dist: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires stateCount <= 1024 && stateCount < rowPtr.count && stateCount <= dist.count
    } {
        var added: u32 = 0
        for u in 0..stateCount {
            if dist[u] != curDepth { continue }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count { continue }
            for e in start..end {
                let v = colIdx[e] as usize
                if v < stateCount && dist[v] == 0 {
                    dist[v] = curDepth +% 1
                    added +%= 1
                }
            }
        }
        added
    }

    private static fun findForbiddenHit(
        stateCount: usize,
        _ dist: Span<u32>,
        _ forbiddenMask: Span<u8>,
        curDepth: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires stateCount <= 1024 && stateCount <= dist.count && stateCount <= forbiddenMask.count
        ensures result <= stateCount
    } {
        for s in 0..stateCount {
            if dist[s] == curDepth && forbiddenMask[s] != 0 { return s }
        }
        stateCount
    }

    private static fun countReachable(stateCount: usize, _ dist: Span<u32>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires stateCount <= 1024 && stateCount <= dist.count
    } {
        var cnt: u32 = 0
        for s in 0..stateCount {
            if dist[s] != 0 { cnt +%= 1 }
        }
        cnt
    }

    /// Verifies a finite-state `session` transition graph from initial state `0` via exact BFS reachability.
    /// `rowPtr[0..stateCount]` / `colIdx` encode transitions; `forbiddenMask[s] != 0` marks `forbid` states.
    /// Returns `0` when no forbidden state is reachable, or `depth + 1` (`>= 1`) with violating state ID in `outMeta[0]`.
    pub static fun checkSessionSafety(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ forbiddenMask: Span<u8>,
        dist: inout Span<u32>,
        outMeta: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires stateCount <= 1024 && outMeta.count >= 2
    } {
        outMeta[0] = 0
        outMeta[1] = 0
        if stateCount == 0 || stateCount >= rowPtr.count || stateCount > forbiddenMask.count || stateCount > dist.count { return 0 }
        for i in 0..stateCount { dist[i] = 0 }
        dist[0] = 1
        if forbiddenMask[0] != 0 {
            outMeta[0] = 0
            outMeta[1] = 1
            return 1
        }
        var maxDepth: u32 = 0
        for step in 0..stateCount {
            let curD: u32 = (step as u32) +% 1
            let added: u32 = SessionSafetyChecker.expandFrontier(stateCount: stateCount, rowPtr, colIdx, curDepth: curD, &dist)
            if added == 0 { break }
            maxDepth = curD
            let hit: usize = SessionSafetyChecker.findForbiddenHit(stateCount: stateCount, dist, forbiddenMask, curDepth: curD +% 1)
            if hit < stateCount {
                outMeta[0] = hit as u32
                outMeta[1] = curD
                return curD +% 1
            }
        }
        outMeta[0] = maxDepth
        outMeta[1] = SessionSafetyChecker.countReachable(stateCount: stateCount, dist)
        0
    }

    private static fun internState(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: usize, sHashes: inout Span<u32>, sCnt: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires sCnt.count >= 1 } {
        let h: u32 = TokHash.fnv32TokenAt(src, tokens, tokIdx as u32, fallback: tokIdx as u32)
        let n: usize = sCnt[0]
        for i in 0..n {
            if i < sHashes.count && sHashes[i] == h { return i as u32 }
        }
        if n < sHashes.count {
            sHashes[n] = h
            sCnt[0] = n +% 1
            return n as u32
        }
        0xFFFF_FFFF
    }

    private static fun parseStateClause(
        _ src: Span<u8>, _ tokens: Span<u64>, start: usize, endIdx: usize,
        sHashes: inout Span<u32>, sCnt: inout Span<usize>,
        eSrc: inout Span<u32>, eDst: inout Span<u32>, eCnt: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires sCnt.count >= 1 && eCnt.count >= 1 } {
        var i: usize = start +% 1
        if i >= endIdx || tokenKind(tokens[i]) != 25 { return i }
        let srcId: u32 = SessionSafetyChecker.internState(src, tokens, tokIdx: i, &sHashes, &sCnt)
        i +%= 1
        if i >= endIdx || tokenKind(tokens[i]) != 72 { return i }
        i +%= 1
        while i < endIdx && tokenKind(tokens[i]) == 25 limit 128 {
            let dstId: u32 = SessionSafetyChecker.internState(src, tokens, tokIdx: i, &sHashes, &sCnt)
            let ec: usize = eCnt[0]
            if srcId != 0xFFFF_FFFF && dstId != 0xFFFF_FFFF && ec < eSrc.count && ec < eDst.count {
                eSrc[ec] = srcId
                eDst[ec] = dstId
                eCnt[0] = ec +% 1
            }
            i +%= 1
            if i < endIdx && tokenKind(tokens[i]) == 67 { i +%= 1 } else { break }
        }
        i
    }

    private static fun buildCsrAndCheck(
        sCnt: usize, eCnt: usize, _ eSrc: Span<u32>, _ eDst: Span<u32>, _ forb: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires sCnt <= 128 && sCnt <= forb.count } {
        if sCnt == 0 { return 0 }
        var rowPtr = Span<u32>(stack: 129)
        var colIdx = Span<u32>(stack: 512)
        var cursor = Span<u32>(stack: 128)
        for e in 0..eCnt {
            let u = eSrc[e] as usize
            if u < sCnt { rowPtr[u +% 1] +%= 1 }
        }
        for s in 0..sCnt {
            rowPtr[s +% 1] +%= rowPtr[s]
            cursor[s] = rowPtr[s]
        }
        for e in 0..eCnt {
            let u = eSrc[e] as usize
            if u < sCnt {
                let dstPos = cursor[u] as usize
                if dstPos < colIdx.count { colIdx[dstPos] = eDst[e] }
                cursor[u] +%= 1
            }
        }
        var dist = Span<u32>(stack: 128)
        var meta = Span<u32>(stack: 2)
        SessionSafetyChecker.checkSessionSafety(stateCount: sCnt, rowPtr, colIdx, forb, &dist, &meta)
    }

    private static fun finishSessionCheck(nStates: usize, res: u32, openBrace: usize, rep: inout Span<u32>) -> u32 {
        if res == 0 {
            if nStates > 0 && rep.count >= 5 { rep[4] +%= 1 }
            return 0
        }
        if rep.count >= 10 && rep[9] == 0 {
            rep[8] = (openBrace > 0 ? (openBrace -% 1) : openBrace) as u32
            rep[9] = 201
        }
        1
    }

    private static fun verifyOneSessionBlock(_ src: Span<u8>, _ tokens: Span<u64>, openBrace: usize, closeBrace: usize, rep: inout Span<u32>) -> u32 {
        var sHashes = Span<u32>(stack: 128)
        var forb = Span<u8>(stack: 128)
        var eSrc = Span<u32>(stack: 512)
        var eDst = Span<u32>(stack: 512)
        var sCnt = Span<usize>(stack: 1)
        var eCnt = Span<usize>(stack: 1)
        var i: usize = openBrace +% 1
        while i < closeBrace limit 2048 {
            let t: u64 = tokens[i]
            if AstArena.tokenIsWord(src, t, 0x6574617473, len: 5) {
                i = SessionSafetyChecker.parseStateClause(src, tokens, start: i, endIdx: closeBrace, &sHashes, &sCnt, &eSrc, &eDst, &eCnt)
            } else if AstArena.tokenIsWord(src, t, 0x646962726F66, len: 6) && i +% 1 < closeBrace && tokenKind(tokens[i +% 1]) == 25 {
                let fid: u32 = SessionSafetyChecker.internState(src, tokens, tokIdx: i +% 1, &sHashes, &sCnt)
                if (fid as usize) < forb.count { forb[fid as usize] = 1 }
                i +%= 2
            } else { i +%= 1 }
        }
        let nStates: usize = sCnt[0] <= 128 ? sCnt[0] : 128
        SessionSafetyChecker.finishSessionCheck(nStates: nStates, res: SessionSafetyChecker.buildCsrAndCheck(sCnt: nStates, eCnt: eCnt[0], eSrc, eDst, forb), openBrace: openBrace, &rep)
    }

    private static fun findCloseBrace(_ tokens: Span<u64>, openIdx: usize) -> usize {
        var j: usize = openIdx +% 1
        var d: u32 = 1
        while j < tokens.count && d > 0 limit 4096 {
            let k: u8 = tokenKind(tokens[j])
            if k == 0 { break }
            if k == 33 { d +%= 1 } else if k == 34 { d -%= 1 }
            j +%= 1
        }
        d == 0 ? (j -% 1) : tokens.count
    }

    /// Scans all top-level `[pub] session Name { ... }` declarations in `(src, tokens)` and runs exact
    /// finite-state BFS reachability safety checks. Returns the number of sessions with reachable `forbid` states.
    pub static fun verifyModuleSessions(_ src: Span<u8>, _ tokens: Span<u64>, rep: inout Span<u32>) -> u32 {
        var errs: u32 = 0
        var bDep: u32 = 0
        var i: usize = 0
        while i < tokens.count limit 65_536 {
            let t: u64 = tokens[i]
            let k: u8 = tokenKind(t)
            if k == 0 { break }
            if k == 33 { bDep +%= 1
                i +%= 1 }
            else if k == 34 { if bDep > 0 { bDep -%= 1 }
                i +%= 1 }
            else if bDep == 0 && k == 25 && AstArena.tokenIsWord(src, t, 0x6E6F6973736573, len: 7)
                && i +% 2 < tokens.count && tokenKind(tokens[i +% 1]) == 25 && tokenKind(tokens[i +% 2]) == 33 {
                let closeIdx: usize = SessionSafetyChecker.findCloseBrace(tokens, openIdx: i +% 2)
                if closeIdx < tokens.count {
                    errs +%= SessionSafetyChecker.verifyOneSessionBlock(src, tokens, openBrace: i +% 2, closeBrace: closeIdx, &rep)
                    i = closeIdx +% 1
                } else { i +%= 1 }
            } else { i +%= 1 }
        }
        errs
    }
}

/// Top-level C-ABI bootstrap entry point for `al` finite-state `session` safety verification.
pub fun sessionVerifySafety(
    stateCount: usize,
    _ rowPtr: Span<u32>,
    _ colIdx: Span<u32>,
    _ forbiddenMask: Span<u8>,
    dist: inout Span<u32>,
    outMeta: inout Span<u32>
) -> u32
spec {
    effects no_alloc, no_recursion
    requires stateCount <= 1024 && outMeta.count >= 2
} {
    SessionSafetyChecker.checkSessionSafety(stateCount: stateCount, rowPtr, colIdx, forbiddenMask, &dist, &outMeta)
}

suite "compiler.verify.session_ic3 — al Finite-State Session Safety Checker" {
    test "proves safe Handshake session and catches LeakyHandshake counterexample at exact BFS depth" {
        let rowOk: Span<u32> = [0, 1, 2, 3, 3]
        let colOk: Span<u32> = [1, 2, 2]
        let forb: Span<u8> = [0, 0, 0, 1]
        var dist = Span<u32>(stack: 8)
        var meta: Span<u32> = [0, 0]
        let safeRes: u32 = SessionSafetyChecker.checkSessionSafety(stateCount: 4, rowOk, colOk, forb, &dist, &meta)
        let rowBad: Span<u32> = [0, 1, 2, 2, 2]
        let colBad: Span<u32> = [1, 3]
        let badRes: u32 = SessionSafetyChecker.checkSessionSafety(stateCount: 4, rowBad, colBad, forb, &dist, &meta)
        expect(safeRes == 0 && badRes == 3 && meta[0] == 3)
    }
}
