/// Formally verified unified linter & style checker for `.al` files (`proven`, zero alloc, zero recursion).
proven mod al.bootstrap.lint.style_linter

use bootstrap.lint.format_helpers

/// Pure-`al` unified style & static linter (`AlStyleLinter`), driven by shared `cfg[0..16)`.
/// Rule codes: `1=line_length`, `2=file_length`, `3=function_body_length`, `4=type_body_length`,
/// `5=cyclomatic_complexity`, `6=nesting`, `7=trailing_whitespace`, `8=trailing_newline`,
/// `9=vertical_whitespace`, `10=redundant_semicolon`, `11=redundant_void_return`,
/// `12=unsorted_imports`, `13=indentation`, `15=todo_comment`.
pub struct AlStyleLinter {
    /// Fills `cfg[0..16)` with canonical `al-style` defaults matching `.swift-format` + `.swiftlint.yml`.
    pub fun fillDefaultConfig(mut cfg: Span<u32>)
    spec { effects no_alloc, no_recursion; requires cfg.count >= 16 } {
        cfg[0] = 4; cfg[1] = 120; cfg[2] = 1; cfg[3] = 500; cfg[4] = 80; cfg[5] = 300
        cfg[6] = 12; cfg[7] = 4; cfg[8] = 6; cfg[9] = 127; cfg[10] = 0; cfg[11] = 0
        cfg[12] = 0; cfg[13] = 0; cfg[14] = 0; cfg[15] = 0
    }

    private fun recordDiag(mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut count: Span<usize>, line: u32, code: u32)
    spec { effects no_alloc, no_recursion; requires diagLines.count == diagCodes.count && count.count >= 1 } {
        let idx: usize = count[0]
        if idx < diagLines.count { diagLines[idx] = line; diagCodes[idx] = code }
        count[0] = idx < 1_000_000 ? idx + 1 : 1_000_000
    }

    private fun matchWord3(_ src: Span<u8>, at lo: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        if hi - lo < 3 || src[lo] != b0 || src[lo + 1] != b1 || src[lo + 2] != b2 { return false }
        lo + 3 == hi || !FormatHelpers.isWordByte(src[lo + 3])
    }

    private fun matchWord4(_ src: Span<u8>, at lo: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        if hi - lo < 4 || src[lo] != b0 || src[lo + 1] != b1 || src[lo + 2] != b2 || src[lo + 3] != b3 { return false }
        lo + 4 == hi || !FormatHelpers.isWordByte(src[lo + 4])
    }

