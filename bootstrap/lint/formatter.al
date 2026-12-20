/// Formally verified canonical source formatter for `.al` files (`proven`, zero alloc, zero recursion).
proven mod al.bootstrap.lint.formatter

use bootstrap.lint.format_helpers
use bootstrap.lint.format_semi
use bootstrap.lint.style_directives

/// Pure-`al` canonical source formatter (`AlFormatter`), unified with `AlStyleLinter` via shared `cfg: Span<u32>`.
pub struct AlFormatter {
    /// Finds the index of the next `\n` (`10`) in `src[from..src.count)`, or `src.count` if none.
    pub static fun findLineEnd(_ src: Span<u8>, from lo: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= src.count
        ensures result >= lo && result <= src.count
    } {
        var i: usize = lo
        for i < src.count && src[i] != 10 invariant i >= lo && i <= src.count limit src.count - i {
            i += 1
        }
        i
    }

    /// Updates `state[0]` (`braceDepth`) and `state[1]` (`parenDepth`) across code range `src[lo..hi)`.
    pub static fun updateDepths(_ src: Span<u8>, from lo: usize, to hi: usize, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10
    } {
        FormatSemi.updateDepths(src, from: lo, to: hi, inout state)
    }

    private static fun clampPos(_ v: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 500_000_000
    } { v <= 500_000_000 ? v : 500_000_000 }

    private static fun resolveIndentWidth(_ raw: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 8
    } { (raw >= 1 && raw <= 8) ? (raw as usize) : 4 }

