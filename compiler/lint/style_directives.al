/// Formally verified unified inline directive parser for `al-style` (`proven`, zero alloc, zero recursion).
///
/// Single clean directive grammar (for formatting, linting, and style in one prefix):
///   `// style:<action>[:<scope>] [lint|format]? [rules...]`
///
/// - `<action>`: `ignore` | `disable` | `enable`
/// - `<scope>` (optional):
///   - `:this`  — current line only
///   - `:next`  — next line only
///   - `:file`  — entire file from this line onward
///   - omitted  — region toggle for `disable`/`enable` (or `:this` if trailing on a code line);
///                `:next` for `ignore` (or `:this` if trailing on a code line)
/// - Optional targets & rules (comma/space-separated):
///   - nothing passed -> `all` (`0xFFFF`: formatting + every lint rule)
///   - `format`       -> formatting only (`bit 0`)
///   - `lint`         -> all lint rules (`0xFFFE`)
///   - specific rules -> `line_length`, `file_length`, `function_body_length`, `type_body_length`,
///                       `cyclomatic_complexity`, `nesting`, `trailing_whitespace`, `trailing_newline`,
///                       `vertical_whitespace`, `redundant_semicolon`, `redundant_void_return`,
///                       `unsorted_imports`, `indentation`, `todo_comment`, `all`
///   - Unknown/typo rule tokens fail closed (`0` — never silently disable everything).
proven mod al.compiler.lint.style_directives

use compiler.lint.format_helpers

/// Pure-`al` unified `// style:...` directive parser (`AlStyleDirectives`) shared by `AlFormatter` and `AlStyleLinter`.
pub struct AlStyleDirectives {
    /// Returns the bitmask for a rule code (`0` = format, `1..15` = lint rules, `17` = missing_doc_comment, `18` = redundant_protocol_derive).
    pub static fun ruleBit(_ code: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if code == 17 {
            return 1 << 17
        }
        if code == 18 {
            return 1 << 21
        }
        code < 16 ? (1 << code) : 0
    }

    private static fun startsWithLit(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && len <= 64
        ensures !result || hi - lo >= len
    } {
        if hi - lo < len {
            return false
        }
        for i in 0..len {
            if src[lo + i] != (pat as *u8)[i] {
                return false
            }
        }
        true
    }

    private static fun wordEquals(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && len <= 64
    } {
        if hi - lo != len {
            return false
        }
        for i in 0..len {
            if src[lo + i] != (pat as *u8)[i] {
                return false
            }
        }
        true
    }

    private static fun scanRuleTokenEnd(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var i: usize = lo
        for i < hi && (FormatHelpers.isWordByte(src[i]) || src[i] == 45) invariant i >= lo && i <= hi limit hi - i {
            i += 1
        }
        i
    }

