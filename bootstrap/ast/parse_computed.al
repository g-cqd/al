/// Pure-`al` Family 1 computed-property parser (Slice P2b).
///
/// Lowers computed properties to ordinary `funDeclaration` members so sema and both emitters reuse
/// the method pipeline:
/// - getter `var name: T { ... }` / `get { ... }` -> `fun name(self) -> T` (aux `0x4000`)
/// - setter `set { ... }` / `set(v) { ... }` -> `fun name(mut self, _ newValue: T)` (aux `0x2000`), registered as the
///   2-parameter overload of `name`
/// - `static var name: T { ... }` -> `static fun name() -> T` (aux `0x4000`, no receiver, no setter)
mod bootstrap.ast.parse_computed

use bootstrap.lexer.token
use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_family1
use bootstrap.ast.parse_expr
use bootstrap.ast.parse_stmt

/// Parser for computed `var` members in structs and enums.
pub struct AstComputedParser {
    pub fun getterFlag() -> u32 { 0x4000 }

    pub fun setterFlag() -> u32 { 0x2000 }

    private fun isGetWord(_ src: Span<u8>, _ tok: u64) -> bool { AstArena.tokenIsWord(src, tok, 0x746567, len: 3) }

    private fun isSetWord(_ src: Span<u8>, _ tok: u64) -> bool { AstArena.tokenIsWord(src, tok, 0x746573, len: 3) }

    /// Returns `true` iff the body at the cursor (`{`) starts an explicit `get` / `set` accessor list.
    private fun isAccessorList(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let p1: u64 = AstArena.peek(tokens, st, 1)
        let k2: u8 = tokenKind(AstArena.peek(tokens, st, 2))
        (AstComputedParser.isGetWord(src, p1) || AstComputedParser.isSetWord(src, p1)) && (k2 == 33 || k2 == 35)
    }

