/// Formally verified Stage-1 lint checks: naming, redundant casts, CT/seed/PRNG rules, & W0215..W0221 correctness lints (`proven`).
proven mod compiler.lint.lint_checks

use compiler.lint.diag_codes
use compiler.parser.cursor

/// Pure lexical checks for naming, redundant casts, CT/PRNG safety, and `W0215..W0221` correctness lints.
pub struct LintChecks {
    private static fun startsWith3(_ src: Span<u8>, at off: usize, length: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && off <= src.count && length <= src.count - off } {
        length >= 3 && src[off] == b0 && src[off + 1] == b1 && src[off + 2] == b2
    }
    private static fun isExemptPrefix(_ src: Span<u8>, at off: usize, length: usize) -> bool spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && off < src.count && length >= 1 && length <= src.count - off } {
        src[off] == 95 || LintChecks.startsWith3(src, at: off, length: length, 111, 112, 95)
    }
    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`), exempting `_`-prefixed discards and `op_*`.
    pub static fun isSnakeCaseIdentifier(_ src: Span<u8>, _ token: u64) -> bool spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        if tokenKind(token) != 25 { return false }
        let off: usize = tokenOffset(token)
        let length: usize = tokenLength(token)
        if length < 2 || off > src.count || length > src.count - off || LintChecks.isExemptPrefix(src, at: off, length: length) { return false }
        for index in 1..length { if src[off + index] == 95 { return true } }
        false
    }
    private static fun hasAttrBefore(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize, _ attr: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 10 ? (funPos -% 10) : 0
        var i: usize = funPos
        for _step in 0..10 { if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if tk == 32 && LintChecks.tokEqBytes(src, tokens[i], attr) { return true } }
        false
    }
    private static fun isExternHeaderAt(_ src: Span<u8>, _ tokens: Span<u64>, at pos: usize) -> bool spec { effects no_alloc, no_recursion } { pos >= 2 && tokenKind(tokens[pos -% 1]) == 29 && isWord(src, tokens[pos -% 2], expected: 0x6e7265747865, expectedLength: 6) }
    private static fun isExternCFun(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        if LintChecks.isExternHeaderAt(src, tokens, at: funPos) || (funPos >= 1 && tokenKind(tokens[funPos -% 1]) == 3 && LintChecks.isExternHeaderAt(src, tokens, at: funPos -% 1)) { return true }
        var depth: u32 = 0
        var i: usize = funPos
        for _step in 0..256 { if i == 0 { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 34 { depth +%= 1 }
            else if tk == 33 { if depth == 0 { return LintChecks.isExternHeaderAt(src, tokens, at: i) }
                depth -%= 1 } }
        false
    }
    /// Checks whether a declaration keyword at `index` (`fun`/`let`/`var`/`case`) introduces a `snake_case` name.
    pub static fun hasSnakeCaseDecl(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && index < tokens.count } {
        let kind: u8 = tokenKind(tokens[index])
        if (kind != 4 && kind != 8 && kind != 11 && kind != 12) || index + 1 >= tokens.count { return false }
        if kind == 4 && index > 0 && isWord(src, tokens[index - 1], expected: 0x65766974616e, expectedLength: 6) { return false }
        if kind == 4 && (LintChecks.hasAttrBefore(src, tokens, funPos: index, b"@export") || LintChecks.isExternCFun(src, tokens, funPos: index)) { return false }
        LintChecks.isSnakeCaseIdentifier(src, tokens[index + 1])
    }
    private static fun tokensEqual(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(a)
        if tokenKind(a) != tokenKind(b) || len != tokenLength(b) || len == 0 { return false }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa > src.count || ob > src.count || len > src.count - oa || len > src.count - ob { return false }
        for k in 0..len { if src[oa + k] != src[ob + k] { return false } }
        true
    }
    private static fun isTopCastBarrier(_ k: u8) -> bool spec { effects no_alloc, no_recursion } { (k >= 44 && k <= 69) || k == 78 || (k >= 79 && k <= 84) || k == 90 || k == 91 }
    private static fun isStmtEnd(_ tokens: Span<u64>, at j: usize) -> bool spec { effects no_alloc, no_recursion } {
        if j >= tokens.count { return true }
        let k: u8 = tokenKind(tokens[j])
        k == 0 || k == 34 || k == 40 || tokenNewline(tokens[j])
    }
    private static fun matchTrailingCast(_ src: Span<u8>, _ tokens: Span<u64>, tStart: usize, tLen: usize, asIdx: usize) -> bool spec { effects no_alloc, no_recursion } {
        if asIdx + tLen >= tokens.count || !LintChecks.isStmtEnd(tokens, at: asIdx + tLen + 1) { return false }
        for k in 0..tLen { if !LintChecks.tokensEqual(src, tokens[tStart + k], tokens[asIdx + 1 + k]) { return false } }
        true
    }
    private static fun nextCastDepth(_ depth: usize, _ tk: u8) -> usize spec { effects no_alloc, no_recursion } {
        if tk == 35 || tk == 37 || tk == 33 { return depth +% 1 }
        ((tk == 36 || tk == 38 || tk == 34) && depth > 0) ? (depth -% 1) : depth
    }
    private static fun scanTrailingCast(_ src: Span<u8>, _ tokens: Span<u64>, tStart: usize, tLen: usize, rhsStart: usize) -> bool spec { effects no_alloc, no_recursion } {
        var depth: usize = 0
        var j: usize = rhsStart
        while j < tokens.count limit 256 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 0 || (depth == 0 && j > rhsStart && LintChecks.isStmtEnd(tokens, at: j)) { break }
            let nd: usize = LintChecks.nextCastDepth(depth, tk)
            if nd != depth { depth = nd }
            else if depth == 0 && tk == 21 { return LintChecks.matchTrailingCast(src, tokens, tStart: tStart, tLen: tLen, asIdx: j) }
            else if depth == 0 && j > rhsStart && LintChecks.isTopCastBarrier(tk) { return false }
            j +%= 1
        }
        false
    }
    private static fun lhsTypeSpanLen(_ tokens: Span<u64>, tStart: usize) -> usize spec { effects no_alloc, no_recursion } {
        let k0: u8 = tokenKind(tokens[tStart])
        (k0 == 54 && tokenKind(tokens[tStart + 1]) == 25) ? 2 : (k0 == 25 ? 1 : 0)
    }
    /// Detects redundant `let/var x: T = expr as T` where `as T` is the top-level initializer cast matching `: T`.
    pub static fun hasRedundantTypeCast(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        let kw: u8 = tokenKind(tokens[index])
        if (kw != 11 && kw != 12) || index + 5 >= tokens.count || tokenKind(tokens[index + 1]) != 25 || tokenKind(tokens[index + 2]) != 41 { return false }
        let tStart: usize = index + 3
        let tLen: usize = LintChecks.lhsTypeSpanLen(tokens, tStart: tStart)
        if tLen == 0 || tStart + tLen + 1 >= tokens.count || tokenKind(tokens[tStart + tLen]) != 47 { return false }
        LintChecks.scanTrailingCast(src, tokens, tStart: tStart, tLen: tLen, rhsStart: tStart + tLen + 1)
    }
    private static fun isAllowedMacroDerive(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        isWord(src, tok, expected: 0x656c6261646f43, expectedLength: 7) || LintChecks.tokEqBytes(src, tok, b"Observable")
    }
    private static fun isDeriveAttrHead(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        index + 3 < tokens.count && tokenKind(tokens[index]) == 32 && tokenKind(tokens[index + 1]) == 35 && LintChecks.tokEqBytes(src, tokens[index], b"@derive")
    }
    /// Detects legacy `@derive(...)` naming protocol traits (`Equatable`, `Hashable`, etc.).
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
    private static fun isInlineAlwaysAt(_ src: Span<u8>, _ tokens: Span<u64>, at idx: usize) -> bool spec { effects no_alloc, no_recursion } {
        idx +% 3 < tokens.count && tokenKind(tokens[idx]) == 32 && LintChecks.tokEqBytes(src, tokens[idx], b"@inline") && tokenKind(tokens[idx +% 1]) == 35 && LintChecks.tokEqBytes(src, tokens[idx +% 2], b"always") && tokenKind(tokens[idx +% 3]) == 36
    }
    private static fun isPrivateOrInlineAlwaysFun(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 8 ? (funPos -% 8) : 0
        var i: usize = funPos
        for _step in 0..8 { if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if (tk == 25 && LintChecks.tokEqBytes(src, tokens[i], b"private")) || LintChecks.isInlineAlwaysAt(src, tokens, at: i) { return true } }
        false
    }
    /// Returns `true` when `spec { ... }` at `bracePos` declares `constant_time`.
    pub static fun specHasConstantTime(_ src: Span<u8>, _ tokens: Span<u64>, bracePos: usize) -> bool spec { effects no_alloc, no_recursion } {
        if bracePos >= tokens.count || tokenKind(tokens[bracePos]) != 33 { return false }
        var depth: u32 = 1
        var j: usize = bracePos +% 1
        while j < tokens.count && depth > 0 limit 256 { let tk: u8 = tokenKind(tokens[j])
            if tk == 33 { depth +%= 1 } else if tk == 34 { depth -%= 1 } else if tk == 25 && LintChecks.tokEqBytes(src, tokens[j], b"constant_time") { return true }
            j +%= 1 }
        false
    }
    /// `W0206` (`redundant_inline_dit`, lint bit `256`).
    pub static fun hasRedundantInlineDit(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize, specPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        specPos +% 1 < tokens.count && LintChecks.tokEqBytes(src, tokens[specPos], b"spec") && LintChecks.isPrivateOrInlineAlwaysFun(src, tokens, funPos: funPos) && LintChecks.specHasConstantTime(src, tokens, bracePos: specPos +% 1)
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
    /// Classifies a module header for `W0214` (`insecure_prng_in_crypto_context`).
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
                    if tk == 25 { if LintChecks.hasCryptoSubstr(src, tokens[p], b"crypto") { hasCrypto = true }
                        stdObfMask |= LintChecks.stdObfBit(src, tokens[p], seg: segs)
                        segs +%= 1 }
                    else if tk != 42 { break }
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
            else if htk == 33 { if specDepth == 0 { break }
                specDepth -%= 1 }
            else if htk == 4 && specDepth == 0 { break }
            else if htk == 25 && specDepth == 0 && LintChecks.isInsecurePrngIdent(src, tokens[h], allowSplitMix: allowSplitMix) { return true }
        }
        false
    }
    /// `W0214` (`insecure_prng_in_crypto_context`, lint bit `8192`).
    pub static fun hasInsecurePrngInBody(_ src: Span<u8>, _ tokens: Span<u64>, at bodyPos: usize, allowSplitMix: bool) -> bool spec { effects no_alloc, no_recursion } {
        if bodyPos >= tokens.count || tokenKind(tokens[bodyPos]) != 33 { return false }
        if LintChecks.hasInsecurePrngInHeader(src, tokens, bodyPos: bodyPos, allowSplitMix: allowSplitMix) { return true }
        var depth: u32 = 1
        var j: usize = bodyPos +% 1
        while j < tokens.count && depth > 0 limit 2048 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 33 { depth +%= 1 } else if tk == 34 { depth -%= 1 } else if tk == 25 && LintChecks.isInsecurePrngIdent(src, tokens[j], allowSplitMix: allowSplitMix) { return true }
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
    pub static fun isTopTestOrSuite(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        index < tokens.count && tokenKind(tokens[index]) == 25 && (LintChecks.tokEqBytes(src, tokens[index], b"test") || LintChecks.tokEqBytes(src, tokens[index], b"suite"))
    }
    private static fun hasSpanArrayLiteralAt(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        if index +% 5 >= tokens.count || tokenKind(tokens[index]) != 25 || !LintChecks.tokEqBytes(src, tokens[index], b"Span") || tokenKind(tokens[index +% 1]) != 45 { return false }
        var depth: u32 = 1
        var j: usize = index +% 2
        while j < tokens.count && depth > 0 limit 32 { let tk: u8 = tokenKind(tokens[j])
            if tk == 45 { depth +%= 1 } else if tk == 46 { depth -%= 1 }
            j +%= 1 }
        depth == 0 && j +% 1 < tokens.count && tokenKind(tokens[j]) == 47 && tokenKind(tokens[j +% 1]) == 37
    }
    /// `W0211` (`inline_budget_explosion`, lint bit `1024`): `@inline(always)` WITHOUT `, force`.
    pub static fun hasUnforcedInlineAlways(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 12 ? (funPos -% 12) : 0
        var i: usize = funPos
        for _step in 0..12 { if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if LintChecks.isInlineAlwaysAt(src, tokens, at: i) { return true } }
        false
    }
    /// `W0207` (`compiler_seed_unsafe_construct`, lint bit `512`).
    pub static fun hasCompilerSeedUnsafeAt(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool spec { effects no_alloc, no_recursion } {
        (index +% 2 < tokens.count && tokenKind(tokens[index]) == 3 && LintChecks.tokEqBytes(src, tokens[index +% 1], b"static") && tokenKind(tokens[index +% 2]) == 11) || LintChecks.hasSpanArrayLiteralAt(src, tokens, at: index)
    }

    // MARK: - Wave 124 Correctness Lints (`W0215..W0221`, bits 14..20, `QAL-P1-2`)

    private static fun normIdentHash(_ src: Span<u8>, _ tok: u64) -> u64 spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if off > src.count || len > src.count -% off { return 0 }
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..len { let b: u8 = src[off +% i]
            if b == 95 { continue }
            let lo: u8 = (b >= 65 && b <= 90) ? (b +% 32) : b
            h = (h ^ (lo as u64)) *% 1_099_511_628_211 }
        h
    }
    private static fun isUseUsedAfter(_ src: Span<u8>, _ tokens: Span<u64>, leafTok: u64, from start: usize) -> bool spec { effects no_alloc, no_recursion } {
        let lh: u64 = LintChecks.normIdentHash(src, leafTok)
        for j in start..tokens.count { if tokenKind(tokens[j]) == 25 && LintChecks.normIdentHash(src, tokens[j]) == lh { return true } }
        false
    }
    /// `W0215` (`unused-import`, bit `16384`): flags `use a.b.c` (exempting `pub use` re-exports) whose leaf is never referenced.
    pub static fun scanUnusedImports(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..tokens.count {
            if tokenKind(tokens[i]) != 2 || (i > 0 && tokenKind(tokens[i -% 1]) == 3) { continue }
            var j: usize = i +% 1
            var leaf: u64 = 0
            while j < tokens.count limit 32 {
                let tk: u8 = tokenKind(tokens[j])
                if tk == 25 { leaf = tokens[j] }
                else if tk != 42 { break }
                j +%= 1
            }
            if leaf != 0 && !LintChecks.isUseUsedAfter(src, tokens, leafTok: leaf, from: j) && !DiagCodes.hasIgnoreDirectiveAt(src, at: tokenOffset(tokens[i]), b"W0215") { return 16384 }
        }
        0
    }
    private static fun collectMustUseFns(_ src: Span<u8>, _ tokens: Span<u64>, outToks: inout Span<u64>, outCnt: inout Span<usize>) spec { effects no_alloc, no_recursion; requires outCnt.count >= 1 } {
        for i in 0..tokens.count {
            if tokenKind(tokens[i]) == 4 && i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 25 && LintChecks.hasAttrBefore(src, tokens, funPos: i, b"@mustUse") && outCnt[0] < outToks.count {
                outToks[outCnt[0]] = tokens[i +% 1]
                outCnt[0] +%= 1
            }
        }
    }
    private static fun isMustUseCall(_ src: Span<u8>, _ tok: u64, _ muToks: Span<u64>, muCnt: usize) -> bool spec { effects no_alloc, no_recursion } {
        if LintChecks.tokEqBytes(src, tok, b"Ok") || LintChecks.tokEqBytes(src, tok, b"Err") { return true }
        for k in 0..muCnt { if LintChecks.tokensEqual(src, tok, muToks[k]) { return true } }
        false
    }
    private static fun skipCallArgs(_ tokens: Span<u64>, lpPos: usize) -> usize spec { effects no_alloc, no_recursion } {
        var d: u32 = 1
        var j: usize = lpPos +% 1
        while j < tokens.count && d > 0 limit 256 { let tk: u8 = tokenKind(tokens[j])
            if tk == 35 { d +%= 1 } else if tk == 36 { d -%= 1 }
            j +%= 1 }
        j
    }
    private static fun isStmtStartTok(_ tokens: Span<u64>, at i: usize) -> bool spec { effects no_alloc, no_recursion } {
        if i == 0 || tokenNewline(tokens[i]) { return true }
        let pk: u8 = tokenKind(tokens[i -% 1])
        pk == 33 || pk == 40
    }
    private static fun isDiscardedMustUseAt(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, _ muToks: Span<u64>, muCnt: usize) -> bool spec { effects no_alloc, no_recursion } {
        if i +% 1 >= tokens.count || tokenKind(tokens[i]) != 25 || tokenKind(tokens[i +% 1]) != 35 { return false }
        if !LintChecks.isStmtStartTok(tokens, at: i) || !LintChecks.isMustUseCall(src, tokens[i], muToks, muCnt: muCnt) { return false }
        let after: usize = LintChecks.skipCallArgs(tokens, lpPos: i +% 1)
        after < tokens.count && tokenKind(tokens[after]) != 34 && !DiagCodes.hasIgnoreDirectiveAt(src, at: tokenOffset(tokens[i]), b"W0216")
    }
    /// `W0216` (`unused-must-use`, bit `32768`): flags discarded `@mustUse` or `Ok`/`Err` call statements.
    pub static fun scanUnusedMustUse(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        var muToks = Span<u64>(stack: 32)
        var muCnt = Span<usize>(stack: 1)
        LintChecks.collectMustUseFns(src, tokens, &muToks, &muCnt)
        var depth: u32 = 0
        for i in 0..tokens.count {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 { depth +%= 1 } else if tk == 34 && depth > 0 { depth -%= 1 }
            else if depth > 0 && LintChecks.isDiscardedMustUseAt(src, tokens, at: i, muToks, muCnt: muCnt[0]) { return 32768 }
        }
        0
    }
    private static fun isConstBoolIfAt(_ tokens: Span<u64>, at i: usize) -> bool spec { effects no_alloc, no_recursion } {
        if i +% 2 >= tokens.count || tokenKind(tokens[i]) != 14 { return false }
        let k1: u8 = tokenKind(tokens[i +% 1])
        if (k1 == 23 || k1 == 24) && tokenKind(tokens[i +% 2]) == 33 { return true }
        i +% 4 < tokens.count && k1 == 35 && (tokenKind(tokens[i +% 2]) == 23 || tokenKind(tokens[i +% 2]) == 24) && tokenKind(tokens[i +% 3]) == 36 && tokenKind(tokens[i +% 4]) == 33
    }
    /// `W0217` (`dead-branch`, bit `65536`): flags `if true { ... }` / `if false { ... }` (exempting `Target.*`, `comptime`, `#if`).
    pub static fun scanDeadBranch(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..tokens.count {
            if LintChecks.isConstBoolIfAt(tokens, at: i) && !DiagCodes.hasIgnoreDirectiveAt(src, at: tokenOffset(tokens[i]), b"W0217") { return 65536 }
        }
        0
    }
    private static fun advanceToNextStmt(_ tokens: Span<u64>, from start: usize) -> usize spec { effects no_alloc, no_recursion } {
        var depth: usize = 0
        var j: usize = start
        while j < tokens.count limit 256 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 0 { return j }
            if depth == 0 && j > start && (tokenNewline(tokens[j]) || tk == 34 || tk == 40) { return tk == 40 ? (j +% 1) : j }
            depth = LintChecks.nextCastDepth(depth, tk)
            j +%= 1
        }
        j
    }
    private static fun stmtReadsIdent(_ src: Span<u8>, _ tokens: Span<u64>, from lo: usize, to hi: usize, nameTok: u64) -> bool spec { effects no_alloc, no_recursion } {
        for k in lo..hi { if k < tokens.count && LintChecks.tokensEqual(src, tokens[k], nameTok) { return true } }
        false
    }
    /// `W0218` (`dead-store`, bit `131072`): flags `var x = e1` immediately overwritten by `x = e2` without reading `x`.
    pub static fun scanDeadStore(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..tokens.count {
            if tokenKind(tokens[i]) != 12 || i +% 4 >= tokens.count || tokenKind(tokens[i +% 1]) != 25 { continue }
            let nameTok: u64 = tokens[i +% 1]
            let nxt: usize = LintChecks.advanceToNextStmt(tokens, from: i +% 2)
            if nxt +% 2 < tokens.count && LintChecks.tokensEqual(src, tokens[nxt], nameTok) && tokenKind(tokens[nxt +% 1]) == 47 {
                let rhsEnd: usize = LintChecks.advanceToNextStmt(tokens, from: nxt +% 2)
                if !LintChecks.stmtReadsIdent(src, tokens, from: nxt +% 2, to: rhsEnd, nameTok: nameTok) && !DiagCodes.hasIgnoreDirectiveAt(src, at: tokenOffset(tokens[i]), b"W0218") { return 131072 }
            }
        }
        0
    }
    /// `W0219` (`unsafe-missing-safety`, bit `262144`): flags `unsafe { ... }` lacking a preceding `// SAFETY:` comment.
    pub static fun scanUnsafeMissingSafety(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..tokens.count {
            if tokenKind(tokens[i]) == 25 && i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 33 && LintChecks.tokEqBytes(src, tokens[i], b"unsafe") {
                let off: usize = tokenOffset(tokens[i])
                if !DiagCodes.hasSafetyCommentAt(src, at: off) && !DiagCodes.hasIgnoreDirectiveAt(src, at: off, b"W0219") { return 262144 }
            }
        }
        0
    }
    private static fun isNanIdent(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        tokenKind(tok) == 25 && (LintChecks.tokEqBytes(src, tok, b"NaN") || LintChecks.tokEqBytes(src, tok, b"nan"))
    }
    private static fun isNanOperandRight(_ src: Span<u8>, _ tokens: Span<u64>, at j: usize) -> bool spec { effects no_alloc, no_recursion } {
        if j >= tokens.count { return false }
        if LintChecks.isNanIdent(src, tokens[j]) { return true }
        j +% 2 < tokens.count && tokenKind(tokens[j]) == 25 && tokenKind(tokens[j +% 1]) == 42 && LintChecks.isNanIdent(src, tokens[j +% 2])
    }
    /// `W0220` (`float-eq-nan`, bit `524288`): flags `x == Float.nan` / `x != Math.nan` / `x == NaN`.
    pub static fun scanFloatEqNan(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..tokens.count {
            let tk: u8 = tokenKind(tokens[i])
            if tk != 48 && tk != 49 { continue }
            let lhsNan: bool = i > 0 && LintChecks.isNanIdent(src, tokens[i -% 1])
            if (lhsNan || LintChecks.isNanOperandRight(src, tokens, at: i +% 1)) && !DiagCodes.hasIgnoreDirectiveAt(src, at: tokenOffset(tokens[i]), b"W0220") { return 524288 }
        }
        0
    }
    private static fun funHasSpecBeforeBody(_ src: Span<u8>, _ tokens: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        var j: usize = funPos +% 2
        var paren: u32 = 0
        while j < tokens.count limit 256 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 35 { paren +%= 1 } else if tk == 36 && paren > 0 { paren -%= 1 }
            else if paren == 0 && tk == 25 && LintChecks.tokEqBytes(src, tokens[j], b"spec") { return true }
            else if paren == 0 && (tk == 33 || tk == 34 || tk == 4) { return false }
            j +%= 1
        }
        false
    }
    /// `W0221` (`export-missing-spec`, bit `1048576`): flags `@export(...)` functions lacking a `spec { ... }` contract.
    pub static fun scanExportMissingSpec(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..tokens.count {
            if tokenKind(tokens[i]) == 4 && LintChecks.hasAttrBefore(src, tokens, funPos: i, b"@export") && !LintChecks.funHasSpecBeforeBody(src, tokens, funPos: i) && !DiagCodes.hasIgnoreDirectiveAt(src, at: tokenOffset(tokens[i]), b"W0221") { return 1048576 }
        }
        0
    }
    /// Runs all enabled Wave 124 correctness lints (`W0215..W0221`, bits `14..20`) honoring `// al:ignore W0xxx -- <reason>`.
    pub static fun scanCorrectness(_ src: Span<u8>, _ tokens: Span<u64>, ruleMask: u64) -> u64 spec { effects no_alloc, no_recursion } {
        var m: u64 = 0
        if (ruleMask & 16384) != 0 { m |= LintChecks.scanUnusedImports(src, tokens) }
        if (ruleMask & 32768) != 0 { m |= LintChecks.scanUnusedMustUse(src, tokens) }
        if (ruleMask & 65536) != 0 { m |= LintChecks.scanDeadBranch(src, tokens) }
        if (ruleMask & 131072) != 0 { m |= LintChecks.scanDeadStore(src, tokens) }
        if (ruleMask & 262144) != 0 { m |= LintChecks.scanUnsafeMissingSafety(src, tokens) }
        if (ruleMask & 524288) != 0 { m |= LintChecks.scanFloatEqNan(src, tokens) }
        if (ruleMask & 1048576) != 0 { m |= LintChecks.scanExportMissingSpec(src, tokens) }
        m
    }
}
test "LintChecks flags snake_case, W0206 DIT, W0207 seed-unsafe, W0211 unforced @inline(always) & W0215..W0221" {
    let src: Span<u8> = "bad_name _ok al_abi op_add goodName"
    let tBad: u64 = ((25 as u64) << 56) | ((8 as u64) << 32) | 0
    let tDisc: u64 = ((25 as u64) << 56) | ((3 as u64) << 32) | 9
    let tAbi: u64 = ((25 as u64) << 56) | ((6 as u64) << 32) | 13
    let tOp: u64 = ((25 as u64) << 56) | ((6 as u64) << 32) | 20
    let tGood: u64 = ((25 as u64) << 56) | ((8 as u64) << 32) | 27
    expect(LintChecks.isSnakeCaseIdentifier(src, tBad) && !LintChecks.isSnakeCaseIdentifier(src, tDisc) && LintChecks.isSnakeCaseIdentifier(src, tAbi) && !LintChecks.isSnakeCaseIdentifier(src, tOp) && !LintChecks.isSnakeCaseIdentifier(src, tGood))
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
    let uSrc: Span<u8> = "unsafe { 1 }"
    var uToks = Span<u64>(stack: 4)
    uToks[0] = ((25 as u64) << 56) | ((6 as u64) << 32) | 0
    uToks[1] = ((33 as u64) << 56) | ((1 as u64) << 32) | 7
    uToks[2] = ((26 as u64) << 56) | ((1 as u64) << 32) | 9
    uToks[3] = ((34 as u64) << 56) | ((1 as u64) << 32) | 11
    expect(LintChecks.scanCorrectness(uSrc, uToks, ruleMask: 262144) == 262144)
}
