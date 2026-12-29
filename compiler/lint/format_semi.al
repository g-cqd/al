/// Formally verified mid-line `;` statement splitter for the `al` formatter (`proven`, zero alloc, zero recursion).
proven mod al.compiler.lint.format_semi

use compiler.lint.format_helpers
use compiler.lint.format_helpers_emit

/// Non-recursive `;` statement splitter (`FormatSemi`): splits top-level `;` and explodes same-line `{ a; b }`
/// blocks while preserving strings, `"""..."""`, `/* ... */`, and trailing `//` comments.
pub struct FormatSemi {
    private static fun clampPos(_ v: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 500_000_000
    } { v <= 500_000_000 ? v : 500_000_000 }
    private static fun clampIdx(_ v: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= cap
    } { v <= cap ? v : cap }
    private static fun isParenOpen(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == 40 || c == 91 }
    private static fun isParenClose(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == 41 || c == 93 }
    private static fun isOpenDelim(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == 40 || c == 91 || c == 123 }
    private static fun isCloseDelim(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == 41 || c == 93 || c == 125 }

    private static fun applyDelimiterByte(_ c: u8, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 10
    } {
        if c == 123 {
            state[0] = state[0] < 64 ? state[0] + 1 : 64
        }
        else if c == 125 {
            if state[0] > 0 {
                state[0] -= 1
            }
        }
        else if FormatSemi.isParenOpen(c) {
            state[1] = state[1] < 64 ? state[1] + 1 : 64
        }
        else if FormatSemi.isParenClose(c) {
            if state[1] > 0 {
                state[1] -= 1
            }
        }
    }

