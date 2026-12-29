/// Actor Isolation, Transitive Binding Classification & Structural-Protocol Soundness Verifier (`proven mod`).
///
/// Enforces:
/// 1. Transitive local binding classification (`ident` alias, `ternary`, `member` field extract, `call`
///    returning `*T` / `Span<T>` / non-`Sendable` struct including instance methods, and `Span<T>` subscripts).
/// 2. `actor` isolation boundaries across `actor` declarations AND `extend Actor` blocks:
///    non-`private` methods, `init(...)`, and stored fields MUST use `Sendable` types.
/// 3. CT-6 firewall: `struct S: Equatable|Hashable` with a direct OR nested `secret` / `Secret<T>` field
///    MUST provide a manual `constant_time` implementation (never auto-synthesized).
/// 4. Hash-equality invariant: `struct S: Equatable, Hashable` declaring a manual `operator fun ==`
///    MUST also provide a matching manual `fun hash(into:)` (prevents `a == b && hash(a) != hash(b)`).
/// 5. Payload enum guard: `enum E: RawRepresentable|CaseIterable` with associated payload cases rejected.
proven mod compiler.verify.actor_proto_check

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.lexer.token
use compiler.sema.symbols

/// Stateless `actor` isolation, transitive binding classification & structural-protocol soundness checker.
pub struct ActorProtoCheck {
    private static fun isSpanTok(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        (tok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[tok as usize], b"Span")
    }

    /// Computes FNV-1a hash of identifier token `tok`.
    pub static fun hashIdent(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u64 { TokHash.fnv64TokenAt(src, tokens, tok) }

    private static fun lookupLocal(_ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, cnt: usize, h: u64, outPref: inout Span<u64>) -> u32 {
        var i: usize = cnt
        while i > 0 limit 512 {
            i -%= 1
            if keys[i] == h {
                outPref[0] = prefs[i]
                return kinds[i] & 15
            }
        }
        0
    }

    private static fun classifySemaSym(_ syms: Span<u64>, symCount: u32, sym: u32, outPref: inout Span<u64>) -> u32 {
        if sym == 0xFFFF_FFFF {
            return 0
        }
        let rty: u32 = SemaTable.symbolReturnType(syms, sym)
        if rty >= 30 && rty <= 39 {
            return 1
        }
        if SemaTable.isSpanSemaTy(rty) {
            return 3
        }
        let rp: u64 = SemaTable.symbolReturnOwnerHash(syms, sym)
        outPref[0] = rp
        (rp != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: symCount, ownerPrefHash: rp)) ? 2 : 0
    }

