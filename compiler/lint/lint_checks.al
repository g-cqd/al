/// Formally verified Stage-1 lint checks for redundant casts and `snake_case` naming (`proven`).
///
/// Extracted from `SelfHostLinter` (`al.compiler.lint`) to keep core complexity/file-length
/// auditing concise and cleanly separated from lexical naming and cast-pattern scanning.
proven mod compiler.lint.lint_checks

use compiler.parser.cursor

/// Pure lexical checks for `snake_case` declaration names and redundant `let/var x: T = expr as T` casts.
pub struct LintChecks {
    private static fun startsWith3(_ src: Span<u8>, at off: usize, length: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && off <= src.count && length <= src.count - off
    } {
        length >= 3 && src[off] == b0 && src[off + 1] == b1 && src[off + 2] == b2
    }

    private static fun isExemptPrefix(_ src: Span<u8>, at off: usize, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && off < src.count && length >= 1 && length <= src.count - off
    } {
        if src[off] == 95 {
            return true
        }
        if LintChecks.startsWith3(src, at: off, length: length, 97, 108, 95) {
            return true
        }
        if LintChecks.startsWith3(src, at: off, length: length, 111, 112, 95) {
            return true
        }
        length >= 4 && LintChecks.startsWith3(src, at: off, length: length, 97, 108, 49) && src[off + 3] == 95
    }

    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`),
    /// exempting `_`-prefixed discards, `al_*`/`al1_*` C-ABI exports, and `op_*` operator hooks.
    pub static fun isSnakeCaseIdentifier(_ src: Span<u8>, _ token: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        if tokenKind(token) != 25 {
            return false
        }
        let off: usize = tokenOffset(token)
        let length: usize = tokenLength(token)
        if length < 2 || off > src.count || length > src.count - off {
            return false
        }
        if LintChecks.isExemptPrefix(src, at: off, length: length) {
            return false
        }
        for index in 1..length {
            if src[off + index] == 95 {
                return true
            }
        }
        false
    }

    /// Checks whether a declaration keyword at `index` (`fun`/`let`/`var`/`case`) introduces a `snake_case` name.
    pub static fun hasSnakeCaseDecl(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && index < tokens.count
    } {
        let kind: u8 = tokenKind(tokens[index])
        if kind != 4 && kind != 8 && kind != 11 && kind != 12 {
            return false
        }
        if index + 1 >= tokens.count {
            return false
        }
        if kind == 4 && index > 0 && isWord(src, tokens[index - 1], expected: 0x65766974616e, expectedLength: 6) {
            return false
        }
        LintChecks.isSnakeCaseIdentifier(src, tokens[index + 1])
    }

    private static fun tokensEqual(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        let len: usize = tokenLength(a)
        if tokenKind(a) != tokenKind(b) || len != tokenLength(b) || len == 0 {
            return false
        }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa > src.count || ob > src.count || len > src.count - oa || len > src.count - ob {
            return false
        }
        for k in 0..len {
            if src[oa + k] != src[ob + k] {
                return false
            }
        }
        true
    }

    private static fun isTopCastBarrier(_ k: u8) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        (k >= 44 && k <= 69) || k == 78 || (k >= 79 && k <= 84) || k == 90 || k == 91
    }

    private static fun isStmtEnd(_ tokens: Span<u64>, at j: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if j >= tokens.count {
            return true
        }
        let k: u8 = tokenKind(tokens[j])
        k == 0 || k == 34 || k == 40 || tokenNewline(tokens[j])
    }

    private static fun matchTrailingCast(_ src: Span<u8>, _ tokens: Span<u64>, tStart: usize, tLen: usize, asIdx: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if asIdx + tLen >= tokens.count || !LintChecks.isStmtEnd(tokens, at: asIdx + tLen + 1) {
            return false
        }
        for k in 0..tLen {
            if !LintChecks.tokensEqual(src, tokens[tStart + k], tokens[asIdx + 1 + k]) {
                return false
            }
        }
        true
    }

    private static fun nextCastDepth(_ depth: usize, _ tk: u8) -> usize
    spec {
        effects no_alloc, no_recursion
    } {
        if tk == 35 || tk == 37 || tk == 33 {
            return depth +% 1
        }
        if (tk == 36 || tk == 38 || tk == 34) && depth > 0 {
            return depth -% 1
        }
        depth
    }

    private static fun scanTrailingCast(_ src: Span<u8>, _ tokens: Span<u64>, tStart: usize, tLen: usize, rhsStart: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        var depth: usize = 0
        var j: usize = rhsStart
        for j < tokens.count limit 256 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 0 {
                break
            }
            if depth == 0 && j > rhsStart && LintChecks.isStmtEnd(tokens, at: j) {
                break
            }
            let nd: usize = LintChecks.nextCastDepth(depth, tk)
            if nd != depth {
                depth = nd
            }
            else if depth == 0 && tk == 21 {
                return LintChecks.matchTrailingCast(src, tokens, tStart: tStart, tLen: tLen, asIdx: j)
            }
            else if depth == 0 && j > rhsStart && LintChecks.isTopCastBarrier(tk) {
                return false
            }
            j +%= 1
        }
        false
    }

    private static fun lhsTypeSpanLen(_ tokens: Span<u64>, tStart: usize) -> usize
    spec {
        effects no_alloc, no_recursion
    } {
        let k0: u8 = tokenKind(tokens[tStart])
        (k0 == 54 && tokenKind(tokens[tStart + 1]) == 25) ? 2 : (k0 == 25 ? 1 : 0)
    }

    /// Detects redundant `let/var x: T = expr as T` where `as T` is the top-level initializer cast matching `: T`.
    pub static fun hasRedundantTypeCast(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        let kw: u8 = tokenKind(tokens[index])
        if (kw != 11 && kw != 12) || index + 5 >= tokens.count {
            return false
        }
        if tokenKind(tokens[index + 1]) != 25 || tokenKind(tokens[index + 2]) != 41 {
            return false
        }
        let tStart: usize = index + 3
        let tLen: usize = LintChecks.lhsTypeSpanLen(tokens, tStart: tStart)
        if tLen == 0 || tStart + tLen + 1 >= tokens.count || tokenKind(tokens[tStart + tLen]) != 47 {
            return false
        }
        LintChecks.scanTrailingCast(src, tokens, tStart: tStart, tLen: tLen, rhsStart: tStart + tLen + 1)
    }

    private static fun isAllowedMacroDerive(_ src: Span<u8>, _ tok: u64) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if isWord(src, tok, expected: 0x656c6261646f43, expectedLength: 7) {
            return true
        }
        let off: usize = tokenOffset(tok)
        if tokenLength(tok) != 10 || off > src.count || 10 > src.count - off {
            return false
        }
        let obs: Span<u8> = b"Observable"
        for i in 0..10 {
            if src[off + i] != obs[i] {
                return false
            }
        }
        true
    }

    private static fun isDeriveAttrHead(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if index + 3 >= tokens.count || tokenKind(tokens[index]) != 32 || tokenKind(tokens[index + 1]) != 35 {
            return false
        }
        let tok: u64 = tokens[index]
        let off: usize = tokenOffset(tok)
        if tokenLength(tok) != 7 || off > src.count || 7 > src.count - off {
            return false
        }
        let pat: Span<u8> = b"@derive"
        for i in 0..7 {
            if src[off + i] != pat[i] {
                return false
            }
        }
        true
    }

    /// Detects legacy `@derive(...)` naming protocol traits (`Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`).
    /// Only true layout/wire-format/AST macros (`Codable`, `Observable`) are permitted in `@derive(...)` (lint bit `128`).
    pub static fun hasRedundantProtocolDerive(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if !LintChecks.isDeriveAttrHead(src, tokens, at: index) {
            return false
        }
        var j: usize = index + 2
        for j < tokens.count && tokenKind(tokens[j]) != 36 invariant j >= index + 2 && j <= tokens.count limit 32 {
            if tokenKind(tokens[j]) == 25 && !LintChecks.isAllowedMacroDerive(src, tokens[j]) {
                return true
            }
            j += 1
        }
        false
    }
}

test "LintChecks flags snake_case identifiers while exempting discards and ABI hooks" {
    let src: Span<u8> = "bad_name _ok al_abi op_add goodName"
    let tBad: u64 = ((25 as u64) << 56) | ((8 as u64) << 32) | 0
    let tDisc: u64 = ((25 as u64) << 56) | ((3 as u64) << 32) | 9
    let tAbi: u64 = ((25 as u64) << 56) | ((6 as u64) << 32) | 13
    let tOp: u64 = ((25 as u64) << 56) | ((6 as u64) << 32) | 20
    let tGood: u64 = ((25 as u64) << 56) | ((8 as u64) << 32) | 27
    expect(LintChecks.isSnakeCaseIdentifier(src, tBad))
    expect(!LintChecks.isSnakeCaseIdentifier(src, tDisc))
    expect(!LintChecks.isSnakeCaseIdentifier(src, tAbi))
    expect(!LintChecks.isSnakeCaseIdentifier(src, tOp))
    expect(!LintChecks.isSnakeCaseIdentifier(src, tGood))
}