    private static fun computeLineSpaces(_ src: Span<u8>, from lo: usize, to hi: usize, _ state: Span<usize>, indentWidth: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && indentWidth >= 1 && indentWidth <= 8
        ensures result <= 256
    } {
        let rawDepth: usize = (state[0] <= 32 ? state[0] : 32) + (state[1] <= 32 ? state[1] : 32)
        let closes: usize = FormatHelpers.countLeadingCloses(src, from: lo, to: hi)
        var lvl: usize = closes < rawDepth ? rawDepth - closes : 0
        if state[1] == 0 && FormatHelpers.isContinuationStart(src, from: lo, to: hi) {
            lvl = lvl < 32 ? lvl + 1 : 32
        }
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

    private static fun emitPendingBlanks(state: inout Span<usize>, maxBlanks: usize, noBraceBlanks: bool, startsClose: bool, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 10 && startPos <= 500_000_000
    } {
        let pb: usize = state[4]
        state[4] = 0
        if pb == 0 || state[6] == 0 {
            return startPos
        }
        if noBraceBlanks && (state[5] != 0 || startsClose) {
            return startPos
        }
        let cap: usize = maxBlanks <= 8 ? maxBlanks : 8
        let emitCnt: usize = pb <= cap ? pb : cap
        var pos: usize = startPos
        for _k in 0..emitCnt {
            if pos <= 500_000_000 {
                pos = FormatHelpers.emitByte(inout out, at: pos, 10)
            }
        }
        pos
    }

    private static fun trimCodeTrailingSemi(_ src: Span<u8>, from lo: usize, to hi: usize, stripSemi: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        if !stripSemi || hi <= lo || src[hi - 1] != 59 {
            return hi
        }
        FormatHelpers.trimEnd(src, from: lo, to: hi - 1)
    }

    private static fun flushImportsIfAny(_ src: Span<u8>, impStarts: inout Span<u32>, impEnds: inout Span<u32>, state: inout Span<usize>, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && impStarts.count >= 64 && impEnds.count >= 64 && state.count >= 10 && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        let cnt: usize = state[7]
        if cnt == 0 {
            return startPos
        }
        state[7] = 0
        state[6] = 1
        state[5] = 0
        let safeCnt: usize = cnt <= 64 ? cnt : 64
        AlFormatter.clampPos(FormatHelpers.emitSortedImports(src, inout impStarts, inout impEnds, count: safeCnt, inout out, at: startPos))
    }

    private static fun formatNormalLine(_ src: Span<u8>, from tLo: usize, to tHi: usize, state: inout Span<usize>, indentWidth: usize, flags: u32, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && state.count >= 10 && indentWidth >= 1 && indentWidth <= 8 && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let rawCodeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        let baseFlags: u32 = ((flags & 64) != 0 ? 1 : 0) | ((flags & 128) != 0 ? 2 : 0)
        if (flags & 2) != 0 && FormatHelpers.lineHasSemicolon(src, from: tLo, to: rawCodeHi) {
            return FormatSemi.emitSplitSemiLine(src, from: tLo, to: rawCodeHi, cmtAt: cmtAt, tHi: tHi, inout state, indentWidth: indentWidth, cFlags: baseFlags, inout out, at: startPos)
        }
        let spaces: usize = AlFormatter.computeLineSpaces(src, from: tLo, to: tHi, state, indentWidth: indentWidth)
        var pos: usize = AlFormatter.clampPos(FormatHelpers.emitSpaces(inout out, at: startPos, count: spaces))
        let codeHi: usize = AlFormatter.trimCodeTrailingSemi(src, from: tLo, to: rawCodeHi, stripSemi: (flags & 2) != 0)
        let pDepthBits: u32 = ((state[1] <= 64 ? state[1] : 64) as u32) << 8
        let cFlags: u32 = baseFlags | pDepthBits
        if codeHi > tLo {
            pos = AlFormatter.clampPos(FormatHelpers.emitSpacedCode(src, from: tLo, to: codeHi, inout out, at: pos, codeFlags: cFlags))
            if cmtAt < tHi {
                pos = AlFormatter.clampPos(FormatHelpers.emitByte(inout out, at: pos, 32))
            }
        }
        if cmtAt < tHi {
            pos = AlFormatter.clampPos(FormatHelpers.emitRange(src, from: cmtAt, to: tHi, inout out, at: pos))
        }
        pos = AlFormatter.clampPos(FormatHelpers.emitByte(inout out, at: pos, 10))
        AlFormatter.updateDepths(src, from: tLo, to: codeHi, inout state)
        state[5] = (codeHi > tLo && src[codeHi - 1] == 123) ? 1 : 0
        state[6] = 1
        pos
    }

    private static fun isTopLevelImport(_ src: Span<u8>, from tLo: usize, to tHi: usize, _ state: Span<usize>, flags: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && state.count >= 10
    } {
        if (flags & 1) == 0 || state[0] != 0 || state[1] != 0 || state[7] >= 64 {
            return false
        }
        FormatHelpers.startsWithUse(src, from: tLo, to: tHi) && FormatHelpers.findLineComment(src, from: tLo, to: tHi) == tHi
    }

    private static fun emitVerbatimLine(_ src: Span<u8>, from lo: usize, to hi: usize, state: inout Span<usize>, isTriple: bool, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        let endIdx: usize = isTriple ? hi : FormatHelpers.trimEnd(src, from: lo, to: hi)
        var pos: usize = AlFormatter.clampPos(FormatHelpers.emitRange(src, from: lo, to: endIdx, inout out, at: startPos))
        pos = AlFormatter.clampPos(FormatHelpers.emitByte(inout out, at: pos, 10))
        FormatHelpers.scanMultilineState(src, from: lo, to: endIdx, inout state, tqSlot: 2, bcSlot: 3)
        state[5] = 0
        state[6] = 1
        pos
    }

    private static fun emitIgnoredLine(_ src: Span<u8>, from lo: usize, to cleanHi: usize, tLo: usize, codeHi: usize, state: inout Span<usize>, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= tLo && tLo <= codeHi && codeHi <= cleanHi && cleanHi <= src.count && state.count >= 10 && startPos <= 500_000_000
    } {
        FormatHelpers.scanMultilineState(src, from: tLo, to: codeHi, inout state, tqSlot: 2, bcSlot: 3)
        var pos: usize = AlFormatter.clampPos(FormatHelpers.emitRange(src, from: lo, to: cleanHi, inout out, at: startPos))
        pos = AlFormatter.clampPos(FormatHelpers.emitByte(inout out, at: pos, 10))
        AlFormatter.updateDepths(src, from: tLo, to: codeHi, inout state)
        state[5] = (codeHi > tLo && src[codeHi - 1] == 123) ? 1 : 0
        state[6] = 1
        pos
    }

    private static fun stepFormatDirectives(_ src: Span<u8>, tLo: usize, codeHi: usize, cmtAt: usize, tHi: usize, state: inout Span<usize>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= codeHi && codeHi <= cmtAt && cmtAt <= tHi && tHi <= src.count && state.count >= 10
    } {
        AlStyleDirectives.parseAndStep(src, from: cmtAt, to: tHi, isTrailing: codeHi > tLo, inout state, offset: 8)
    }

    private static fun handleBlankLine(_ src: Span<u8>, impStarts: inout Span<u32>, impEnds: inout Span<u32>, state: inout Span<usize>, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && impStarts.count >= 64 && impEnds.count >= 64 && state.count >= 10 && startPos <= 500_000_000
    } {
        let pos: usize = AlFormatter.flushImportsIfAny(src, inout impStarts, inout impEnds, inout state, inout out, at: startPos)
        if (state[8] & 1) != 0 {
            return AlFormatter.clampPos(FormatHelpers.emitByte(inout out, at: pos, 10))
        }
        if state[6] != 0 && state[4] < 16 {
            state[4] = state[4] + 1
        }
        pos
    }

    private static fun processLine(_ src: Span<u8>, from lo: usize, to hi: usize, state: inout Span<usize>, impStarts: inout Span<u32>, impEnds: inout Span<u32>, _ cfg: Span<u32>, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && impStarts.count >= 64 && impEnds.count >= 64 && cfg.count >= 16 && startPos <= 500_000_000
    } {
        let cleanHi: usize = (hi > lo && src[hi - 1] == 13) ? hi - 1 : hi
        if state[2] != 0 || state[3] != 0 {
            return AlFormatter.emitVerbatimLine(src, from: lo, to: cleanHi, inout state, isTriple: state[2] != 0, inout out, at: startPos)
        }
        let tLo: usize = FormatHelpers.trimStart(src, from: lo, to: cleanHi)
        let tHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cleanHi)
        if tLo >= tHi {
            return AlFormatter.handleBlankLine(src, inout impStarts, inout impEnds, inout state, inout out, at: startPos)
        }
        let cmtAt: usize = FormatHelpers.findLineComment(src, from: tLo, to: tHi)
        let codeHi: usize = FormatHelpers.trimEnd(src, from: tLo, to: cmtAt)
        let effMask: u32 = AlFormatter.stepFormatDirectives(src, tLo: tLo, codeHi: codeHi, cmtAt: cmtAt, tHi: tHi, inout state)
        let maxBlanks: usize = cfg[2] as usize
        let flags: u32 = cfg[9]
        if (effMask & 1) != 0 {
            let p1: usize = AlFormatter.flushImportsIfAny(src, inout impStarts, inout impEnds, inout state, inout out, at: startPos)
            let p2: usize = AlFormatter.clampPos(AlFormatter.emitPendingBlanks(inout state, maxBlanks: maxBlanks, noBraceBlanks: false, startsClose: false, inout out, at: p1))
            return AlFormatter.emitIgnoredLine(src, from: lo, to: cleanHi, tLo: tLo, codeHi: codeHi, inout state, inout out, at: p2)
        }
        if AlFormatter.isTopLevelImport(src, from: tLo, to: tHi, state, flags: flags) {
            return AlFormatter.bufferTopLevelImport(src, from: tLo, to: tHi, maxBlanks: maxBlanks, flags: flags, inout state, inout impStarts, inout impEnds, inout out, at: startPos)
        }
        let p1: usize = AlFormatter.flushImportsIfAny(src, inout impStarts, inout impEnds, inout state, inout out, at: startPos)
        let p2: usize = AlFormatter.clampPos(AlFormatter.emitPendingBlanks(inout state, maxBlanks: maxBlanks, noBraceBlanks: (flags & 4) != 0, startsClose: src[tLo] == 125, inout out, at: p1))
        FormatHelpers.scanMultilineState(src, from: tLo, to: codeHi, inout state, tqSlot: 2, bcSlot: 3)
        AlFormatter.formatNormalLine(src, from: tLo, to: tHi, inout state, indentWidth: AlFormatter.resolveIndentWidth(cfg[0]), flags: flags, inout out, at: p2)
    }

