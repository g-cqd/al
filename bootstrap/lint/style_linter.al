/// Formally verified unified linter & style checker for `.al` files (`proven`, zero alloc, zero recursion).
// style:disable:file lint file_length -- unified 17-rule pure-al linter; split tracked
proven mod al.bootstrap.lint.style_linter

use bootstrap.lint.format_helpers
use bootstrap.lint.style_directives

/// Pure-`al` unified style & static linter (`AlStyleLinter`), driven by shared `cfg[0..16)`.
/// Codes: `1=line_length 2=file_length 3=fn_len 4=type_len 5=cc 6=nest 7=trail_ws 8=newline 9=blanks 10=semi 11=void 12=imports 13=indent 14=comma 15=todo 16=reason`.
pub struct AlStyleLinter {
    /// Fills `cfg[0..16)` with official `al` defaults (4sp/120col, 350/60/250/CC12, flexible braces, no `;`/`,`).
    pub static fun fillDefaultConfig(cfg: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16
    } {
        cfg[0] = 4
        cfg[1] = 120
        cfg[2] = 1
        cfg[3] = 350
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
        count[0] = idx < 1_000_000 ? idx + 1 : 1_000_000
    }

    private static fun matchWord3(_ src: Span<u8>, at lo: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < 3 || src[lo] != b0 || src[lo + 1] != b1 || src[lo + 2] != b2 {
            return false
        }
        lo + 3 == hi || !FormatHelpers.isWordByte(src[lo + 3])
    }
    private static fun matchWord4(_ src: Span<u8>, at lo: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if hi - lo < 4 || src[lo] != b0 || src[lo + 1] != b1 || src[lo + 2] != b2 || src[lo + 3] != b3 {
            return false
        }
        lo + 4 == hi || !FormatHelpers.isWordByte(src[lo + 4])
    }
    private static fun isStructAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if i + 6 > hi {
            return false
        }
        let ok: bool = src[i] == 115 && src[i + 1] == 116 && src[i + 2] == 114 && src[i + 3] == 117 && src[i + 4] == 99 && src[i + 5] == 116
        ok && (i + 6 == hi || !FormatHelpers.isWordByte(src[i + 6]))
    }
    private static fun isActorAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if i + 5 > hi {
            return false
        }
        let ok: bool = src[i] == 97 && src[i + 1] == 99 && src[i + 2] == 116 && src[i + 3] == 111 && src[i + 4] == 114
        ok && (i + 5 == hi || !FormatHelpers.isWordByte(src[i + 5]))
    }
    private static fun isTypeKwAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        AlStyleLinter.matchWord4(src, at: i, to: hi, 101, 110, 117, 109) || AlStyleLinter.isStructAt(src, at: i, to: hi) || AlStyleLinter.isActorAt(src, at: i, to: hi)
    }

    private static fun hasFunOrType(_ src: Span<u8>, from lo: usize, to hi: usize, checkType: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                let prevOk: bool = i == lo || !FormatHelpers.isWordByte(src[i - 1])
                let hit: bool = prevOk && (checkType ? AlStyleLinter.isTypeKwAt(src, at: i, to: hi) : AlStyleLinter.matchWord3(src, at: i, to: hi, 102, 117, 110))
                if hit {
                    return true
                }
                i += 1
            }
        }
        false
    }

    private static fun isDecisionWordAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        let isIf: bool = i + 2 <= hi && src[i] == 105 && src[i + 1] == 102 && (i + 2 == hi || !FormatHelpers.isWordByte(src[i + 2]))
        if isIf {
            return true
        }
        if AlStyleLinter.matchWord3(src, at: i, to: hi, 102, 111, 114) {
            return true
        }
        AlStyleLinter.matchWord4(src, at: i, to: hi, 99, 97, 115, 101)
    }

    private static fun isLogicalOpAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count
    } {
        if i + 1 >= hi {
            return false
        }
        (src[i] == 38 && src[i + 1] == 38) || (src[i] == 124 && src[i + 1] == 124)
    }

    private static fun countDecisionPoints(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result <= hi - lo
    } {
        var pts: usize = 0
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi && pts <= i - lo limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if src[i] == 63 {
                pts += 1
                i += 1
            } else if AlStyleLinter.isLogicalOpAt(src, at: i, to: hi) {
                pts += 1
                i += 2
            } else {
                let prevOk: bool = i == lo || !FormatHelpers.isWordByte(src[i - 1])
                if prevOk && AlStyleLinter.isDecisionWordAt(src, at: i, to: hi) {
                    pts += 1
                }
                i += 1
            }
        }
        pts
    }

    private static fun lineHasRedundantVoid(_ src: Span<u8>, from lo: usize, to hi: usize, startParenDepth: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else if FormatHelpers.isReturnVoidAt(src, from: lo, at: i, to: hi, startParenDepth: startParenDepth) {
                return true
            }
            else {
                i += 1
            }
        }
        false
    }

    private static fun isTodoAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        i + 4 <= hi && src[i] == 84 && src[i + 1] == 79 && src[i + 2] == 68 && src[i + 3] == 79
    }
    private static fun isFixmeAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        i + 5 <= hi && src[i] == 70 && src[i + 1] == 73 && src[i + 2] == 88 && src[i + 3] == 77 && src[i + 4] == 69
    }
    private static fun lineHasTodoComment(_ src: Span<u8>, from cmtAt: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cmtAt <= hi && hi <= src.count
    } {
        var i: usize = cmtAt
        for i + 4 <= hi invariant i >= cmtAt && i <= hi limit hi - i {
            if AlStyleLinter.isTodoAt(src, at: i, to: hi) || AlStyleLinter.isFixmeAt(src, at: i, to: hi) {
                return true
            }
            i += 1
        }
        false
    }

    private static fun applyParenDepthByte(_ c: u8, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 21
    } {
        if c == 40 || c == 91 {
            if st[20] < 64 {
                st[20] = st[20] + 1
            }
        }
        else if (c == 41 || c == 93) && st[20] > 0 {
            st[20] = st[20] - 1
        }
    }

    private static fun applyDepthByte(_ c: u8, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 21
    } {
        if c == 123 {
            if st[0] < 64 {
                st[0] = st[0] + 1
            }
            if st[2] != 0 && st[0] > st[6] {
                st[6] = st[0]
            }
        } else if c == 125 && st[0] > 0 {
            st[0] = st[0] - 1
        }
        else {
            AlStyleLinter.applyParenDepthByte(c, inout st)
        }
    }

    private static fun updateBraceDepth(_ src: Span<u8>, from lo: usize, to hi: usize, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && st.count >= 21
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                AlStyleLinter.applyDepthByte(src[i], inout st)
                i += 1
            }
        }
    }

    private static fun checkOneLineFlagRule(
        _ cond: bool, lineNo: u32, code: u32, suppressMask: u32, diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        if cond {
            AlStyleLinter.recordDiag(inout diagLines, inout diagCodes, inout dCount, line: lineNo, code: code, suppressMask: suppressMask)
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
        let sup: u32 = (st[14] & 0xFFFF) as u32
        let hasSemi: bool = (flags & 2) != 0 && FormatHelpers.lineHasSemicolon(src, from: tLo, to: codeHi)
        AlStyleLinter.checkOneLineFlagRule(cfg[1] > 0 && cleanHi - lo > (cfg[1] as usize), lineNo: lineNo, code: 1, suppressMask: sup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 8) != 0 && tHi < cleanHi, lineNo: lineNo, code: 7, suppressMask: sup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule(hasSemi, lineNo: lineNo, code: 10, suppressMask: sup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 64) != 0 && AlStyleLinter.lineHasRedundantVoid(src, from: tLo, to: codeHi, startParenDepth: st[20]), lineNo: lineNo, code: 11, suppressMask: sup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule((flags & 128) != 0 && FormatHelpers.lineHasTrailingComma(src, from: tLo, to: codeHi), lineNo: lineNo, code: 14, suppressMask: sup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule(cmtAt < tHi && AlStyleLinter.lineHasTodoComment(src, from: cmtAt, to: tHi), lineNo: lineNo, code: 15, suppressMask: sup, inout diagLines, inout diagCodes, inout dCount)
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
        let basePlus1: usize = st[3] < 64 ? st[3] + 1 : 64
        let nest: usize = st[6] > basePlus1 ? st[6] - basePlus1 : 0
        let fnSup: u32 = suppressMask | ((st[15] & 0xFFFF) as u32)
        AlStyleLinter.checkOneLineFlagRule(cfg[4] > 0 && fnLen > (cfg[4] as usize), lineNo: st[4] as u32, code: 3, suppressMask: fnSup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule(cfg[6] > 0 && st[5] > (cfg[6] as usize), lineNo: st[4] as u32, code: 5, suppressMask: fnSup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule(cfg[7] > 0 && nest > (cfg[7] as usize), lineNo: st[4] as u32, code: 6, suppressMask: fnSup, inout diagLines, inout diagCodes, inout dCount)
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
            AlStyleLinter.closeFnScope(lineNo: lineNo, suppressMask: suppressMask, cfg, inout st, inout diagLines, inout diagCodes, inout dCount)
        }
        if st[7] != 0 && st[0] <= st[8] {
            let tyLen: usize = (lineNo as usize) >= st[9] ? ((lineNo as usize) - st[9]) +% 1 : 0
            AlStyleLinter.checkOneLineFlagRule(cfg[5] > 0 && tyLen > (cfg[5] as usize), lineNo: st[9] as u32, code: 4, suppressMask: suppressMask, inout diagLines, inout diagCodes, inout dCount)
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
                AlStyleLinter.recordDiag(inout diagLines, inout diagCodes, inout dCount, line: lineNo, code: 12, suppressMask: suppressMask)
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
        var hasTab: bool = false
        for i in lo..tLo {
            if src[i] == 9 {
                hasTab = true
            }
        }
        let width: usize = tLo - lo
        let mask: usize = indentWidth == 4 ? 3 : (indentWidth == 2 ? 1 : (indentWidth == 8 ? 7 : 0))
        if hasTab || (width & mask) != 0 {
            AlStyleLinter.recordDiag(inout diagLines, inout diagCodes, inout dCount, line: lineNo, code: 13, suppressMask: suppressMask)
        }
    }

    private static fun satAdd100k(_ a: usize, _ b: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 100_000
    } {
        let ca: usize = a <= 100_000 ? a : 100_000
        let cb: usize = b <= 100_000 ? b : 100_000
        ca + cb <= 100_000 ? ca + cb : 100_000
    }

    private static fun scanDecls(_ src: Span<u8>, from tLo: usize, to codeHi: usize, lineNo: u32, effMask: u32, st: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= src.count && st.count >= 16
    } {
        let depthBefore: usize = st[0] <= 64 ? st[0] : 64
        if st[7] == 0 && AlStyleLinter.hasFunOrType(src, from: tLo, to: codeHi, checkType: true) {
            st[7] = 1
            st[8] = depthBefore
            st[9] = lineNo as usize
        }
        if st[2] == 0 && AlStyleLinter.hasFunOrType(src, from: tLo, to: codeHi, checkType: false) {
            st[2] = 1
            st[3] = depthBefore
            st[4] = lineNo as usize
            st[5] = 1
            st[6] = depthBefore + 1
            st[15] = effMask as usize
        }
        if st[2] != 0 {
            st[5] = AlStyleLinter.satAdd100k(st[5], AlStyleLinter.countDecisionPoints(src, from: tLo, to: codeHi))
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
        let isPub: bool = codeHi > tLo && FormatHelpers.startsWithPubDecl(src, from: tLo, to: codeHi)
        AlStyleLinter.checkOneLineFlagRule(reqDocs && isPub && st[16] == 0, lineNo: lineNo, code: 17, suppressMask: effMask, inout diagLines, inout diagCodes, inout dCount)
        if codeHi == tLo && FormatHelpers.startsWithDocComment(src, from: tLo, to: tHi) {
            st[16] = 1
        } else if codeHi > tLo && !FormatHelpers.isStandaloneModifierLine(src, from: tLo, to: codeHi) {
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
        let isClose: bool = codeHi > tLo && FormatHelpers.isClosingDelim(src[tLo])
        let prevLine: u32 = lineNo > 1 ? lineNo - 1 : 1
        AlStyleLinter.checkOneLineFlagRule(checkComma && st[17] != 0 && isClose, lineNo: prevLine, code: 14, suppressMask: effMask, inout diagLines, inout diagCodes, inout dCount)
        if codeHi > tLo {
            st[17] = src[codeHi - 1] == 44 ? 1 : 0
        }
    }

    private static fun handleBlankLine(
        lineNo: u32, _ cfg: Span<u32>, st: inout Span<usize>,
        diagLines: inout Span<u32>, diagCodes: inout Span<u32>, dCount: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 16 && st.count >= 20 && diagLines.count == diagCodes.count && dCount.count >= 1
    } {
        let bMask: u32 = (st[13] & 0xFFFF) as u32
        st[10] = 0
        st[1] = st[1] < 100 ? st[1] + 1 : 100
        if st[1] > (cfg[2] as usize) {
            AlStyleLinter.recordDiag(inout diagLines, inout diagCodes, inout dCount, line: lineNo, code: 9, suppressMask: bMask)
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
            FormatHelpers.scanMultilineState(src, from: lo, to: cleanHi, inout st, tqSlot: 18, bcSlot: 19)
            return
        }
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: cleanHi)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cleanHi)
        if tLo >= tHi {
            AlStyleLinter.handleBlankLine(lineNo: lineNo, cfg, inout st, inout diagLines, inout diagCodes, inout dCount)
            return
        }
        st[1] = 0
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let codeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        let rawDir: u32 = AlStyleDirectives.parseAndStep(src, from: cmtAt, to: tHi, isTrailing: codeHi > tLo, inout st, offset: 13)
        let effMask: u32 = rawDir & 0x2_FFFF
        AlStyleLinter.checkOneLineFlagRule(cfg[10] != 0 && (rawDir & 0x1_0000) != 0, lineNo: lineNo, code: 16, suppressMask: 0, inout diagLines, inout diagCodes, inout dCount)
        let savedNext: usize = st[14]
        st[14] = effMask as usize
        let indentWidth: usize = (cfg[0] >= 1 && cfg[0] <= 8) ? (cfg[0] as usize) : 4
        AlStyleLinter.checkTabsAndIndent(src, from: lo, to: tLo, lineNo: lineNo, indentWidth: indentWidth, flags: cfg[9], suppressMask: effMask, inout diagLines, inout diagCodes, inout dCount)
        var bounds: Span<usize> = Span<u64>(stack: 6)
        bounds[0] = lo
        bounds[1] = cleanHi
        bounds[2] = tLo
        bounds[3] = tHi
        bounds[4] = cmtAt
        bounds[5] = codeHi
        AlStyleLinter.checkDocRule(src, tLo: tLo, tHi: tHi, codeHi: codeHi, lineNo: lineNo, effMask: effMask, reqDocs: cfg[11] != 0, inout st, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkMultilineCommaRule(src, tLo: tLo, codeHi: codeHi, lineNo: lineNo, effMask: effMask, checkComma: (cfg[9] & 128) != 0, inout st, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkLineStyleRules(src, bounds, lineNo: lineNo, cfg, st, inout diagLines, inout diagCodes, inout dCount)
        st[14] = savedNext
        if (cfg[9] & 1) != 0 && st[0] == 0 && FormatHelpers.startsWithUse(src, from: tLo, to: tHi) {
            AlStyleLinter.checkImportOrder(src, from: tLo, to: tHi, lineNo: lineNo, suppressMask: effMask, inout st, inout diagLines, inout diagCodes, inout dCount)
        } else {
            st[10] = 0
        }
        AlStyleLinter.scanDecls(src, from: tLo, to: codeHi, lineNo: lineNo, effMask: effMask, inout st)
        AlStyleLinter.updateBraceDepth(src, from: tLo, to: codeHi, inout st)
        AlStyleLinter.checkScopeClosings(lineNo: lineNo, suppressMask: effMask, cfg, inout st, inout diagLines, inout diagCodes, inout dCount)
        FormatHelpers.scanMultilineState(src, from: tLo, to: codeHi, inout st, tqSlot: 18, bcSlot: 19)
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
        var st: Span<usize> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var dCount: Span<usize> = [0]
        var cur: usize = 0
        var lineNo: u32 = 0
        for cur < src.count invariant cur <= src.count limit src.count - cur {
            lineNo = lineNo < 10_000_000 ? lineNo + 1 : 10_000_000
            var endIdx: usize = cur
            for endIdx < src.count && src[endIdx] != 10 invariant endIdx >= cur && endIdx <= src.count limit src.count - endIdx {
                endIdx += 1
            }
            AlStyleLinter.lintOneLine(src, from: cur, to: endIdx, lineNo: lineNo, cfg, inout st, inout diagLines, inout diagCodes, inout dCount)
            cur = endIdx < src.count ? endIdx + 1 : src.count
        }
        let endSup: u32 = (st[13] & 0xFFFF) as u32
        AlStyleLinter.checkOneLineFlagRule(cfg[3] > 0 && (lineNo as usize) > (cfg[3] as usize), lineNo: lineNo, code: 2, suppressMask: endSup, inout diagLines, inout diagCodes, inout dCount)
        AlStyleLinter.checkOneLineFlagRule((cfg[9] & 16) != 0 && src[src.count - 1] != 10, lineNo: lineNo, code: 8, suppressMask: endSup, inout diagLines, inout diagCodes, inout dCount)
        dCount[0]
    }
}

/// Top-level C-ABI bootstrap entry point for unified pure-`al` style & static linting.
pub fun al_style_lint_source(_ src: Span<u8>, _ cfg: Span<u32>, diagLines: inout Span<u32>, diagCodes: inout Span<u32>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 200_000_000 && cfg.count >= 16 && diagLines.count == diagCodes.count
} {
    AlStyleLinter.lintSource(src, cfg, inout diagLines, inout diagCodes)
}