    private static fun resolveReceiverPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, cnt: usize, baseN: u32
    ) -> u64 {
        if baseN == 0 || AstArena.nodeKind(ast, baseN) != AstKind.ident {
            return 0
        }
        let bt: u32 = AstArena.nodeToken(ast, baseN)
        var lp = Span<u64>(stack: 1)
        let _lk: u32 = ActorProtoCheck.lookupLocal(keys, kinds, prefs, cnt: cnt, h: ActorProtoCheck.hashIdent(src, tokens, tok: bt), &lp)
        lp[0] != 0 ? lp[0] : SemaTable.ownerPrefixHash(src, tokens, ownerToken: bt)
    }

    /// `sc[0]=symCount, sc[1]=cnt, sc[2]=depth`.
    private static fun classifyCallInitKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, _ sc: Span<u32>, cal: u32, outPref: inout Span<u64>
    ) -> u32 {
        let ck: u32 = AstArena.nodeKind(ast, cal)
        var sym: u32 = 0xFFFF_FFFF
        if ck == AstKind.ident {
            let ct: u32 = AstArena.nodeToken(ast, cal)
            if ActorProtoCheck.isSpanTok(src, tokens, tok: ct) {
                return 3
            }
            let p: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: ct)
            outPref[0] = p
            if p != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: sc[0], ownerPrefHash: p) {
                return 2
            }
            sym = SemaTable.lookup(syms, symbolCount: sc[0], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ct))
        } else if ck == AstKind.member {
            let rPref: u64 = ActorProtoCheck.resolveReceiverPrefix(src, tokens, ast, keys, kinds, prefs, cnt: sc[1] as usize, baseN: AstArena.nodeA(ast, cal))
            sym = rPref != 0 ? SemaTable.lookup(syms, symbolCount: sc[0], SemaTable.qualHashFromPrefix(rPref, src, tokens, nameToken: AstArena.nodeToken(ast, cal))) : 0xFFFF_FFFF
        }
        ActorProtoCheck.classifySemaSym(syms, symCount: sc[0], sym: sym, &outPref)
    }

    private static fun classifyMemberInitKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, _ sc: Span<u32>, initNode: u32, outPref: inout Span<u64>
    ) -> u32 {
        let mtok: u32 = AstArena.nodeToken(ast, initNode)
        if (mtok as usize) < tokens.count && (AstArena.tokenMatches(src, tokens[mtok as usize], b"rawPtr") || AstArena.tokenMatches(src, tokens[mtok as usize], b"ptr")) {
            return 1
        }
        let rPref: u64 = ActorProtoCheck.resolveReceiverPrefix(src, tokens, ast, keys, kinds, prefs, cnt: sc[1] as usize, baseN: AstArena.nodeA(ast, initNode))
        let fs: u32 = rPref != 0 ? SemaTable.lookup(syms, symbolCount: sc[0], SemaTable.qualHashFromPrefix(rPref, src, tokens, nameToken: mtok)) : 0xFFFF_FFFF
        ActorProtoCheck.classifySemaSym(syms, symCount: sc[0], sym: fs, &outPref)
    }

    private static fun classifySpecialInitKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, _ sc: Span<u32>, initNode: u32, outPref: inout Span<u64>
    ) -> u32 {
        let ik: u32 = AstArena.nodeKind(ast, initNode)
        if ik == AstKind.castExpression {
            let tn: u32 = AstArena.nodeB(ast, initNode)
            return (tn != 0 && (AstArena.nodeAux(ast, tn) & 128) != 0) ? 1 : 0
        }
        if ik == AstKind.ternary {
            let pair = AstArena.nodeB(ast, initNode) as usize
            if pair +% 1 < extra.count {
                var sc2 = Span<u32>(stack: 3)
                sc2[0] = sc[0]
                sc2[1] = sc[1]
                sc2[2] = sc[2] +% 1
                let k1: u32 = ActorProtoCheck.classifyInitExprKind(src, tokens, ast, extra, syms, keys, kinds, prefs, sc2, initNode: extra[pair], &outPref)
                return k1 != 0 ? k1 : ActorProtoCheck.classifyInitExprKind(src, tokens, ast, extra, syms, keys, kinds, prefs, sc2, initNode: extra[pair +% 1], &outPref)
            }
        }
        if ik == AstKind.index {
            let bp: u64 = ActorProtoCheck.resolveReceiverPrefix(src, tokens, ast, keys, kinds, prefs, cnt: sc[1] as usize, baseN: AstArena.nodeA(ast, initNode))
            if bp != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: sc[0], ownerPrefHash: bp) {
                outPref[0] = bp
                return 2
            }
        }
        0
    }

    /// Classifies an initializer expression (`0`=Sendable, `1`=raw `*T`, `2`=non-Sendable struct, `3`=borrowed `Span<T>`).
    /// `sc[0]=symCount, sc[1]=cnt, sc[2]=depth`.
    pub static fun classifyInitExprKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, _ sc: Span<u32>, initNode: u32, outPref: inout Span<u64>
    ) -> u32 {
        if initNode == 0 || sc[2] > 32 {
            return 0
        }
        let ik: u32 = AstArena.nodeKind(ast, initNode)
        if ik == AstKind.ident {
            return ActorProtoCheck.lookupLocal(keys, kinds, prefs, cnt: sc[1] as usize, h: ActorProtoCheck.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, initNode)), &outPref)
        }
        if ik == AstKind.call {
            return ActorProtoCheck.classifyCallInitKind(src, tokens, ast, syms, keys, kinds, prefs, sc, cal: AstArena.nodeA(ast, initNode), &outPref)
        }
        if ik == AstKind.member {
            return ActorProtoCheck.classifyMemberInitKind(src, tokens, ast, syms, keys, kinds, prefs, sc, initNode: initNode, &outPref)
        }
        ActorProtoCheck.classifySpecialInitKind(src, tokens, ast, extra, syms, keys, kinds, prefs, sc, initNode: initNode, &outPref)
    }

    /// Classifies a local binding (`0`=Sendable, `1`=raw `*T`, `2`=non-Sendable struct, `3`=borrowed `Span<T>`) and writes owner prefix into `outPref[0]`.
    pub static fun classifyBindingKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, _ sc: Span<u32>, pair: Span<u32>, outPref: inout Span<u64>
    ) -> u32 {
        outPref[0] = 0
        let typeNode: u32 = pair[0]
        if typeNode == 0 {
            return ActorProtoCheck.classifyInitExprKind(src, tokens, ast, extra, syms, keys, kinds, prefs, sc, initNode: pair[1], &outPref)
        }
        if (AstArena.nodeAux(ast, typeNode) & 128) != 0 {
            return 1
        }
        let tt: u32 = AstArena.nodeToken(ast, typeNode)
        if ActorProtoCheck.isSpanTok(src, tokens, tok: tt) {
            let elemN: u32 = AstArena.nodeA(ast, typeNode)
            outPref[0] = elemN != 0 ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, elemN)) : 0
            return 3
        }
        let p: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: tt)
        outPref[0] = p
        (p != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: sc[0], ownerPrefHash: p)) ? 2 : 0
    }

    /// Returns `true` iff type AST node `typeNode` cannot cross an `actor` or `async let` boundary.
    pub static fun isTypeNonSendable(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, typeNode: u32
    ) -> bool {
        if typeNode == 0 {
            return false
        }
        if (AstArena.nodeAux(ast, typeNode) & 128) != 0 {
            return true
        }
        let tt: u32 = AstArena.nodeToken(ast, typeNode)
        if ActorProtoCheck.isSpanTok(src, tokens, tok: tt) {
            return true
        }
        let p: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: tt)
        p != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: symCount, ownerPrefHash: p)
    }

    /// Verifies that a non-`private` method or `init` on an `actor` only accepts and returns `Sendable` types.
    pub static fun checkActorMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32
    ) -> u32 {
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        if (fAux & 8) != 0 {
            return 0
        }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 2 >= extra.count {
            return 0
        }
        var errs: u32 = 0
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count && ActorProtoCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: symbolCount, typeNode: AstArena.nodeA(ast, extra[pOff +% i])) {
                errs +%= 1
            }
        }
        if (fAux & 16) == 0 && ActorProtoCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: symbolCount, typeNode: extra[mOff +% 2]) {
            errs +%= 1
        }
        errs
    }

    /// Verifies that a non-`private` stored field on an `actor` is `Sendable`.
    pub static fun checkActorField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, fieldNode: u32
    ) -> u32 {
        if (AstArena.nodeAux(ast, fieldNode) & 8) != 0 {
            return 0
        }
        ActorProtoCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: symbolCount, typeNode: AstArena.nodeA(ast, fieldNode)) ? 1 : 0
    }

    private static fun conformanceProtoBits(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, m: u32) -> u32 {
        let cAux: u32 = AstArena.nodeAux(ast, m)
        let pt = (cAux == 0 || cAux == 3) ? (AstArena.nodeToken(ast, m) as usize) : tokens.count
        if pt >= tokens.count {
            return 0
        }
        if cAux == 3 {
            return AstArena.tokenMatches(src, tokens[pt], b"Sendable") ? 256 : 0
        }
        let b1: u32 = AstArena.tokenMatches(src, tokens[pt], b"Equatable") ? 1 : 0
        let b2: u32 = AstArena.tokenMatches(src, tokens[pt], b"Hashable") ? 2 : 0
        let b4: u32 = (AstArena.tokenMatches(src, tokens[pt], b"RawRepresentable") || AstArena.tokenMatches(src, tokens[pt], b"CaseIterable")) ? 4 : 0
        let b64: u32 = AstArena.tokenMatches(src, tokens[pt], b"Sendable") ? 64 : 0
        b1 | b2 | b4 | b64
    }

    private static fun isSynthFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, m: u32, isEq: bool) -> bool {
        let mOff = AstArena.nodeA(ast, m) as usize
        if mOff +% 1 >= extra.count || extra[mOff +% 1] != 2 {
            return false
        }
        let pOff = extra[mOff] as usize
        let p1 = (pOff +% 1 < extra.count) ? (AstArena.nodeToken(ast, extra[pOff +% 1]) as usize) : tokens.count
        p1 < tokens.count && AstArena.tokenMatches(src, tokens[p1], isEq ? b"_alSynthOther" : b"_alSynthHasher")
    }

    private static fun fieldIsSecret(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ftn: u32) -> bool {
        if ftn == 0 {
            return false
        }
        let fti = AstArena.nodeToken(ast, ftn) as usize
        if (AstArena.nodeAux(ast, ftn) & 2) != 0 || (fti < tokens.count && AstArena.tokenMatches(src, tokens[fti], b"Secret")) {
            return true
        }
        let fp: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, ftn))
        fp != 0 && SemaTable.structHasW9BitByPrefix(syms, symCount: symbolCount, ownerPrefHash: fp, bit: Wire.symHasSecretBit)
    }

    private static fun memberProtoBits(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, m: u32) -> u32 {
        let mk: u32 = AstArena.nodeKind(ast, m)
        if mk == AstKind.conformanceDeclaration {
            return ActorProtoCheck.conformanceProtoBits(src, tokens, ast, m: m)
        }
        if mk == AstKind.fieldDeclaration {
            let ftn: u32 = AstArena.nodeA(ast, m)
            let secBit: u32 = ActorProtoCheck.fieldIsSecret(src, tokens, ast, syms, symbolCount: symbolCount, ftn: ftn) ? 8 : 0
            let nsBit: u32 = ActorProtoCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: symbolCount, typeNode: ftn) ? 128 : 0
            return secBit | nsBit
        }
        if mk == AstKind.funDeclaration {
            let nt = AstArena.nodeToken(ast, m) as usize
            let isEq: bool = ((AstArena.nodeAux(ast, m) >> 5) & 7) == 1 && !ActorProtoCheck.isSynthFun(src, tokens, ast, extra, m: m, isEq: true)
            let isHash: bool = nt < tokens.count && AstArena.tokenMatches(src, tokens[nt], b"hash") && !ActorProtoCheck.isSynthFun(src, tokens, ast, extra, m: m, isEq: false)
            return (isEq ? 16 : 0) | (isHash ? 32 : 0)
        }
        0
    }

    private static fun enumHeaderHasUnitSynthProto(_ src: Span<u8>, _ tokens: Span<u64>, nameTok: u32) -> bool {
        var i = (nameTok as usize) +% 1
        var sawColon = false
        while i < tokens.count limit 256 {
            let k: u8 = tokenKind(tokens[i])
            if k == 33 || k == 0 {
                return false
            }
            if k == 41 {
                sawColon = true
            } else if sawColon && k == 25 && (AstArena.tokenMatches(src, tokens[i], b"RawRepresentable") || AstArena.tokenMatches(src, tokens[i], b"CaseIterable")) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun hasProtoContractError(_ flags: u32) -> bool {
        let ct6Err: bool = (flags & 8) != 0 && (((flags & 1) != 0 && (flags & 16) == 0) || ((flags & 2) != 0 && (flags & 32) == 0))
        let sendErr: bool = (flags & 64) != 0 && (flags & 128) != 0 && (flags & 256) == 0
        ct6Err || sendErr || ((flags & 16) != 0 && (flags & 2) != 0 && (flags & 32) == 0)
    }

    private static fun hasPrefixAt(_ src: Span<u8>, off: usize, _ pref: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if off > src.count || pref.count > src.count -% off { return false }
        for k in 0..pref.count { if src[off +% k] != pref[k] { return false } }
        true
    }
    private static fun tokIsExistentialType(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if (tok as usize) >= tokens.count { return false }
        let off: usize = tokenOffset(tokens[tok as usize])
        let len: usize = tokenLength(tokens[tok as usize])
        (len >= 6 && ActorProtoCheck.hasPrefixAt(src, off: off, b"AlAny")) || (len >= 9 && ActorProtoCheck.hasPrefixAt(src, off: off, b"AlRefAny"))
    }
    private static fun stmtHasExistential(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, st: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let sk: u32 = AstArena.nodeKind(ast, st)
        (sk == AstKind.letStatement || sk == AstKind.variableStatement) && AstArena.nodeA(ast, st) != 0
            && ActorProtoCheck.tokIsExistentialType(src, tokens, tok: AstArena.nodeToken(ast, AstArena.nodeA(ast, st)))
    }
    private static fun blockHasExistential(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block { return false }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            if ActorProtoCheck.stmtHasExistential(src, tokens, ast, st: extra[off +% i]) { return true }
        }
        false
    }
    /// CT-6 / BSOTA-21 hard compile-time ban: returns `1` iff a `constant_time` function (`funAux & 1024 != 0`)
    /// accepts OR locally binds an existential (`any P`, `inout any P`, `AlRefAnyP`, `AlAnyP`), preventing indirect-branch BTB side channels!
    pub static fun checkConstantTimeExistentialBan(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if functionNode == 0 || AstArena.nodeKind(ast, functionNode) != AstKind.funDeclaration { return 0 }
        if (AstArena.nodeAux(ast, functionNode) & 1024) == 0 { return 0 }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count { return 0 }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i >= extra.count { break }
            let tyN: u32 = AstArena.nodeA(ast, extra[pOff +% i])
            if tyN != 0 && ActorProtoCheck.tokIsExistentialType(src, tokens, tok: AstArena.nodeToken(ast, tyN)) { return 1 }
        }
        ActorProtoCheck.blockHasExistential(src, tokens, ast, extra, blk: AstArena.nodeB(ast, functionNode)) ? 1 : 0
    }

    /// H5: returns `true` iff `await actor.method()` is allowed (`TaskGroup`, `test`, or `async fun`).
    pub static fun isAsyncActorAwaitAllowed(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, enclosingNode: u32, inTaskGroup: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if inTaskGroup { return true }
        if enclosingNode == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, enclosingNode)
        if k == AstKind.testDeclaration { return true }
        if k != AstKind.funDeclaration { return false }
        if (AstArena.nodeAux(ast, enclosingNode) & 2) != 0 { return true }
        let ft = AstArena.nodeToken(ast, enclosingNode) as usize
        let lo: usize = ft > 16 ? (ft -% 16) : 0
        var i: usize = ft
        while i > lo limit 16 {
            i -%= 1
            if i < tokens.count && AstArena.tokenMatches(src, tokens[i], b"async") { return true }
        }
        false
    }
    /// H6: returns `true` iff `structNode` is a `global actor` declaration.
    pub static fun isGlobalActorDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if structNode == 0 || AstArena.nodeKind(ast, structNode) != AstKind.structDeclaration { return false }
        let nt = AstArena.nodeToken(ast, structNode) as usize
        let lo: usize = nt > 24 ? (nt -% 24) : 0
        var i: usize = nt
        while i > lo limit 24 {
            i -%= 1
            if i < tokens.count && (AstArena.tokenMatches(src, tokens[i], b"global") || AstArena.tokenMatches(src, tokens[i], b"globalActor")) { return true }
        }
        false
    }
    /// H6: allows `global actor` `var` field access inside isolated actor methods (`inIsolatedMethod == true`).
    pub static fun checkGlobalActorField(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, containerNode: u32, fieldNode: u32, inIsolatedMethod: bool) -> u32 {
        if inIsolatedMethod && ActorProtoCheck.isGlobalActorDecl(src, tokens, ast, structNode: containerNode) { return 0 }
        ActorProtoCheck.checkActorField(src, tokens, ast, syms, symbolCount: symbolCount, fieldNode: fieldNode)
    }
    /// Returns `true` iff `containerNode` declares an explicit `unsafe Sendable` conformance.
    pub static fun hasUnsafeSendable(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, containerNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if containerNode == 0 { return false }
        let mOff = AstArena.nodeA(ast, containerNode) as usize
        let mCnt = AstArena.nodeB(ast, containerNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.conformanceDeclaration && (ActorProtoCheck.conformanceProtoBits(src, tokens, ast, m: m) & 256) != 0 { return true }
        }
        false
    }
    /// Counts `unsafe Sendable` opt-outs across `moduleRoot`.
    pub static fun countUnsafeSendableDecls(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if moduleRoot == 0 { return 0 }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var total: u32 = 0
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration && ActorProtoCheck.hasUnsafeSendable(src, tokens, ast, extra, containerNode: d) { total +%= 1 }
        }
        total
    }

    /// Enforces CT-6 (direct/nested `secret` struct conforming to `Equatable`/`Hashable` without manual CT method),
    /// manual-`==`/auto-`Hashable` contract soundness, and payload-enum rejection for `RawRepresentable`/`CaseIterable`.
    pub static fun checkStructOrEnumProtocols(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, containerNode: u32
    ) -> u32 {
        let dk: u32 = AstArena.nodeKind(ast, containerNode)
        if dk == AstKind.enumDeclaration {
            return ((AstArena.nodeAux(ast, containerNode) & 2) != 0 && ActorProtoCheck.enumHeaderHasUnitSynthProto(src, tokens, nameTok: AstArena.nodeToken(ast, containerNode))) ? 1 : 0
        }
        let mOff = AstArena.nodeA(ast, containerNode) as usize
        let mCnt = AstArena.nodeB(ast, containerNode) as usize
        var flags: u32 = 0
        for j in 0..mCnt {
            if mOff +% j < extra.count {
                let m: u32 = extra[mOff +% j]
                flags |= ActorProtoCheck.memberProtoBits(src, tokens, ast, extra, syms, symbolCount: symbolCount, m: m)
                if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && ActorProtoCheck.checkConstantTimeExistentialBan(src, tokens, ast, extra, functionNode: m) != 0 { return 1 }
            }
        }
        ActorProtoCheck.hasProtoContractError(flags) ? 1 : 0
    }
}

