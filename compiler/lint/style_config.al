/// Formally verified `.al-style.toml` configuration parser for the unified pure-`al` formatter & linter (`proven`).
proven mod al.compiler.lint.style_config

use compiler.lint.format_helpers

/// Pure-`al` `.al-style.toml` parser filling the shared `cfg[0..16)` array used by both `AlFormatter` and `AlStyleLinter`.
///
/// Supported keys (unified SwiftLint + swift-format schema):
/// - `indent_width` -> `cfg[0]` (1..8, default 4)
/// - `line_length` -> `cfg[1]` (default 120)
/// - `max_blank_lines` -> `cfg[2]` (default 1)
/// - `file_length` -> `cfg[3]` (default 500)
/// - `function_body_length` -> `cfg[4]` (default 80)
/// - `type_body_length` -> `cfg[5]` (default 300)
/// - `cyclomatic_complexity` -> `cfg[6]` (default 12)
/// - `nesting` -> `cfg[7]` (default 4)
/// - `max_parameters` -> `cfg[8]` (default 6)
/// - `sort_imports` (bool) -> `cfg[9]` bit 0
/// - `no_trailing_semicolon` (bool) -> `cfg[9]` bit 1
/// - `no_blank_around_braces` (bool) -> `cfg[9]` bit 2
/// - `no_trailing_whitespace` (bool) -> `cfg[9]` bit 3
/// - `trailing_newline` (bool) -> `cfg[9]` bit 4
/// - `check_indentation` (bool) -> `cfg[9]` bit 5
/// - `strip_void_return` (bool) -> `cfg[9]` bit 6
/// - `strict` (bool) -> `cfg[10]`
pub struct AlStyleConfig {
    private static fun keyEquals(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo != pat.count {
            return false
        }
        for i in 0..pat.count {
            if src[lo + i] != pat[i] {
                return false
            }
        }
        true
    }

    private static fun parseUint(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var acc: u32 = 0
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if c >= 48 && c <= 57 {
                let d = (c - 48) as u32
                acc = acc <= 100_000 ? acc * 10 + d : 1_000_000
                i += 1
            } else {
                break
            }
        }
        acc
    }

    private static fun parseBool(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo >= 4 && src[lo] == 116 && src[lo + 1] == 114 && src[lo + 2] == 117 && src[lo + 3] == 101 {
            return true
        }
        hi - lo >= 1 && src[lo] == 49
    }

    private static fun setFlagBit(cfg: inout Span<u32>, bit: u32, enabled: bool)
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16
    } {
        cfg[9] = enabled ? (cfg[9] | bit) : (cfg[9] & (0xFFFF_FFFF ^ bit))
    }

    private static fun applyIntKey(_ src: Span<u8>, _ kLo: usize, _ kHi: usize, val: u32, cfg: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && kLo <= kHi && kHi <= src.count && cfg.count >= 16
    } {
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "indent_width") {
            if val >= 1 && val <= 8 {
                cfg[0] = val
            }
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "line_length") {
            cfg[1] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "max_blank_lines") {
            cfg[2] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "file_length") {
            cfg[3] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "function_body_length") {
            cfg[4] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "type_body_length") {
            cfg[5] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "cyclomatic_complexity") {
            cfg[6] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "nesting") {
            cfg[7] = val
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "max_parameters") {
            cfg[8] = val
            return true
        }
        false
    }

    private static fun applyBoolKey(_ src: Span<u8>, _ kLo: usize, _ kHi: usize, bVal: bool, cfg: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && kLo <= kHi && kHi <= src.count && cfg.count >= 16
    } {
        if AlStyleConfig.applyFormatBoolKey(src, kLo, kHi, bVal: bVal, &cfg) {
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "check_indentation") {
            AlStyleConfig.setFlagBit(&cfg, bit: 32, enabled: bVal)
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "strip_void_return") {
            AlStyleConfig.setFlagBit(&cfg, bit: 64, enabled: bVal)
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "no_trailing_comma") {
            AlStyleConfig.setFlagBit(&cfg, bit: 128, enabled: bVal)
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "strict") {
            cfg[10] = bVal ? 1 : 0
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "require_public_docs") {
            cfg[11] = bVal ? 1 : 0
        }
    }

    private static fun applyFormatBoolKey(_ src: Span<u8>, _ kLo: usize, _ kHi: usize, bVal: bool, cfg: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && kLo <= kHi && kHi <= src.count && cfg.count >= 16
    } {
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "sort_imports") {
            AlStyleConfig.setFlagBit(&cfg, bit: 1, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "no_trailing_semicolon")
            || AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "no_semicolons")
        {
            AlStyleConfig.setFlagBit(&cfg, bit: 2, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "no_blank_around_braces") {
            AlStyleConfig.setFlagBit(&cfg, bit: 4, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "no_trailing_whitespace") {
            AlStyleConfig.setFlagBit(&cfg, bit: 8, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, "trailing_newline") {
            AlStyleConfig.setFlagBit(&cfg, bit: 16, enabled: bVal)
            return true
        }
        false
    }

    private static fun findChar(_ src: Span<u8>, from lo: usize, to hi: usize, target: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var i: usize = lo
        for i < hi && src[i] != target invariant i >= lo && i <= hi limit hi - i {
            i += 1
        }
        i
    }

    private static fun parseConfigLine(_ src: Span<u8>, from lo: usize, to hi: usize, cfg: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && cfg.count >= 16
    } {
        let hashAt: usize = AlStyleConfig.findChar(src, from: lo, to: hi, target: 35)
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: hashAt)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: hashAt)
        if tLo >= tHi || src[tLo] == 91 {
            return
        }
        let eqAt: usize = AlStyleConfig.findChar(src, from: tLo, to: tHi, target: 61)
        if eqAt >= tHi {
            return
        }
        let kHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: eqAt)
        let vLo: usize = FormatHelpers.trimStart(src, from: eqAt + 1, to: tHi)
        if kHi <= tLo || vLo >= tHi {
            return
        }
        let uVal: u32 = AlStyleConfig.parseUint(src, from: vLo, to: tHi)
        if !AlStyleConfig.applyIntKey(src, tLo, kHi, val: uVal, &cfg) {
            AlStyleConfig.applyBoolKey(src, tLo, kHi, bVal: AlStyleConfig.parseBool(src, from: vLo, to: tHi), &cfg)
        }
    }

    /// Parses `.al-style.toml` bytes `src`, overriding matching fields in `cfg[0..16)`.
    pub static fun parseToml(_ src: Span<u8>, cfg: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cfg.count >= 16
    } {
        var cur: usize = 0
        for cur < src.count invariant cur <= src.count limit src.count - cur {
            let lineEnd: usize = AlStyleConfig.findChar(src, from: cur, to: src.count, target: 10)
            AlStyleConfig.parseConfigLine(src, from: cur, to: lineEnd, &cfg)
            cur = lineEnd < src.count ? lineEnd + 1 : src.count
        }
    }
}

test "AlStyleConfig parses TOML integer/bool keys, comments, and section headers" {
    var cfg = Span<u32>(stack: 16)
    cfg[0] = 4
    cfg[1] = 120
    cfg[3] = 500
    cfg[9] = 0
    let toml: Span<u8> = "[rules]\n# comment\nindent_width = 2\nline_length = 100\nsort_imports = true\nstrict = true\n"
    AlStyleConfig.parseToml(toml, &cfg)
    expect(cfg[0] == 2 && cfg[1] == 100 && cfg[3] == 500)
    expect((cfg[9] & 1) != 0 && cfg[10] == 1)
}
