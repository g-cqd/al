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
        src[off] == 95 || LintChecks.startsWith3(src, at: off, length: length, 111, 112, 95)
    }

    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`),
    /// exempting `_`-prefixed discards and `op_*` operator hooks (`@export(...)` and `native fun` are exempted by `hasSnakeCaseDecl`).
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

    private static fun hasExportAttrBefore(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 10 ? (funPos -% 10) : 0
        var i: usize = funPos
        for _step in 0..10 {
            if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if tk == 32 && LintChecks.tokEqBytes(src, tokens[i], b"@export") {
                return true
            }
        }
        false
    }

    private static fun isExternHeaderAt(_ src: Span<u8>, _ tokens: Span<u64>, at pos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        pos >= 2 && tokenKind(tokens[pos -% 1]) == 29 && isWord(src, tokens[pos -% 2], expected: 0x6e7265747865, expectedLength: 6)
    }

    private static fun isExternCFun(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if LintChecks.isExternHeaderAt(src, tokens, at: funPos) { return true }
        if funPos >= 1 && tokenKind(tokens[funPos -% 1]) == 3 && LintChecks.isExternHeaderAt(src, tokens, at: funPos -% 1) { return true }
        var depth: u32 = 0
        var i: usize = funPos
        for _step in 0..256 {
            if i == 0 { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 34 { depth +%= 1 }
            else if tk == 33 {
                if depth == 0 { return LintChecks.isExternHeaderAt(src, tokens, at: i) }
                depth -%= 1
            }
        }
        false
    }

    /// Checks whether a declaration keyword at `index` (`fun`/`let`/`var`/`case`) introduces a `snake_case` name.
    /// Exempts `native fun`, `extern "C"`, and `@export("C")` / `@export("sym")` function declarations.
    pub static fun hasSnakeCaseDecl(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && index < tokens.count
    } {
        let kind: u8 = tokenKind(tokens[index])
        if (kind != 4 && kind != 8 && kind != 11 && kind != 12) || index + 1 >= tokens.count { return false }
        if kind == 4 && index > 0 && isWord(src, tokens[index - 1], expected: 0x65766974616e, expectedLength: 6) { return false }
        if kind == 4 && (LintChecks.hasExportAttrBefore(src, tokens, funPos: index) || LintChecks.isExternCFun(src, tokens, funPos: index)) { return false }
        LintChecks.isSnakeCaseIdentifier(src, tokens[index + 1])
    }

    private static fun tokensEqual(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(a)
        if tokenKind(a) != tokenKind(b) || len != tokenLength(b) || len == 0 { return false }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa > src.count || ob > src.count || len > src.count - oa || len > src.count - ob { return false }
        for k in 0..len { if src[oa + k] != src[ob + k] { return false } }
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
        while j < tokens.count limit 256 {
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

    private static fun isAllowedMacroDerive(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        isWord(src, tok, expected: 0x656c6261646f43, expectedLength: 7) || LintChecks.tokEqBytes(src, tok, b"Observable")
    }

    private static fun isDeriveAttrHead(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        index + 3 < tokens.count && tokenKind(tokens[index]) == 32 && tokenKind(tokens[index + 1]) == 35 && LintChecks.tokEqBytes(src, tokens[index], b"@derive")
    }

    /// Detects legacy `@derive(...)` naming protocol traits (`Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`).
    /// Only true layout/wire-format/AST macros (`Codable`, `Observable`) are permitted in `@derive(...)` (lint bit `128`).
    pub static fun hasRedundantProtocolDerive(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        if !LintChecks.isDeriveAttrHead(src, tokens, at: index) { return false }
        var j: usize = index + 2
        while j < tokens.count && tokenKind(tokens[j]) != 36 invariant j >= index + 2 && j <= tokens.count limit 32 {
            if tokenKind(tokens[j]) == 25 && !LintChecks.isAllowedMacroDerive(src, tokens[j]) { return true }
            j += 1
        }
        false
    }

    private static fun tokEqBytes(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len != pat.count || off > src.count || len > src.count -% off { return false }
        for i in 0..pat.count { if src[off +% i] != pat[i] { return false } }
        true
    }

    private static fun isInlineAlwaysAt(_ src: Span<u8>, _ tokens: Span<u64>, at idx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        idx +% 3 < tokens.count && tokenKind(tokens[idx]) == 32
            && LintChecks.tokEqBytes(src, tokens[idx], b"@inline")
            && tokenKind(tokens[idx +% 1]) == 35
            && LintChecks.tokEqBytes(src, tokens[idx +% 2], b"always")
            && tokenKind(tokens[idx +% 3]) == 36
    }

    private static fun isPrivateOrInlineAlwaysFun(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 8 ? (funPos -% 8) : 0
        var i: usize = funPos
        for _step in 0..8 {
            if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if tk == 25 && LintChecks.tokEqBytes(src, tokens[i], b"private") {
                return true
            }
            if LintChecks.isInlineAlwaysAt(src, tokens, at: i) {
                return true
            }
        }
        false
    }

    /// Returns `true` when `spec { ... }` at `bracePos` declares `constant_time`.
    pub static fun specHasConstantTime(_ src: Span<u8>, _ tokens: Span<u64>, bracePos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if bracePos >= tokens.count || tokenKind(tokens[bracePos]) != 33 { return false }
        var depth: u32 = 1
        var j: usize = bracePos +% 1
        while j < tokens.count && depth > 0 limit 256 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if tk == 25 && LintChecks.tokEqBytes(src, tokens[j], b"constant_time") { return true }
            j +%= 1
        }
        false
    }

    /// `W0206` (`redundant_inline_dit`, lint bit `256`): flags `private` or `@inline(always)` functions
    /// declaring `effects ... constant_time` (nested DIT barriers cause 4.76x–24.7x pipeline-flush regressions).
    pub static fun hasRedundantInlineDit(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize, specPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if specPos +% 1 >= tokens.count || !LintChecks.tokEqBytes(src, tokens[specPos], b"spec") { return false }
        LintChecks.isPrivateOrInlineAlwaysFun(src, tokens, funPos: funPos) && LintChecks.specHasConstantTime(src, tokens, bracePos: specPos +% 1)
    }

    private static fun isInsecurePrngIdent(_ src: Span<u8>, _ tok: u64, allowSplitMix: bool) -> bool spec { effects no_alloc, no_recursion } {
        LintChecks.tokEqBytes(src, tok, b"FastRandom") || (!allowSplitMix && (LintChecks.tokEqBytes(src, tok, b"SplitMix64") || LintChecks.tokEqBytes(src, tok, b"nextRandom")))
    }
    private static fun hasCryptoSubstr(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len < pat.count || off > src.count || len > src.count -% off { return false }
        for s in 0..(len -% pat.count +% 1) {
            var ok = true
            for k in 0..pat.count { let c: u8 = src[off +% s +% k]
                if ((c >= 65 && c <= 90) ? (c +% 32) : c) != pat[k] { ok = false
                    break } }
            if ok { return true }
        }
        false
    }
    private static fun isCryptoFunName(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        LintChecks.hasCryptoSubstr(src, tok, b"crypto") || LintChecks.hasCryptoSubstr(src, tok, b"keygen") || LintChecks.hasCryptoSubstr(src, tok, b"nonce") || LintChecks.hasCryptoSubstr(src, tok, b"token") || LintChecks.hasCryptoSubstr(src, tok, b"sign")
    }
    private static fun isCryptoFunAt(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize) -> bool spec { effects no_alloc, no_recursion } {
        if i +% 2 >= tokens.count || tokenKind(tokens[i]) != 4 || tokenKind(tokens[i +% 1]) != 25 || !LintChecks.isCryptoFunName(src, tokens[i +% 1]) { return false }
        var j: usize = i +% 2
        while j < tokens.count && tokenKind(tokens[j]) != 33 && tokenKind(tokens[j]) != 4 limit 64 { j +%= 1 }
        j < tokens.count && tokenKind(tokens[j]) == 33 && LintChecks.hasInsecurePrngInBody(src, tokens, at: j, allowSplitMix: true)
    }
    private static fun hasCryptoFunUsingFastRandom(_ src: Span<u8>, _ tokens: Span<u64>) -> bool spec { effects no_alloc, no_recursion } {
        var depth: u32 = 0
        for i in 0..tokens.count {
            let tk: u8 = tokenKind(tokens[i])
            if depth == 0 && LintChecks.isTopTestOrSuite(src, tokens, at: i) { return false }
            if tk == 33 { depth +%= 1 } else if tk == 34 && depth > 0 { depth -%= 1 } else if LintChecks.isCryptoFunAt(src, tokens, at: i) { return true }
        }
        false
    }
    private static fun stdObfBit(_ src: Span<u8>, _ tok: u64, seg: u32) -> u32 spec { effects no_alloc, no_recursion } {
        seg == 0 ? (LintChecks.tokEqBytes(src, tok, b"al") ? 1 : 0) : (seg == 1 ? (LintChecks.tokEqBytes(src, tok, b"std") ? 2 : 0) : (seg == 2 ? (LintChecks.tokEqBytes(src, tok, b"crypto") ? 4 : 0) : ((seg == 3 && LintChecks.tokEqBytes(src, tok, b"obfuscation")) ? 8 : 0)))
    }
    /// Classifies a module header for `W0214` (`insecure_prng_in_crypto_context`, BSOTA-44B F-08 & BSOTA-48A F-05).
    pub static fun cryptoModuleKind(_ src: Span<u8>, _ tokens: Span<u64>) -> u32 spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < tokens.count limit 64 {
            if tokenKind(tokens[i]) == 1 {
                var p: usize = i +% 1
                var hasCrypto = false
                var segs: u32 = 0
                var stdObfMask: u32 = 0
                while p < tokens.count limit 16 {
                    let tk: u8 = tokenKind(tokens[p])
                    if tk == 25 {
                        if LintChecks.hasCryptoSubstr(src, tokens[p], b"crypto") { hasCrypto = true }
                        stdObfMask |= LintChecks.stdObfBit(src, tokens[p], seg: segs)
                        segs +%= 1
                    } else if tk != 42 { break }
                    p +%= 1
                }
                if hasCrypto { return (segs == 4 && stdObfMask == 15) ? 2 : 1 }
                return LintChecks.hasCryptoFunUsingFastRandom(src, tokens) ? 2 : 0
            }
            i +%= 1
        }
        0
    }

    private static fun hasInsecurePrngInHeader(_ src: Span<u8>, _ tokens: Span<u64>, bodyPos: usize, allowSplitMix: bool) -> bool spec { effects no_alloc, no_recursion } {
        var h: usize = bodyPos
        var specDepth: u32 = 0
        while h > 0 limit 96 {
            h -%= 1
            let htk: u8 = tokenKind(tokens[h])
            if htk == 34 { specDepth +%= 1 }
            else if htk == 33 {
                if specDepth == 0 { break }
                specDepth -%= 1
            } else if htk == 4 && specDepth == 0 { break }
            else if htk == 25 && specDepth == 0 && LintChecks.isInsecurePrngIdent(src, tokens[h], allowSplitMix: allowSplitMix) { return true }
        }
        false
    }
    /// `W0214` (`insecure_prng_in_crypto_context`, lint bit `8192`, BSOTA-44B F-08): flags `FastRandom`
    /// (and `SplitMix64` when `!allowSplitMix`) in function header parameters OR body inside crypto/CT contexts!
    pub static fun hasInsecurePrngInBody(_ src: Span<u8>, _ tokens: Span<u64>, at bodyPos: usize, allowSplitMix: bool) -> bool spec { effects no_alloc, no_recursion } {
        if bodyPos >= tokens.count || tokenKind(tokens[bodyPos]) != 33 { return false }
        if LintChecks.hasInsecurePrngInHeader(src, tokens, bodyPos: bodyPos, allowSplitMix: allowSplitMix) { return true }
        var depth: u32 = 1
        var j: usize = bodyPos +% 1
        while j < tokens.count && depth > 0 limit 2048 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if tk == 25 && LintChecks.isInsecurePrngIdent(src, tokens[j], allowSplitMix: allowSplitMix) { return true }
            j +%= 1
        }
        false
    }

    /// Returns `true` when the module header declares `compiler.*` or `al.compiler.*` (excluding `compiler.tests.*`).
    pub static fun isCompilerSeedModule(_ src: Span<u8>, _ tokens: Span<u64>) -> bool spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < tokens.count limit 64 {
            if tokenKind(tokens[i]) == 1 && i +% 1 < tokens.count {
                var p: usize = i +% 1
                if LintChecks.tokEqBytes(src, tokens[p], b"al") && p +% 2 < tokens.count { p +%= 2 }
                if !LintChecks.tokEqBytes(src, tokens[p], b"compiler") { return false }
                return !(p +% 2 < tokens.count && LintChecks.tokEqBytes(src, tokens[p +% 2], b"tests"))
            }
            i +%= 1
        }
        false
    }
    /// Returns `true` if `tokens[index]` begins a top-level `test` or `suite` block.
    pub static fun isTopTestOrSuite(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        index < tokens.count && tokenKind(tokens[index]) == 25 && (LintChecks.tokEqBytes(src, tokens[index], b"test") || LintChecks.tokEqBytes(src, tokens[index], b"suite"))
    }
    private static fun hasSpanArrayLiteralAt(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        if index +% 5 >= tokens.count || tokenKind(tokens[index]) != 25 || !LintChecks.tokEqBytes(src, tokens[index], b"Span") || tokenKind(tokens[index +% 1]) != 45 { return false }
        var depth: u32 = 1
        var j: usize = index +% 2
        while j < tokens.count && depth > 0 limit 32 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 45 { depth +%= 1 } else if tk == 46 { depth -%= 1 }
            j +%= 1
        }
        depth == 0 && j +% 1 < tokens.count && tokenKind(tokens[j]) == 47 && tokenKind(tokens[j +% 1]) == 37
    }
    /// `W0211` (`inline_budget_explosion`, lint bit `1024`): returns `true` iff `funPos` is preceded by `@inline(always)` WITHOUT `, force`.
    pub static fun hasUnforcedInlineAlways(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 12 ? (funPos -% 12) : 0
        var i: usize = funPos
        for _step in 0..12 {
            if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if LintChecks.isInlineAlwaysAt(src, tokens, at: i) { return true }
        }
        false
    }
    /// `W0207` (`compiler_seed_unsafe_construct`, lint bit `512`): flags `pub static let` and `Span<T> = [...]` literals inside `compiler/`.
    pub static fun hasCompilerSeedUnsafeAt(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        if index +% 2 < tokens.count && tokenKind(tokens[index]) == 3 && LintChecks.tokEqBytes(src, tokens[index +% 1], b"static") && tokenKind(tokens[index +% 2]) == 11 { return true }
        LintChecks.hasSpanArrayLiteralAt(src, tokens, at: index)
    }
}

test "LintChecks flags snake_case, W0206 DIT, W0207 seed-unsafe, and W0211 unforced @inline(always)" {
    let src: Span<u8> = "bad_name _ok al_abi op_add goodName"
    let tBad: u64 = ((25 as u64) << 56) | ((8 as u64) << 32) | 0
    let tDisc: u64 = ((25 as u64) << 56) | ((3 as u64) << 32) | 9
    let tAbi: u64 = ((25 as u64) << 56) | ((6 as u64) << 32) | 13
    let tOp: u64 = ((25 as u64) << 56) | ((6 as u64) << 32) | 20
    let tGood: u64 = ((25 as u64) << 56) | ((8 as u64) << 32) | 27
    expect(LintChecks.isSnakeCaseIdentifier(src, tBad) && !LintChecks.isSnakeCaseIdentifier(src, tDisc) && LintChecks.isSnakeCaseIdentifier(src, tAbi) && !LintChecks.isSnakeCaseIdentifier(src, tOp) && !LintChecks.isSnakeCaseIdentifier(src, tGood))

    // W0207: pub static let in compiler.demo flagged; test module exempt
    let cSrc: Span<u8> = "mod compiler.demo pub static let x"
    var cToks = Span<u64>(stack: 8)
    cToks[0] = ((1 as u64) << 56) | ((3 as u64) << 32) | 0
    cToks[1] = ((25 as u64) << 56) | ((8 as u64) << 32) | 4
    cToks[2] = ((42 as u64) << 56) | ((1 as u64) << 32) | 12
    cToks[3] = ((25 as u64) << 56) | ((4 as u64) << 32) | 13
    cToks[4] = ((3 as u64) << 56) | ((3 as u64) << 32) | 18
    cToks[5] = ((25 as u64) << 56) | ((6 as u64) << 32) | 22
    cToks[6] = ((11 as u64) << 56) | ((3 as u64) << 32) | 29
    cToks[7] = ((25 as u64) << 56) | ((1 as u64) << 32) | 33
    expect(LintChecks.isCompilerSeedModule(cSrc, cToks) && LintChecks.hasCompilerSeedUnsafeAt(cSrc, cToks, at: 4) && !LintChecks.hasCompilerSeedUnsafeAt(cSrc, cToks, at: 0))
    let ctSrc: Span<u8> = "private fun f() spec { effects constant_time } {}"
    var ctToks = Span<u64>(stack: 12)
    ctToks[0] = ((25 as u64) << 56) | ((7 as u64) << 32) | 0
    ctToks[1] = ((4 as u64) << 56) | ((3 as u64) << 32) | 8
    ctToks[2] = ((25 as u64) << 56) | ((1 as u64) << 32) | 12
    ctToks[3] = ((35 as u64) << 56) | ((1 as u64) << 32) | 13
    ctToks[4] = ((36 as u64) << 56) | ((1 as u64) << 32) | 14
    ctToks[5] = ((25 as u64) << 56) | ((4 as u64) << 32) | 16
    ctToks[6] = ((33 as u64) << 56) | ((1 as u64) << 32) | 21
    ctToks[7] = ((25 as u64) << 56) | ((7 as u64) << 32) | 23
    ctToks[8] = ((25 as u64) << 56) | ((13 as u64) << 32) | 31
    ctToks[9] = ((34 as u64) << 56) | ((1 as u64) << 32) | 45
    ctToks[10] = ((33 as u64) << 56) | ((1 as u64) << 32) | 47
    ctToks[11] = ((34 as u64) << 56) | ((1 as u64) << 32) | 48
    expect(LintChecks.hasRedundantInlineDit(ctSrc, ctToks, funPos: 1, specPos: 5))
    ctToks[0] = ((3 as u64) << 56) | ((3 as u64) << 32) | 0
    expect(!LintChecks.hasRedundantInlineDit(ctSrc, ctToks, funPos: 1, specPos: 5))
    let inlSrc: Span<u8> = "@inline(always) fun f() {} @inline(always, force) fun g() {}"
    var inlToks = Span<u64>(stack: 12)
    inlToks[0] = ((32 as u64) << 56) | ((7 as u64) << 32) | 0
    inlToks[1] = ((35 as u64) << 56) | ((1 as u64) << 32) | 7
    inlToks[2] = ((25 as u64) << 56) | ((6 as u64) << 32) | 8
    inlToks[3] = ((36 as u64) << 56) | ((1 as u64) << 32) | 14
    inlToks[4] = ((4 as u64) << 56) | ((3 as u64) << 32) | 16
    inlToks[5] = ((32 as u64) << 56) | ((7 as u64) << 32) | 27
    inlToks[6] = ((35 as u64) << 56) | ((1 as u64) << 32) | 34
    inlToks[7] = ((25 as u64) << 56) | ((6 as u64) << 32) | 35
    inlToks[8] = ((39 as u64) << 56) | ((1 as u64) << 32) | 41
    inlToks[9] = ((25 as u64) << 56) | ((5 as u64) << 32) | 43
    inlToks[10] = ((36 as u64) << 56) | ((1 as u64) << 32) | 48
    inlToks[11] = ((4 as u64) << 56) | ((3 as u64) << 32) | 50
    expect(LintChecks.hasUnforcedInlineAlways(inlSrc, inlToks, funPos: 4) && !LintChecks.hasUnforcedInlineAlways(inlSrc, inlToks, funPos: 11))
}
