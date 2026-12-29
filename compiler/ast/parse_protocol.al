/// `al` parsing of `protocol` declarations with relational `axiom` laws, and `struct S: P, Q` conformances (AX-3).
///
/// - `protocol P [: Parents] { requirements...; axiom name(a: Self, b: Self) [where guard] { preds } }`
///   becomes `protocolDeclaration` (tok = name, a/b = member list) whose members are `axiomDeclaration` nodes
///   (tok = axiom name, a = metadata offset `[paramOff, paramCount, guard, predOff, predCount]`).
///   Requirements are skipped: their bodies live on the conforming types.
/// - Each protocol named after `:` in a struct header becomes a `conformanceDeclaration` member (tok = protocol).
proven mod compiler.ast.parse_protocol

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.ast.parse_mod_fn
use compiler.lexer.token

/// Parser for protocol axioms and struct conformance lists (AX-3).
pub struct AstProtocolParser {
    private static fun isAxiomWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x6D6F697861, len: 5)
    }

    private static fun shouldRecordConformance(inWhere: bool, angle: u32, prevKind: u8, nextKind: u8) -> bool {
        !inWhere && angle == 0 && (prevKind == 41 || prevKind == 39) && nextKind == 25
    }

    /// Records the protocols after `:` in a struct/extend header (outside `<...>` and before `where`)
    /// as conformance members; stops at `{`. Returns the number of members written.
    private static fun parseGenericConstraint(_ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, members: inout Span<u32>, nIn: usize) -> usize {
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 && tokenKind(AstArena.peek(tokens, st, 2)) == 25 && nIn < members.count {
            let gParam: u32 = AstArena.bump(tokens, &st)
            let _cl: u32 = AstArena.bump(tokens, &st)
            let gBound: u32 = AstArena.bump(tokens, &st)
            members[nIn] = AstArena.alloc(&ast, &st, kind: AstKind.conformanceDeclaration, aux: 1, tok: gParam, a: gBound, b: 0)
            return nIn +% 1
        }
        nIn
    }

    private static fun shouldRecordNegConformance(inWhere: bool, angle: u32, prevKind: u8, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        !inWhere && angle == 0 && (prevKind == 41 || prevKind == 39)
            && tokenKind(AstArena.cur(tokens, st)) == 70 && tokenKind(AstArena.peek(tokens, st, 1)) == 25
    }

    private static fun shouldRecordUncheckedConformance(inWhere: bool, angle: u32, prevKind: u8, _ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        !inWhere && angle == 0 && (prevKind == 41 || prevKind == 39)
            && tokenKind(AstArena.cur(tokens, st)) == 32
            && AstArena.tokenMatches(src, AstArena.cur(tokens, st), b"@unchecked")
            && tokenKind(AstArena.peek(tokens, st, 1)) == 25
    }

    private static fun tryRecordOneConformance(
        inWhere: bool, angle: u32, prevKind: u8, _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, members: inout Span<u32>, nIn: usize
    ) -> usize {
        if nIn >= members.count {
            return nIn
        }
        if AstProtocolParser.shouldRecordNegConformance(inWhere: inWhere, angle: angle, prevKind: prevKind, tokens, st) {
            let _tl: u32 = AstArena.bump(tokens, &st)
            let pTok: u32 = AstArena.bump(tokens, &st)
            members[nIn] = AstArena.alloc(&ast, &st, kind: AstKind.conformanceDeclaration, aux: 2, tok: pTok, a: 0, b: 0)
            return nIn +% 1
        }
        if AstProtocolParser.shouldRecordUncheckedConformance(inWhere: inWhere, angle: angle, prevKind: prevKind, src, tokens, st) {
            let _at: u32 = AstArena.bump(tokens, &st)
            let pTok: u32 = AstArena.bump(tokens, &st)
            members[nIn] = AstArena.alloc(&ast, &st, kind: AstKind.conformanceDeclaration, aux: 3, tok: pTok, a: 0, b: 0)
            return nIn +% 1
        }
        if AstProtocolParser.shouldRecordConformance(inWhere: inWhere, angle: angle, prevKind: prevKind, nextKind: tokenKind(AstArena.cur(tokens, st))) {
            let pTok: u32 = AstArena.bump(tokens, &st)
            members[nIn] = AstArena.alloc(&ast, &st, kind: AstKind.conformanceDeclaration, aux: 0, tok: pTok, a: 0, b: 0)
            return nIn +% 1
        }
        nIn
    }

    /// Parses generic `<T: Proto>` constraint + protocol conformance list on a `struct` header.
    /// Generic `<Param: Bound>` is recorded as `conformanceDeclaration(aux: 1, tok: paramTok, a: boundTok, b: 0)`.
    pub static fun parseConformances(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, members: inout Span<u32>) -> usize {
        var n: usize = 0
        var angle: u32 = 0
        var inWhere = false
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if angle == 0 && AstArena.tokenIsWord(src, cur, 0x6572656877, len: 5) {
                inWhere = true
            }
            if k == 45 {
                let _lt: u32 = AstArena.bump(tokens, &st)
                if angle == 0 {
                    n = AstProtocolParser.parseGenericConstraint(tokens, &ast, &st, &members, nIn: n)
                }
                angle +%= 1
                continue
            }
            if k == 46 && angle > 0 {
                angle = angle -% 1
            }
            let _t: u32 = AstArena.bump(tokens, &st)
            n = AstProtocolParser.tryRecordOneConformance(inWhere: inWhere, angle: angle, prevKind: k, src, tokens, &ast, &st, &members, nIn: n)
        }
        n
    }

    private static fun isLegacyProtoParamMode(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x74756D, len: 3) || AstArena.tokenIsWord(src, tok, 0x65766F6D, len: 4)
    }

    private static fun stepSkipDepth(_ k: u8, depth: u32) -> u32 {
        if k == 33 || k == 35 {
            return depth +% 1
        }
        ((k == 34 || k == 36) && depth > 0) ? (depth -% 1) : depth
    }

    /// Skips one requirement (`fun f(self) -> T`, `type A`, ...) up to the next member at depth 0,
    /// rejecting retired legacy `: mut T` / `: move T` parameter annotations inside requirement signatures.
    private static fun skipRequirement(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        let _first: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 0
        while tokenKind(AstArena.cur(tokens, st)) != 0 limit 1024 {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if depth == 0 && (k == 4 || k == 3 || k == 34 || AstProtocolParser.isAxiomWord(src, cur)) {
                return
            }
            if k == 41 && depth > 0 && AstProtocolParser.isLegacyProtoParamMode(src, AstArena.peek(tokens, st, 1)) {
                AstArena.fail(&st)
            }
            depth = AstProtocolParser.stepSkipDepth(k, depth: depth)
            let _t: u32 = AstArena.bump(tokens, &st)
        }
    }

    /// Parses `(a: T, _ b: T)`: one `parameterDeclaration` per parameter (tok = name, a = type).
    private static fun parseAxiomParams(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var params = Span<u32>(stack: 32)
        var n: usize = 0
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
        }
        while tokenKind(AstArena.cur(tokens, st)) == 25 limit 32 {
            var nameTok: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 25 {
                nameTok = AstArena.bump(tokens, &st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                let _cl: u32 = AstArena.bump(tokens, &st)
            }
            let ty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
            if n < params.count {
                params[n] = AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration, aux: 0, tok: nameTok, a: ty, b: nameTok)
                n +%= 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, &st)
            }
            else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp: u32 = AstArena.bump(tokens, &st)
        }
        st[7] = n as u32
        AstArena.commitList(&extra, &st, params, count: n)
    }

    private static fun parsePredicates(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var preds = Span<u32>(stack: 64)
        var n: usize = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) != 40 {
                let pred: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
                if pred != 0 && n < preds.count {
                    preds[n] = pred
                    n +%= 1
                }
            }
            if tokenKind(AstArena.cur(tokens, st)) == 40 || st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        st[7] = n as u32
        AstArena.commitList(&extra, &st, preds, count: n)
    }

    private static fun parseAxiom(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _kw: u32 = AstArena.bump(tokens, &st)
        let nameTok: u32 = AstArena.bump(tokens, &st)
        let pOff: u32 = AstProtocolParser.parseAxiomParams(src, tokens, &ast, &extra, &st)
        let pCnt: u32 = st[7]
        var guardNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6572656877, len: 5) {
            let _wh: u32 = AstArena.bump(tokens, &st)
            let savedNoTrail: u32 = st[5]
            st[5] = 1
            guardNode = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            st[5] = savedNoTrail
        }
        let predOff: u32 = AstProtocolParser.parsePredicates(src, tokens, &ast, &extra, &st)
        let predCnt: u32 = st[7]
        let meta: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOff)
        AstArena.pushExtra(&extra, &st, pCnt)
        AstArena.pushExtra(&extra, &st, guardNode)
        AstArena.pushExtra(&extra, &st, predOff)
        AstArena.pushExtra(&extra, &st, predCnt)
        AstArena.alloc(&ast, &st, kind: AstKind.axiomDeclaration, aux: 0, tok: nameTok, a: meta, b: 0)
    }

    private static fun skipSpecBrace(_ tokens: Span<u64>, from pos: usize) -> usize {
        var i: usize = pos +% 1
        var bd: u32 = 1
        while i < tokens.count && bd > 0 limit 512 {
            let bk: u8 = tokenKind(tokens[i])
            if bk == 33 {
                bd = bd +% 1
            }
            else if bk == 34 {
                bd = bd -% 1
            }
            i +%= 1
        }
        i
    }

    private static fun skipLeadingFunMods(_ src: Span<u8>, _ tokens: Span<u64>, from start: usize) -> usize {
        var pos: usize = start
        let lim: usize = start +% 4
        while pos < tokens.count && pos < lim limit 4 {
            let cur: u64 = tokens[pos]
            let k: u8 = tokenKind(cur)
            if k == 4 {
                return pos
            }
            if k == 3 || AstArena.tokenIsWord(src, cur, 0x636974617473, len: 6) || AstArena.tokenIsWord(src, cur, 0x676E69746174756D, len: 8) {
                pos +%= 1
            } else {
                return tokens.count
            }
        }
        pos
    }

    private static fun isDefaultFunStop(_ src: Span<u8>, _ cur: u64, k: u8) -> bool {
        k == 4 || k == 3 || k == 12 || k == 34 || AstProtocolParser.isAxiomWord(src, cur)
    }

    private static fun stepDefaultFunScan(_ src: Span<u8>, _ tokens: Span<u64>, pos: usize, paren: inout Span<u32>) -> u32 {
        let cur: u64 = tokens[pos]
        let k: u8 = tokenKind(cur)
        if k == 35 {
            paren[0] +%= 1
            return 0
        }
        if k == 36 && paren[0] > 0 {
            paren[0] -%= 1
            return 0
        }
        if paren[0] != 0 {
            return 0
        }
        if k == 33 {
            return (pos > 0 && AstArena.tokenIsWord(src, tokens[pos -% 1], 0x63657073, len: 4)) ? 3 : 1
        }
        AstProtocolParser.isDefaultFunStop(src, cur, k: k) ? 2 : 0
    }

    private static fun isDefaultFunStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        var pos: usize = AstProtocolParser.skipLeadingFunMods(src, tokens, from: st[0] as usize)
        if pos >= tokens.count || tokenKind(tokens[pos]) != 4 {
            return false
        }
        pos +%= 1
        var paren = Span<u32>(stack: 1)
        while pos < tokens.count limit 512 {
            let res: u32 = AstProtocolParser.stepDefaultFunScan(src, tokens, pos: pos, &paren)
            if res == 1 {
                return true
            }
            if res == 2 {
                return false
            }
            pos = res == 3 ? AstProtocolParser.skipSpecBrace(tokens, from: pos) : (pos +% 1)
        }
        false
    }

    private static fun parseDefaultMethod(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var flags: u32 = 0
        var isStatic = false
        var selfMode: u32 = 1
        while true limit 4 {
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 3 {
                let _p: u32 = AstArena.bump(tokens, &st)
                flags |= 1
            } else if AstArena.tokenIsWord(src, cur, 0x636974617473, len: 6) {
                let _s: u32 = AstArena.bump(tokens, &st)
                isStatic = true
                selfMode = 0
            } else if AstArena.tokenIsWord(src, cur, 0x676E69746174756D, len: 8) {
                let _m: u32 = AstArena.bump(tokens, &st)
                selfMode = 2
            } else {
                break
            }
        }
        AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: flags, selfMode: selfMode, keywordToken: 0, isStatic: isStatic)
    }

    /// Parses `protocol Name [: Parents] { ... }` keeping its axioms and default method implementations.
    pub static fun parseProtocol(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _kw: u32 = AstArena.bump(tokens, &st)
        let nameTok: u32 = AstArena.bump(tokens, &st)
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let _t: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        var members = Span<u32>(stack: 128)
        var n: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 1024 {
            if AstProtocolParser.isAxiomWord(src, AstArena.cur(tokens, st)) {
                let ax: u32 = AstProtocolParser.parseAxiom(src, tokens, &ast, &extra, &st)
                if n < members.count {
                    members[n] = ax
                    n +%= 1
                }
            } else if AstProtocolParser.isDefaultFunStart(src, tokens, st) {
                let fnNode: u32 = AstProtocolParser.parseDefaultMethod(src, tokens, &ast, &extra, &st)
                if n < members.count {
                    members[n] = fnNode
                    n +%= 1
                }
            } else {
                AstProtocolParser.skipRequirement(src, tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        let off: u32 = AstArena.commitList(&extra, &st, members, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.protocolDeclaration, aux: 0, tok: nameTok, a: off, b: n as u32)
    }
}

test "AstProtocolParser parses an empty protocol declaration with its name token" {
    let src: Span<u8> = "protocol Empty { }"
    var toks = Span<u64>(stack: 5)
    toks[0] = ((25 as u64) << 56) | ((8 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((5 as u64) << 32) | 9
    toks[2] = ((33 as u64) << 56) | ((1 as u64) << 32) | 15
    toks[3] = ((34 as u64) << 56) | ((1 as u64) << 32) | 17
    toks[4] = 0
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let p: u32 = AstProtocolParser.parseProtocol(src, toks, &ast, &extra, &st)
    expect(AstArena.nodeKind(ast, p) == AstKind.protocolDeclaration && AstArena.nodeToken(ast, p) == 1 && st[0] == 4)

    // Regression: bodyless `fun` requirement followed by `var prop: T { get }` must NOT be mistaken for a default method!
    let src2: Span<u8> = "protocol P { fun f() -> u32 var x: u32 { get } }"
    var t2 = Span<u64>(stack: 16)
    t2[0] = ((25 as u64) << 56) | ((8 as u64) << 32) | 0
    t2[1] = ((25 as u64) << 56) | ((1 as u64) << 32) | 9
    t2[2] = ((33 as u64) << 56) | ((1 as u64) << 32) | 11
    t2[3] = ((4 as u64) << 56) | ((3 as u64) << 32) | 13
    t2[4] = ((25 as u64) << 56) | ((1 as u64) << 32) | 17
    t2[5] = ((35 as u64) << 56) | ((1 as u64) << 32) | 18
    t2[6] = ((36 as u64) << 56) | ((1 as u64) << 32) | 19
    t2[7] = ((72 as u64) << 56) | ((2 as u64) << 32) | 21
    t2[8] = ((25 as u64) << 56) | ((3 as u64) << 32) | 24
    t2[9] = ((12 as u64) << 56) | ((3 as u64) << 32) | 28
    t2[10] = ((25 as u64) << 56) | ((1 as u64) << 32) | 32
    t2[11] = ((41 as u64) << 56) | ((1 as u64) << 32) | 33
    t2[12] = ((25 as u64) << 56) | ((3 as u64) << 32) | 35
    t2[13] = ((33 as u64) << 56) | ((1 as u64) << 32) | 39
    t2[14] = ((25 as u64) << 56) | ((3 as u64) << 32) | 41
    t2[15] = ((34 as u64) << 56) | ((1 as u64) << 32) | 45
    var st2 = Span<u32>(stack: 8)
    st2[1] = 1
    let p2: u32 = AstProtocolParser.parseProtocol(src2, t2, &ast, &extra, &st2)
    expect(AstArena.nodeKind(ast, p2) == AstKind.protocolDeclaration && st2[3] == 0)
}
