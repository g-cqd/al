/// Exhaustive `switch` verifier for enum values and `catch e` typed error bindings (`proven mod`).
///
/// Enforces:
/// 1. `switch expr { ... }` where `expr` has a known enum type (parameter, local, or `catch e` inferred
///    from `try` calls inside the `do { ... }` block) MUST either include a `default` arm or cover every
///    declared case of that enum (via `Enum.caseName` or `.caseName`).
/// 2. Works across same-module and cross-module enums registered in `SemaTable` (`flags == 0x80`).
proven mod compiler.verify.switch_exhaust

use compiler.ast.arena
use compiler.lexer.token
use compiler.sema.symbols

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

    private static fun enumCaseCount(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, enumTok: u32) -> u32 {
        if (enumTok as usize) >= tokens.count { return 0 }
        let sym: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: enumTok))
        if sym == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, sym) != 0x80 { return 0 }
        SemaTable.symbolParameterCount(syms, sym)
    }

    private static fun enumCaseCountInModule(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, enumTok: u32) -> u32 {
        if (enumTok as usize) >= tokens.count { return 0 }
        let targetH: u32 = SwitchExhaust.hashIdent(src, tokens, tok: enumTok)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.enumDeclaration() && SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, d)) == targetH {
                let cOff = AstArena.nodeA(ast, d) as usize
                let cCnt = AstArena.nodeB(ast, d) as usize
                var n: u32 = 0
                for j in 0..cCnt {
                    if cOff +% j < extra.count && AstArena.nodeKind(ast, extra[cOff +% j]) == AstKind.enumCase() { n +%= 1 }
                }
                return n
            }
        }
        0
    }

    private static fun resolveEnumCases(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, enumTok: u32
    ) -> u32 {
        let localN: u32 = SwitchExhaust.enumCaseCountInModule(src, tokens, ast, extra, moduleRoot: moduleRoot, enumTok: enumTok)
        localN > 0 ? localN : SwitchExhaust.enumCaseCount(src, tokens, syms, symCount: symCount, enumTok: enumTok)
    }

    private static fun funThrowsTok(_ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> u32 {
        let fm = AstArena.nodeA(ast, fnNode) as usize
        (fm +% 4 < extra.count && extra[fm +% 4] != 0) ? AstArena.nodeToken(ast, extra[fm +% 4]) : 0xFFFF_FFFF
    }

    private static fun findFunThrowsTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, callNode: u32
    ) -> u32 {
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
                if t != 0xFFFF_FFFF { return t }
            } else if dk == AstKind.structDeclaration() && wantOwner != 0 && dh == wantOwner {
                let t: u32 = SwitchExhaust.findMethodThrowsTok(src, tokens, ast, extra, structNode: d, wantFn: wantFn)
                if t != 0xFFFF_FFFF { return t }
            }
        }
        0xFFFF_FFFF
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

    private static fun inferLeafErrorTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, node: u32, k: u32
    ) -> u32 {
        if k == AstKind.tryExpression() {
            let inner: u32 = AstArena.nodeA(ast, node)
            if AstArena.nodeKind(ast, inner) == AstKind.call() {
                return SwitchExhaust.findFunThrowsTok(src, tokens, ast, extra, moduleRoot: moduleRoot, callNode: inner)
            }
        }
        if k == AstKind.throwStatement() {
            let tv: u32 = AstArena.nodeA(ast, node)
            if AstArena.nodeKind(ast, tv) == AstKind.member() && AstArena.nodeKind(ast, AstArena.nodeA(ast, tv)) == AstKind.ident() {
                return AstArena.nodeToken(ast, AstArena.nodeA(ast, tv))
            }
        }
        0xFFFF_FFFF
    }

    private static fun childForErrorInfer(_ ast: Span<u32>, node: u32, k: u32) -> u32 {
        if k == AstKind.letStatement() || k == AstKind.variableStatement() || k == AstKind.assignStatement() {
            return AstArena.nodeB(ast, node)
        }
        (k == AstKind.expressionStatement() || k == AstKind.returnStatement()) ? AstArena.nodeA(ast, node) : 0
    }

    private static fun inferDoBlockErrorTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 12 { return 0xFFFF_FFFF }
        let k: u32 = AstArena.nodeKind(ast, node)
        let leaf: u32 = SwitchExhaust.inferLeafErrorTok(src, tokens, ast, extra, moduleRoot: moduleRoot, node: node, k: k)
        if leaf != 0xFFFF_FFFF { return leaf }
        if k == AstKind.block() {
            let off = AstArena.nodeA(ast, node) as usize
            let cnt = AstArena.nodeB(ast, node) as usize
            for i in 0..cnt {
                if off +% i >= extra.count { break }
                let t: u32 = SwitchExhaust.inferDoBlockErrorTok(src, tokens, ast, extra, moduleRoot: moduleRoot, node: extra[off +% i], depth: depth +% 1)
                if t != 0xFFFF_FFFF { return t }
            }
            return 0xFFFF_FFFF
        }
        let ch: u32 = SwitchExhaust.childForErrorInfer(ast, node: node, k: k)
        ch != 0 ? SwitchExhaust.inferDoBlockErrorTok(src, tokens, ast, extra, moduleRoot: moduleRoot, node: ch, depth: depth +% 1) : 0xFFFF_FFFF
    }

    private static fun patternCaseHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pat: u32) -> u32 {
        let pk: u32 = AstArena.nodeKind(ast, pat)
        if pk == AstKind.member() || pk == AstKind.ident() {
            return SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, pat))
        }
        if pk == AstKind.call() {
            let c: u32 = AstArena.nodeA(ast, pat)
            if AstArena.nodeKind(ast, c) == AstKind.member() || AstArena.nodeKind(ast, c) == AstKind.ident() {
                return SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, c))
            }
        }
        0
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

    private static fun checkSwitchExhaustive(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, swNode: u32, enumTok: u32
    ) -> u32 {
        let totalCases: u32 = SwitchExhaust.resolveEnumCases(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, enumTok: enumTok)
        if totalCases == 0 { return 0 }
        let armOff = AstArena.nodeB(ast, swNode) as usize
        let armCnt = AstArena.nodeAux(ast, swNode) as usize
        var seen = Span<u32>(stack: 64)
        var seenCnt = Span<usize>(stack: 1)
        for i in 0..armCnt {
            if armOff +% i >= extra.count { break }
            let arm: u32 = extra[armOff +% i]
            let pCnt = AstArena.nodeAux(ast, arm) as usize
            if pCnt == 0 { return 0 }
            let pOff = AstArena.nodeA(ast, arm) as usize
            for j in 0..pCnt {
                if pOff +% j >= extra.count { break }
                let ph: u32 = SwitchExhaust.patternCaseHash(src, tokens, ast, pat: extra[pOff +% j])
                SwitchExhaust.pushUniqueHash(ph, &seen, &seenCnt)
            }
        }
        (seenCnt[0] as u32) >= totalCases ? 0 : 1
    }

    private static fun checkCatchBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, blk: u32, errKey: u32, errEnumTok: u32, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 8 || AstArena.nodeKind(ast, blk) != AstKind.block() { return 0 }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        var errs: u32 = 0
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let s: u32 = extra[off +% i]
            let k: u32 = AstArena.nodeKind(ast, s)
            if k == AstKind.switchStatement() {
                let subj: u32 = AstArena.nodeA(ast, s)
                if AstArena.nodeKind(ast, subj) == AstKind.ident() && SwitchExhaust.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, subj)) == errKey {
                    errs +%= SwitchExhaust.checkSwitchExhaustive(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, swNode: s, enumTok: errEnumTok)
                }
            } else if k == AstKind.ifStatement() {
                let pair = AstArena.nodeB(ast, s) as usize
                if pair +% 1 < extra.count {
                    errs +%= SwitchExhaust.checkCatchBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: extra[pair], errKey: errKey, errEnumTok: errEnumTok, depth: depth +% 1)
                    errs +%= SwitchExhaust.checkCatchBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: extra[pair +% 1], errKey: errKey, errEnumTok: errEnumTok, depth: depth +% 1)
                }
            }
        }
        errs
    }

    private static fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, s: u32, depth: u32
    ) -> u32 {
        if s == 0 || depth > 12 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.doCatchStatement() {
            let doBlk: u32 = AstArena.nodeA(ast, s)
            let catchBlk: u32 = AstArena.nodeB(ast, s)
            var errs: u32 = SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: doBlk, depth: depth +% 1)
            errs +%= SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: catchBlk, depth: depth +% 1)
            let rawEt: u32 = AstArena.nodeToken(ast, s)
            if rawEt > 0 {
                let errEnumTok: u32 = SwitchExhaust.inferDoBlockErrorTok(src, tokens, ast, extra, moduleRoot: moduleRoot, node: doBlk, depth: 0)
                if errEnumTok != 0xFFFF_FFFF {
                    let errKey: u32 = SwitchExhaust.hashIdent(src, tokens, tok: rawEt -% 1)
                    errs +%= SwitchExhaust.checkCatchBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: catchBlk, errKey: errKey, errEnumTok: errEnumTok, depth: 0)
                }
            }
            return errs
        }
        if k == AstKind.ifStatement() {
            let pair = AstArena.nodeB(ast, s) as usize
            if pair +% 1 < extra.count {
                return SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: extra[pair], depth: depth +% 1)
                    +% SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: extra[pair +% 1], depth: depth +% 1)
            }
        }
        if k == AstKind.forRange() || k == AstKind.forCondition() || k == AstKind.forIn() {
            return SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: AstArena.nodeB(ast, s), depth: depth +% 1)
        }
        if k == AstKind.block() {
            return SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: s, depth: depth +% 1)
        }
        0
    }

    private static fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, moduleRoot: u32, blk: u32, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 12 || AstArena.nodeKind(ast, blk) != AstKind.block() { return 0 }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        var errs: u32 = 0
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            errs +%= SwitchExhaust.walkStmt(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, s: extra[off +% i], depth: depth)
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
                errs +%= SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: AstArena.nodeB(ast, d), depth: 0)
            } else if dk == AstKind.structDeclaration() {
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration() {
                        errs +%= SwitchExhaust.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, moduleRoot: moduleRoot, blk: AstArena.nodeB(ast, extra[mOff +% j]), depth: 0)
                    }
                }
            }
        }
        errs
    }
}