    private fun parseVis(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        var f: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 3 {
            let _p: u32 = AstArena.bump(tokens, mut st)
            f = 1
        }
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x65746176697270, len: 7) {
            let _pr: u32 = AstArena.bump(tokens, mut st)
            f = f | 8
        }
        f
    }

    private fun push(mut members: Span<u32>, at n: usize, _ node: u32) -> usize {
        if node == 0 || n >= members.count { return n }
        members[n] = node
        n +% 1
    }

    private fun allocFun(
        mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, _ params: Span<u32>, pCount: usize,
        returnType: u32, nameToken: u32, aux: u32, body: u32
    ) -> u32 {
        let pOffset: u32 = AstArena.commitList(mut extra, mut st, params, count: pCount)
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, pOffset)
        AstArena.pushExtra(mut extra, mut st, pCount as u32)
        AstArena.pushExtra(mut extra, mut st, returnType)
        AstArena.pushExtra(mut extra, mut st, 0)
        AstArena.alloc(mut ast, mut st, kind: AstKind.funDeclaration(), aux: aux, tok: nameToken, a: metadataOffset, b: body)
    }

    /// Parses a getter body at the cursor (`{`) into `fun name(self) -> T` (no receiver when `isStatic`).
    private fun parseGetter(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32, keywordToken: u32, isStatic: bool
    ) -> u32 {
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        if isStatic && selfTok != 0xFFFF_FFFF { AstArena.fail(mut st) }
        var params: Span<u32> = Span<u32>(stack: 2)
        var pCount: usize = 0
        if !isStatic {
            params[0] = AstFamily1.allocReceiver(mut ast, mut st, mode: 2, owned: false, selfToken: selfTok, keywordToken: keywordToken)
            pCount = 1
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        AstComputedParser.allocFun(mut ast, mut extra, mut st, params, pCount: pCount, returnType: typeNode, nameToken: nameToken, aux: flags | 0x4000, body: body)
    }

    /// Parses `set { ... }` / `set(name) { ... }` (cursor after `set`) into `fun name(mut self, _ newValue: T)`.
    private fun parseSetter(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32, setToken: u32
    ) -> u32 {
        var valueTok: u32 = 0xFFFF_FFFF
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, mut st)
            valueTok = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) != 36 { AstArena.fail(mut st) }
            let _rp: u32 = AstArena.bump(tokens, mut st)
        } else {
            valueTok = AstFamily1.findNewValueToken(src, tokens, from: st[0])
        }
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        var params: Span<u32> = Span<u32>(stack: 2)
        params[0] = AstFamily1.allocReceiver(mut ast, mut st, mode: 3, owned: false, selfToken: selfTok, keywordToken: setToken)
        let vTok: u32 = valueTok != 0xFFFF_FFFF ? valueTok : setToken
        params[1] = AstArena.alloc(mut ast, mut st, kind: AstKind.parameterDeclaration(), aux: 0, tok: vTok, a: typeNode, b: 0xFFFF_FFFF)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        AstComputedParser.allocFun(mut ast, mut extra, mut st, params, pCount: 2, returnType: 0, nameToken: nameToken, aux: flags | 0x2000, body: body)
    }

    /// Parses `{ get { ... } set(v) { ... } }` (either order, `set` optional, `get` required); the getter is
    /// always appended before the setter so the setter registers as the 2-parameter overload.
    private fun parseAccessors(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>,
        nameToken: u32, typeNode: u32, flags: u32, mut members: Span<u32>, at n: usize
    ) -> usize {
        let _lb: u32 = AstArena.bump(tokens, mut st)
        var getter: u32 = 0
        var setter: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 4 {
            let accTok: u32 = AstArena.bump(tokens, mut st)
            let t: u64 = tokens[accTok as usize]
            if AstComputedParser.isGetWord(src, t) && getter == 0 {
                getter = AstComputedParser.parseGetter(src, tokens, mut ast, mut extra, mut st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: accTok, isStatic: false)
            } else if AstComputedParser.isSetWord(src, t) && setter == 0 {
                setter = AstComputedParser.parseSetter(src, tokens, mut ast, mut extra, mut st, nameToken: nameToken, typeNode: typeNode, flags: flags, setToken: accTok)
            } else {
                AstArena.fail(mut st)
                break
            }
        }
        if getter == 0 { AstArena.fail(mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        AstComputedParser.push(mut members, at: AstComputedParser.push(mut members, at: n, getter), setter)
    }

    /// Parses `[pub|private] var name: T { ... }` at the cursor, appending the getter (and setter) to `members`.
    pub fun parseInstance(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>,
        mut members: Span<u32>, at n: usize
    ) -> usize {
        let flags: u32 = AstComputedParser.parseVis(src, tokens, mut st)
        let varToken: u32 = AstArena.bump(tokens, mut st)
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        let _colon: u32 = AstArena.bump(tokens, mut st)
        let typeNode: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            AstArena.fail(mut st)
            return n
        }
        if AstComputedParser.isAccessorList(src, tokens, st) {
            return AstComputedParser.parseAccessors(src, tokens, mut ast, mut extra, mut st, nameToken: nameToken, typeNode: typeNode, flags: flags, mut members, at: n)
        }
        let getter: u32 = AstComputedParser.parseGetter(src, tokens, mut ast, mut extra, mut st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: varToken, isStatic: false)
        AstComputedParser.push(mut members, at: n, getter)
    }

    /// Parses `static var name: T { ... }` (cursor at `var`, after `static`) into a receiver-less getter.
    /// Stored `static var name = ...`, a missing body, and `get`/`set` accessor lists are rejected.
    pub fun parseStatic(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, flags: u32
    ) -> u32 {
        let varToken: u32 = AstArena.bump(tokens, mut st)
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 41 {
            AstArena.fail(mut st)
            return 0
        }
        let _colon: u32 = AstArena.bump(tokens, mut st)
        let typeNode: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 33 || AstComputedParser.isAccessorList(src, tokens, st) {
            AstArena.fail(mut st)
            return 0
        }
        AstComputedParser.parseGetter(src, tokens, mut ast, mut extra, mut st, nameToken: nameToken, typeNode: typeNode, flags: flags, keywordToken: varToken, isStatic: true)
    }
}
