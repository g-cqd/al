/// Formally verified inline ignore / disable directive parser for `al-style` (`proven`, zero alloc, zero recursion).
///
/// Supported comment directives (matching swift-format + SwiftLint ergonomics in one syntax):
/// - `// al-style-ignore`                       — ignore formatting & all lint rules on the next line (or trailing on current line)
/// - `// al-style-ignore-file`                  — ignore formatting & all lint rules for the entire file
/// - `// al-style:disable <rule|all>`           — disable `<rule>` (or `all`) from this point until `enable`
/// - `// al-style:enable <rule|all>`            — re-enable `<rule>` (or `all`)
/// - `// al-style:disable:next <rule|all>`      — disable `<rule>` (or `all`) on the next line only
/// - `// al-style:disable:this <rule|all>`      — disable `<rule>` (or `all`) on the current line only
/// - `// al-format-ignore` / `// al-lint-ignore`— short aliases for `format` / `all` next-line/this-line ignore
///
/// Rule bitmask layout (`u32`):
/// - bit 0 (`1`)       = `format` (suppresses formatter edits on the line/region)
/// - bit `code` (`1<<code` for `code` in `1..15`) = lint rule `code`
/// - `0xFFFF`          = `all` (formatting + every lint rule)
proven mod al.bootstrap.lint.style_directives

use bootstrap.lint.format_helpers

/// Pure-`al` inline directive parser (`AlStyleDirectives`) shared by `AlFormatter` and `AlStyleLinter`.
pub struct AlStyleDirectives {
    /// Returns the bitmask for a rule code (`0` = format, `1..15` = lint rule codes).
    pub fun ruleBit(_ code: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        code < 16 ? (1 << code) : 0
    }

    private fun startsWithLit(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures  !result || hi - lo >= pat.count
    } {
        if hi - lo < pat.count { return false }
        for i in 0..pat.count { if src[lo + i] != pat[i] { return false } }
        true
    }

    private fun wordEquals(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        if hi - lo != pat.count { return false }
        for i in 0..pat.count { if src[lo + i] != pat[i] { return false } }
        true
    }

    private fun scanRuleTokenEnd(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures  result >= lo && result <= hi
    } {
        var i: usize = lo
        for i < hi && (FormatHelpers.isWordByte(src[i]) || src[i] == 45) invariant i >= lo && i <= hi limit hi - i {
            i += 1
        }
        i
    }

