/// Pure-`al` `al-style` (`AlFormatter` + `AlStyleLinter` + `AlStyleConfig`) End-to-End Integration Suite.
mod test.al_style

use bootstrap.lint.format_helpers
use bootstrap.lint.formatter
use bootstrap.lint.style_config
use bootstrap.lint.style_linter

/// End-to-end verification helpers for `AlFormatter`, `AlStyleLinter`, and `AlStyleConfig`.
pub struct AlStyleSmoke {
    private static fun spansEqual(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize) -> bool {
        if lenA != lenB {
            return false
        }
        for i in 0..lenA {
            if i >= a.count || i >= b.count {
                return false
            }
            if a[i] != b[i] {
                return false
            }
        }
        true
    }

    private static fun testFormattingAndIdempotence(_ messy: Span<u8>, _ cfg: Span<u32>, out1: inout Span<u8>) -> usize {
        let len1: usize = AlFormatter.formatSource(messy, inout out1, cfg)
        if len1 == 0 || len1 > out1.count {
            return 0
        }
        var out2: Span<u8> = Span<u8>(stack: 1024)
        let len2: usize = AlFormatter.formatSource(out1[0..len1], inout out2, cfg)
        if !AlStyleSmoke.spansEqual(out1, lenA: len1, out2, lenB: len2) {
            return 0
        }
        let expected: Span<u8> = "mod demo\n\nuse a.mod\nuse b.mod\n\npub struct S {\n\n    pub fun f(_ a: u32, _ b: u32) {\n        let s: Str = \"keep  ,  ; -> void {}\"\n        let x: u32 = a +% b\n    }\n}\n"
        AlStyleSmoke.spansEqual(out1, lenA: len1, expected, lenB: expected.count) ? len1 : 0
    }

    private static fun testLintAndConfig(_ messy: Span<u8>, _ formatted: Span<u8>, cfg: inout Span<u32>) -> i32 {
        var dLines: Span<u32> = Span<u32>(stack: 64)
        var dCodes: Span<u32> = Span<u32>(stack: 64)
        if AlStyleLinter.lintSource(messy, cfg, inout dLines, inout dCodes) < 6 {
            return 6
        }
        if AlStyleLinter.lintSource(formatted, cfg, inout dLines, inout dCodes) != 0 {
            return 7
        }
        let toml: Span<u8> = "# al-style config\nindent_width = 2\nline_length = 24\nsort_imports = true\nstrip_void_return = false\n"
        AlStyleConfig.parseToml(toml, inout cfg)
        if cfg[0] != 2 || cfg[1] != 24 || (cfg[9] & 64) != 0 {
            return 8
        }
        if AlStyleLinter.lintSource(formatted, cfg, inout dLines, inout dCodes) == 0 {
            return 9
        }
        var tiny: Span<u8> = Span<u8>(stack: 8)
        AlFormatter.formatSource(messy, inout tiny, cfg) > 0 ? 0 : 10
    }

    pub static fun runAll() -> i32 {
        var cfg: Span<u32> = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(inout cfg)
        let messy: Span<u8> = "mod demo\n\nuse b.mod\nuse a.mod\nuse a.mod\n\n\npub struct S{\n\n  pub fun f(_ a: u32,_ b: u32) -> void{\n    let s: Str = \"keep  ,  ; -> void {}\"\n    let x: u32 = a +% b;   \n  }\n}\n"
        var out1: Span<u8> = Span<u8>(stack: 1024)
        let len1: usize = AlStyleSmoke.testFormattingAndIdempotence(messy, cfg, inout out1)
        if len1 == 0 {
            return 1
        }
        AlStyleSmoke.testLintAndConfig(messy, out1[0..len1], inout cfg)
    }
}

pub fun main() -> i32 { AlStyleSmoke.runAll() }
