/// `al` Family 1 member-syntax helpers (Slice P2): `static fun`, `mutating fun`, `consuming fun`,
/// implicit borrowing `self`, and `inout` / `consuming` / `borrowing` parameter modes.
///
/// Receiver modes passed to `AstModParser.parseFun` (`selfMode`):
/// - `0`: no receiver synthesis (top-level and `static` functions)
/// - `1`: implicit borrowing `self` on every non-static member `fun`
/// - `2`: `consuming fun` (owned `self`, parameter aux `2`)
/// - `3`: `mutating fun` (exclusive `inout self`, parameter aux `3`)
proven mod compiler.ast.parse_family1

use compiler.abi.wire
use compiler.ast.arena
use compiler.lexer.token
use compiler.parser.cursor

/// Token classification and receiver synthesis for Family 1 member declarations.
pub struct AstFamily1 {
    pub static fun isSelfWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x666C6573, len: 4)
    }

    pub static fun isStaticWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x636974617473, len: 6)
    }

    pub static fun isMutatingWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x676E69746174756D, len: 8)
    }

    pub static fun isConsumingWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsLongWord(src, tok, 0x6E696D75736E6F63, 0x67, len: 9)
    }

    pub static fun isBorrowingWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsLongWord(src, tok, 0x6E69776F72726F62, 0x67, len: 9)
    }

    pub static fun isInoutWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x74756F6E69, len: 5)
    }

    pub static fun isConsumeWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x656D75736E6F63, len: 7)
    }

    pub static fun isMoveWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x65766F6D, len: 4)
    }

    pub static fun isMutWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x74756D, len: 3)
    }

    /// Returns the receiver mode introduced by a member modifier word (`3` mutating, `2` consuming, `0` none).
    pub static fun receiverModifierMode(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstFamily1.isMutatingWord(src, tok) {
            return 3
        }
        AstFamily1.isConsumingWord(src, tok) ? 2 : 0
    }

    /// Classifies a parameter-mode word in type position (`x: inout T`): `1` exclusive, `2` borrowed, `3` owned, `4` retired legacy (`mut`/`move`), `0` none.
    /// Only a word followed by an identifier type name counts, so parameters typed `inout`-like names never misparse.
    pub static fun typePositionMode(_ src: Span<u8>, _ tok: u64, next: u64) -> u32 {
        if tokenKind(next) != 25 && tokenKind(next) != 54 {
            return 0
        }
        if AstFamily1.isMutWord(src, tok) || AstFamily1.isMoveWord(src, tok) {
            return 4
        }
        if AstFamily1.isInoutWord(src, tok) {
            return 1
        }
        if AstFamily1.isConsumingWord(src, tok) {
            return 3
        }
        AstFamily1.isBorrowingWord(src, tok) ? 2 : 0
    }

    /// Returns `true` iff a call-site argument starts with `&<name>` (exclusive access).
    pub static fun isExclusiveArgument(_ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let next: u64 = AstArena.peek(tokens, st, 1)
        tokenKind(AstArena.cur(tokens, st)) == 65 && tokenKind(next) == 25 && !tokenNewline(next)
    }

    /// Returns `true` iff a call-site argument uses the retired `inout <name>` or `mut <name>` spelling.
    pub static fun isLegacyCallArgument(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let cur: u64 = AstArena.cur(tokens, st)
        let next: u64 = AstArena.peek(tokens, st, 1)
        (AstFamily1.isMutWord(src, cur) || AstFamily1.isInoutWord(src, cur)) && tokenKind(next) == 25 && !tokenNewline(next)
    }

    /// Returns `true` iff the parameter at the cursor starts with a legacy spelling: `mut <ident>`, `move <ident>:` or `self`
    /// (before the parameter name; ordinary `mut: T` or `_ mut: T` remain valid identifiers!).
    pub static fun isLegacyParameterStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let t: u64 = AstArena.cur(tokens, st)
        if AstFamily1.isSelfWord(src, t) {
            return true
        }
        if AstFamily1.isMutWord(src, t) && tokenKind(AstArena.peek(tokens, st, 1)) == 25 {
            return true
        }
        AstFamily1.isMoveWord(src, t) && tokenKind(AstArena.peek(tokens, st, 1)) == 25 && tokenKind(AstArena.peek(tokens, st, 2)) == 41
    }

    /// Returns `true` iff the cursor is at `consume <operand>` (ownership transfer, lowered like `move`).
    pub static fun isConsumeOperator(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let next: u64 = AstArena.peek(tokens, st, 1)
        AstFamily1.isConsumeWord(src, AstArena.cur(tokens, st)) && tokenKind(next) == 25 && !tokenNewline(next)
    }

    /// Returns `true` iff the parameter list at the cursor (`(`) starts with an explicit `self` receiver.
    pub static fun hasExplicitSelf(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        if tokenKind(AstArena.cur(tokens, st)) != 35 {
            return false
        }
        let p1: u64 = AstArena.peek(tokens, st, 1)
        if AstFamily1.isSelfWord(src, p1) {
            return true
        }
        let isModifier: bool = AstFamily1.isMutWord(src, p1) || AstFamily1.isMoveWord(src, p1)
        isModifier && AstFamily1.isSelfWord(src, AstArena.peek(tokens, st, 2))
    }

    private static fun isSpecWord(_ src: Span<u8>, _ tokens: Span<u64>, _ idx: usize) -> bool {
        idx < tokens.count && AstArena.tokenIsWord(src, tokens[idx], 0x63657073, len: 4)
    }

    /// Returns `true` iff the cursor is at a prefix lowered as a pass-through wrapper: `try`, `await`, `move`, `consume x`.
    pub static fun isPrefixPassthrough(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        let t: u64 = AstArena.cur(tokens, st)
        if AstArena.tokenIsWord(src, t, 0x797274, len: 3) || AstArena.tokenIsWord(src, t, 0x7469617761, len: 5) {
            return true
        }
        AstFamily1.isConsumeOperator(src, tokens, st)
    }

    private static fun isOpenKind(_ k: u8) -> bool { k == 33 || k == 35 || k == 37 }

    private static fun isCloseKind(_ k: u8) -> bool { k == 34 || k == 36 || k == 38 }

    /// Returns `true` iff token `i` ends the member scan at nesting depth `0`: EOF, the enclosing `}`,
    /// or a sibling `fun` (a `-> fun(...)` function-pointer return type is not a sibling).
    private static fun endsMemberScan(_ tokens: Span<u64>, _ i: usize, depth: u32) -> bool {
        let k: u8 = tokenKind(tokens[i])
        if k == 0 {
            return true
        }
        if depth != 0 {
            return false
        }
        k == 34 || (k == 4 && !(i > 0 && tokenKind(tokens[i -% 1]) == 72))
    }

    /// Scans a member signature, `spec { ... }`, and body starting at token `from` (the parameter list or body `{`) and
    /// returns the index of the first identifier spelling `word` (`len` bytes), or `0xFFFF_FFFF`. Stops after the body's
    /// closing brace, at a sibling `fun`, or at the enclosing type's `}`.
    private static fun findWordToken(_ src: Span<u8>, _ tokens: Span<u64>, from: u32, word: u64, len: usize) -> u32 {
        var depth: u32 = 0
        var inSpec = false
        var i = from as usize
        while i < tokens.count limit tokens.count {
            if AstFamily1.endsMemberScan(tokens, i, depth: depth) {
                return 0xFFFF_FFFF
            }
            let k: u8 = tokenKind(tokens[i])
            if AstArena.tokenIsWord(src, tokens[i], word, len: len) {
                return i as u32
            }
            if AstFamily1.isOpenKind(k) {
                if depth == 0 && k == 33 {
                    inSpec = i > 0 && AstFamily1.isSpecWord(src, tokens, i -% 1)
                }
                depth +%= 1
            } else if AstFamily1.isCloseKind(k) {
                depth -%= 1
                if depth == 0 && k == 34 && !inSpec {
                    return 0xFFFF_FFFF
                }
            }
            i +%= 1
        }
        0xFFFF_FFFF
    }

    /// Returns the index of the first `self` token in the member starting at `from`, or `0xFFFF_FFFF`.
    pub static fun findSelfToken(_ src: Span<u8>, _ tokens: Span<u64>, from: u32) -> u32 {
        AstFamily1.findWordToken(src, tokens, from: from, word: 0x666C6573, len: 4)
    }

    /// Returns the index of the first implicit setter `newValue` token in the body starting at `from`, or `0xFFFF_FFFF`.
    pub static fun findNewValueToken(_ src: Span<u8>, _ tokens: Span<u64>, from: u32) -> u32 {
        AstFamily1.findWordToken(src, tokens, from: from, word: 0x65756C615677656E, len: 8)
    }

    /// Returns `true` iff the cursor starts `[pub] [private] var name: T [spec { ... }] {` (a computed instance property):
    /// the type must be followed by `{` on the same line, or by `spec {` (optionally after a line break), before any `=`.
    pub static fun isComputedVarStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        var o: usize = 0
        if tokenKind(AstArena.peek(tokens, st, o)) == 3 {
            o +%= 1
        }
        if AstArena.tokenIsWord(src, AstArena.peek(tokens, st, o), 0x65746176697270, len: 7) {
            o +%= 1
        }
        if tokenKind(AstArena.peek(tokens, st, o)) != 12 || tokenKind(AstArena.peek(tokens, st, o +% 2)) != 41 {
            return false
        }
        AstFamily1.typeEndsInBrace(src, tokens, st, from: o +% 3)
    }

    private static fun typeEndsInBrace(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, from: usize) -> bool {
        for j in 0..64 {
            let t: u64 = AstArena.peek(tokens, st, from +% j)
            let k: u8 = tokenKind(t)
            if k == 0 || k == 47 {
                return false
            }
            if j > 0 && tokenNewline(t) {
                return AstArena.tokenIsWord(src, t, 0x63657073, len: 4)
                    && tokenKind(AstArena.peek(tokens, st, from +% j +% 1)) == 33
            }
            if k == 33 {
                return j > 0
            }
        }
        false
    }

    /// Allocates the synthesized receiver parameter (`aux` `2` borrowing, `2 | 0x8000` consuming, `3` mutating).
    /// Its name token is the first `self` reference, or the modifier keyword when the body never names `self`
    /// (a keyword can never collide with a user binding).
    pub static fun allocReceiver(ast: inout Span<u32>, st: inout Span<u32>, mode: u32, owned: bool, selfToken: u32, keywordToken: u32) -> u32 {
        let tok: u32 = selfToken != 0xFFFF_FFFF ? selfToken : keywordToken
        AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration, aux: mode | (owned ? Wire.paramOwnedFlag : 0), tok: tok, a: 0, b: tok)
    }

    /// Resolves the receiver to synthesize for `fun` at cursor (`(`), failing on invalid Family 1 combinations.
    /// Returns `0` (none), `2`, or `3`; `selfBox[0]` receives the `self` token (or `0xFFFF_FFFF`).
    pub static fun resolveReceiver(
        _ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, selfMode: u32, isStatic: bool, selfBox: inout Span<u32>
    ) -> u32 {
        let explicit: bool = AstFamily1.hasExplicitSelf(src, tokens, st)
        let selfTok: u32 = AstFamily1.findSelfToken(src, tokens, from: st[0])
        selfBox[0] = selfTok
        if explicit {
            AstArena.fail(&st)
        }
        if isStatic {
            if selfTok != 0xFFFF_FFFF {
                AstArena.fail(&st)
            }
            return 0
        }
        if selfMode >= 2 {
            return selfMode
        }
        // Every non-static member of a type receives `self`, whether or not its body names it.
        selfMode == 1 ? 2 : 0
    }
}

test "AstFamily1 synthesizes borrowing/mutating/consuming receiver parameters with proper Wire flags" {
    var ast = Span<u32>(stack: 32)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let rBor: u32 = AstFamily1.allocReceiver(&ast, &st, mode: 2, owned: false, selfToken: 5, keywordToken: 1)
    let rMut: u32 = AstFamily1.allocReceiver(&ast, &st, mode: 3, owned: false, selfToken: 0xFFFF_FFFF, keywordToken: 2)
    let rOwn: u32 = AstFamily1.allocReceiver(&ast, &st, mode: 2, owned: true, selfToken: 7, keywordToken: 3)
    expect(AstArena.nodeToken(ast, rBor) == 5 && AstArena.nodeAux(ast, rBor) == 2)
    expect(AstArena.nodeToken(ast, rMut) == 2 && AstArena.nodeAux(ast, rMut) == 3)
    expect((AstArena.nodeAux(ast, rOwn) & Wire.paramOwnedFlag) != 0)
}
