/// Formally verified canonical source formatter for `.al` files (`proven`, zero alloc, zero recursion).
proven mod al.bootstrap.lint.formatter

use bootstrap.lint.format_helpers
use bootstrap.lint.style_directives

/// Pure-`al` canonical source formatter (`AlFormatter`), unified with `AlStyleLinter` via shared `cfg: Span<u32>`.
pub struct AlFormatter {
    /// Finds the index of the next `\n` (`10`) in `src[from..src.count)`, or `src.count` if none.
    pub fun findLineEnd(_ src: Span<u8>, from lo: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= src.count
        ensures result >= lo && result <= src.count
    } {
        var i: usize = lo
        for i < src.count && src[i] != 10 invariant i >= lo && i <= src.count limit src.count - i { i += 1 }
        i
    }

    private fun isTripleAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        i + 2 < hi && src[i] == 34 && src[i + 1] == 34 && src[i + 2] == 34
    }

    /// Scans `src[lo..hi)` for `"""` toggles, stopping at `//` comments and skipping single-line literals.
    pub fun scanTripleQuotes(_ src: Span<u8>, from lo: usize, to hi: usize, mut state: Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if i + 2 < hi && c == 34 && src[i + 1] == 34 && src[i + 2] == 34 {
                state[2] = state[2] == 0 ? 1 : 0
                i += 3
            } else if state[2] == 0 && (c == 34 || c == 39) {
                i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
            } else { i += 1 }
        }
    }

    /// Scans `src[lo..hi)` for `/*` and `*/` outside string/char literals, updating `state[3]` (`inBlockComment`).
    pub fun scanBlockCommentToggle(_ src: Span<u8>, from lo: usize, to hi: usize, mut state: Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10
    } {
        var i: usize = lo
        for i + 1 < hi invariant i >= lo && i <= hi limit hi - i {
            let c0: u8 = src[i]
            let c1: u8 = src[i + 1]
            if state[3] != 0 {
                if c0 == 42 && c1 == 47 {
                    state[3] = 0
                    i += 2
                } else { i += 1 }
            } else if c0 == 34 || c0 == 39 {
                i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi)
            } else if c0 == 47 && c1 == 47 { return }
            else if c0 == 47 && c1 == 42 {
                state[3] = 1
                i += 2
            }
            else { i += 1 }
        }
    }

    private fun applyDelimiterByte(_ c: u8, mut state: Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 10
    } {
        if c == 123 { state[0] = state[0] < 64 ? state[0] + 1 : 64 }
        else if c == 125 { if state[0] > 0 { state[0] -= 1 } }
        else if c == 40 || c == 91 { state[1] = state[1] < 64 ? state[1] + 1 : 64 }
        else if c == 41 || c == 93 { if state[1] > 0 { state[1] -= 1 } }
    }

    /// Updates `state[0]` (`braceDepth`) and `state[1]` (`parenDepth`) across code range `src[lo..hi)`.
    pub fun updateDepths(_ src: Span<u8>, from lo: usize, to hi: usize, mut state: Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10
    } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            let c: u8 = src[i]
            if c == 34 || c == 39 { i = FormatHelpers.scanQuotedLiteral(src, from: i, to: hi) }
            else {
                AlFormatter.applyDelimiterByte(c, mut state)
                i += 1
            }
        }
    }

    private fun clampPos(_ v: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 500_000_000
    } { v <= 500_000_000 ? v : 500_000_000 }

    private fun resolveIndentWidth(_ raw: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 8
    } { (raw >= 1 && raw <= 8) ? (raw as usize) : 4 }

    private fun computeLineSpaces(_ src: Span<u8>, from lo: usize, to hi: usize, _ state: Span<usize>, indentWidth: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && indentWidth >= 1 && indentWidth <= 8
        ensures  result <= 256
    } {
        let rawDepth: usize = (state[0] <= 32 ? state[0] : 32) + (state[1] <= 32 ? state[1] : 32)
        let closes: usize = FormatHelpers.countLeadingCloses(src, from: lo, to: hi)
        var lvl: usize = closes < rawDepth ? rawDepth - closes : 0
        if state[1] == 0 && FormatHelpers.isContinuationStart(src, from: lo, to: hi) { lvl = lvl < 32 ? lvl + 1 : 32 }
        let spaces: usize = switch indentWidth {
            case 1 { lvl }
            case 2 { lvl << 1 }
            case 3 { (lvl << 1) + lvl }
            case 4 { lvl << 2 }
            case 5 { (lvl << 2) + lvl }
            case 6 { (lvl << 2) + (lvl << 1) }
            case 7 { (lvl << 3) - lvl }
            default { lvl << 3 }
        }
        spaces <= 256 ? spaces : 256
    }

    private fun emitPendingBlanks(mut state: Span<usize>, maxBlanks: usize, noBraceBlanks: bool, startsClose: bool, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 10 && startPos <= 500_000_000
    } {
        let pb: usize = state[4]
        state[4] = 0
        if pb == 0 || state[6] == 0 { return startPos }
        if noBraceBlanks && (state[5] != 0 || startsClose) { return startPos }
        let cap: usize = maxBlanks <= 8 ? maxBlanks : 8
        let emitCnt: usize = pb <= cap ? pb : cap
        var pos: usize = startPos
        for _k in 0..emitCnt { if pos <= 500_000_000 { pos = FormatHelpers.emitByte(mut out, at: pos, 10) } }
        pos
    }

    private fun trimCodeTrailingSemi(_ src: Span<u8>, from lo: usize, to hi: usize, stripSemi: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        if !stripSemi || hi <= lo || src[hi - 1] != 59 { return hi }
        FormatHelpers.trimEnd(src, from: lo, to: hi - 1)
    }

    private fun flushImportsIfAny(_ src: Span<u8>, mut impStarts: Span<u32>, mut impEnds: Span<u32>, mut state: Span<usize>, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && impStarts.count >= 64 && impEnds.count >= 64 && state.count >= 10 && startPos <= 500_000_000
        ensures  result <= 500_000_000
    } {
        let cnt: usize = state[7]
        if cnt == 0 { return startPos }
        state[7] = 0
        state[6] = 1
        state[5] = 0
        let safeCnt: usize = cnt <= 64 ? cnt : 64
        AlFormatter.clampPos(FormatHelpers.emitSortedImports(src, mut impStarts, mut impEnds, count: safeCnt, mut out, at: startPos))
    }

    private fun formatNormalLine(_ src: Span<u8>, from tLo: usize, to tHi: usize, mut state: Span<usize>, indentWidth: usize, flags: u32, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && state.count >= 10 && indentWidth >= 1 && indentWidth <= 8 && startPos <= 500_000_000
        ensures  result <= 500_000_000
    } {
        let spaces: usize = AlFormatter.computeLineSpaces(src, from: tLo, to: tHi, state, indentWidth: indentWidth)
        var pos: usize = AlFormatter.clampPos(FormatHelpers.emitSpaces(mut out, at: startPos, count: spaces))
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let rawCodeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        let codeHi: usize = AlFormatter.trimCodeTrailingSemi(src, from: tLo, to: rawCodeHi, stripSemi: (flags & 2) != 0)
        if codeHi > tLo {
            let cFlags: u32 = ((flags & 64) != 0 ? 1 : 0) | ((flags & 128) != 0 ? 2 : 0)
            pos = AlFormatter.clampPos(FormatHelpers.emitSpacedCode(src, from: tLo, to: codeHi, mut out, at: pos, codeFlags: cFlags))
            if cmtAt < tHi { pos = AlFormatter.clampPos(FormatHelpers.emitByte(mut out, at: pos, 32)) }
        }
        if cmtAt < tHi { pos = AlFormatter.clampPos(FormatHelpers.emitRange(src, from: cmtAt, to: tHi, mut out, at: pos)) }
        pos = AlFormatter.clampPos(FormatHelpers.emitByte(mut out, at: pos, 10))
        AlFormatter.updateDepths(src, from: tLo, to: codeHi, mut state)
        state[5] = (codeHi > tLo && src[codeHi - 1] == 123) ? 1 : 0
        state[6] = 1
        pos
    }

    private fun isTopLevelImport(_ src: Span<u8>, from tLo: usize, to tHi: usize, _ state: Span<usize>, flags: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && state.count >= 10
    } {
        if (flags & 1) == 0 || state[0] != 0 || state[1] != 0 || state[7] >= 64 { return false }
        FormatHelpers.startsWithUse(src, from: tLo, to: tHi) && FormatHelpers.findLineComment(src, from: tLo, to: tHi) == tHi
    }

    private fun emitVerbatimLine(_ src: Span<u8>, from lo: usize, to hi: usize, mut state: Span<usize>, isTriple: bool, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && startPos <= 500_000_000
        ensures  result <= 500_000_000
    } {
        let endIdx: usize = isTriple ? hi : FormatHelpers.trimEnd(src, from: lo, to: hi)
        var pos: usize = AlFormatter.clampPos(FormatHelpers.emitRange(src, from: lo, to: endIdx, mut out, at: startPos))
        pos = AlFormatter.clampPos(FormatHelpers.emitByte(mut out, at: pos, 10))
        if isTriple { AlFormatter.scanTripleQuotes(src, from: lo, to: endIdx, mut state) }
        else { AlFormatter.scanBlockCommentToggle(src, from: lo, to: endIdx, mut state) }
        state[5] = 0
        state[6] = 1
        pos
    }

    private fun emitIgnoredLine(_ src: Span<u8>, from lo: usize, to cleanHi: usize, tLo: usize, codeHi: usize, mut state: Span<usize>, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= tLo && tLo <= codeHi && codeHi <= cleanHi && cleanHi <= src.count && state.count >= 10 && startPos <= 500_000_000
    } {
        AlFormatter.scanTripleQuotes(src, from: tLo, to: codeHi, mut state)
        AlFormatter.scanBlockCommentToggle(src, from: tLo, to: codeHi, mut state)
        var pos: usize = AlFormatter.clampPos(FormatHelpers.emitRange(src, from: lo, to: cleanHi, mut out, at: startPos))
        pos = AlFormatter.clampPos(FormatHelpers.emitByte(mut out, at: pos, 10))
        AlFormatter.updateDepths(src, from: tLo, to: codeHi, mut state)
        state[5] = (codeHi > tLo && src[codeHi - 1] == 123) ? 1 : 0
        state[6] = 1
        pos
    }

    private fun stepFormatDirectives(_ src: Span<u8>, tLo: usize, codeHi: usize, cmtAt: usize, tHi: usize, mut state: Span<usize>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= cmtAt && cmtAt <= tHi && tHi <= src.count && state.count >= 10
    } {
        AlStyleDirectives.parseAndStep(src, from: cmtAt, to: tHi, isTrailing: codeHi > tLo, mut state, offset: 8)
    }

    private fun handleBlankLine(_ src: Span<u8>, mut impStarts: Span<u32>, mut impEnds: Span<u32>, mut state: Span<usize>, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && impStarts.count >= 64 && impEnds.count >= 64 && state.count >= 10 && startPos <= 500_000_000
    } {
        let pos: usize = AlFormatter.flushImportsIfAny(src, mut impStarts, mut impEnds, mut state, mut out, at: startPos)
        if (state[8] & 1) != 0 { return AlFormatter.clampPos(FormatHelpers.emitByte(mut out, at: pos, 10)) }
        if state[6] != 0 && state[4] < 16 { state[4] = state[4] + 1 }
        pos
    }

    private fun processLine(_ src: Span<u8>, from lo: usize, to hi: usize, mut state: Span<usize>, mut impStarts: Span<u32>, mut impEnds: Span<u32>, _ cfg: Span<u32>, mut out: Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && impStarts.count >= 64 && impEnds.count >= 64 && cfg.count >= 16 && startPos <= 500_000_000
    } {
        let cleanHi: usize = (hi > lo && src[hi - 1] == 13) ? hi - 1 : hi
        if state[2] != 0 || state[3] != 0 {
            return AlFormatter.emitVerbatimLine(src, from: lo, to: cleanHi, mut state, isTriple: state[2] != 0, mut out, at: startPos)
        }
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: cleanHi)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cleanHi)
        if tLo >= tHi { return AlFormatter.handleBlankLine(src, mut impStarts, mut impEnds, mut state, mut out, at: startPos) }
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let codeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        let effMask: u32 = AlFormatter.stepFormatDirectives(src, tLo: tLo, codeHi: codeHi, cmtAt: cmtAt, tHi: tHi, mut state)
        let maxBlanks: usize = cfg[2] as usize
        let flags: u32 = cfg[9]
        if (effMask & 1) != 0 {
            let p1: usize = AlFormatter.flushImportsIfAny(src, mut impStarts, mut impEnds, mut state, mut out, at: startPos)
            let p2: usize = AlFormatter.clampPos(AlFormatter.emitPendingBlanks(mut state, maxBlanks: maxBlanks, noBraceBlanks: false, startsClose: false, mut out, at: p1))
            return AlFormatter.emitIgnoredLine(src, from: lo, to: cleanHi, tLo: tLo, codeHi: codeHi, mut state, mut out, at: p2)
        }
        if AlFormatter.isTopLevelImport(src, from: tLo, to: tHi, state, flags: flags) {
            return AlFormatter.bufferTopLevelImport(src, from: tLo, to: tHi, maxBlanks: maxBlanks, flags: flags, mut state, mut impStarts, mut impEnds, mut out, at: startPos)
        }
        let p1: usize = AlFormatter.flushImportsIfAny(src, mut impStarts, mut impEnds, mut state, mut out, at: startPos)
        let p2: usize = AlFormatter.clampPos(AlFormatter.emitPendingBlanks(mut state, maxBlanks: maxBlanks, noBraceBlanks: (flags & 4) != 0, startsClose: src[tLo] == 125, mut out, at: p1))
        AlFormatter.scanTripleQuotes(src, from: tLo, to: codeHi, mut state)
        AlFormatter.scanBlockCommentToggle(src, from: tLo, to: codeHi, mut state)
        AlFormatter.formatNormalLine(src, from: tLo, to: tHi, mut state, indentWidth: AlFormatter.resolveIndentWidth(cfg[0]), flags: flags, mut out, at: p2)
    }

    private fun bufferTopLevelImport(
        _ src: Span<u8>, from tLo: usize, to tHi: usize, maxBlanks: usize, flags: u32,
        mut state: Span<usize>, mut impStarts: Span<u32>, mut impEnds: Span<u32>, mut out: Span<u8>, at startPos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && state.count >= 10 && impStarts.count >= 64 && impEnds.count >= 64 && startPos <= 500_000_000
    } {
        var p: usize = startPos
        if state[7] == 0 { p = AlFormatter.emitPendingBlanks(mut state, maxBlanks: maxBlanks, noBraceBlanks: (flags & 4) != 0, startsClose: false, mut out, at: p) }
        let idx: usize = state[7]
        if idx < 64 {
            impStarts[idx] = tLo as u32
            impEnds[idx] = tHi as u32
            state[7] = idx + 1
        }
        p
    }

    /// Formats `.al` source bytes `src` into `out` according to `cfg[0..16)`, returning formatted byte length.
    /// Respects unified `// style:[ignore|disable|enable]:[this|next|file] [lint|format]? [rules]?` directives.
    pub fun formatSource(_ src: Span<u8>, mut out: Span<u8>, _ cfg: Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cfg.count >= 16
    } {
        if src.count == 0 { return 0 }
        var state: Span<usize> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var impStarts: Span<u32> = StackBuf.alloc_u32(64)
        var impEnds: Span<u32> = StackBuf.alloc_u32(64)
        var pos: usize = 0
        var cur: usize = 0
        for cur < src.count invariant cur <= src.count && pos <= 500_000_000 limit src.count - cur {
            let lineEnd: usize = AlFormatter.findLineEnd(src, from: cur)
            let np: usize = AlFormatter.processLine(src, from: cur, to: lineEnd, mut state, mut impStarts, mut impEnds, cfg, mut out, at: pos)
            pos = np <= 500_000_000 ? np : 500_000_000
            cur = lineEnd < src.count ? lineEnd + 1 : src.count
        }
        AlFormatter.flushImportsIfAny(src, mut impStarts, mut impEnds, mut state, mut out, at: pos)
    }
}

/// Top-level C-ABI bootstrap entry point for canonical pure-`al` source formatting.
pub fun al_format_source(_ src: Span<u8>, mut out: Span<u8>, _ cfg: Span<u32>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 200_000_000 && cfg.count >= 16
} {
    AlFormatter.formatSource(src, mut out, cfg)
}
