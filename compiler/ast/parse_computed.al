/// `al` Family 1 computed-property parser (Slice P2b).
///
/// Lowers computed properties to ordinary `funDeclaration` members so sema and both emitters reuse
/// the method pipeline:
/// - getter `var name: T { ... }` / `get { ... }` -> `fun name(self) -> T` (aux `Wire.funGetterFlag`)
/// - setter `set { ... }` / `set(v) { ... }` -> `fun name(mut self, _ newValue: T)` (aux `Wire.funSetterFlag`), registered as the
///   2-parameter overload of `name`
/// - `static var name: T { ... }` -> `static fun name() -> T` (aux `Wire.funGetterFlag`, no receiver, no setter)
proven mod compiler.ast.parse_computed

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.ast.parse_family1
use compiler.ast.parse_stmt
use compiler.lexer.token
use compiler.parser.cursor

/// Parser for computed `var` members in structs and enums.
pub struct AstComputedParser {
    private static fun isGetWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x746567, len: 3)
    }

    private static fun isSetWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x746573, len: 3)
    }

    /// Returns `true` iff the body at the cursor (`{`) starts an explicit `get` / `set` accessor list
    /// (`{ get { ... } }`, `{ get spec { ... } { ... } }`, `{ set(v) { ... } }`).
    private static fun isAccessorList(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let p1: u64 = AstArena.peek(tokens, st, 1)
        let p2: u64 = AstArena.peek(tokens, st, 2)
        let k2: u8 = tokenKind(p2)
        (AstComputedParser.isGetWord(src, p1) || AstComputedParser.isSetWord(src, p1))
            && (k2 == 33 || k2 == 35 || AstArena.tokenIsWord(src, p2, 0x63657073, len: 4))
    }

    private static fun parseVis(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var f: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 3 {
            let _p: u32 = AstArena.bump(tokens, &st)
            f = 1
        }
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x65746176697270, len: 7) {
            let _pr: u32 = AstArena.bump(tokens, &st)
            f |= 8
        }
        f
    }

    private static fun push(members: inout Span<u32>, at n: usize, _ node: u32) -> usize {
        if node == 0 || n >= members.count {
            return n
        }
        members[n] = node
        n +% 1
    }

    private static fun parseSpecEffectWord(_ src: Span<u8>, _ tokens: Span<u64>, cur: u64, st: inout Span<u32>) -> u32 {
        let _w: u32 = AstArena.bump(tokens, &st)
        if AstArena.tokenIsWord(src, cur, 0x766964, len: 3) { return Wire.funDivFlag() }
        if AstArena.tokenIsWord(src, cur, 0x636F6C6C615F6F6E, len: 8) { return 256 }
        if AstArena.tokenMatches(src, cur, b"no_recursion") { return Wire.funNoRecursionFlag() }
        if AstArena.tokenMatches(src, cur, b"constant_time") { return 1024 }
        0
    }

    private static fun parseSpecStep(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, clauses: inout Span<u32>, cntBox: inout Span<u32>
    ) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        if AstArena.tokenIsWord(src, cur, 0x7365726975716572, len: 8) || AstArena.tokenIsWord(src, cur, 0x73657275736E65, len: 7) {
            let isEns: u32 = tokenLength(cur) == 7 ? 1 : 0
            let kwTok: u32 = AstArena.bump(tokens, &st)
            let exprN: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            let cnt = cntBox[0] as usize
            if exprN != 0 && cnt < clauses.count {
                clauses[cnt] = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: isEns, tok: kwTok, a: exprN, b: 0)
                cntBox[0] = (cnt +% 1) as u32
            }
            return 0
        }
        AstComputedParser.parseSpecEffectWord(src, tokens, cur: cur, &st)
    }

    /// Parses an optional `spec { ... }` block on a computed property or accessor; returns effect flags and stores the spec AST node in `st[6]`.
    private static fun parseOptSpec(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        st[6] = 0
        if !AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) { return 0 }
        let _sp: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(&st)
            return 0
        }
        let _lb: u32 = AstArena.bump(tokens, &st)
        var clauses = Span<u32>(stack: 16)
        var cntBox = Span<u32>(stack: 2)
        var flags: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let before: u32 = st[0]
            flags |= AstComputedParser.parseSpecStep(src, tokens, &ast, &extra, &st, &clauses, &cntBox)
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, &st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        let cnt = cntBox[0] as usize
        if cnt > 0 {
            let off: u32 = AstArena.commitList(&extra, &st, clauses, count: cnt)
            st[6] = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: off, b: cnt as u32)
            flags |= 512
        }
        flags
    }

    private static fun allocFun(
        ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ params: Span<u32>, pCount: usize,
        returnType: u32, specNode: u32, nameToken: u32, aux: u32, body: u32
    ) -> u32 {
        let pOffset: u32 = AstArena.commitList(&extra, &st, params, count: pCount)
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount as u32)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: aux, tok: nameToken, a: metadataOffset, b: body)
    }

    /// Parses a getter body at the cursor (`{`) into `fun name(self) -> T` (no receiver when `isStatic`).
    private static fun parseGetter(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, specNode: u32, flags: u32, keywordToken: u32, isStatic: bool
    ) -> u32 {
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        if isStatic && selfTok != 0xFFFF_FFFF {
            AstArena.fail(&st)
        }
        var params = Span<u32>(stack: 2)
        var pCount: usize = 0
        if !isStatic {
            params[0] = AstFamily1.allocReceiver(&ast, &st, mode: 2, owned: false, selfToken: selfTok, keywordToken: keywordToken)
            pCount = 1
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstComputedParser.allocFun(&ast, &extra, &st, params, pCount: pCount, returnType: typeNode, specNode: specNode, nameToken: nameToken, aux: flags | Wire.funGetterFlag(), body: body)
    }

    /// Parses `set { ... }` / `set(name) { ... }` (cursor after `set`) into `fun name(mut self, _ newValue: T)`.
    private static fun parseSetter(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, specNode: u32, flags: u32, setToken: u32
    ) -> u32 {
        var valueTok: u32 = 0xFFFF_FFFF
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
            valueTok = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) != 36 {
                AstArena.fail(&st)
            }
            let _rp: u32 = AstArena.bump(tokens, &st)
        } else {
            valueTok = AstFamily1.findNewValueToken(src, tokens, from: st[0])
        }
        let sFlags: u32 = flags | AstComputedParser.parseOptSpec(src, tokens, &ast, &extra, &st)
        let sNode: u32 = st[6] != 0 ? st[6] : specNode
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        var params = Span<u32>(stack: 2)
        params[0] = AstFamily1.allocReceiver(&ast, &st, mode: 3, owned: false, selfToken: selfTok, keywordToken: setToken)
        let vTok: u32 = valueTok != 0xFFFF_FFFF ? valueTok : setToken
        params[1] = AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration(), aux: 0, tok: vTok, a: typeNode, b: 0xFFFF_FFFF)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstComputedParser.allocFun(&ast, &extra, &st, params, pCount: 2, returnType: 0, specNode: sNode, nameToken: nameToken, aux: sFlags | Wire.funSetterFlag(), body: body)
    }

    /// Parses `{ get { ... } set(v) { ... } }` (either order, `set` optional, `get` required); the getter is
    /// always appended before the setter so the setter registers as the 2-parameter overload.
    private static fun parseAccessors(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, specNode: u32, flags: u32, members: inout Span<u32>, at n: usize
    ) -> usize {
        let _lb: u32 = AstArena.bump(tokens, &st)
        var getter: u32 = 0
        var setter: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 4 {
            let accTok: u32 = AstArena.bump(tokens, &st)
            let t: u64 = tokens[accTok as usize]
            if AstComputedParser.isGetWord(src, t) && getter == 0 {
                let gFlags: u32 = flags | AstComputedParser.parseOptSpec(src, tokens, &ast, &extra, &st)
                let gSpec: u32 = st[6] != 0 ? st[6] : specNode
                getter = AstComputedParser.parseGetter(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: gSpec, flags: gFlags, keywordToken: accTok, isStatic: false)
            } else if AstComputedParser.isSetWord(src, t) && setter == 0 {
                setter = AstComputedParser.parseSetter(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: specNode, flags: flags, setToken: accTok)
            } else {
                AstArena.fail(&st)
                break
            }
        }
        if getter == 0 {
            AstArena.fail(&st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        AstComputedParser.push(&members, at: AstComputedParser.push(&members, at: n, getter), setter)
    }

    private static fun sameText(_ src: Span<u8>, _ tokens: Span<u64>, _ a: u32, _ b: u32) -> bool {
        if (a as usize) >= tokens.count || (b as usize) >= tokens.count {
            return false
        }
        let ta: u64 = tokens[a as usize]
        let tb: u64 = tokens[b as usize]
        let n: usize = tokenLength(ta)
        if n != tokenLength(tb) {
            return false
        }
        let oa: usize = tokenOffset(ta)
        let ob: usize = tokenOffset(tb)
        if oa +% n > src.count || ob +% n > src.count {
            return false
        }
        for i in 0..n {
            if src[oa +% i] != src[ob +% i] {
                return false
            }
        }
        true
    }

    private static fun accessorKind(_ ast: Span<u32>, _ node: u32) -> u32 {
        if AstArena.nodeKind(ast, node) != AstKind.funDeclaration() {
            return 0
        }
        (AstArena.nodeAux(ast, node) & Wire.funAccessorMask()) != 0 ? (AstArena.nodeAux(ast, node) & Wire.funAccessorMask()) : 1
    }

    /// Returns `true` iff members `i` and `j` clash: an accessor sharing its name with a method (as Stage-0 rejects), or
    /// two getters / two setters of the same name (one getter plus one setter of a property is the only allowed pair).
    private static fun clashes(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ members: Span<u32>, i: usize, j: usize) -> bool {
        let ki: u32 = AstComputedParser.accessorKind(ast, members[i])
        let kj: u32 = AstComputedParser.accessorKind(ast, members[j])
        if ki <= 1 || kj == 0 {
            return false
        }
        if !AstComputedParser.sameText(src, tokens, AstArena.nodeToken(ast, members[i]), AstArena.nodeToken(ast, members[j])) {
            return false
        }
        kj == 1 || kj == ki
    }

    /// Rejects a computed property that shares its name with a method, or is declared twice, in the same type.
    pub static fun rejectAccessorClashes(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ members: Span<u32>, count: usize, st: inout Span<u32>) {
        let n: usize = count <= members.count ? count : members.count
        for i in 0..n {
            for j in 0..n {
                if i != j && AstComputedParser.clashes(src, tokens, ast, members, i: i, j: j) {
                    AstArena.fail(&st)
                }
            }
        }
    }

    /// Parses `[pub|private] var name: T [spec { ... }] { ... }` at the cursor, appending the getter (and setter) to `members`.
    pub static fun parseInstance(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        members: inout Span<u32>, at n: usize
    ) -> usize {
        let flags: u32 = AstComputedParser.parseVis(src, tokens, &st)
        let varToken: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        let _colon: u32 = AstArena.bump(tokens, &st)
        let typeNode: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        let specFlags: u32 = AstComputedParser.parseOptSpec(src, tokens, &ast, &extra, &st)
        let specNode: u32 = st[6]
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(&st)
            return n
        }
        if AstComputedParser.isAccessorList(src, tokens, st) {
            return AstComputedParser.parseAccessors(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: specNode, flags: flags | specFlags, &members, at: n)
        }
        let getter: u32 = AstComputedParser.parseGetter(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: specNode, flags: flags | specFlags, keywordToken: varToken, isStatic: false)
        AstComputedParser.push(&members, at: n, getter)
    }

    /// Parses `static var name: T [spec { ... }] { ... }` / `{ get [spec { ... }] { ... } }` (cursor at `var`, after `static`)
    /// into a receiver-less getter. Stored `static var name = ...`, a missing body, and a `set` accessor are rejected.
    pub static fun parseStatic(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32
    ) -> u32 {
        let varToken: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 41 {
            AstArena.fail(&st)
            return 0
        }
        let _colon: u32 = AstArena.bump(tokens, &st)
        let typeNode: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        let specFlags: u32 = AstComputedParser.parseOptSpec(src, tokens, &ast, &extra, &st)
        let specNode: u32 = st[6]
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(&st)
            return 0
        }
        if !AstComputedParser.isAccessorList(src, tokens, st) {
            return AstComputedParser.parseGetter(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: specNode, flags: flags | specFlags, keywordToken: varToken, isStatic: true)
        }
        AstComputedParser.parseStaticGetOnly(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: specNode, flags: flags | specFlags)
    }

    /// Parses `{ get [spec { ... }] { ... } }` for a `static var` (a type property has no storage to set, so `set` is rejected).
    private static fun parseStaticGetOnly(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, specNode: u32, flags: u32
    ) -> u32 {
        let _lb: u32 = AstArena.bump(tokens, &st)
        let getTok: u32 = AstArena.bump(tokens, &st)
        if !AstComputedParser.isGetWord(src, tokens[getTok as usize]) {
            AstArena.fail(&st)
            return 0
        }
        let gFlags: u32 = flags | AstComputedParser.parseOptSpec(src, tokens, &ast, &extra, &st)
        let gSpec: u32 = st[6] != 0 ? st[6] : specNode
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(&st)
            return 0
        }
        let getter: u32 = AstComputedParser.parseGetter(src, tokens, &ast, &extra, &st, nameToken: nameToken, typeNode: typeNode, specNode: gSpec, flags: gFlags, keywordToken: getTok, isStatic: true)
        if tokenKind(AstArena.cur(tokens, st)) != 34 {
            AstArena.fail(&st)
            return 0
        }
        let _rb: u32 = AstArena.bump(tokens, &st)
        getter
    }
}

