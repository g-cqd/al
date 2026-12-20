/// Pure-`al` Family 1 computed-property parser (Slice P2b).
///
/// Lowers computed properties to ordinary `funDeclaration` members so sema and both emitters reuse
/// the method pipeline:
/// - getter `var name: T { ... }` / `get { ... }` -> `fun name(self) -> T` (aux `Wire.funGetterFlag`)
/// - setter `set { ... }` / `set(v) { ... }` -> `fun name(mut self, _ newValue: T)` (aux `Wire.funSetterFlag`), registered as the
///   2-parameter overload of `name`
/// - `static var name: T { ... }` -> `static fun name() -> T` (aux `Wire.funGetterFlag`, no receiver, no setter)
mod bootstrap.ast.parse_computed

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.ast.parse_expr
use bootstrap.ast.parse_family1
use bootstrap.ast.parse_stmt
use bootstrap.lexer.token
use bootstrap.parser.cursor

/// Parser for computed `var` members in structs and enums.
pub struct AstComputedParser {
    private static fun isGetWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x746567, len: 3)
    }

    private static fun isSetWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x746573, len: 3)
    }

    /// Returns `true` iff the body at the cursor (`{`) starts an explicit `get` / `set` accessor list.
    private static fun isAccessorList(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let p1: u64 = AstArena.peek(tokens, st, 1)
        let k2: u8 = tokenKind(AstArena.peek(tokens, st, 2))
        (AstComputedParser.isGetWord(src, p1) || AstComputedParser.isSetWord(src, p1)) && (k2 == 33 || k2 == 35)
    }

    private static fun parseVis(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var f: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 3 {
            let _p: u32 = AstArena.bump(tokens, inout st)
            f = 1
        }
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x65746176697270, len: 7) {
            let _pr: u32 = AstArena.bump(tokens, inout st)
            f = f | 8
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

    private static fun allocFun(
        ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ params: Span<u32>, pCount: usize,
        returnType: u32, nameToken: u32, aux: u32, body: u32
    ) -> u32 {
        let pOffset: u32 = AstArena.commitList(inout extra, inout st, params, count: pCount)
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(inout extra, inout st, pOffset)
        AstArena.pushExtra(inout extra, inout st, pCount as u32)
        AstArena.pushExtra(inout extra, inout st, returnType)
        AstArena.pushExtra(inout extra, inout st, 0)
        AstArena.alloc(inout ast, inout st, kind: AstKind.funDeclaration(), aux: aux, tok: nameToken, a: metadataOffset, b: body)
    }

    /// Parses a getter body at the cursor (`{`) into `fun name(self) -> T` (no receiver when `isStatic`).
    private static fun parseGetter(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32, keywordToken: u32, isStatic: bool
    ) -> u32 {
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        if isStatic && selfTok != 0xFFFF_FFFF {
            AstArena.fail(inout st)
        }
        var params: Span<u32> = Span<u32>(stack: 2)
        var pCount: usize = 0
        if !isStatic {
            params[0] = AstFamily1.allocReceiver(inout ast, inout st, mode: 2, owned: false, selfToken: selfTok, keywordToken: keywordToken)
            pCount = 1
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        AstComputedParser.allocFun(inout ast, inout extra, inout st, params, pCount: pCount, returnType: typeNode, nameToken: nameToken, aux: flags | Wire.funGetterFlag(), body: body)
    }

    /// Parses `set { ... }` / `set(name) { ... }` (cursor after `set`) into `fun name(mut self, _ newValue: T)`.
    private static fun parseSetter(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32, setToken: u32
    ) -> u32 {
        var valueTok: u32 = 0xFFFF_FFFF
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, inout st)
            valueTok = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) != 36 {
                AstArena.fail(inout st)
            }
            let _rp: u32 = AstArena.bump(tokens, inout st)
        } else {
            valueTok = AstFamily1.findNewValueToken(src, tokens, from: st[0])
        }
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        var params: Span<u32> = Span<u32>(stack: 2)
        params[0] = AstFamily1.allocReceiver(inout ast, inout st, mode: 3, owned: false, selfToken: selfTok, keywordToken: setToken)
        let vTok: u32 = valueTok != 0xFFFF_FFFF ? valueTok : setToken
        params[1] = AstArena.alloc(inout ast, inout st, kind: AstKind.parameterDeclaration(), aux: 0, tok: vTok, a: typeNode, b: 0xFFFF_FFFF)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        AstComputedParser.allocFun(inout ast, inout extra, inout st, params, pCount: 2, returnType: 0, nameToken: nameToken, aux: flags | Wire.funSetterFlag(), body: body)
    }

    /// Parses `{ get { ... } set(v) { ... } }` (either order, `set` optional, `get` required); the getter is
    /// always appended before the setter so the setter registers as the 2-parameter overload.
    private static fun parseAccessors(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32, members: inout Span<u32>, at n: usize
    ) -> usize {
        let _lb: u32 = AstArena.bump(tokens, inout st)
        var getter: u32 = 0
        var setter: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 4 {
            let accTok: u32 = AstArena.bump(tokens, inout st)
            let t: u64 = tokens[accTok as usize]
            if AstComputedParser.isGetWord(src, t) && getter == 0 {
                getter = AstComputedParser.parseGetter(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: accTok, isStatic: false)
            } else if AstComputedParser.isSetWord(src, t) && setter == 0 {
                setter = AstComputedParser.parseSetter(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags, setToken: accTok)
            } else {
                AstArena.fail(inout st)
                break
            }
        }
        if getter == 0 {
            AstArena.fail(inout st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        AstComputedParser.push(inout members, at: AstComputedParser.push(inout members, at: n, getter), setter)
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
                    AstArena.fail(inout st)
                }
            }
        }
    }

    /// Parses `[pub|private] var name: T { ... }` at the cursor, appending the getter (and setter) to `members`.
    pub static fun parseInstance(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        members: inout Span<u32>, at n: usize
    ) -> usize {
        let flags: u32 = AstComputedParser.parseVis(src, tokens, inout st)
        let varToken: u32 = AstArena.bump(tokens, inout st)
        let nameToken: u32 = AstArena.bump(tokens, inout st)
        let _colon: u32 = AstArena.bump(tokens, inout st)
        let typeNode: u32 = AstExprParser.parseType(src, tokens, inout ast, inout st)
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(inout st)
            return n
        }
        if AstComputedParser.isAccessorList(src, tokens, st) {
            return AstComputedParser.parseAccessors(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags, inout members, at: n)
        }
        let getter: u32 = AstComputedParser.parseGetter(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: varToken, isStatic: false)
        AstComputedParser.push(inout members, at: n, getter)
    }

    /// Parses `static var name: T { ... }` / `{ get { ... } }` (cursor at `var`, after `static`) into a receiver-less
    /// getter. Stored `static var name = ...`, a missing body, and a `set` accessor are rejected.
    pub static fun parseStatic(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32
    ) -> u32 {
        let varToken: u32 = AstArena.bump(tokens, inout st)
        let nameToken: u32 = AstArena.bump(tokens, inout st)
        if tokenKind(AstArena.cur(tokens, st)) != 41 {
            AstArena.fail(inout st)
            return 0
        }
        let _colon: u32 = AstArena.bump(tokens, inout st)
        let typeNode: u32 = AstExprParser.parseType(src, tokens, inout ast, inout st)
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(inout st)
            return 0
        }
        if !AstComputedParser.isAccessorList(src, tokens, st) {
            return AstComputedParser.parseGetter(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: varToken, isStatic: true)
        }
        AstComputedParser.parseStaticGetOnly(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags)
    }

    /// Parses `{ get { ... } }` for a `static var` (a type property has no storage to set, so `set` is rejected).
    private static fun parseStaticGetOnly(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32
    ) -> u32 {
        let _lb: u32 = AstArena.bump(tokens, inout st)
        let getTok: u32 = AstArena.bump(tokens, inout st)
        if !AstComputedParser.isGetWord(src, tokens[getTok as usize]) || tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(inout st)
            return 0
        }
        let getter: u32 = AstComputedParser.parseGetter(src, tokens, inout ast, inout extra, inout st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: getTok, isStatic: true)
        if tokenKind(AstArena.cur(tokens, st)) != 34 {
            AstArena.fail(inout st)
            return 0
        }
        let _rb: u32 = AstArena.bump(tokens, inout st)
        getter
    }
}
