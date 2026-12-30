/// Formally verified unified linter & style checker for `.al` files (`proven`, zero alloc, zero recursion).
proven mod al.compiler.lint.style_linter

use al.compiler.lint.style_linter_scan

use compiler.lint.format_helpers
use compiler.lint.format_helpers_emit
use compiler.lint.style_directives

/// `al` unified style & static linter (`AlStyleLinter`), driven by shared `cfg[0..16)`.
/// Codes: `1=line_length 2=file_length 3=fn_len 4=type_len 5=cc 6=nest 7=trail_ws 8=newline 9=blanks 10=semi 11=void 12=imports 13=indent 14=comma 15=todo 16=reason`.
pub struct AlStyleLinter {
    /// Maximum diagnostics counted per file (`4,000,000`, 4× raised).
    pub static fun maxDiagCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 4_000_000 } { 4_000_000 }
    /// Maximum tracked brace nesting depth (`256`, 4× raised).
    pub static fun maxNestDepth() -> usize spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }

    /// Fills `cfg[0..16)` with official `al` defaults (4sp/120col, 500/60/250/CC12, flexible braces, no `;`/`,`).
    pub static fun fillDefaultConfig(cfg: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16
    } {
        cfg[0] = 4
        cfg[1] = 120
        cfg[2] = 1
        cfg[3] = 500
        cfg[4] = 60
        cfg[5] = 250
        cfg[6] = 12
        cfg[7] = 4
        cfg[8] = 6
        cfg[9] = 251
        cfg[10] = 0
        cfg[11] = 0
        cfg[12] = 0
        cfg[13] = 0
        cfg[14] = 0
        cfg[15] = 0
    }

    private static fun recordDiag(diagLines: inout Span<u32>, diagCodes: inout Span<u32>, count: inout Span<usize>, line: u32, code: u32, suppressMask: u32)
    spec {
        effects no_alloc, no_recursion
        requires diagLines.count == diagCodes.count && count.count >= 1
    } {
        if (suppressMask & AlStyleDirectives.ruleBit(code)) != 0 {
            return
        }
        let idx: usize = count[0]
        if idx < diagLines.count {
            diagLines[idx] = line
            diagCodes[idx] = code
        }
        count[0] = idx < 4_000_000 ? idx + 1 : 4_000_000
    }

    private static fun checkOneLineFlagRule(
        _ cond: bool, lineNo: u32, code: u32, suppressMask: u32, diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        if cond {
            AlStyleLinter.recordDiag(&diagLines, &diagCodes, &dCount, line: lineNo, code: code, suppressMask: suppressMask)
        }
    }

    private static fun clampRange(_ v: usize, lo: usize, hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi
        ensures result >= lo && result <= hi
    } {
        (v <= hi && v >= lo) ? v : lo
    }

    private static fun checkLineStyleRules(
        _ src: Span<u8>, _ bounds: Span<usize>, lineNo: u32, _ cfg: Span<u32>, _ st: Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && bounds.count >= 6 && cfg.count >= 16 && st.count >= 21
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let lo: usize = AlStyleLinter.clampRange(bounds[0], lo: 0, hi: src.count)
        let cleanHi: usize = AlStyleLinter.clampRange(bounds[1], lo: lo, hi: src.count)
        let tLo: usize = AlStyleLinter.clampRange(bounds[2], lo: lo, hi: cleanHi)
        let tHi: usize = AlStyleLinter.clampRange(bounds[3], lo: tLo, hi: cleanHi)
        let cmtAt: usize = AlStyleLinter.clampRange(bounds[4], lo: tLo, hi: tHi)
        let codeHi: usize = AlStyleLinter.clampRange(bounds[5], lo: tLo, hi: cmtAt)
        let flags: u32 = cfg[9]
        let sup = (st[14] & 0xFFFF) as u32
        let hasSemi: bool = (flags & 2) != 0 && FormatHelpers.lineHasSemicolon(src, from: tLo, to: codeHi)
        AlStyleLinter.checkOneLineFlagRule(cfg[1] > 0 && cleanHi - lo > (cfg[1] as usize), lineNo: lineNo, code: 1, suppressMask: sup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 8) != 0 && tHi < cleanHi, lineNo: lineNo, code: 7, suppressMask: sup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule(hasSemi, lineNo: lineNo, code: 10, suppressMask: sup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 64) != 0 && AlStyleScan.lineHasRedundantVoid(src, from: tLo, to: codeHi, startParenDepth: st[20]), lineNo: lineNo, code: 11, suppressMask: sup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 128) != 0 && FormatEmit.lineHasTrailingComma(src, from: tLo, to: codeHi), lineNo: lineNo, code: 14, suppressMask: sup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule(cmtAt < tHi && AlStyleScan.lineHasTodoComment(src, from: cmtAt, to: tHi), lineNo: lineNo, code: 15, suppressMask: sup, &diagLines, &diagCodes, &dCount)
    }

    private static fun closeFnScope(
        lineNo: u32, suppressMask: u32, _ cfg: Span<u32>, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16 && st.count >= 16 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let fnLen: usize = (lineNo as usize) >= st[4] ? ((lineNo as usize) - st[4]) +% 1 : 0
        let basePlus1: usize = st[3] < 256 ? st[3] + 1 : 256
        let nest: usize = st[6] > basePlus1 ? st[6] - basePlus1 : 0
        let fnSup: u32 = suppressMask | ((st[15] & 0xFFFF) as u32)
        AlStyleLinter.checkOneLineFlagRule(cfg[4] > 0 && fnLen > (cfg[4] as usize), lineNo: st[4] as u32, code: 3, suppressMask: fnSup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule(cfg[6] > 0 && st[5] > (cfg[6] as usize), lineNo: st[4] as u32, code: 5, suppressMask: fnSup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule(cfg[7] > 0 && nest > (cfg[7] as usize), lineNo: st[4] as u32, code: 6, suppressMask: fnSup, &diagLines, &diagCodes, &dCount)
        st[2] = 0
        st[5] = 0
        st[6] = 0
        st[15] = 0
    }

    private static fun checkScopeClosings(
        lineNo: u32, suppressMask: u32, _ cfg: Span<u32>, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16 && st.count >= 16 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        if st[2] != 0 && st[0] <= st[3] {
            AlStyleLinter.closeFnScope(lineNo: lineNo, suppressMask: suppressMask, cfg, &st, &diagLines, &diagCodes, &dCount)
        }
        if st[7] != 0 && st[0] <= st[8] {
            let tyLen: usize = (lineNo as usize) >= st[9] ? ((lineNo as usize) - st[9]) +% 1 : 0
            AlStyleLinter.checkOneLineFlagRule(cfg[5] > 0 && tyLen > (cfg[5] as usize), lineNo: st[9] as u32, code: 4, suppressMask: suppressMask, &diagLines, &diagCodes, &dCount)
            st[7] = 0
        }
    }

    private static fun checkImportOrder(
        _ src: Span<u8>, from tLo: usize, to tHi: usize, lineNo: u32, suppressMask: u32, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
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
                AlStyleLinter.recordDiag(&diagLines, &diagCodes, &dCount, line: lineNo, code: 12, suppressMask: suppressMask)
            }
        }
        st[10] = 1
        st[11] = tLo
        st[12] = tHi
    }

    private static fun checkTabsAndIndent(
        _ src: Span<u8>, from lo: usize, to tLo: usize, lineNo: u32, indentWidth: usize, flags: u32, suppressMask: u32,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= tLo && tLo <= src.count && indentWidth >= 1 && indentWidth <= 8
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        if (flags & 32) == 0 {
            return
        }
        var hasTab = false
        for i in lo..tLo {
            if src[i] == 9 {
                hasTab = true
            }
        }
        let width: usize = tLo - lo
        let mask: usize = indentWidth == 4 ? 3 : (indentWidth == 2 ? 1 : (indentWidth == 8 ? 7 : 0))
        if hasTab || (width & mask) != 0 {
            AlStyleLinter.recordDiag(&diagLines, &diagCodes, &dCount, line: lineNo, code: 13, suppressMask: suppressMask)
        }
    }

    private static fun satAdd400k(_ a: usize, _ b: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 400_000
    } {
        let ca: usize = a <= 400_000 ? a : 400_000
        let cb: usize = b <= 400_000 ? b : 400_000
        ca + cb <= 400_000 ? ca + cb : 400_000
    }

    private static fun scanDecls(_ src: Span<u8>, from tLo: usize, to codeHi: usize, lineNo: u32, effMask: u32, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= src.count && st.count >= 16
    } {
        let depthBefore: usize = st[0] <= 256 ? st[0] : 256
        if st[7] == 0 && AlStyleScan.hasFunOrType(src, from: tLo, to: codeHi, checkType: true) {
            st[7] = 1
            st[8] = depthBefore
            st[9] = lineNo as usize
        }
        if st[2] == 0 && AlStyleScan.hasFunOrType(src, from: tLo, to: codeHi, checkType: false) {
            st[2] = 1
            st[3] = depthBefore
            st[4] = lineNo as usize
            st[5] = 1
            st[6] = depthBefore + 1
            st[15] = effMask as usize
        }
        if st[2] != 0 {
            st[5] = AlStyleLinter.satAdd400k(st[5], AlStyleScan.countDecisionPoints(src, from: tLo, to: codeHi))
        }
    }

    private static fun checkDocRule(
        _ src: Span<u8>, tLo: usize, tHi: usize, codeHi: usize, lineNo: u32, effMask: u32,
        reqDocs: bool, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= tHi && tHi <= src.count
        requires st.count >= 18 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let isPub: bool = codeHi > tLo && FormatEmit.startsWithPubDecl(src, from: tLo, to: codeHi)
        AlStyleLinter.checkOneLineFlagRule(reqDocs && isPub && st[16] == 0, lineNo: lineNo, code: 17, suppressMask: effMask, &diagLines, &diagCodes, &dCount)
        if codeHi == tLo && FormatEmit.startsWithDocComment(src, from: tLo, to: tHi) {
            st[16] = 1
        } else if codeHi > tLo && !FormatEmit.isStandaloneModifierLine(src, from: tLo, to: codeHi) {
            st[16] = 0
        }
    }

    private static fun checkMultilineCommaRule(
        _ src: Span<u8>, tLo: usize, codeHi: usize, lineNo: u32, effMask: u32,
        checkComma: bool, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= src.count
        requires st.count >= 18 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let isClose: bool = codeHi > tLo && FormatEmit.isClosingDelim(src[tLo])
        let prevLine: u32 = lineNo > 1 ? lineNo - 1 : 1
        AlStyleLinter.checkOneLineFlagRule(checkComma && st[17] != 0 && isClose, lineNo: prevLine, code: 14, suppressMask: effMask, &diagLines, &diagCodes, &dCount)
        if codeHi > tLo {
            st[17] = src[codeHi - 1] == 44 ? 1 : 0
        }
    }

    private static fun hasSubstrInLine(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str, patLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && patLen <= 128
    } {
        if patLen == 0 || hi - lo < patLen {
            return false
        }
        var i: usize = lo
        while i + patLen <= hi invariant i >= lo && i <= hi limit hi - lo {
            var ok = true
            for j in 0..patLen {
                if src[i + j] != (pat as *u8)[j] {
                    ok = false
                    break
                }
            }
            if ok {
                return true
            }
            i += 1
        }
        false
    }

    private static fun findDerivePos(_ src: Span<u8>, tLo: usize, codeHi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= src.count
    } {
        var i: usize = tLo
        while i + 8 <= codeHi invariant i >= tLo && i <= codeHi limit codeHi - tLo {
            if AlStyleLinter.hasSubstrInLine(src, from: i, to: i + 8, "@derive(", patLen: 8) {
                return i
            }
            i += 1
        }
        codeHi
    }

    /// Enforces protocol-vs-macro governance: flags `@derive(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet|Sendable|Identifiable)`.
    /// Only true layout/wire-format/AST macros (`Codable`, `Observable`) belong in `@derive(...)`.
    private static fun checkRedundantProtocolDerive(
        _ src: Span<u8>, tLo: usize, codeHi: usize, lineNo: u32, effMask: u32,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= src.count
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let dAt: usize = AlStyleLinter.findDerivePos(src, tLo: tLo, codeHi: codeHi)
        if dAt + 8 >= codeHi {
            return
        }
        let s: usize = dAt + 8
        let bad: bool = AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "Equatable", patLen: 9)
            || AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "Hashable", patLen: 8)
            || AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "CaseIterable", patLen: 12)
            || AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "RawRepresentable", patLen: 16)
            || AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "OptionSet", patLen: 9)
            || AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "Sendable", patLen: 8)
            || AlStyleLinter.hasSubstrInLine(src, from: s, to: codeHi, "Identifiable", patLen: 12)
        AlStyleLinter.checkOneLineFlagRule(bad, lineNo: lineNo, code: 18, suppressMask: effMask, &diagLines, &diagCodes, &dCount)
    }

    private static fun handleBlankLine(
        lineNo: u32, _ cfg: Span<u32>, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16 && st.count >= 20 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let bMask = (st[13] & 0xFFFF) as u32
        st[10] = 0
        st[1] = st[1] < 400 ? st[1] + 1 : 400
        if st[1] > (cfg[2] as usize) {
            AlStyleLinter.recordDiag(&diagLines, &diagCodes, &dCount, line: lineNo, code: 9, suppressMask: bMask)
        }
    }

    private static fun lintOneLine(
        _ src: Span<u8>, from lo: usize, to hi: usize, lineNo: u32, _ cfg: Span<u32>, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && cfg.count >= 16 && st.count >= 21
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let cleanHi: usize = (hi > lo && src[hi - 1] == 13) ? hi - 1 : hi
        if st[18] != 0 || st[19] != 0 {
            st[1] = 0
            FormatHelpers.scanMultilineState(src, from: lo, to: cleanHi, &st, tqSlot: 18, bcSlot: 19)
            return
        }
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: cleanHi)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cleanHi)
        if tLo >= tHi {
            AlStyleLinter.handleBlankLine(lineNo: lineNo, cfg, &st, &diagLines, &diagCodes, &dCount)
            return
        }
        st[1] = 0
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let codeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        let rawDir: u32 = AlStyleDirectives.parseAndStep(src, from: cmtAt, to: tHi, isTrailing: codeHi > tLo, &st, offset: 13)
        let effMask: u32 = rawDir & 0x22_FFFF
        AlStyleLinter.checkOneLineFlagRule(cfg[10] != 0 && (rawDir & 0x1_0000) != 0, lineNo: lineNo, code: 16, suppressMask: 0, &diagLines, &diagCodes, &dCount)
        let savedNext: usize = st[14]
        st[14] = effMask as usize
        let indentWidth: usize = (cfg[0] >= 1 && cfg[0] <= 8) ? (cfg[0] as usize) : 4
        AlStyleLinter.checkTabsAndIndent(src, from: lo, to: tLo, lineNo: lineNo, indentWidth: indentWidth, flags: cfg[9], suppressMask: effMask, &diagLines, &diagCodes, &dCount)
        var bounds: Span<usize> = Span<u64>(stack: 6)
        bounds[0] = lo
        bounds[1] = cleanHi
        bounds[2] = tLo
        bounds[3] = tHi
        bounds[4] = cmtAt
        bounds[5] = codeHi
        AlStyleLinter.checkDocRule(src, tLo: tLo, tHi: tHi, codeHi: codeHi, lineNo: lineNo, effMask: effMask, reqDocs: cfg[11] != 0, &st, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkRedundantProtocolDerive(src, tLo: tLo, codeHi: codeHi, lineNo: lineNo, effMask: effMask, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkMultilineCommaRule(src, tLo: tLo, codeHi: codeHi, lineNo: lineNo, effMask: effMask, checkComma: (cfg[9] & 128) != 0, &st, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkLineStyleRules(src, bounds, lineNo: lineNo, cfg, st, &diagLines, &diagCodes, &dCount)
        st[14] = savedNext
        if (cfg[9] & 1) != 0 && st[0] == 0 && FormatHelpers.startsWithUse(src, from: tLo, to: tHi) {
            AlStyleLinter.checkImportOrder(src, from: tLo, to: tHi, lineNo: lineNo, suppressMask: effMask, &st, &diagLines, &diagCodes, &dCount)
        } else {
            st[10] = 0
        }
        AlStyleLinter.scanDecls(src, from: tLo, to: codeHi, lineNo: lineNo, effMask: effMask, &st)
        AlStyleScan.updateBraceDepth(src, from: tLo, to: codeHi, &st)
        AlStyleLinter.checkScopeClosings(lineNo: lineNo, suppressMask: effMask, cfg, &st, &diagLines, &diagCodes, &dCount)
        FormatHelpers.scanMultilineState(src, from: tLo, to: codeHi, &st, tqSlot: 18, bcSlot: 19)
    }

    /// Runs all configured lint rules on `src`, honoring unified
    /// `// style:[ignore|disable|enable]:[this|next|file] [lint|format]? [rules]?` directives.
    pub static fun lintSource(_ src: Span<u8>, _ cfg: Span<u32>, diagLines: inout Span<u32>, diagCodes: inout Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cfg.count >= 16 && diagLines.count == diagCodes.count
    } {
        if src.count == 0 {
            return 0
        }
        var st = Span<usize>(stack: 21)
        var dCount = Span<usize>(stack: 1)
        var cur: usize = 0
        var lineNo: u32 = 0
        while cur < src.count invariant cur <= src.count limit src.count - cur {
            lineNo = lineNo < 40_000_000 ? lineNo + 1 : 40_000_000
            var endIdx: usize = cur
            while endIdx < src.count && src[endIdx] != 10 invariant endIdx >= cur && endIdx <= src.count limit src.count - endIdx {
                endIdx += 1
            }
            AlStyleLinter.lintOneLine(src, from: cur, to: endIdx, lineNo: lineNo, cfg, &st, &diagLines, &diagCodes, &dCount)
            cur = endIdx < src.count ? endIdx + 1 : src.count
        }
        let endSup = (st[13] & 0xFFFF) as u32
        AlStyleLinter.checkOneLineFlagRule(cfg[3] > 0 && (lineNo as usize) > (cfg[3] as usize), lineNo: lineNo, code: 2, suppressMask: endSup, &diagLines, &diagCodes, &dCount)
        AlStyleLinter.checkOneLineFlagRule((cfg[9] & 16) != 0 && src[src.count - 1] != 10, lineNo: lineNo, code: 8, suppressMask: endSup, &diagLines, &diagCodes, &dCount)
        dCount[0]
    }
}

/// Top-level C-ABI bootstrap entry point for unified `al` style & static linting.
pub fun styleLintSource(_ src: Span<u8>, _ cfg: Span<u32>, diagLines: inout Span<u32>, diagCodes: inout Span<u32>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 200_000_000 && cfg.count >= 16 && diagLines.count == diagCodes.count
} {
    AlStyleLinter.lintSource(src, cfg, &diagLines, &diagCodes)
}

test "AlStyleLinter passes clean source, flags missing newline, and enforces redundant_protocol_derive (code 18)" {
    var cfg: Span<u32> = [4, 120, 1, 500, 80, 300, 12, 4, 6, 127, 0, 0, 0, 0, 0, 0]
    var lines = Span<u32>(stack: 16)
    var codes = Span<u32>(stack: 16)
    let clean: Span<u8> = "mod m\npub fun ok() -> u64 {\n    1\n}\n"
    expect(styleLintSource(clean, cfg, &lines, &codes) == 0)
    let noNl: Span<u8> = "mod m\npub fun ok() -> u64 { 1 }"
    expect(styleLintSource(noNl, cfg, &lines, &codes) >= 1)
    let goodMacro: Span<u8> = "mod m\n@derive(Codable, Observable)\npub struct Model {\n    pub var x: u64\n}\n"
    expect(styleLintSource(goodMacro, cfg, &lines, &codes) == 0)
    let badProtoDerive: Span<u8> = "mod m\n@derive(Equatable)\npub struct Pt {\n    pub let x: u64\n}\n"
    expect(styleLintSource(badProtoDerive, cfg, &lines, &codes) == 1 && codes[0] == 18)
    let suppressed: Span<u8> = "mod m\n// style:ignore:next lint redundant_protocol_derive -- legacy test\n@derive(OptionSet)\npub struct F {\n    pub let rawValue: u64\n}\n"
    expect(styleLintSource(suppressed, cfg, &lines, &codes) == 0)
}
