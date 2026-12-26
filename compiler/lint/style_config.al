/// Formally verified `al.toml` (`[format]` & `[lint]`) configuration parser for the unified `al` formatter & linter (`proven`).
proven mod al.compiler.lint.style_config

use compiler.lint.format_helpers

/// `al.toml` `[format]`/`[lint]` parser filling the shared `cfg[0..16)` array used by both `AlFormatter` and `AlStyleLinter`.
///
/// Supported keys under `[format]`, `[lint]`, `[style]`, or `[rules]` (other sections such as
/// `[package]`, `[capabilities]`, `[dependencies]`, `[build]`, and `[bundle]` are ignored):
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

    private static fun findUnquotedHash(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var i: usize = lo
        var inQuote: bool = false
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let b: u8 = src[i]
            if b == 34 {
                inQuote = !inQuote
            } else if b == 35 && !inQuote {
                return i
            }
            i += 1
        }
        hi
    }

    private static fun parseUint(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if lo >= hi {
            return 0xFFFF_FFFF
        }
        var acc: u32 = 0
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if c >= 48 && c <= 57 {
                let d = (c - 48) as u32
                acc = acc <= 100_000 ? acc * 10 + d : 1_000_000
                i += 1
            } else {
                return 0xFFFF_FFFF
            }
        }
        acc
    }

    private static fun parseBoolCode(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if AlStyleConfig.keyEquals(src, from: lo, to: hi, b"true") || AlStyleConfig.keyEquals(src, from: lo, to: hi, b"1") {
            return 1
        }
        if AlStyleConfig.keyEquals(src, from: lo, to: hi, b"false") || AlStyleConfig.keyEquals(src, from: lo, to: hi, b"0") {
            return 0
        }
        2
    }

    private static fun setFlagBit(cfg: inout Span<u32>, bit: u32, enabled: bool)
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16
    } {
        cfg[9] = enabled ? (cfg[9] | bit) : (cfg[9] & (0xFFFF_FFFF ^ bit))
    }

    private static fun applyFormatIntKey(_ src: Span<u8>, _ kLo: usize, _ kHi: usize, val: u32, cfg: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && kLo <= kHi && kHi <= src.count && cfg.count >= 16
    } {
        let validPos: bool = val >= 1 && val <= 1_000_000
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"indent_width") {
            if val >= 1 && val <= 8 { cfg[0] = val }
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"line_length") {
            if validPos { cfg[1] = val }
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"max_blank_lines") {
            if val <= 16 { cfg[2] = val }
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"file_length") {
            if validPos { cfg[3] = val }
            return true
        }
        false
    }

    private static fun applyIntKey(_ src: Span<u8>, _ kLo: usize, _ kHi: usize, val: u32, cfg: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && kLo <= kHi && kHi <= src.count && cfg.count >= 16
    } {
        if AlStyleConfig.applyFormatIntKey(src, kLo, kHi, val: val, &cfg) { return true }
        let validPos: bool = val >= 1 && val <= 1_000_000
        let idx: usize = AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"function_body_length") ? 4
            : (AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"type_body_length") ? 5
            : (AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"cyclomatic_complexity") ? 6
            : (AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"nesting") ? 7
            : (AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"max_parameters") ? 8 : 99))))
        if idx < 16 {
            if validPos { cfg[idx] = val }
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
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"check_indentation") {
            AlStyleConfig.setFlagBit(&cfg, bit: 32, enabled: bVal)
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"strip_void_return") {
            AlStyleConfig.setFlagBit(&cfg, bit: 64, enabled: bVal)
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"no_trailing_comma") {
            AlStyleConfig.setFlagBit(&cfg, bit: 128, enabled: bVal)
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"strict") {
            cfg[10] = bVal ? 1 : 0
            return
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"require_public_docs") {
            cfg[11] = bVal ? 1 : 0
        }
    }

    private static fun applyFormatBoolKey(_ src: Span<u8>, _ kLo: usize, _ kHi: usize, bVal: bool, cfg: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && kLo <= kHi && kHi <= src.count && cfg.count >= 16
    } {
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"sort_imports") {
            AlStyleConfig.setFlagBit(&cfg, bit: 1, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"no_trailing_semicolon")
            || AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"no_semicolons")
        {
            AlStyleConfig.setFlagBit(&cfg, bit: 2, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"no_blank_around_braces") {
            AlStyleConfig.setFlagBit(&cfg, bit: 4, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"no_trailing_whitespace") {
            AlStyleConfig.setFlagBit(&cfg, bit: 8, enabled: bVal)
            return true
        }
        if AlStyleConfig.keyEquals(src, from: kLo, to: kHi, b"trailing_newline") {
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
        while i < hi && src[i] != target invariant i >= lo && i <= hi limit hi - i {
            i += 1
        }
        i
    }

    private static fun classifySection(_ src: Span<u8>, from lo: usize, to hi: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        let rb: usize = AlStyleConfig.findChar(src, from: lo, to: hi, target: 93)
        if rb >= hi || rb <= lo + 1 {
            return 2
        }
        let sLo: usize = FormatHelpers.trimStart(src, from: lo + 1, to: rb)
        let sHi: usize = FormatHelpers.trimEnd(src, from: sLo, to: rb)
        if AlStyleConfig.keyEquals(src, from: sLo, to: sHi, b"format")
            || AlStyleConfig.keyEquals(src, from: sLo, to: sHi, b"lint")
            || AlStyleConfig.keyEquals(src, from: sLo, to: sHi, b"style")
            || AlStyleConfig.keyEquals(src, from: sLo, to: sHi, b"rules")
        {
            return 1
        }
        2
    }

    private static fun applyKvLine(
        _ src: Span<u8>, _ tLo: usize, _ tHi: usize, cfg: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && cfg.count >= 16
    } {
        let eqAt: usize = AlStyleConfig.findChar(src, from: tLo, to: tHi, target: 61)
        if eqAt >= tHi { return }
        let kHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: eqAt)
        let vLo: usize = FormatHelpers.trimStart(src, from: eqAt + 1, to: tHi)
        if kHi <= tLo || vLo >= tHi { return }
        let uVal: u32 = AlStyleConfig.parseUint(src, from: vLo, to: tHi)
        if !AlStyleConfig.applyIntKey(src, tLo, kHi, val: uVal, &cfg) {
            let bCode: u32 = AlStyleConfig.parseBoolCode(src, from: vLo, to: tHi)
            if bCode <= 1 {
                AlStyleConfig.applyBoolKey(src, tLo, kHi, bVal: bCode == 1, &cfg)
            }
        }
    }

    private static fun parseConfigLine(_ src: Span<u8>, from lo: usize, to hi: usize, secKind: u32, cfg: inout Span<u32>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && cfg.count >= 16
    } {
        let hashAt: usize = AlStyleConfig.findUnquotedHash(src, from: lo, to: hi)
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: hashAt)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: hashAt)
        if tLo >= tHi { return secKind }
        if src[tLo] == 91 { return AlStyleConfig.classifySection(src, from: tLo, to: tHi) }
        if secKind != 2 { AlStyleConfig.applyKvLine(src, tLo, tHi, &cfg) }
        secKind
    }

    /// Parses `[format]` and `[lint]` sections from `al.toml` bytes `src`, overriding matching fields in `cfg[0..16)`.
    pub static fun parseToml(_ src: Span<u8>, cfg: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cfg.count >= 16
    } {
        var cur: usize = 0
        var secKind: u32 = 0
        while cur < src.count invariant cur <= src.count limit src.count - cur {
            let lineEnd: usize = AlStyleConfig.findChar(src, from: cur, to: src.count, target: 10)
            secKind = AlStyleConfig.parseConfigLine(src, from: cur, to: lineEnd, secKind: secKind, &cfg)
            cur = lineEnd < src.count ? lineEnd + 1 : src.count
        }
    }
}

test "AlStyleConfig parses [format]/[lint] from unified al.toml and ignores unrelated sections" {
    var cfg = Span<u32>(stack: 16)
    cfg[0] = 4
    cfg[1] = 120
    cfg[3] = 500
    cfg[9] = 0
    cfg[10] = 0
    let toml: Span<u8> = "[package]\nname = \"demo\"\nindent_width = 8\n\n[capabilities]\nstrict = true\n\n[format]\nindent_width = 2\nline_length = 100\nsort_imports = true\n\n[lint]\nrequire_public_docs = true\n"
    AlStyleConfig.parseToml(toml, &cfg)
    expect(cfg[0] == 2 && cfg[1] == 100 && cfg[3] == 500)
    expect((cfg[9] & 1) != 0 && cfg[10] == 0 && cfg[11] == 1)
}