    private fun isStructAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i <= hi && hi <= src.count } {
        if i + 6 > hi { return false }
        let ok: bool = src[i] == 115 && src[i + 1] == 116 && src[i + 2] == 114 && src[i + 3] == 117
        let ok2: bool = ok && src[i + 4] == 99 && src[i + 5] == 116
        ok2 && (i + 6 == hi || !FormatHelpers.isWordByte(src[i + 6]))
    }

    private fun isActorAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i <= hi && hi <= src.count } {
        if i + 5 > hi { return false }
        let ok: bool = src[i] == 97 && src[i + 1] == 99 && src[i + 2] == 116 && src[i + 3] == 111 && src[i + 4] == 114
        ok && (i + 5 == hi || !FormatHelpers.isWordByte(src[i + 5]))
    }

    private fun isTypeKwAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i <= hi && hi <= src.count } {
        AlStyleLinter.matchWord4(src, at: i, to: hi, 101, 110, 117, 109)
            || AlStyleLinter.isStructAt(src, at: i, to: hi)
            || AlStyleLinter.isActorAt(src, at: i, to: hi)
    }

    private fun hasFunOrType(_ src: Span<u8>, from lo: usize, to hi: usize, checkType: bool) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if c == 34 || c == 39 {
                i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
            } else {
                let prevOk: bool = i == lo || !FormatHelpers.isWordByte(src[i - 1])
                let hit: bool = prevOk && (checkType ? AlStyleLinter.isTypeKwAt(src, at: i, to: hi) : AlStyleLinter.matchWord3(src, at: i, to: hi, 102, 117, 110))
                if hit { return true }
                i += 1
            }
        }
        false
    }

    private fun isDecisionWordAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i <= hi && hi <= src.count } {
        let isIf: bool = i + 2 <= hi && src[i] == 105 && src[i + 1] == 102 && (i + 2 == hi || !FormatHelpers.isWordByte(src[i + 2]))
        if isIf { return true }
        if AlStyleLinter.matchWord3(src, at: i, to: hi, 102, 111, 114) { return true }
        AlStyleLinter.matchWord4(src, at: i, to: hi, 99, 97, 115, 101)
    }

    private fun isLogicalOpAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i < hi && hi <= src.count } {
        if i + 1 >= hi { return false }
        (src[i] == 38 && src[i + 1] == 38) || (src[i] == 124 && src[i + 1] == 124)
    }

    private fun countDecisionPoints(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures  result <= hi - lo
    } {
        var pts: usize = 0; var i: usize = lo
        for i < hi invariant i >= lo && i <= hi && pts <= i - lo limit hi - i {
            let c: u8 = src[i]
            if c == 34 || c == 39 {
                i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
            } else if c == 63 {
                pts += 1; i += 1
            } else if AlStyleLinter.isLogicalOpAt(src, at: i, to: hi) {
                pts += 1; i += 2
            } else {
                let prevOk: bool = i == lo || !FormatHelpers.isWordByte(src[i - 1])
                if prevOk && AlStyleLinter.isDecisionWordAt(src, at: i, to: hi) { pts += 1 }
                i += 1
            }
        }
        pts
    }

    private fun lineHasRedundantVoid(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if c == 34 || c == 39 {
                i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
            } else if FormatHelpers.isRedundantVoidAt(src, at: i, to: hi) {
                return true
            } else { i += 1 }
        }
        false
    }

    private fun isTodoAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i <= hi && hi <= src.count } {
        i + 4 <= hi && src[i] == 84 && src[i + 1] == 79 && src[i + 2] == 68 && src[i + 3] == 79
    }

    private fun isFixmeAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && i <= hi && hi <= src.count } {
        i + 5 <= hi && src[i] == 70 && src[i + 1] == 73 && src[i + 2] == 88 && src[i + 3] == 77 && src[i + 4] == 69
    }

    private fun lineHasTodoComment(_ src: Span<u8>, from cmtAt: usize, to hi: usize) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count } {
        var i: usize = cmtAt
        for i + 4 <= hi invariant i >= cmtAt && i <= hi limit hi - i {
            if AlStyleLinter.isTodoAt(src, at: i, to: hi) || AlStyleLinter.isFixmeAt(src, at: i, to: hi) { return true }
            i += 1
        }
        false
    }

    private fun updateBraceDepth(_ src: Span<u8>, from lo: usize, to hi: usize, mut st: Span<usize>)
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && st.count >= 16 } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if c == 34 || c == 39 {
                i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
            } else {
                if c == 123 {
                    if st[0] < 64 { st[0] = st[0] + 1 }
                    if st[2] != 0 && st[0] > st[6] { st[6] = st[0] }
                } else if c == 125 && st[0] > 0 { st[0] = st[0] - 1 }
                i += 1
            }
        }
    }

    private fun checkOneLineFlagRule(
        _ cond: bool, lineNo: u32, code: u32, mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires diagLines.count == diagCodes.count && dCount.count >= 1 } {
        if cond { AlStyleLinter.recordDiag(mut diagLines, mut diagCodes, mut dCount, line: lineNo, code: code) }
    }

    private fun checkLineStyleRules(
        _ src: Span<u8>, from lo: usize, to cleanHi: usize, tLo: usize, tHi: usize, codeHi: usize, cmtAt: usize,
        lineNo: u32, _ cfg: Span<u32>, mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= tLo && tLo <= codeHi && codeHi <= cmtAt && cmtAt <= tHi && tHi <= cleanHi && cleanHi <= src.count
        requires cfg.count >= 16 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let flags: u32 = cfg[9]
        AlStyleLinter.checkOneLineFlagRule(cfg[1] > 0 && cleanHi - lo > (cfg[1] as usize), lineNo: lineNo, code: 1, mut diagLines, mut diagCodes, mut dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 8) != 0 && tHi < cleanHi, lineNo: lineNo, code: 7, mut diagLines, mut diagCodes, mut dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 2) != 0 && codeHi > tLo && src[codeHi - 1] == 59, lineNo: lineNo, code: 10, mut diagLines, mut diagCodes, mut dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 64) != 0 && AlStyleLinter.lineHasRedundantVoid(src, from: tLo, to: codeHi), lineNo: lineNo, code: 11, mut diagLines, mut diagCodes, mut dCount)
        AlStyleLinter.checkOneLineFlagRule(cmtAt < tHi && AlStyleLinter.lineHasTodoComment(src, from: cmtAt, to: tHi), lineNo: lineNo, code: 15, mut diagLines, mut diagCodes, mut dCount)
    }

    private fun closeFnScope(
        lineNo: u32, _ cfg: Span<u32>, mut st: Span<usize>,
        mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires cfg.count >= 16 && st.count >= 16 && diagLines.count == diagCodes.count && dCount.count >= 1 } {
        let fnLen: usize = (lineNo as usize) >= st[4] ? ((lineNo as usize) - st[4]) +% 1 : 0
        let basePlus1: usize = st[3] < 64 ? st[3] + 1 : 64
        let nest: usize = st[6] > basePlus1 ? st[6] - basePlus1 : 0
        AlStyleLinter.checkOneLineFlagRule(cfg[4] > 0 && fnLen > (cfg[4] as usize), lineNo: st[4] as u32, code: 3, mut diagLines, mut diagCodes, mut dCount)
        AlStyleLinter.checkOneLineFlagRule(cfg[6] > 0 && st[5] > (cfg[6] as usize), lineNo: st[4] as u32, code: 5, mut diagLines, mut diagCodes, mut dCount)
        AlStyleLinter.checkOneLineFlagRule(cfg[7] > 0 && nest > (cfg[7] as usize), lineNo: st[4] as u32, code: 6, mut diagLines, mut diagCodes, mut dCount)
        st[2] = 0; st[5] = 0; st[6] = 0
    }

    private fun checkScopeClosings(
        lineNo: u32, _ cfg: Span<u32>, mut st: Span<usize>,
        mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires cfg.count >= 16 && st.count >= 16 && diagLines.count == diagCodes.count && dCount.count >= 1 } {
        if st[2] != 0 && st[0] <= st[3] { AlStyleLinter.closeFnScope(lineNo: lineNo, cfg, mut st, mut diagLines, mut diagCodes, mut dCount) }
        if st[7] != 0 && st[0] <= st[8] {
            let tyLen: usize = (lineNo as usize) >= st[9] ? ((lineNo as usize) - st[9]) +% 1 : 0
            AlStyleLinter.checkOneLineFlagRule(cfg[5] > 0 && tyLen > (cfg[5] as usize), lineNo: st[9] as u32, code: 4, mut diagLines, mut diagCodes, mut dCount)
            st[7] = 0
        }
    }

    private fun checkImportOrder(
        _ src: Span<u8>, from tLo: usize, to tHi: usize, lineNo: u32, mut st: Span<usize>,
        mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && st.count >= 16
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        if st[10] != 0 {
            let pLo: usize = st[11] <= src.count ? st[11] : src.count
            let pHi: usize = (st[12] <= src.count && st[12] >= pLo) ? st[12] : pLo
            if FormatHelpers.compareRanges(src, pLo, pHi, tLo, tHi) > 0 {
                AlStyleLinter.recordDiag(mut diagLines, mut diagCodes, mut dCount, line: lineNo, code: 12)
            }
        }
        st[10] = 1; st[11] = tLo; st[12] = tHi
    }

    private fun checkTabsAndIndent(
        _ src: Span<u8>, from lo: usize, to tLo: usize, lineNo: u32, indentWidth: usize, flags: u32,
        mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= tLo && tLo <= src.count && indentWidth >= 1 && indentWidth <= 8
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        if (flags & 32) == 0 { return }
        var hasTab: bool = false
        for i in lo..tLo { if src[i] == 9 { hasTab = true } }
        let width: usize = tLo - lo
        let mask: usize = indentWidth == 4 ? 3 : (indentWidth == 2 ? 1 : (indentWidth == 8 ? 7 : 0))
        if hasTab || (width & mask) != 0 {
            AlStyleLinter.recordDiag(mut diagLines, mut diagCodes, mut dCount, line: lineNo, code: 13)
        }
    }

    private fun satAdd100k(_ a: usize, _ b: usize) -> usize
    spec { effects no_alloc, no_recursion; ensures result <= 100_000 } {
        let ca: usize = a <= 100_000 ? a : 100_000
        let cb: usize = b <= 100_000 ? b : 100_000
        ca + cb <= 100_000 ? ca + cb : 100_000
    }

    private fun scanDecls(_ src: Span<u8>, from tLo: usize, to codeHi: usize, lineNo: u32, mut st: Span<usize>)
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= src.count && st.count >= 16 } {
        let depthBefore: usize = st[0] <= 64 ? st[0] : 64
        if st[7] == 0 && AlStyleLinter.hasFunOrType(src, from: tLo, to: codeHi, checkType: true) {
            st[7] = 1; st[8] = depthBefore; st[9] = lineNo as usize
        }
        if st[2] == 0 && AlStyleLinter.hasFunOrType(src, from: tLo, to: codeHi, checkType: false) {
            st[2] = 1; st[3] = depthBefore; st[4] = lineNo as usize; st[5] = 1; st[6] = depthBefore + 1
        }
        if st[2] != 0 {
            st[5] = AlStyleLinter.satAdd100k(st[5], AlStyleLinter.countDecisionPoints(src, from: tLo, to: codeHi))
        }
    }

    private fun lintOneLine(
        _ src: Span<u8>, from lo: usize, to hi: usize, lineNo: u32, _ cfg: Span<u32>, mut st: Span<usize>,
        mut diagLines: Span<u32>, mut diagCodes: Span<u32>, mut dCount: Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && cfg.count >= 16 && st.count >= 16
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let cleanHi: usize = (hi > lo && src[hi - 1] == 13) ? hi - 1 : hi
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: cleanHi)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cleanHi)
        if tLo >= tHi {
            st[10] = 0; st[1] = st[1] < 100 ? st[1] + 1 : 100
            if st[1] > (cfg[2] as usize) {
                AlStyleLinter.recordDiag(mut diagLines, mut diagCodes, mut dCount, line: lineNo, code: 9)
            }
            return
        }
        st[1] = 0
        let indentWidth: usize = (cfg[0] >= 1 && cfg[0] <= 8) ? (cfg[0] as usize) : 4
        AlStyleLinter.checkTabsAndIndent(src, from: lo, to: tLo, lineNo: lineNo, indentWidth: indentWidth, flags: cfg[9], mut diagLines, mut diagCodes, mut dCount)
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let codeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        AlStyleLinter.checkLineStyleRules(src, from: lo, to: cleanHi, tLo: tLo, tHi: tHi, codeHi: codeHi, cmtAt: cmtAt, lineNo: lineNo, cfg, mut diagLines, mut diagCodes, mut dCount)
        if (cfg[9] & 1) != 0 && st[0] == 0 && FormatHelpers.startsWithUse(src, from: tLo, to: tHi) {
            AlStyleLinter.checkImportOrder(src, from: tLo, to: tHi, lineNo: lineNo, mut st, mut diagLines, mut diagCodes, mut dCount)
        } else { st[10] = 0 }
        AlStyleLinter.scanDecls(src, from: tLo, to: codeHi, lineNo: lineNo, mut st)
        AlStyleLinter.updateBraceDepth(src, from: tLo, to: codeHi, mut st)
        AlStyleLinter.checkScopeClosings(lineNo: lineNo, cfg, mut st, mut diagLines, mut diagCodes, mut dCount)
    }

    /// Runs all configured lint rules on `src`, writing `(line, ruleCode)` pairs into `diagLines`/`diagCodes`
    /// and returning total violation count.
    pub fun lintSource(_ src: Span<u8>, _ cfg: Span<u32>, mut diagLines: Span<u32>, mut diagCodes: Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && cfg.count >= 16 && diagLines.count == diagCodes.count } {
        if src.count == 0 { return 0 }
        var st: Span<usize> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var dCount: Span<usize> = [0]
        var cur: usize = 0; var lineNo: u32 = 0
        for cur < src.count invariant cur <= src.count limit src.count - cur {
            lineNo = lineNo < 10_000_000 ? lineNo + 1 : 10_000_000
            var endIdx: usize = cur
            for endIdx < src.count && src[endIdx] != 10 invariant endIdx >= cur && endIdx <= src.count limit src.count - endIdx { endIdx += 1 }
            AlStyleLinter.lintOneLine(src, from: cur, to: endIdx, lineNo: lineNo, cfg, mut st, mut diagLines, mut diagCodes, mut dCount)
            cur = endIdx < src.count ? endIdx + 1 : src.count
        }
        if cfg[3] > 0 && (lineNo as usize) > (cfg[3] as usize) {
            AlStyleLinter.recordDiag(mut diagLines, mut diagCodes, mut dCount, line: lineNo, code: 2)
        }
        if (cfg[9] & 16) != 0 && src[src.count - 1] != 10 {
            AlStyleLinter.recordDiag(mut diagLines, mut diagCodes, mut dCount, line: lineNo, code: 8)
        }
        dCount[0]
    }
}

/// Top-level C-ABI bootstrap entry point for unified pure-`al` style & static linting.
pub fun al_style_lint_source(_ src: Span<u8>, _ cfg: Span<u32>, mut diagLines: Span<u32>, mut diagCodes: Span<u32>) -> usize
spec { effects no_alloc, no_recursion; requires src.count <= 200_000_000 && cfg.count >= 16 && diagLines.count == diagCodes.count } {
    AlStyleLinter.lintSource(src, cfg, mut diagLines, mut diagCodes)
}
