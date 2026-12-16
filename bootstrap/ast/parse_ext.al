/// Pure-`al` Type & Extended Expression Parsing Helpers (SH-7 self-hosting stdlib parity).
mod bootstrap.ast.parse_ext

use bootstrap.lexer.token
use bootstrap.ast.arena

/// Helper routines keeping `parse_expr.al` and `parse_mod.al` concise and low-complexity.
pub struct AstParseExt {
    /// Skips balanced `{ ... }` blocks (used for inline closures, `do`/`catch`, `if`/`switch` exprs).
    pub fun skipBraced(_ tokens: Span<u64>, mut st: Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 33 { return }
        let _lb: u32 = AstArena.bump(tokens, mut st)
        var d: u32 = 1
        for d > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 33 { d = d +% 1 } else if k == 34 { d = d -% 1 }
            let _x: u32 = AstArena.bump(tokens, mut st)
        }
    }

    /// Skips balanced `< ... >` generic parameter or argument lists.
    pub fun skipAngleList(_ tokens: Span<u64>, mut st: Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 45 { return }
        let _lt: u32 = AstArena.bump(tokens, mut st)
        var d: usize = 1
        for d > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 45 { d = d +% 1 } else if k == 46 { d = d -% 1 }
            let _g: u32 = AstArena.bump(tokens, mut st)
        }
    }

    /// Skips balanced `( ... )` or `[ ... ]` delimiter pairs.
    pub fun skipDelimPair(_ tokens: Span<u64>, mut st: Span<u32>, openKind: u8, closeKind: u8) {
        if tokenKind(AstArena.cur(tokens, st)) != openKind { return }
        let _o: u32 = AstArena.bump(tokens, mut st)
        var d: usize = 1
        for d > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == openKind { d = d +% 1 } else if k == closeKind { d = d -% 1 }
            let _s: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun isGenericArgToken(_ k: u8) -> bool {
        k == 25 || k == 39 || k == 26 || k == 37 || k == 38 || k == 41
    }

    /// Disambiguates `Foo<T>(...)` / `Array<u8>.empty()` from `a < b` without whitespace sensitivity.
    pub fun looksLikeGenericArgs(_ tokens: Span<u64>, _ st: Span<u32>) -> bool {
        var off: usize = 1
        var depth: usize = 1
        for off < 24 limit 24 {
            let k: u8 = tokenKind(AstArena.peek(tokens, st, off))
            if k == 45 { depth = depth +% 1 }
            else if k == 46 {
                depth = depth -% 1
                if depth == 0 {
                    let nk: u8 = tokenKind(AstArena.peek(tokens, st, off +% 1))
                    return nk == 35 || nk == 42 || nk == 33
                }
            } else if !AstParseExt.isGenericArgToken(k) { return false }
            off = off +% 1
        }
        false
    }

    /// Returns `true` if `tok` is the keyword `subscript` or `operator`.
    pub fun isSkippedMemberWord(_ src: Span<u8>, _ tok: u64) -> bool {
        if AstArena.tokenIsWord(src, tok, 0x726F74617265706F, len: 8) { return true }
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        len == 9 && off +% 9 <= src.count && src[off] == 115 && src[off +% 8] == 116
    }

    /// Skips a single `type Alias = Target` associated type declaration inside a struct/protocol.
    pub fun skipTypeAliasLine(_ tokens: Span<u64>, mut st: Span<u32>) {
        for tokenKind(AstArena.cur(tokens, st)) != 0 && !tokenNewline(AstArena.peek(tokens, st, 1)) limit 16 {
            let _s: u32 = AstArena.bump(tokens, mut st)
        }
        let _last: u32 = AstArena.bump(tokens, mut st)
    }

    /// Skips a `do { ... } catch err { ... }` expression cleanly.
    pub fun skipDoCatchExpr(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        let dt: u32 = AstArena.bump(tokens, mut st)
        AstParseExt.skipBraced(tokens, mut st)
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let _c: u32 = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 25 { let _ev: u32 = AstArena.bump(tokens, mut st) }
            AstParseExt.skipBraced(tokens, mut st)
        }
        dt
    }

    /// Skips an inline `if cond { ... } else { ... }` or `switch x { ... }` expression.
    pub fun skipControlExpr(_ tokens: Span<u64>, mut st: Span<u32>, _ k: u8) -> u32 {
        let kt: u32 = AstArena.bump(tokens, mut st)
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let _s: u32 = AstArena.bump(tokens, mut st)
        }
        AstParseExt.skipBraced(tokens, mut st)
        if k == 14 {
            for tokenKind(AstArena.cur(tokens, st)) == 15 limit 16 {
                let _el: u32 = AstArena.bump(tokens, mut st)
                if tokenKind(AstArena.cur(tokens, st)) == 14 {
                    for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
                        let _s2: u32 = AstArena.bump(tokens, mut st)
                    }
                }
                AstParseExt.skipBraced(tokens, mut st)
            }
        }
        kt
    }

    /// Matches a single declaration modifier keyword, returning its bit flag (`0` if none).
    /// Note: `private` uses bit `8`; `local` uses bit `1024` so `local` declarations are never misclassified as `private`!
    pub fun matchModifierFlag(_ src: Span<u8>, _ cur: u64) -> u32 {
        if tokenKind(cur) == 3 { return 1 }
        if AstArena.tokenIsWord(src, cur, 0x65766974616E, len: 6) { return 2 }
        if AstArena.tokenIsWord(src, cur, 0x65746176697270, len: 7) { return 8 }
        if AstArena.tokenIsWord(src, cur, 0x6C61636F6C, len: 5) { return 1024 }
        if AstArena.tokenIsWord(src, cur, 0x7261656E696C, len: 6) { return 16 }
        if AstArena.tokenIsWord(src, cur, 0x64656B636170, len: 6) { return 32 }
        if AstArena.tokenIsWord(src, cur, 0x636E797361, len: 5) { return 64 }
        let len: usize = tokenLength(cur)
        let off: usize = tokenOffset(cur)
        if len == 10 && off +% 10 <= src.count && src[off] == 111 && src[off +% 9] == 101 { return 128 }
        0
    }

    /// Skips a `spec { ... }` block, returning `128` if `div` and `256` if `no_alloc` appear inside `effects`.
    pub fun skipSpecAndScanDiv(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) != 33 { return 0 }
        let _o: u32 = AstArena.bump(tokens, mut st)
        var depth: u32 = 1
        var flags: u32 = 0
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if k == 33 { depth = depth +% 1 } else if k == 34 { depth = depth -% 1 }
            else if AstArena.tokenIsWord(src, cur, 0x766964, len: 3) { flags = flags | 128 }
            else if AstArena.tokenIsWord(src, cur, 0x636F6C6C615F6F6E, len: 8) { flags = flags | 256 }
            let _x: u32 = AstArena.bump(tokens, mut st)
        }
        flags
    }
}