test "ActorProtoCheck validates H5 TaskGroup/test await, H6 global actor var fields, and unsafe Sendable audit counter" {
    let src: Span<u8> = b"global actor Counter async fun work test case Sendable"
    var toks = Span<u64>(stack: 12)
    toks[0] = (0 as u64) | ((6 as u64) << 32) | ((25 as u64) << 56)   // global
    toks[1] = (7 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)   // actor
    toks[2] = (13 as u64) | ((7 as u64) << 32) | ((25 as u64) << 56)  // Counter
    toks[3] = (21 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)  // async
    toks[4] = (27 as u64) | ((3 as u64) << 32) | ((25 as u64) << 56)  // fun
    toks[5] = (31 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)  // work
    toks[6] = (36 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)  // test
    toks[7] = (46 as u64) | ((8 as u64) << 32) | ((25 as u64) << 56)  // Sendable
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 16)
    var syms = Span<u64>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let fnSync: u32 = AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration, aux: 0, tok: 1, a: 0, b: 0)
    let fnAsync: u32 = AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration, aux: 2, tok: 5, a: 0, b: 0)
    let testDecl: u32 = AstArena.alloc(&ast, &st, kind: AstKind.testDeclaration, aux: 0, tok: 6, a: 0, b: 0)
    // H5: TaskGroup, test block, and async fun allow await; plain sync fun rejects
    expect(ActorProtoCheck.isAsyncActorAwaitAllowed(src, toks, ast, enclosingNode: fnSync, inTaskGroup: true))
    expect(ActorProtoCheck.isAsyncActorAwaitAllowed(src, toks, ast, enclosingNode: testDecl, inTaskGroup: false))
    expect(ActorProtoCheck.isAsyncActorAwaitAllowed(src, toks, ast, enclosingNode: fnAsync, inTaskGroup: false))
    expect(!ActorProtoCheck.isAsyncActorAwaitAllowed(src, toks, ast, enclosingNode: fnSync, inTaskGroup: false))
    // H6: global actor var field allowed inside isolated method, non-Sendable *u8 rejected outside
    let ptrTy: u32 = AstArena.alloc(&ast, &st, kind: AstKind.typeReference, aux: 128, tok: 1, a: 0, b: 0)
    let fNode: u32 = AstArena.alloc(&ast, &st, kind: AstKind.fieldDeclaration, aux: 2, tok: 5, a: ptrTy, b: 0)
    let usConf: u32 = AstArena.alloc(&ast, &st, kind: AstKind.conformanceDeclaration, aux: 3, tok: 7, a: 0, b: 0)
    extra[0] = fNode
    extra[1] = usConf
    let gaDecl: u32 = AstArena.alloc(&ast, &st, kind: AstKind.structDeclaration, aux: 65, tok: 2, a: 0, b: 2)
    expect(ActorProtoCheck.isGlobalActorDecl(src, toks, ast, structNode: gaDecl))
    expect(ActorProtoCheck.checkGlobalActorField(src, toks, ast, syms, symbolCount: 0, containerNode: gaDecl, fieldNode: fNode, inIsolatedMethod: true) == 0)
    expect(ActorProtoCheck.checkGlobalActorField(src, toks, ast, syms, symbolCount: 0, containerNode: gaDecl, fieldNode: fNode, inIsolatedMethod: false) == 1)
    // unsafe Sendable audit counter tracks explicit opt-outs in moduleRoot
    extra[2] = gaDecl
    let modRoot: u32 = AstArena.alloc(&ast, &st, kind: AstKind.moduleNode, aux: 0, tok: 0, a: 2, b: 1)
    expect(ActorProtoCheck.hasUnsafeSendable(src, toks, ast, extra, containerNode: gaDecl))
    expect(ActorProtoCheck.countUnsafeSendableDecls(src, toks, ast, extra, moduleRoot: modRoot) == 1)
}