    private fun matchRuleBitLow(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "all") { return 0xFFFF }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "format") { return 1 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "line_length") { return 2 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "file_length") { return 4 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "function_body_length") { return 8 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "type_body_length") { return 16 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "cyclomatic_complexity") { return 32 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "nesting") { return 64 }
        0
    }

    private fun matchRuleBitHigh(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "trailing_whitespace") { return 128 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "trailing_newline") { return 256 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "vertical_whitespace") { return 512 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "redundant_semicolon") { return 1024 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "redundant_void_return") { return 2048 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "unsorted_imports") { return 4096 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "indentation") { return 8192 }
        if AlStyleDirectives.wordEquals(src, from: lo, to: hi, "todo_comment") { return 32768 }
        0
    }

    /// Parses a comma/space-separated list of rule names in `src[lo..hi)` into a rule bitmask.
    /// An empty list defaults to `0xFFFF` (`all`).
    pub fun parseRuleMask(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        var mask: u32 = 0
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if FormatHelpers.isHorizSpace(c) || c == 44 || c == 58 {
                i += 1
            } else {
                let endW: usize = AlStyleDirectives.scanRuleTokenEnd(src, from: i, to: hi)
                if endW <= i { break }
                let low: u32 = AlStyleDirectives.matchRuleBitLow(src, from: i, to: endW)
                let bit: u32 = low != 0 ? low : AlStyleDirectives.matchRuleBitHigh(src, from: i, to: endW)
                if bit == 0 { break }
                mask = mask | bit
                i = endW
            }
        }
        mask == 0 ? 0xFFFF : mask
    }

    private fun packDirective(action: u32, mask: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        ((action as u64) << 32) | (mask as u64)
    }

    private fun parseColonDirective(_ src: Span<u8>, from lo: usize, to hi: usize, isTrailing: bool) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, "disable:next") {
            let p: usize = lo + 12 <= hi ? lo + 12 : hi
            return AlStyleDirectives.packDirective(action: 3, mask: AlStyleDirectives.parseRuleMask(src, from: p, to: hi))
        }
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, "disable:this") {
            let p: usize = lo + 12 <= hi ? lo + 12 : hi
            return AlStyleDirectives.packDirective(action: 4, mask: AlStyleDirectives.parseRuleMask(src, from: p, to: hi))
        }
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, "disable") {
            let p: usize = lo + 7 <= hi ? lo + 7 : hi
            return AlStyleDirectives.packDirective(action: isTrailing ? 4 : 1, mask: AlStyleDirectives.parseRuleMask(src, from: p, to: hi))
        }
        if AlStyleDirectives.startsWithLit(src, at: lo, to: hi, "enable") {
            let p: usize = lo + 6 <= hi ? lo + 6 : hi
            return AlStyleDirectives.packDirective(action: 2, mask: AlStyleDirectives.parseRuleMask(src, from: p, to: hi))
        }
        0
    }

    private fun parseIgnoreDirective(_ src: Span<u8>, from s: usize, to hi: usize, isTrailing: bool) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && s <= hi && hi <= src.count } {
        if AlStyleDirectives.startsWithLit(src, at: s, to: hi, "al-style-ignore-file") {
            return AlStyleDirectives.packDirective(action: 5, mask: 0xFFFF)
        }
        if AlStyleDirectives.startsWithLit(src, at: s, to: hi, "al-style-ignore") {
            let p: usize = s + 15 <= hi ? s + 15 : hi
            return AlStyleDirectives.packDirective(action: isTrailing ? 4 : 3, mask: AlStyleDirectives.parseRuleMask(src, from: p, to: hi))
        }
        if AlStyleDirectives.startsWithLit(src, at: s, to: hi, "al-format-ignore") {
            return AlStyleDirectives.packDirective(action: isTrailing ? 4 : 3, mask: 1)
        }
        if AlStyleDirectives.startsWithLit(src, at: s, to: hi, "al-lint-ignore") {
            let p: usize = s + 14 <= hi ? s + 14 : hi
            return AlStyleDirectives.packDirective(action: isTrailing ? 4 : 3, mask: AlStyleDirectives.parseRuleMask(src, from: p, to: hi) & 0xFFFE)
        }
        0
    }

    /// Parses a `// ...` comment slice `src[cmtAt..hi)` for an `al-style` / `al-format` / `al-lint` directive.
    /// Returns packed `(action << 32) | ruleMask`:
    /// - `action == 0`: no directive
    /// - `action == 1`: disable region (`activeMask |= mask`)
    /// - `action == 2`: enable region (`activeMask &= ~mask`)
    /// - `action == 3`: disable next line (`nextMask |= mask`)
    /// - `action == 4`: disable current line (`thisMask |= mask`)
    /// - `action == 5`: disable entire file (`activeMask = 0xFFFF`)
    pub fun parseComment(_ src: Span<u8>, from cmtAt: usize, to hi: usize, isTrailing: bool) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count } {
        if hi - cmtAt < 10 || src[cmtAt] != 47 || src[cmtAt + 1] != 47 { return 0 }
        let s: usize = FormatHelpers.trimStart(src, from: cmtAt + 2, to: hi)
        if AlStyleDirectives.startsWithLit(src, at: s, to: hi, "al-style:") {
            let p: usize = s + 9 <= hi ? s + 9 : hi
            return AlStyleDirectives.parseColonDirective(src, from: p, to: hi, isTrailing: isTrailing)
        }
        AlStyleDirectives.parseIgnoreDirective(src, from: s, to: hi, isTrailing: isTrailing)
    }

    /// Applies a parsed directive `packed` to `(st[offset]=activeMask, st[offset+1]=nextMask)`
    /// and returns the effective disable bitmask for the current line (combining `prevNext`, `active`, `this`).
    pub fun stepLineDirectivesAt(_ packed: u64, mut st: Span<usize>, offset: usize) -> u32
    spec { effects no_alloc, no_recursion; requires offset <= 64 && offset + 2 <= st.count } {
        let prevNext: u32 = (st[offset + 1] & 0xFFFF) as u32
        st[offset + 1] = 0
        var active: u32 = (st[offset] & 0xFFFF) as u32
        let action: u32 = ((packed >> 32) & 0xFF) as u32
        let mask: u32 = (packed & 0xFFFF) as u32
        var thisLine: u32 = 0
        if action == 1 { active = active | mask }
        else if action == 2 { active = active & (0xFFFF ^ mask) }
        else if action == 3 { st[offset + 1] = mask as usize }
        else if action == 4 { thisLine = mask }
        else if action == 5 { active = 0xFFFF }
        st[offset] = active as usize
        active | prevNext | thisLine
    }
}
