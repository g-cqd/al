/// Self-hosted checking of protocol `axiom`s on `struct` conformances (AX-3).
///
/// For every `struct S: P` and every `axiom` of `P`, parameters typed `Self` are bound as records of `S`'s
/// fields and the law is evaluated (methods resolve in `S` first) over 512 boundary-value points, including
/// points where parameters are equal so that equality guards (transitivity, hash consistency) are exercised.
/// This is a bounded refutation check, not a proof: it is counted as a checked obligation (`rep[4]`), never
/// as a proof, and the Stage-0 FormalSAT discharge remains authoritative.
/// - `extend T: P` conformances use `T`'s fields and resolve methods in every declaration of `T`.
/// - `enum E: P` conformers are not modelled yet: an error in `proven` modules, skipped elsewhere.
/// - A law that fails at some point, an impure law, or a `where` guard no point satisfies (R1) is an error.
/// - Parameters or fields outside `u64`/`i64`/`usize`/`bool` cannot be modelled yet: an error in `proven`
///   modules (fail closed), skipped elsewhere.
proven mod compiler.verify.protocol_axioms

use compiler.ast.arena
use compiler.lexer.token
use compiler.verify.axiom_env
use compiler.verify.axiom_law
use compiler.verify.axiom_verify

/// Protocol-axiom checks over `struct` conformances in a parsed module (AX-3).
pub struct ProtocolAxiomVerifier {
    /// `1` = 64-bit integer, `2` = bool, `3` = `Self` record, `0` = unsupported.
    private static fun typeKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> u32 {
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        if typeNode == 0 || ti >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[ti]
        if AstArena.tokenIsWord(src, tok, 0x666C6553, len: 4) {
            return 3
        }
        if AstArena.tokenIsWord(src, tok, 0x6C6F6F62, len: 4) {
            return 2
        }
        let isInt: bool = AstArena.tokenIsWord(src, tok, 0x343675, len: 3) || AstArena.tokenIsWord(src, tok, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x657A697375, len: 5)
        isInt ? 1 : 0
    }