    private static fun matchRuleBitLow(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "all", len: 3) {
            return 0xFFFF
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "format", len: 6) {
            return 1
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "lint", len: 4) {
            return 0xFFFE
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "line_length", len: 11) {
            return 2
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "file_length", len: 11) {
            return 4
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "function_body_length", len: 20)
            || AlStyleDirectives.wordEquals(src, from: lo, to: hi, "function_length", len: 15)
        {
            return 8
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "type_body_length", len: 16) {
            return 16
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "cyclomatic_complexity", len: 21) {
            return 32
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "nesting", len: 7) {
            return 64
        }
        0
    }

    private static fun findReasonSplit(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var i: usize = lo
        for i + 1 < hi invariant i >= lo && i <= hi limit hi - i {
            if src[i] == 45 && src[i + 1] == 45 && (i == lo || FormatHelpers.isHorizSpace(src[i - 1])) {
                return i
            }
            i += 1
        }
        hi
    }

    private static fun hasNonEmptyReason(_ src: Span<u8>, from dashAt: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && dashAt <= hi && hi <= src.count
    } {
        if dashAt + 2 >= hi {
            return false
        }
        let s: usize = FormatHelpers.trimStart(src, from: dashAt + 2, to: hi)
        s < hi
    }

    private static fun matchRuleBitExtra(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "missing_doc_comment", len: 19) {
            return 131072
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "parameter_count", len: 15)
            || AlStyleDirectives.wordEquals(src, from: lo, to: hi, "max_parameters", len: 14)
        {
            return 262144
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "redundant_total", len: 15) {
            return 524288
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "naming_convention", len: 17) {
            return 1048576
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "redundant_protocol_derive", len: 25) {
            return 2097152
        }
        0
    }

    private static fun matchRuleBitHigh(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "trailing_whitespace", len: 19) {
            return 128
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "trailing_newline", len: 16) {
            return 256
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "vertical_whitespace", len: 19) {
            return 512
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "redundant_semicolon", len: 19) {
            return 1024
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "redundant_void_return", len: 21) {
            return 2048
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "unsorted_imports", len: 16) {
            return 4096
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "indentation", len: 11) {
            return 8192
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "trailing_comma", len: 14) {
            return 16384
        }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "todo_comment", len: 12) {
            return 32768
        }
        AlStyleDirectives.matchRuleBitExtra(src, from: lo, to: hi)
    }

    private static fun applyRuleBit(_ bit: u32, acc: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 3
    } {
        if bit == 0xFFFF {
            acc[0] = 1
            acc[1] = 1
        }
        else if bit == 1 {
            acc[0] = 1
        }
        else if bit == 0xFFFE {
            acc[1] = 1
        }
        else {
            acc[2] |= bit
        }
    }

    /// Parses optional `[lint|format]? [rules...]` before any `-- <reason>` in `src[lo..hi)`.
    /// - Empty list -> `0xFFFF` (`all`: format + all lint rules).
    /// - `lint` followed by specific rules narrows to those specific rules (plus `format` if also listed).
    /// - Unknown/typo tokens FAIL CLOSED (do not widen to `all`!).
    pub static fun parseRuleMask(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        let stopAt: usize = AlStyleDirectives.findReasonSplit(src, from: lo, to: hi)
        var acc = Span<u32>(stack: 3)
        var sawToken = false
        var i: usize = lo
        for i < stopAt invariant i >= lo && i <= stopAt limit stopAt - i {
            let c: u8 = src[i]
            if FormatHelpers.isHorizSpace(c) || c == 44 {
                i += 1
            } else {
                let endW: usize = AlStyleDirectives.scanRuleTokenEnd(src, from: i, to: stopAt)
                if endW <= i {
                    break
                }
                sawToken = true
                let low: u32 = AlStyleDirectives.matchRuleBitLow(src, from: i, to: endW)
                let bit: u32 = low != 0 ? low : AlStyleDirectives.matchRuleBitHigh(src, from: i, to: endW)
                if bit == 0 {
                    return 0
                }
                AlStyleDirectives.applyRuleBit(bit, &acc)
                i = endW
            }
        }
        if !sawToken {
            return 0x1E_FFFF
        }
        let effLint: u32 = acc[2] != 0 ? acc[2] : (acc[1] != 0 ? 0x1E_FFFE : 0)
        acc[0] | effLint
    }

    private static fun packDirective(action: u32, mask: u32, hasReason: bool) -> u64
    spec { effects no_alloc, no_recursion } {
        let rBit: u64 = hasReason ? ((1 as u64) << 40) : 0
        mask == 0 ? 0 : (((action as u64) << 32) | rBit | (mask as u64))
    }

    private static fun isSepOrEnd(_ src: Span<u8>, at idx: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && idx <= hi && hi <= src.count
    } {
        idx >= hi || FormatHelpers.isHorizSpace(src[idx]) || src[idx] == 58 || src[idx] == 44
    }

    private static fun matchScopeAt(_ src: Span<u8>, at lo: usize, to hi: usize, verb: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < 5 || !AlStyleDirectives.isSepOrEnd(src, at: lo + 5, to: hi) {
            return 0
        }
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, ":this", len: 5) {
            return verb == 3 ? 6 : 4
        }
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, ":next", len: 5) {
            return verb == 3 ? 7 : 3
        }
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, ":file", len: 5) {
            return verb == 3 ? 2 : 5
        }
        0
    }

    /// Parses optional `:this` | `:next` | `:file` scope after `<action>` (`verb`: `1=ignore`, `2=disable`, `3=enable`).
    private static fun parseScopeAndRules(_ src: Span<u8>, from lo: usize, to hi: usize, verb: u32, isTrailing: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var action: u32 = verb == 3 ? 2 : (isTrailing ? 4 : (verb == 1 ? 3 : 1))
        var rest: usize = lo
        if lo < hi && src[lo] == 58 {
            let scoped: u32 = AlStyleDirectives.matchScopeAt(src, at: lo, to: hi, verb: verb)
            if scoped == 0 {
                return 0
            }
            action = scoped
            rest = lo + 5 <= hi ? lo + 5 : hi
        }
        if rest < hi && !FormatHelpers.isHorizSpace(src[rest]) {
            return 0
        }
        let reasonAt: usize = AlStyleDirectives.findReasonSplit(src, from: rest, to: hi)
        let hasReason: bool = AlStyleDirectives.hasNonEmptyReason(src, from: reasonAt, to: hi)
        let mask: u32 = AlStyleDirectives.parseRuleMask(src, from: rest, to: hi)
        AlStyleDirectives.packDirective(action: action, mask: mask, hasReason: hasReason)
    }

    /// Parses `// style:<ignore|disable|enable>[:this|:next|:file] [lint|format]? [rules...]` in `src[cmtAt..hi)`.
    pub static fun parseComment(_ src: Span<u8>, from cmtAt: usize, to hi: usize, isTrailing: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count
    } {
        if hi - cmtAt < 9 || src[cmtAt] != 47 || src[cmtAt + 1] != 47 {
            return 0
        }
        let s: usize = FormatHelpers.trimStart(src, from: cmtAt + 2, to: hi)
        if !AlStyleDirectives.startsWithLit(src, at: s, to: hi, "style:", len: 6) {
            return 0
        }
        let p: usize = s + 6 <= hi ? s + 6 : hi
        if AlStyleDirectives.startsWithLit(src, at: p, to: hi, "ignore", len: 6) && AlStyleDirectives.isSepOrEnd(src, at: p + 6, to: hi) {
            return AlStyleDirectives.parseScopeAndRules(src, from: p + 6, to: hi, verb: 1, isTrailing: isTrailing)
        }
        if AlStyleDirectives.startsWithLit(src, at: p, to: hi, "disable", len: 7) && AlStyleDirectives.isSepOrEnd(src, at: p + 7, to: hi) {
            return AlStyleDirectives.parseScopeAndRules(src, from: p + 7, to: hi, verb: 2, isTrailing: isTrailing)
        }
        if AlStyleDirectives.startsWithLit(src, at: p, to: hi, "enable", len: 6) && AlStyleDirectives.isSepOrEnd(src, at: p + 6, to: hi) {
            return AlStyleDirectives.parseScopeAndRules(src, from: p + 6, to: hi, verb: 3, isTrailing: isTrailing)
        }
        0
    }

    /// Applies packed directive to `st[offset]` (`activeMask`) and `st[offset+1]` (`nextDis | (nextEn << 24)`),
    /// returning the effective disable bitmask (24-bit) for the current line.
    pub static fun stepLineDirectivesAt(_ packed: u64, st: inout Span<usize>, offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 64 && offset + 2 <= st.count
    } {
        let prevNextDis = (st[offset + 1] & 0x3F_FFFF) as u32
        let prevNextEn = ((st[offset + 1] >> 24) & 0x3F_FFFF) as u32
        st[offset + 1] = 0
        var active = (st[offset] & 0x3F_FFFF) as u32
        let action = ((packed >> 32) & 0xFF) as u32
        let mask = (packed & 0x3F_FFFF) as u32
        var thisDis: u32 = 0
        var thisEn: u32 = 0
        if action == 1 || action == 5 {
            active |= mask
        }
        else if action == 2 {
            active &= (0x3F_FFFF ^ mask)
        }
        else if action == 3 {
            st[offset + 1] = mask as usize
        }
        else if action == 4 {
            thisDis = mask
        }
        else if action == 6 {
            thisEn = mask
        }
        else if action == 7 {
            st[offset + 1] = ((mask as usize) << 24)
        }
        st[offset] = active as usize
        let combined: u32 = active | prevNextDis | thisDis
        combined & (0x23_FFFF ^ (prevNextEn | thisEn))
    }

    /// Parses and applies any `// style:...` directive in `src[cmtAt..hi)` directly to `st[offset..offset+2)`,
    /// returning the effective disable bitmask (bits 0..17 & 21, excluding bit 16) plus bit 16 (`0x1_0000`) when a
    /// directive lacks a `-- <reason>` explanation (enforced in `--strict` mode).
    pub static fun parseAndStep(_ src: Span<u8>, from cmtAt: usize, to hi: usize, isTrailing: bool, st: inout Span<usize>, offset: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count && offset <= 64 && offset + 2 <= st.count
        ensures result <= 0x23_FFFF
    } {
        let packed: u64 = cmtAt < hi ? AlStyleDirectives.parseComment(src, from: cmtAt, to: hi, isTrailing: isTrailing) : 0
        let action = ((packed >> 32) & 0xFF) as u32
        let hasReason: bool = ((packed >> 40) & 1) != 0
        let missingReason: u32 = (action == 1 || action == 3 || action == 4 || action == 5) && !hasReason ? 0x1_0000 : 0
        (AlStyleDirectives.stepLineDirectivesAt(packed, &st, offset: offset) & 0x22_FFFF) | missingReason
    }
}

/// Top-level C-ABI export of the FormalSAT-proven unified `// style:...` comment parser
/// Scans `style:disable`/`style:enable` directives in a single zero-allocation pass.
pub fun al_style_parse_comment(_ src: Span<u8>, cmtAt: usize, hi: usize, isTrailing: bool) -> u64
spec {
    effects no_alloc, no_recursion
    requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count
} {
    AlStyleDirectives.parseComment(src, from: cmtAt, to: hi, isTrailing: isTrailing)
}

test "AlStyleDirectives parses inline ignore/disable rules and flags missing -- reason" {
    let withReason: Span<u8> = "// style:ignore:this lint line_length -- table"
    let p1: u64 = al_style_parse_comment(withReason, cmtAt: 0, hi: withReason.count, isTrailing: true)
    expect(((p1 >> 32) & 0xFF) == 4 && ((p1 >> 40) & 1) == 1 && (p1 & 0xFFFF_FFFF) != 0)
    var st = Span<usize>(stack: 4)
    let noReason: Span<u8> = "// style:ignore:next lint line_length"
    let mask: u32 = AlStyleDirectives.parseAndStep(noReason, from: 0, to: noReason.count, isTrailing: false, &st, offset: 0)
    expect((mask & 0x1_0000) != 0)
}