    /// Updates `state[0]` (`braceDepth`) and `state[1]` (`parenDepth`) across `src[lo..hi)`, skipping non-code spans.
    pub static fun updateDepths(_ src: Span<u8>, from lo: usize, to hi: usize, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10
    } {
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                FormatSemi.applyDelimiterByte(src[i], &state)
                i += 1
            }
        }
    }

    /// Finds the first `;` at combined delimiter depth 0 (`()`, `[]`, `{}`) in `src[lo..hi)`, or returns `hi`.
    pub static fun findTopLevelSemi(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
        ensures result >= lo && result <= hi
    } {
        var depth: usize = 0
        var i: usize = lo
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                let c: u8 = src[i]
                if FormatSemi.isOpenDelim(c) {
                    if depth < 64 {
                        depth += 1
                    }
                }
                else if FormatSemi.isCloseDelim(c) {
                    if depth > 0 {
                        depth -= 1
                    }
                }
                else if c == 59 && depth == 0 {
                    return i
                }
                i += 1
            }
        }
        hi
    }

    private static fun scanMatchingBraceWithSemi(_ src: Span<u8>, openIdx: usize, to hi: usize, hasSemi: inout Span<usize>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && openIdx < hi && hi <= src.count && hasSemi.count >= 1
        ensures result > openIdx && result <= hi
    } {
        var bDepth: usize = 1
        var j: usize = openIdx + 1
        hasSemi[0] = 0
        while j < hi invariant j >= openIdx + 1 && j <= hi limit hi - j {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: j, to: hi)
            if nxt > j {
                j = nxt
            }
            else {
                let c: u8 = src[j]
                if c == 123 {
                    if bDepth < 64 {
                        bDepth += 1
                    }
                }
                else if c == 125 {
                    if bDepth <= 1 {
                        return j
                    }
                    bDepth -= 1
                } else if c == 59 {
                    hasSemi[0] = 1
                }
                j += 1
            }
        }
        hi
    }

    /// Finds the first balanced `{ ... }` block outside `(...)`/`[...]` in `src[lo..hi)` containing a `;`.
    pub static fun findBalancedSemiBrace(_ src: Span<u8>, from lo: usize, to hi: usize, outPair: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && outPair.count >= 2
    } {
        var pDepth: usize = 0
        var i: usize = lo
        var foundSemi = Span<u64>(stack: 1)
        while i < hi invariant i >= lo && i <= hi limit hi - i {
            let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if nxt > i {
                i = nxt
            }
            else {
                let c: u8 = src[i]
                if FormatSemi.isParenOpen(c) {
                    if pDepth < 64 {
                        pDepth += 1
                    }
                    i += 1
                } else if FormatSemi.isParenClose(c) {
                    if pDepth > 0 {
                        pDepth -= 1
                    }
                    i += 1
                } else if c == 123 && pDepth == 0 {
                    let closeIdx: usize = FormatSemi.scanMatchingBraceWithSemi(src, openIdx: i, to: hi, &foundSemi)
                    if closeIdx >= hi {
                        return false
                    }
                    if foundSemi[0] != 0 {
                        outPair[0] = i
                        outPair[1] = closeIdx
                        return true
                    }
                    i = closeIdx + 1
                } else {
                    i += 1
                }
            }
        }
        false
    }

    private static fun scaleSpaces(_ lvl: usize, indentWidth: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires lvl <= 32 && indentWidth >= 1 && indentWidth <= 8
        ensures result <= 256
    } {
        let spaces: usize = lvl *% indentWidth
        spaces <= 256 ? spaces : 256
    }
    private static fun computeSegSpaces(_ src: Span<u8>, from lo: usize, to hi: usize, leadClose: bool, _ state: Span<usize>, indentWidth: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10 && indentWidth >= 1 && indentWidth <= 8
        ensures result <= 256
    } {
        let rawDepth: usize = (state[0] <= 32 ? state[0] : 32) + (state[1] <= 32 ? state[1] : 32)
        let closes: usize = (leadClose ? 1 : 0) +% (lo < hi ? FormatHelpers.countLeadingCloses(src, from: lo, to: hi) : 0)
        var lvl: usize = closes < rawDepth ? rawDepth - closes : 0
        if !leadClose && lo < hi && state[1] == 0 && FormatHelpers.isContinuationStart(src, from: lo, to: hi) {
            lvl = lvl < 32 ? lvl + 1 : 32
        }
        FormatSemi.scaleSpaces(lvl <= 32 ? lvl : 32, indentWidth: indentWidth)
    }
    private static fun updateSegState(_ src: Span<u8>, from lo: usize, to hi: usize, leadClose: bool, appendOpen: bool, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && state.count >= 10
    } {
        if leadClose && state[0] > 0 {
            state[0] -= 1
        }
        if lo < hi {
            FormatSemi.updateDepths(src, from: lo, to: hi, &state)
        }
        if appendOpen && state[0] < 64 {
            state[0] += 1
        }
        state[5] = (appendOpen || (lo < hi && src[hi - 1] == 123)) ? 1 : 0
        state[6] = 1
    }
    private static fun emitSegTail(_ src: Span<u8>, appendOpen: bool, withCmt: bool, emitted: bool, cmtAt: usize, tHi: usize, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && cmtAt <= tHi && tHi <= src.count && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        var pos: usize = startPos
        var didEmit: bool = emitted
        if appendOpen {
            if didEmit {
                pos = FormatSemi.clampPos(FormatHelpers.emitByte(&out, at: pos, 32))
            }
            pos = FormatSemi.clampPos(FormatHelpers.emitByte(&out, at: pos, 123))
            didEmit = true
        }
        if withCmt {
            if didEmit {
                pos = FormatSemi.clampPos(FormatHelpers.emitByte(&out, at: pos, 32))
            }
            pos = FormatSemi.clampPos(FormatHelpers.emitRange(src, from: cmtAt, to: tHi, &out, at: pos))
        }
        FormatSemi.clampPos(FormatHelpers.emitByte(&out, at: pos, 10))
    }
    private static fun emitOneSegment(_ src: Span<u8>, from lo: usize, to hi: usize, segFlags: usize, cmtAt: usize, tHi: usize, state: inout Span<usize>, indentWidth: usize, cFlags: u32, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && cmtAt <= tHi && tHi <= src.count
        requires state.count >= 10 && indentWidth >= 1 && indentWidth <= 8 && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        let leadClose: bool = (segFlags & 1) != 0
        let appendOpen: bool = (segFlags & 2) != 0
        let withCmt: bool = (segFlags & 4) != 0 && cmtAt < tHi
        let hasCode: bool = lo < hi
        if !leadClose && !hasCode && !appendOpen && !withCmt {
            return startPos
        }
        let spaces: usize = FormatSemi.computeSegSpaces(src, from: lo, to: hi, leadClose: leadClose, state, indentWidth: indentWidth)
        var pos: usize = FormatSemi.clampPos(FormatHelpers.emitSpaces(&out, at: startPos, count: spaces))
        var emitted = false
        if leadClose {
            pos = FormatSemi.clampPos(FormatHelpers.emitByte(&out, at: pos, 125))
            emitted = true
            if hasCode {
                pos = FormatSemi.clampPos(FormatHelpers.emitByte(&out, at: pos, 32))
            }
        }
        if hasCode {
            let segFlagsWithDepth: u32 = (cFlags & 0xFF) | (((state[1] <= 64 ? state[1] : 64) as u32) << 8)
            pos = FormatSemi.clampPos(FormatEmit.emitSpacedCode(src, from: lo, to: hi, &out, at: pos, codeFlags: segFlagsWithDepth))
            emitted = true
        }
        pos = FormatSemi.emitSegTail(src, appendOpen: appendOpen, withCmt: withCmt, emitted: emitted, cmtAt: cmtAt, tHi: tHi, &out, at: pos)
        FormatSemi.updateSegState(src, from: lo, to: hi, leadClose: leadClose, appendOpen: appendOpen, &state)
        pos
    }
    private static fun pushItem(stLo: inout Span<usize>, stHi: inout Span<usize>, stFl: inout Span<usize>, at sp: usize, lo: usize, hi: usize, fl: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires stLo.count >= 256 && stHi.count >= 256 && stFl.count >= 256 && sp < 256
        ensures result == sp + 1
    } {
        stLo[sp] = lo
        stHi[sp] = hi
        stFl[sp] = fl
        sp + 1
    }
    private static fun tryPushSemiSplit(_ src: Span<u8>, from lo: usize, to hi: usize, fl: usize, semiAt: usize, stLo: inout Span<usize>, stHi: inout Span<usize>, stFl: inout Span<usize>, sp: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= semiAt && semiAt < hi && hi <= src.count
        requires stLo.count >= 256 && stHi.count >= 256 && stFl.count >= 256 && sp <= 254
        ensures result <= 256
    } {
        let lLo: usize = FormatHelpers.trimStart(src, from: lo, to: semiAt)
        let lHi: usize = FormatHelpers.trimEnd(src, from: lLo, to: semiAt)
        let rLo: usize = FormatHelpers.trimStart(src, from: semiAt + 1, to: hi)
        let rHi: usize = FormatHelpers.trimEnd(src, from: rLo, to: hi)
        var nsp: usize = sp
        if lLo < lHi && rLo < rHi {
            nsp = FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: rLo, hi: rHi, fl: fl & 6)
            return FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: lLo, hi: lHi, fl: fl & 1)
        }
        if lLo < lHi {
            return FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: lLo, hi: lHi, fl: fl)
        }
        if rLo < rHi {
            return FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: rLo, hi: rHi, fl: fl)
        }
        if (fl & 7) != 0 {
            return FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: lo, hi: lo, fl: fl)
        }
        nsp
    }
    private static fun pushBraceExplosion(_ src: Span<u8>, from lo: usize, to hi: usize, fl: usize, openIdx: usize, closeIdx: usize, stLo: inout Span<usize>, stHi: inout Span<usize>, stFl: inout Span<usize>, sp: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= openIdx && openIdx < closeIdx && closeIdx < hi && hi <= src.count
        requires stLo.count >= 256 && stHi.count >= 256 && stFl.count >= 256 && sp <= 253
        ensures result <= 256
    } {
        let headLo: usize = FormatHelpers.trimStart(src, from: lo, to: openIdx)
        let headHi: usize = FormatHelpers.trimEnd(src, from: headLo, to: openIdx)
        let inLo: usize = FormatHelpers.trimStart(src, from: openIdx + 1, to: closeIdx)
        let inHi: usize = FormatHelpers.trimEnd(src, from: inLo, to: closeIdx)
        let restLo: usize = FormatHelpers.trimStart(src, from: closeIdx + 1, to: hi)
        let restHi: usize = FormatHelpers.trimEnd(src, from: restLo, to: hi)
        var nsp: usize = FormatSemi.pushItem(&stLo, &stHi, &stFl, at: sp, lo: restLo, hi: restHi, fl: 1 | (fl & 6))
        if inLo < inHi {
            nsp = FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: inLo, hi: inHi, fl: 0)
        }
        FormatSemi.pushItem(&stLo, &stHi, &stFl, at: nsp, lo: headLo, hi: headHi, fl: (fl & 1) | 2)
    }
    private static fun canExplodeBrace(_ src: Span<u8>, from lo: usize, to hi: usize, steps: usize, sp: usize, pair: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && pair.count >= 2
        ensures !result || (steps < 2040 && sp <= 253 && pair[0] >= lo && pair[0] < pair[1] && pair[1] < hi)
    } {
        if steps >= 2040 || sp > 253 {
            return false
        }
        if !FormatSemi.findBalancedSemiBrace(src, from: lo, to: hi, &pair) {
            return false
        }
        pair[0] >= lo && pair[0] < pair[1] && pair[1] < hi
    }
    private static fun drainStack(_ src: Span<u8>, _ stLo: Span<usize>, _ stHi: Span<usize>, _ stFl: Span<usize>, count: usize, cmtAt: usize, tHi: usize, state: inout Span<usize>, indentWidth: usize, cFlags: u32, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && stLo.count >= 256 && stHi.count >= 256 && stFl.count >= 256 && count <= 256
        requires cmtAt <= tHi && tHi <= src.count && state.count >= 10 && indentWidth >= 1 && indentWidth <= 8 && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        var sp: usize = count
        var pos: usize = startPos
        while sp > 0 invariant sp <= 256 && pos <= 500_000_000 limit sp {
            sp -= 1
            let lo: usize = FormatSemi.clampIdx(stLo[sp], cap: src.count)
            let rawHi: usize = FormatSemi.clampIdx(stHi[sp], cap: src.count)
            let hi: usize = rawHi >= lo ? rawHi : lo
            pos = FormatSemi.emitOneSegment(src, from: lo, to: hi, segFlags: stFl[sp], cmtAt: cmtAt, tHi: tHi, &state, indentWidth: indentWidth, cFlags: cFlags, &out, at: pos)
        }
        pos
    }

    /// Formats a code line containing one or more `;` separators into idiomatic multi-line statements.
    pub static fun emitSplitSemiLine(
        _ src: Span<u8>, from tLo: usize, to rawCodeHi: usize, cmtAt: usize, tHi: usize,
        state: inout Span<usize>, indentWidth: usize, cFlags: u32, out: inout Span<u8>, at startPos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && tLo <= rawCodeHi && rawCodeHi <= cmtAt && cmtAt <= tHi && tHi <= src.count
        requires state.count >= 10 && indentWidth >= 1 && indentWidth <= 8 && startPos <= 500_000_000
        ensures result <= 500_000_000
    } {
        var stLo: Span<usize> = Span<u64>(stack: 256)
        var stHi: Span<usize> = Span<u64>(stack: 256)
        var stFl: Span<usize> = Span<u64>(stack: 256)
        var pair = Span<u64>(stack: 2)
        var sp: usize = FormatSemi.pushItem(&stLo, &stHi, &stFl, at: 0, lo: tLo, hi: rawCodeHi, fl: cmtAt < tHi ? 4 : 0)
        var pos: usize = startPos
        var steps: usize = 0
        while sp > 0 && steps < 2048 invariant sp <= 256 && steps <= 2048 && pos <= 500_000_000 limit 2048 - steps {
            steps += 1
            sp -= 1
            let lo: usize = FormatSemi.clampIdx(stLo[sp], cap: src.count)
            let rawHi: usize = FormatSemi.clampIdx(stHi[sp], cap: src.count)
            let hi: usize = rawHi >= lo ? rawHi : lo
            let fl: usize = stFl[sp]
            let semiAt: usize = (steps < 2042 && sp <= 254) ? FormatSemi.findTopLevelSemi(src, from: lo, to: hi) : hi
            if semiAt < hi {
                sp = FormatSemi.tryPushSemiSplit(src, from: lo, to: hi, fl: fl, semiAt: semiAt, &stLo, &stHi, &stFl, sp: sp)
            } else if FormatSemi.canExplodeBrace(src, from: lo, to: hi, steps: steps, sp: sp, &pair) {
                sp = FormatSemi.pushBraceExplosion(src, from: lo, to: hi, fl: fl, openIdx: pair[0], closeIdx: pair[1], &stLo, &stHi, &stFl, sp: sp)
            } else {
                pos = FormatSemi.emitOneSegment(src, from: lo, to: hi, segFlags: fl, cmtAt: cmtAt, tHi: tHi, &state, indentWidth: indentWidth, cFlags: cFlags, &out, at: pos)
            }
        }
        FormatSemi.drainStack(src, stLo, stHi, stFl, count: sp, cmtAt: cmtAt, tHi: tHi, &state, indentWidth: indentWidth, cFlags: cFlags, &out, at: pos)
    }
}

test "FormatSemi finds top-level semicolons and splits semicolon-separated statements cleanly" {
    let line: Span<u8> = "let a = 1; let b = 2"
    expect(FormatSemi.findTopLevelSemi(line, from: 0, to: line.count) == 9)
    let quoted: Span<u8> = "let s = \"a;b\""
    expect(FormatSemi.findTopLevelSemi(quoted, from: 0, to: quoted.count) == quoted.count)
    var state = Span<usize>(stack: 10)
    var out = Span<u8>(stack: 128)
    let endPos: usize = FormatSemi.emitSplitSemiLine(line, tLo: 0, rawCodeHi: line.count, cmtAt: line.count, tHi: line.count, &state, indentWidth: 4, cFlags: 127, &out, at: 0)
    expect(endPos >= line.count && endPos <= 128)
}