test "AstComputedParser detects get/set accessor lists, accepts newline-before-spec, and rejects stored fields" {
    let src: Span<u8> = "{ get { 1 } } { 1 }"
    var toks = Span<u64>(stack: 8)
    toks[0] = ((33 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((3 as u64) << 32) | 2
    toks[2] = ((33 as u64) << 56) | ((1 as u64) << 32) | 6
    toks[3] = ((26 as u64) << 56) | ((1 as u64) << 32) | 8
    toks[4] = ((34 as u64) << 56) | ((1 as u64) << 32) | 10
    toks[5] = ((34 as u64) << 56) | ((1 as u64) << 32) | 12
    toks[6] = ((33 as u64) << 56) | ((1 as u64) << 32) | 14
    toks[7] = ((26 as u64) << 56) | ((1 as u64) << 32) | 16
    var st = Span<u32>(stack: 8)
    expect(AstComputedParser.isAccessorList(src, toks, st))
    st[0] = 6
    expect(!AstComputedParser.isAccessorList(src, toks, st))

    // Verify `pub var x: i32\nspec { ... } { 1 }` is recognized as a computed property (`t674`),
    // while stored field `pub var x: i32\npub var y: i32` is NOT.
    let s2: Span<u8> = "pub var x: i32\nspec { } { 1 }"
    var t2 = Span<u64>(stack: 12)
    let nlBit: u64 = (1 as u64) << 52
    t2[0] = ((3 as u64) << 56) | ((3 as u64) << 32) | 0
    t2[1] = ((12 as u64) << 56) | ((3 as u64) << 32) | 4
    t2[2] = ((25 as u64) << 56) | ((1 as u64) << 32) | 8
    t2[3] = ((41 as u64) << 56) | ((1 as u64) << 32) | 9
    t2[4] = ((25 as u64) << 56) | ((3 as u64) << 32) | 11
    t2[5] = ((25 as u64) << 56) | nlBit | ((4 as u64) << 32) | 15
    t2[6] = ((33 as u64) << 56) | ((1 as u64) << 32) | 20
    t2[7] = ((34 as u64) << 56) | ((1 as u64) << 32) | 22
    t2[8] = ((33 as u64) << 56) | ((1 as u64) << 32) | 24
    t2[9] = ((26 as u64) << 56) | ((1 as u64) << 32) | 26
    t2[10] = ((34 as u64) << 56) | ((1 as u64) << 32) | 28
    var st2 = Span<u32>(stack: 8)
    expect(AstFamily1.isComputedVarStart(s2, t2, st2))
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 64)
    var members = Span<u32>(stack: 8)
    st2[1] = 1
    let cnt: usize = AstComputedParser.parseInstance(s2, t2, &ast, &extra, &st2, &members, at: 0)
    expect(cnt == 1 && st2[3] == 0)
    // Stored field followed by newline + `pub`: must NOT match computed var start
    t2[5] = ((3 as u64) << 56) | nlBit | ((3 as u64) << 32) | 0
    st2[0] = 0
    expect(!AstFamily1.isComputedVarStart(s2, t2, st2))
}
