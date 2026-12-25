/// Exhaustive `switch` verifier for enum values and `catch e` typed error bindings (`proven mod`).
///
/// Enforces:
/// 1. `switch e { ... }` inside `catch e` MUST either include an unguarded `default` arm or unconditionally
///    cover EVERY declared case of EVERY error enum thrown inside the `do { ... }` block (including
///    cross-module throwing functions resolved via `SemaTable`, nested `if`/`for`/`switch`/`binary`, and `else if`).
/// 2. Guarded arms (`case .a if cond { ... }`) do NOT count as unconditional coverage.
/// 3. Pattern names are verified against the enum's actual declared cases in `SemaTable` so bogus `.fake`
///    cases never inflate coverage.
proven mod compiler.verify.switch_exhaust

use compiler.ast.arena
use compiler.lexer.token
use compiler.sema.symbols
use compiler.verify.ast_walk

/// Stateless exhaustive enum & `catch e` `switch` verifier.
pub struct SwitchExhaust {
    private static fun hashIdent(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u32 {
        let ti = tok as usize
        if ti >= tokens.count { return 0 }
        let t: u64 = tokens[ti]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count { h = (h ^ (src[off +% i] as u32)) *% 16777619 }
        }
        h
    }

    /// Recovers exact `qualHash(EnumName)` from `ownerPrefixHash(EnumName)` in O(1) via modular inverse of FNV-1a prime mod 2^64.
    private static fun enumKeyFromPrefix(_ prefixHash: u64) -> u64 {
        (prefixHash *% 0xCE96_5057_AFF6_957B) ^ 0x2E
    }