    private static fun bufferTopLevelImport(
        _ src: Span<u8>, from tLo: usize, to tHi: usize, maxBlanks: usize, flags: u32,
        state: inout Span<usize>, impStarts: inout Span<u32>, impEnds: inout Span<u32>, out: inout Span<u8>, at startPos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= tHi && tHi <= src.count && state.count >= 10 && impStarts.count >= 64 && impEnds.count >= 64 && startPos <= 500_000_000
    } {
        var p: usize = startPos
        if state[7] == 0 {
            p = AlFormatter.emitPendingBlanks(inout state, maxBlanks: maxBlanks, noBraceBlanks: (flags & 4) != 0, startsClose: false, inout out, at: p)
        }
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
    pub static fun formatSource(_ src: Span<u8>, out: inout Span<u8>, _ cfg: Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cfg.count >= 16
    } {
        if src.count == 0 {
            return 0
        }
        var state: Span<usize> = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var impStarts: Span<u32> = Span<u32>(stack: 64)
        var impEnds: Span<u32> = Span<u32>(stack: 64)
        var pos: usize = 0
        var cur: usize = 0
        for cur < src.count invariant cur <= src.count && pos <= 500_000_000 limit src.count - cur {
            let lineEnd: usize = AlFormatter.findLineEnd(src, from: cur)
            let np: usize = AlFormatter.processLine(src, from: cur, to: lineEnd, inout state, inout impStarts, inout impEnds, cfg, inout out, at: pos)
            pos = np <= 500_000_000 ? np : 500_000_000
            cur = lineEnd < src.count ? lineEnd + 1 : src.count
        }
        AlFormatter.flushImportsIfAny(src, inout impStarts, inout impEnds, inout state, inout out, at: pos)
    }
}

/// Top-level C-ABI bootstrap entry point for canonical pure-`al` source formatting.
pub fun al_format_source(_ src: Span<u8>, out: inout Span<u8>, _ cfg: Span<u32>) -> usize
spec {
    effects no_alloc, no_recursion
    requires src.count <= 200_000_000 && cfg.count >= 16
} {
    AlFormatter.formatSource(src, inout out, cfg)
}
