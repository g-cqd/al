/// `al` Type & Extended Expression Parsing Helpers.
proven mod compiler.ast.parse_ext

use compiler.ast.arena
use compiler.lexer.token

/// Helper routines keeping `parse_expr.al` and `parse_mod.al` concise and low-complexity.
pub struct AstParseExt {
    /// Skips balanced `{ ... }` blocks (used for inline closures, `do`/`catch`, `if`/`switch` exprs).
    pub static fun skipBraced(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            return
        }
        let _lb: u32 = AstArena.bump(tokens, &st)
        var d: u32 = 1
        while d > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 33 {
                d = d +% 1
            }
            else if k == 34 {
                d -%= 1
            }
            let _x: u32 = AstArena.bump(tokens, &st)
        }
    }

    /// Skips balanced `< ... >` generic parameter or argument lists.
    pub static fun skipAngleList(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 45 {
            return
        }
        let _lt: u32 = AstArena.bump(tokens, &st)
        var d: usize = 1
        while d > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 45 {
                d = d +% 1
            }
            else if k == 46 {
                d -%= 1
            }
            let _g: u32 = AstArena.bump(tokens, &st)
        }
    }

    /// Skips balanced `( ... )` or `[ ... ]` delimiter pairs.
    pub static fun skipDelimPair(_ tokens: Span<u64>, st: inout Span<u32>, openKind: u8, closeKind: u8) {
        if tokenKind(AstArena.cur(tokens, st)) != openKind {
            return
        }
        let _o: u32 = AstArena.bump(tokens, &st)
        var d: usize = 1
        while d > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == openKind {
                d = d +% 1
            }
            else if k == closeKind {
                d -%= 1
            }
            let _s: u32 = AstArena.bump(tokens, &st)
        }
    }

    private static fun isGenericArgToken(_ k: u8) -> bool {
        k == 25 || k == 39 || k == 26 || k == 37 || k == 38 || k == 41
    }

    /// Disambiguates `Foo<T>(...)` / `Array<u8>.empty()` from `a < b` without whitespace sensitivity.
    pub static fun looksLikeGenericArgs(_ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        var off: usize = 1
        var depth: usize = 1
        while off < 24 limit 24 {
            let k: u8 = tokenKind(AstArena.peek(tokens, st, off))
            if k == 45 {
                depth +%= 1
            }
            else if k == 46 {
                depth -%= 1
                if depth == 0 {
                    let nk: u8 = tokenKind(AstArena.peek(tokens, st, off +% 1))
                    return nk == 35 || nk == 42 || nk == 33
                }
            } else if !AstParseExt.isGenericArgToken(k) {
                return false
            }
            off +%= 1
        }
        false
    }

    /// Returns `true` if `tok` is the keyword `subscript` or `operator`.
    pub static fun isSkippedMemberWord(_ src: Span<u8>, _ tok: u64) -> bool {
        if AstArena.tokenIsWord(src, tok, 0x726F74617265706F, len: 8) {
            return true
        }
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        len == 9 && off +% 9 <= src.count && src[off] == 115 && src[off +% 8] == 116
    }

    /// Skips a single `type Alias = Target` associated type declaration inside a struct/protocol.
    pub static fun skipTypeAliasLine(_ tokens: Span<u64>, st: inout Span<u32>) {
        while tokenKind(AstArena.cur(tokens, st)) != 0 && !tokenNewline(AstArena.peek(tokens, st, 1)) limit 16 {
            let _s: u32 = AstArena.bump(tokens, &st)
        }
        let _last: u32 = AstArena.bump(tokens, &st)
    }

    /// Skips a `do { ... } catch err { ... }` expression cleanly.
    pub static fun skipDoCatchExpr(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let dt: u32 = AstArena.bump(tokens, &st)
        AstParseExt.skipBraced(tokens, &st)
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let _c: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 25 {
                let _ev: u32 = AstArena.bump(tokens, &st)
            }
            AstParseExt.skipBraced(tokens, &st)
        }
        dt
    }

    /// Skips an inline `if cond { ... } else { ... }` or `switch x { ... }` expression.
    pub static fun skipControlExpr(_ tokens: Span<u64>, st: inout Span<u32>, _ k: u8) -> u32 {
        let kt: u32 = AstArena.bump(tokens, &st)
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let _s: u32 = AstArena.bump(tokens, &st)
        }
        AstParseExt.skipBraced(tokens, &st)
        if k == 14 {
            while tokenKind(AstArena.cur(tokens, st)) == 15 limit 16 {
                let _el: u32 = AstArena.bump(tokens, &st)
                if tokenKind(AstArena.cur(tokens, st)) == 14 {
                    while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
                        let _s2: u32 = AstArena.bump(tokens, &st)
                    }
                }
                AstParseExt.skipBraced(tokens, &st)
            }
        }
        kt
    }

    /// Matches a single declaration modifier keyword, returning its bit flag (`0` if none).
    /// Note: `private` uses bit `8`; `local` uses bit `1024` so `local` declarations are never misclassified as `private`!
    /// Skips an optional labeled subscript prefix (`keyPath:`) inside `[...]`.
    pub static fun skipOptionalSubscriptLabel(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
            let _lbl: u32 = AstArena.bump(tokens, &st)
            let _col: u32 = AstArena.bump(tokens, &st)
        }
    }

    pub static fun matchModifierFlag(_ src: Span<u8>, _ cur: u64) -> u32 {
        if tokenKind(cur) == 3 {
            return 1
        }
        if AstArena.tokenIsWord(src, cur, 0x65766974616E, len: 6) {
            return 2
        }
        if AstArena.tokenIsWord(src, cur, 0x65746176697270, len: 7) {
            return 8
        }
        if AstArena.tokenIsWord(src, cur, 0x6C61636F6C, len: 5) {
            return 1024
        }
        if AstArena.tokenIsWord(src, cur, 0x7261656E696C, len: 6) {
            return 16
        }
        if AstArena.tokenIsWord(src, cur, 0x64656B636170, len: 6) {
            return 32
        }
        AstArena.tokenIsWord(src, cur, 0x636E797361, len: 5) ? 0x1000 : 0
    }

    /// Parses `effects(paramName)` at `st[0]`, storing the parameter identifier token index in `outTokIdx[0]`.
    pub static fun parseForwardedEffectParam(
        _ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, outTokIdx: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outTokIdx.count >= 1 } {
        let cur: u64 = AstArena.cur(tokens, st)
        if !AstArena.tokenMatches(src, cur, b"effects") { return false }
        if tokenKind(AstArena.peek(tokens, st, 1)) != 35 { return false }
        if tokenKind(AstArena.peek(tokens, st, 2)) != 25 { return false }
        if tokenKind(AstArena.peek(tokens, st, 3)) != 36 { return false }
        let _ek: u32 = AstArena.bump(tokens, &st)
        let _lp: u32 = AstArena.bump(tokens, &st)
        outTokIdx[0] = AstArena.bump(tokens, &st)
        let _rp: u32 = AstArena.bump(tokens, &st)
        true
    }

    /// Scans a `spec { ... }` block for all `effects(paramName)` forwarding clauses, storing each
    /// parameter identifier token index in `outParamToks` and returning the count (up to `outParamToks.count`).
    pub static fun scanSpecForwardedParams(
        _ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, outParamToks: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if tokenKind(AstArena.cur(tokens, st)) != 33 { return 0 }
        let _o: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        var count: usize = 0
        var tokBox = Span<u32>(stack: 1)
        while depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if k == 33 {
                depth = depth +% 1
                let _x0: u32 = AstArena.bump(tokens, &st)
            } else if k == 34 {
                depth -%= 1
                let _x1: u32 = AstArena.bump(tokens, &st)
            } else if depth == 1 && AstParseExt.parseForwardedEffectParam(src, tokens, &st, &tokBox) {
                if count < outParamToks.count {
                    outParamToks[count] = tokBox[0]
                    count +%= 1
                }
            } else {
                let _x2: u32 = AstArena.bump(tokens, &st)
            }
        }
        count
    }

    /// Skips a `spec { ... }` block, returning `512` if `div`, `256` if `no_alloc`, and `1024` if `effects(param)` appear.
    pub static fun skipSpecAndScanDiv(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            return 0
        }
        let _o: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        var flags: u32 = 0
        var tokBox = Span<u32>(stack: 1)
        while depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if k == 33 {
                depth = depth +% 1
                let _x0: u32 = AstArena.bump(tokens, &st)
            } else if k == 34 {
                depth -%= 1
                let _x1: u32 = AstArena.bump(tokens, &st)
            } else if depth == 1 && AstParseExt.parseForwardedEffectParam(src, tokens, &st, &tokBox) {
                flags |= 1024
            } else {
                if AstArena.tokenIsWord(src, cur, 0x766964, len: 3) { flags |= 512 }
                else if AstArena.tokenIsWord(src, cur, 0x636F6C6C615F6F6E, len: 8) { flags |= 256 }
                let _x2: u32 = AstArena.bump(tokens, &st)
            }
        }
        flags
    }

    private static fun parseSmallDec(_ src: Span<u8>, _ tok: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 255
    } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || len > 4 || off +% len > src.count {
            return 0
        }
        var acc: u32 = 0
        for i in 0..len {
            let b: u8 = src[off +% i]
            if b < '0' || b > '9' {
                return 0
            }
            acc = acc *% 10 +% ((b -% '0') as u32)
        }
        acc <= 255 ? acc : 0
    }

    private static fun skipAttrGenerics(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 45 {
            return
        }
        let _lt: u32 = AstArena.bump(tokens, &st)
        while tokenKind(AstArena.cur(tokens, st)) != 46 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let _ga: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 46 {
            let _gt: u32 = AstArena.bump(tokens, &st)
        }
    }

    private static fun isIgnoredAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        len == 8 && off +% 8 <= src.count && src[off] == '@' && src[off +% 1] == 'i' && src[off +% 2] == 'g' && src[off +% 7] == 'd'
    }

    private static fun isThreadLocalAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        len == 12 && off +% 12 <= src.count && src[off] == '@' && src[off +% 1] == 't' && src[off +% 7] == 'L' && src[off +% 11] == 'l'
    }

    private static fun isDeriveOrFieldAttr(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if len == 7 && off +% 7 <= src.count && src[off] == '@' && src[off +% 1] == 'd' && src[off +% 6] == 'e' {
            return 1
        }
        (len == 6 && off +% 6 <= src.count && src[off] == '@' && src[off +% 1] == 'f' && src[off +% 5] == 'd') ? 2 : 0
    }

    /// Bit 9 (`0x0200`) in `AstKind.structDeclaration`'s `aux` marking a `@seamState` hot-migratable state struct.
    pub static var seamStateFlag: u32 { 0x0200 }

    private static fun attrKind(_ src: Span<u8>, _ tok: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 8
    } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if AstParseExt.isIgnoredAttr(src, off: off, len: len) { return 3 }
        if AstParseExt.isThreadLocalAttr(src, off: off, len: len) { return 4 }
        if AstArena.tokenMatches(src, tok, b"@packed") { return 5 }
        if AstArena.tokenMatches(src, tok, b"@bits") { return 6 }
        if AstArena.tokenMatches(src, tok, b"@seamState") { return 7 }
        if AstArena.tokenMatches(src, tok, b"@migrate") { return 8 }
        AstParseExt.isDeriveOrFieldAttr(src, off: off, len: len)
    }

    private static fun parseMigrateArgList(_ tokens: Span<u64>, st: inout Span<u32>) {
        let _lp: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        var mask: u32 = 0
        while depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 35 { depth +%= 1 }
            else if k == 36 { depth -%= 1 }
            else if depth == 1 && k == 72 { mask |= 2 }
            else if depth == 1 && k == 25 { mask |= (mask & 2) == 0 ? 1 : 4 }
            let _x: u32 = AstArena.bump(tokens, &st)
        }
        if mask != 7 { AstArena.fail(&st) }
    }

    private static fun packedOrBitsArgFlag(_ src: Span<u8>, _ cur: u64, ak: u32) -> u32 {
        if ak == 5 {
            if AstArena.tokenMatches(src, cur, b"be") { return 0x0080 }
            return AstArena.tokenMatches(src, cur, b"le") ? 0x0100 : 0
        }
        if ak == 6 && tokenKind(cur) == 26 {
            let bits: u32 = AstParseExt.parseSmallDec(src, cur)
            return (bits >= 1 && bits <= 64) ? (0x0080 | ((bits & 0x7F) << 8)) : 0
        }
        0
    }

    private static fun attrArgFlag(_ src: Span<u8>, _ cur: u64, ak: u32) -> u32 {
        if ak == 1 {
            if AstArena.tokenMatches(src, cur, b"Codable") { return 0x4000 }
            return AstArena.tokenMatches(src, cur, b"Observable") ? 0x8000 : 0
        }
        if ak == 2 && tokenKind(cur) == 26 {
            let tag: u32 = AstParseExt.parseSmallDec(src, cur)
            // Bit 5 (`32`) marks an invalid `@field(N)` (`N == 0` or `N > 255`) within the 16-bit AST `aux` field.
            return (tag > 0 && tag <= 255) ? (tag << 8) : 32
        }
        AstParseExt.packedOrBitsArgFlag(src, cur, ak: ak)
    }

    private static fun isStrictSingleArgAttr(_ ak: u32) -> bool { ak == 5 || ak == 6 }

    private static fun parseAttrArgList(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, ak: u32) -> u32 {
        let _lp: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        var outFlags: u32 = 0
        var argCount: u32 = 0
        while depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if k == 35 { depth +%= 1 }
            else if k == 36 { depth -%= 1 }
            else if depth == 1 && k != 39 {
                argCount +%= 1
                outFlags |= AstParseExt.attrArgFlag(src, cur, ak: ak)
            }
            let _x: u32 = AstArena.bump(tokens, &st)
        }
        if AstParseExt.isStrictSingleArgAttr(ak) && (argCount != 1 || outFlags == 0) { AstArena.fail(&st) }
        outFlags
    }

    /// Parses `@derive(Codable, Observable)` (`0x4000`/`0x8000`), `@field(N)` (`(N & 0xFF) << 8`), `@ignored` (`64`),
    /// `@threadLocal` (`2048`), `@packed(be|le)` (`0x0080`/`0x0100`), `@bits(1..64)` (`0x0080 | (N << 8)`),
    /// `@seamState` (`0x0200`), and `@migrate` / `@migrate(OldState -> NewState)` (`0`).
    pub static fun parseAttributeFlags(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let ak: u32 = AstParseExt.attrKind(src, AstArena.cur(tokens, st))
        let _at: u32 = AstArena.bump(tokens, &st)
        if ak == 3 { return 64 }
        if ak == 4 { return 2048 }
        if ak == 7 { return AstParseExt.seamStateFlag }
        AstParseExt.skipAttrGenerics(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 35 {
            if AstParseExt.isStrictSingleArgAttr(ak) { AstArena.fail(&st) }
            return 0
        }
        if ak == 8 {
            AstParseExt.parseMigrateArgList(tokens, &st)
            return 0
        }
        AstParseExt.parseAttrArgList(src, tokens, &st, ak: ak)
    }
}

test "AstParseExt skips braced spec blocks and detects div (512) and no_alloc (256) flags" {
    let src: Span<u8> = "{ effects div, no_alloc }"
    var toks = Span<u64>(stack: 6)
    toks[0] = ((33 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((7 as u64) << 32) | 2
    toks[2] = ((25 as u64) << 56) | ((3 as u64) << 32) | 10
    toks[3] = ((25 as u64) << 56) | ((8 as u64) << 32) | 15
    toks[4] = ((34 as u64) << 56) | ((1 as u64) << 32) | 24
    toks[5] = 0
    var st = Span<u32>(stack: 8)
    let flags: u32 = AstParseExt.skipSpecAndScanDiv(src, toks, &st)
    expect(flags == (512 | 256) && st[0] == 5)
}