    private static fun enumCaseCountByPrefix(_ syms: Span<u64>, symCount: u32, enumPrefix: u64) -> u32 {
        if enumPrefix == 0 { return 0 }
        let sym: u32 = SemaTable.lookup(syms, symbolCount: symCount, SwitchExhaust.enumKeyFromPrefix(enumPrefix))
        if sym == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, sym) != 0x80 { return 0 }
        SemaTable.symbolParameterCount(syms, sym)
    }

    private static fun funThrowsTok(_ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> u32 {
        let fm = AstArena.nodeA(ast, fnNode) as usize
        (fm +% 4 < extra.count && extra[fm +% 4] != 0) ? AstArena.nodeToken(ast, extra[fm +% 4]) : 0xFFFF_FFFF
    }

    private static fun findMethodThrowsTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, structNode: u32, wantFn: u32
    ) -> u32 {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration() && SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, m)) == wantFn {
                let t: u32 = SwitchExhaust.funThrowsTok(ast, extra, fnNode: m)
                if t != 0xFFFF_FFFF { return t }
            }
        }
        0xFFFF_FFFF
    }

    private static fun findLocalFunThrowsPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, callNode: u32
    ) -> u64 {
        let callee: u32 = AstArena.nodeA(ast, callNode)
        let wantOwner: u32 = AstArena.nodeKind(ast, callee) == AstKind.member()
            ? SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))) : 0
        let wantFn: u32 = SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, callee))
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            let dh: u32 = SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, d))
            if dk == AstKind.funDeclaration() && wantOwner == 0 && dh == wantFn {
                let t: u32 = SwitchExhaust.funThrowsTok(ast, extra, fnNode: d)
                if t != 0xFFFF_FFFF { return SemaTable.ownerPrefixHash(src, tokens, ownerToken: t) }
            } else if dk == AstKind.structDeclaration() && wantOwner != 0 && dh == wantOwner {
                let t: u32 = SwitchExhaust.findMethodThrowsTok(src, tokens, ast, extra, structNode: d, wantFn: wantFn)
                if t != 0xFFFF_FFFF { return SemaTable.ownerPrefixHash(src, tokens, ownerToken: t) }
            }
        }
        0
    }

    /// Resolves the thrown error enum `ownerPrefixHash` of `callNode` across BOTH cross-module `SemaTable`
    /// (`paramEnumPrefixKey(fnKey, 15)`) and local `moduleRoot` declarations.
    private static fun findCallThrowsPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, callNode: u32
    ) -> u64 {
        let callee: u32 = AstArena.nodeA(ast, callNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let nameTok: u32 = AstArena.nodeToken(ast, callee)
        let ownerTok: u32 = (ck == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, callee)) == AstKind.ident())
            ? AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)) : 0xFFFF_FFFF
        let fnKey: u64 = SemaTable.qualHash(src, tokens, ownerToken: ownerTok, nameToken: nameTok)
        let tSym: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.paramEnumPrefixKey(fnKey, 15))
        if tSym != 0xFFFF_FFFF {
            let p: u64 = SemaTable.symbolPackedWord(syms, tSym)
            if p != 0 { return p }
        }
        SwitchExhaust.findLocalFunThrowsPrefix(src, tokens, ast, extra, moduleRoot: moduleRoot, callNode: callNode)
    }

    private static fun pushUniquePrefix(_ p: u64, outPrefs: inout Span<u64>, outCnt: inout Span<usize>) {
        if p == 0 { return }
        for i in 0..outCnt[0] {
            if outPrefs[i] == p { return }
        }
        if outCnt[0] < outPrefs.count {
            outPrefs[outCnt[0]] = p
            outCnt[0] +%= 1
        }
    }

    /// Exhaustively collects EVERY distinct error enum `ownerPrefixHash` thrown or propagated (`try` / `throw`)
    /// anywhere inside `node` (descending into `if`/`for`/`switch`/`binary`/nested blocks via `AstExprWalk.directSubNodes`).
    private static fun collectDoBlockErrors(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, node: u32,
        outPrefs: inout Span<u64>, outCnt: inout Span<usize>, depth: u32
    ) {
        if node == 0 || depth > 16 { return }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.doCatchStatement() {
            // Inner `do { ... } catch` handles its own errors; only errors thrown in its `catch` escape outward!
            SwitchExhaust.collectDoBlockErrors(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, node: AstArena.nodeB(ast, node), &outPrefs, &outCnt, depth: depth +% 1)
            return
        }
        if k == AstKind.tryExpression() && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.call() {
            let p: u64 = SwitchExhaust.findCallThrowsPrefix(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, callNode: AstArena.nodeA(ast, node))
            SwitchExhaust.pushUniquePrefix(p, &outPrefs, &outCnt)
        } else if k == AstKind.throwStatement() {
            let tv: u32 = AstArena.nodeA(ast, node)
            if AstArena.nodeKind(ast, tv) == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, tv)) == AstKind.ident() {
                SwitchExhaust.pushUniquePrefix(SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, tv))), &outPrefs, &outCnt)
            }
        }
        var kids = Span<u32>(stack: 32)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: node, &kids)
        for i in 0..n {
            SwitchExhaust.collectDoBlockErrors(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, node: kids[i], &outPrefs, &outCnt, depth: depth +% 1)
        }
    }

    private static fun patternCaseToken(_ ast: Span<u32>, pat: u32) -> u32 {
        let pk: u32 = AstArena.nodeKind(ast, pat)
        if pk == AstKind.member() || pk == AstKind.ident() {
            return AstArena.nodeToken(ast, pat)
        }
        if pk == AstKind.call() {
            let c: u32 = AstArena.nodeA(ast, pat)
            if c == 0 { return AstArena.nodeToken(ast, pat) }
            if AstArena.nodeKind(ast, c) == AstKind.member() || AstArena.nodeKind(ast, c) == AstKind.ident() {
                return AstArena.nodeToken(ast, c)
            }
        }
        0xFFFF_FFFF
    }

    private static fun isDeclaredEnumCase(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, enumPrefix: u64, caseTok: u32
    ) -> bool {
        if caseTok == 0xFFFF_FFFF || enumPrefix == 0 { return false }
        let caseSym: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHashFromPrefix(enumPrefix, src, tokens, nameToken: caseTok))
        caseSym != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, caseSym) == 0x80
    }

    private static fun pushUniqueHash(_ h: u32, seen: inout Span<u32>, count: inout Span<usize>) {
        if h == 0 { return }
        for i in 0..count[0] {
            if seen[i] == h { return }
        }
        if count[0] < seen.count {
            seen[count[0]] = h
            count[0] +%= 1
        }
    }

    private static fun checkSwitchExhaustivePrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, swNode: u32, enumPrefix: u64
    ) -> u32 {
        let totalCases: u32 = SwitchExhaust.enumCaseCountByPrefix(syms, symCount: symCount, enumPrefix: enumPrefix)
        if totalCases == 0 { return 0 }
        let armOff = AstArena.nodeB(ast, swNode) as usize
        let armCnt = AstArena.nodeAux(ast, swNode) as usize
        var seen = Span<u32>(stack: 64)
        var seenCnt = Span<usize>(stack: 1)
        for i in 0..armCnt {
            if armOff +% i >= extra.count { break }
            let arm: u32 = extra[armOff +% i]
            let rawAux: u32 = AstArena.nodeAux(ast, arm)
            let pCnt = (rawAux & 0xFF) as usize
            // Unguarded `default` arm covers all cases unconditionally.
            if pCnt == 0 && (rawAux & 0x100) == 0 { return 0 }
            // Guarded `case .x if cond` arms do NOT unconditionally cover `.x`!
            if (rawAux & 0x100) != 0 { continue }
            let pOff = AstArena.nodeA(ast, arm) as usize
            for j in 0..pCnt {
                if pOff +% j >= extra.count { break }
                let ctok: u32 = SwitchExhaust.patternCaseToken(ast, pat: extra[pOff +% j])
                if SwitchExhaust.isDeclaredEnumCase(src, tokens, syms, symCount: symCount, enumPrefix: enumPrefix, caseTok: ctok) {
                    SwitchExhaust.pushUniqueHash(SwitchExhaust.hashIdent(src, tokens, tok: ctok), &seen, &seenCnt)
                }
            }
        }
        (seenCnt[0] as u32) >= totalCases ? 0 : 1
    }

    private static fun checkSwitchAgainstAllErrors(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, swNode: u32, _ errPrefs: Span<u64>, errCnt: usize
    ) -> u32 {
        for i in 0..errCnt {
            if SwitchExhaust.checkSwitchExhaustivePrefix(src, tokens, ast, extra, syms, symCount: symCount, swNode: swNode, enumPrefix: errPrefs[i]) != 0 {
                return 1
            }
        }
        0
    }

    /// Recursively inspects `catch e` body (including `if`/`else if`, nested `switch`, `for`, blocks via `AstExprWalk.directSubNodes`).
    private static fun checkCatchSubtree(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, node: u32, errKey: u32, _ errPrefs: Span<u64>, errCnt: usize, depth: u32
    ) -> u32 {
        if node == 0 || depth > 14 { return 0 }
        var errs: u32 = 0
        if AstArena.nodeKind(ast, node) == AstKind.switchStatement() {
            let subj: u32 = AstArena.nodeA(ast, node)
            if AstArena.nodeKind(ast, subj) == AstKind.ident() && SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, subj)) == errKey {
                errs +%= SwitchExhaust.checkSwitchAgainstAllErrors(src, tokens, ast, extra, syms, symCount: symCount, swNode: node, errPrefs, errCnt: errCnt)
            }
        }
        var kids = Span<u32>(stack: 32)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: node, &kids)
        for i in 0..n {
            errs +%= SwitchExhaust.checkCatchSubtree(src, tokens, ast, extra, syms, symCount: symCount, node: kids[i], errKey: errKey, errPrefs, errCnt: errCnt, depth: depth +% 1)
        }
        errs
    }

    private static fun walkSubtree(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 14 { return 0 }
        var errs: u32 = 0
        if AstArena.nodeKind(ast, node) == AstKind.doCatchStatement() {
            let doBlk: u32 = AstArena.nodeA(ast, node)
            let catchBlk: u32 = AstArena.nodeB(ast, node)
            let rawEt: u32 = AstArena.nodeToken(ast, node)
            if rawEt > 0 {
                var errPrefs = Span<u64>(stack: 16)
                var errCnt = Span<usize>(stack: 1)
                SwitchExhaust.collectDoBlockErrors(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, node: doBlk, &errPrefs, &errCnt, depth: 0)
                if errCnt[0] > 0 {
                    let errKey: u32 = SwitchExhaust.hashIdent(src, tokens, tok: rawEt -% 1)
                    errs +%= SwitchExhaust.checkCatchSubtree(src, tokens, ast, extra, syms, symCount: symCount, node: catchBlk, errKey: errKey, errPrefs, errCnt: errCnt[0], depth: 0)
                }
            }
        }
        var kids = Span<u32>(stack: 32)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: node, &kids)
        for i in 0..n {
            errs +%= SwitchExhaust.walkSubtree(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, node: kids[i], depth: depth +% 1)
        }
        errs
    }

    /// Checks every `do { ... } catch e { switch e { ... } }` in `moduleRoot` for exhaustive enum coverage.
    pub static fun checkModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32
    ) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var errs: u32 = 0
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() || dk == AstKind.testDeclaration() {
                errs +%= SwitchExhaust.walkSubtree(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, node: AstArena.nodeB(ast, d), depth: 0)
            } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j >= extra.count { break }
                    let m: u32 = extra[mOff +% j]
                    if AstArena.nodeKind(ast, m) == AstKind.funDeclaration() {
                        errs +%= SwitchExhaust.walkSubtree(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, node: AstArena.nodeB(ast, m), depth: 0)
                    }
                }
            }
        }
        errs
    }
}