    /// Field kinds of `structNode` into `kinds`/`hashes`; returns the field count, or `0` if any field is unsupported.
    private static fun recordFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, kinds: inout Span<u32>, hashes: inout Span<u32>
    ) -> usize {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var n: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                let fk: u32 = ProtocolAxiomVerifier.typeKind(src, tokens, ast, typeNode: AstArena.nodeA(ast, m))
                if fk == 0 || fk == 3 || n >= kinds.count {
                    return 0
                }
                kinds[n] = fk
                hashes[n] = AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, m))
                n +%= 1
            }
        }
        n
    }

    private static fun pointValue(kind: u32, t: usize, param: usize, field: usize) -> u64 {
        let mixed: u64 = (((t as u64) *% 0x9E37_79B9) ^ ((param as u64) *% 0x85EB_CA6B) ^ ((field as u64) *% 0xC2B2_AE35)) >> 7
        let v: u64 = AxiomLawVerifier.edgeValue((mixed % 9) as usize)
        kind == 2 ? (v & 1) : v
    }

    /// Point `t`: pattern `t & 3` makes parameter 1 equal to 0, 2 equal to 1, or all equal to 0.
    private static fun sourceParam(t: usize, i: usize, _ pKinds: Span<u32>) -> usize {
        let pat: usize = t & 3
        let si: usize = (pat == 1 && i == 1) || (pat == 2 && i == 2) ? i -% 1 : ((pat == 3 && i > 0) ? 0 : i)
        pKinds[si] == pKinds[i] ? si : i
    }

    private static fun bindPoint(
        t: usize, pCnt: usize, _ pHashes: Span<u32>, _ pKinds: Span<u32>,
        fCnt: usize, _ fKinds: Span<u32>, _ fHashes: Span<u32>, structNode: u32, env: inout Span<u64>
    ) {
        env[0] = 0
        env[1] = structNode as u64
        for i in 0..pCnt {
            let si: usize = ProtocolAxiomVerifier.sourceParam(t: t, i: i, pKinds)
            if pKinds[i] == 3 {
                for j in 0..fCnt {
                    AxiomEnv.push(&env, h: AxiomEnv.fieldKey(v: pHashes[i], f: fHashes[j]), v: ProtocolAxiomVerifier.pointValue(kind: fKinds[j], t: t, param: si, field: j))
                }
            } else {
                AxiomEnv.push(&env, h: pHashes[i], v: ProtocolAxiomVerifier.pointValue(kind: pKinds[i], t: t, param: si, field: 0))
            }
        }
    }

    /// Evaluates guard + predicates at one bound point; `stats[0]` = guard hits, `stats[1]` = failures.
    private static fun checkPoint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, meta: usize, _ env: Span<u64>, stats: inout Span<u32>
    ) {
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let guardNode: u32 = extra[meta +% 2]
        if guardNode != 0 {
            let gv: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: guardNode, env, depth: 0, &ok)
            if ok[0] == 0 {
                stats[1] +%= 1
            }
            if ok[0] == 0 || gv == 0 {
                return
            }
        }
        stats[0] +%= 1
        let predOff = extra[meta +% 3] as usize
        let predCnt = extra[meta +% 4] as usize
        for k in 0..predCnt {
            if predOff +% k >= extra.count {
                break
            }
            let pv: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: extra[predOff +% k], env, depth: 0, &ok)
            if ok[0] == 0 || pv == 0 {
                stats[1] +%= 1
                return
            }
        }
    }

    private static fun isPure(_ ast: Span<u32>, _ extra: Span<u32>, meta: usize) -> bool {
        var bad: u32 = AxiomVerifier.checkPurity(ast, extra, node: extra[meta +% 2], depth: 0)
        let predOff = extra[meta +% 3] as usize
        let predCnt = extra[meta +% 4] as usize
        for k in 0..predCnt {
            if predOff +% k < extra.count {
                bad +%= AxiomVerifier.checkPurity(ast, extra, node: extra[predOff +% k], depth: 0)
            }
        }
        bad == 0 && predCnt > 0
    }

    /// Fills parameter kinds and name hashes; `false` when a parameter cannot be modelled.
    private static fun classifyParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOff: usize, pCnt: usize, fCnt: usize, pKinds: inout Span<u32>, pHashes: inout Span<u32>
    ) -> bool {
        for i in 0..pCnt {
            if pOff +% i >= extra.count {
                return false
            }
            let p: u32 = extra[pOff +% i]
            pKinds[i] = ProtocolAxiomVerifier.typeKind(src, tokens, ast, typeNode: AstArena.nodeA(ast, p))
            pHashes[i] = AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, p))
            if pKinds[i] == 0 || (pKinds[i] == 3 && fCnt == 0) {
                return false
            }
        }
        true
    }

    /// Checks one axiom on one conforming struct: `0` = holds on all points, otherwise an error count.
    private static fun verifyAxiom(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, structNode: u32, axNode: u32, rep: inout Span<u32>
    ) -> u32 {
        let meta = AstArena.nodeA(ast, axNode) as usize
        if meta +% 4 >= extra.count || !ProtocolAxiomVerifier.isPure(ast, extra, meta: meta) {
            return 1
        }
        let pOff = extra[meta] as usize
        let pCnt = extra[meta +% 1] as usize
        var pKinds = Span<u32>(stack: 4)
        var pHashes = Span<u32>(stack: 4)
        var fKinds = Span<u32>(stack: 6)
        var fHashes = Span<u32>(stack: 6)
        let fCnt: usize = ProtocolAxiomVerifier.recordFields(src, tokens, ast, extra, structNode: structNode, &fKinds, &fHashes)
        if pCnt == 0 || pCnt > 4 {
            return 1
        }
        if !ProtocolAxiomVerifier.classifyParams(src, tokens, ast, extra, pOff: pOff, pCnt: pCnt, fCnt: fCnt, &pKinds, &pHashes) {
            return (rep.count >= 6 && rep[5] >= 2) ? 1 : 0
        }
        var env = Span<u64>(stack: 64)
        var stats = Span<u32>(stack: 2)
        stats[0] = 0
        stats[1] = 0
        for t in 0..512 {
            ProtocolAxiomVerifier.bindPoint(t: t, pCnt: pCnt, pHashes, pKinds, fCnt: fCnt, fKinds, fHashes, structNode: structNode, &env)
            ProtocolAxiomVerifier.checkPoint(src, tokens, ast, extra, moduleRoot: moduleRoot, meta: meta, env, &stats)
        }
        if stats[0] == 0 {
            return 1
        }
        if stats[1] != 0 {
            return stats[1]
        }
        if rep.count >= 5 {
            rep[4] +%= 1
        }
        0
    }

    private static fun findProtocol(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, nameHash: u32) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.protocolDeclaration() && AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, d)) == nameHash {
                return d
            }
        }
        0
    }

    /// The declaration of `structNode`'s type that carries its fields (`extend T: P` blocks have none).
    private static fun primaryDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, structNode: u32) -> u32 {
        let typeHash: u32 = AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, structNode))
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() && AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, d)) == typeHash
                && ProtocolAxiomVerifier.hasField(ast, extra, d)
            {
                return d
            }
        }
        structNode
    }

    private static fun hasField(_ ast: Span<u32>, _ extra: Span<u32>, _ d: u32) -> bool {
        let mOff = AstArena.nodeA(ast, d) as usize
        let mCnt = AstArena.nodeB(ast, d) as usize
        for j in 0..mCnt {
            if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.fieldDeclaration() {
                return true
            }
        }
        false
    }

    private static fun countProtocolAxioms(_ ast: Span<u32>, _ extra: Span<u32>, proto: u32) -> u32 {
        let aOff = AstArena.nodeA(ast, proto) as usize
        let aCnt = AstArena.nodeB(ast, proto) as usize
        var n: u32 = 0
        for k in 0..aCnt {
            if aOff +% k < extra.count && AstArena.nodeKind(ast, extra[aOff +% k]) == AstKind.axiomDeclaration() {
                n +%= 1
            }
        }
        n
    }

    /// An `enum E: P` conformer cannot be modelled yet: an error per axiom in `proven` modules, skipped elsewhere.
    private static fun enumConformanceErrors(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, enumNode: u32, _ rep: Span<u32>) -> u32 {
        guard rep.count >= 6 && rep[5] >= 2 else {
            return 0
        }
        let nameTok = AstArena.nodeToken(ast, enumNode) as usize
        guard nameTok +% 2 < tokens.count && tokenKind(tokens[nameTok +% 1]) == 41 else {
            return 0
        }
        let proto: u32 = ProtocolAxiomVerifier.findProtocol(src, tokens, ast, extra, moduleRoot: moduleRoot, nameHash: AxiomEnv.hashTok(src, tokens, ti: (nameTok +% 2) as u32))
        proto != 0 ? ProtocolAxiomVerifier.countProtocolAxioms(ast, extra, proto: proto) : 0
    }

    private static fun verifyConformance(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, structNode: u32, confNode: u32, rep: inout Span<u32>
    ) -> u32 {
        let proto: u32 = ProtocolAxiomVerifier.findProtocol(src, tokens, ast, extra, moduleRoot: moduleRoot, nameHash: AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, confNode)))
        guard proto != 0 else {
            return 0
        }
        let aOff = AstArena.nodeA(ast, proto) as usize
        let aCnt = AstArena.nodeB(ast, proto) as usize
        let primary: u32 = ProtocolAxiomVerifier.primaryDecl(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: structNode)
        var errs: u32 = 0
        for k in 0..aCnt {
            if aOff +% k < extra.count && AstArena.nodeKind(ast, extra[aOff +% k]) == AstKind.axiomDeclaration() {
                errs +%= ProtocolAxiomVerifier.verifyAxiom(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: primary, axNode: extra[aOff +% k], &rep)
            }
        }
        errs
    }

    /// Checks every axiom of every protocol a `struct` in `moduleRoot` conforms to; returns the error count.
    pub static fun verifyModuleAxioms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, rep: inout Span<u32>) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var errs: u32 = 0
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.enumDeclaration() {
                errs +%= ProtocolAxiomVerifier.enumConformanceErrors(src, tokens, ast, extra, moduleRoot: moduleRoot, enumNode: d, rep)
            }
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() {
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.conformanceDeclaration() {
                        errs +%= ProtocolAxiomVerifier.verifyConformance(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: d, confNode: extra[mOff +% j], &rep)
                    }
                }
            }
        }
        errs
    }
}

test "ProtocolAxiomVerifier returns zero errors on empty module" {
    let src: Span<u8> = "mod m"
    var toks = Span<u64>(stack: 2)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let root: u32 = AstArena.alloc(&ast, &st, kind: AstKind.moduleNode(), aux: 0, tok: 0, a: 0, b: 0)
    var rep = Span<u32>(stack: 6)
    expect(ProtocolAxiomVerifier.verifyModuleAxioms(src, toks, ast, extra, moduleRoot: root, &rep) == 0)
}
