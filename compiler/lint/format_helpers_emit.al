/// Formally verified byte, line, spacing, and import-sorting helpers for the pure-`al` formatter (`proven`).
proven mod al.compiler.lint.format_helpers_emit

use compiler.lint.format_helpers

/// Pure-`al` low-level formatting primitives (zero allocation, zero recursion, FormalSAT-proven bounds).
pub struct FormatEmit {
    pub static fun isRedundantVoidAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && i <= hi && hi <= src.count
    } {
        if hi - i < 7 || src[i] != 45 || src[i + 1] != 62 {
            return false
        }
        let s: usize = FormatHelpers.trimStart(src, from: i + 2, to: hi)
        if hi - s < 4 {
            return false
        }
        if src[s] != 118 || src[s + 1] != 111 || src[s + 2] != 105 || src[s + 3] != 100 {
            return false
        }
        s + 4 == hi || !FormatHelpers.isWordByte(src[s + 4])
    }

    /// Returns the offset right past `-> void` when `isRedundantVoidAt` holds, or `i + 1` otherwise.
    pub static fun skipRedundantVoid(_ src: Span<u8>, at i: usize, to hi: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && i < hi && hi <= src.count
        ensures result > i && result <= hi
    } {
        if !FormatEmit.isRedundantVoidAt(src, at: i, to: hi) {
            return i + 1
        }
        let s: usize = FormatHelpers.trimStart(src, from: i + 2, to: hi)
        s + 4 <= hi ? s + 4 : hi
    }

    private static fun isWord4At(_ src: Span<u8>, at i: usize, to hi: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if hi - i < 4 || src[i] != b0 || src[i + 1] != b1 || src[i + 2] != b2 || src[i + 3] != b3 {
            return false
        }
        i + 4 == hi || !FormatHelpers.isWordByte(src[i + 4])
    }

    private static fun isWord5Where(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i <= hi && hi <= src.count
    } {
        if hi - i < 5 || src[i] != 119 || src[i + 1] != 104 || src[i + 2] != 101 || src[i + 3] != 114 || src[i + 4] != 101 {
            return false
        }
        i + 5 == hi || !FormatHelpers.isWordByte(src[i + 5])
    }

    private static fun isVoidReturnFollower(_ src: Span<u8>, at after: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && after <= hi && hi <= src.count
    } {
        if after >= hi || src[after] == 123 {
            return true
        }
        FormatEmit.isWord4At(src, at: after, to: hi, 115, 112, 101, 99) || FormatEmit.isWord5Where(src, at: after, to: hi)
    }

    private static fun isScopeResetByte(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } { c == 123 || c == 125 || c == 59 }

    private static fun stepVoidPrefixTopLevel(_ src: Span<u8>, lo: usize, at k: usize, to limitIdx: usize, st: inout Span<usize>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= k && k < limitIdx && limitIdx <= src.count && st.count >= 3
        ensures result > k && result <= limitIdx
    } {
        let c: u8 = src[k]
        if c == 60 && k > lo && FormatHelpers.isWordByte(src[k - 1]) {
            if st[1] < 16 {
                st[1] = st[1] + 1
            }
        } else if c == 62 && st[1] > 0 {
            st[1] = st[1] - 1
        } else if FormatEmit.isScopeResetByte(c) {
            st[1] = 0
            st[2] = 0
        } else if (c == 58 && st[1] == 0) || c == 61 {
            st[1] = 0
            st[2] = 1
        } else if FormatHelpers.isTwoBytesAt(src, at: k, to: limitIdx, 45, 62) {
            st[2] = 1
            return k + 2
        }
        k + 1
    }

    private static fun stepVoidPrefixScan(_ src: Span<u8>, lo: usize, at k: usize, to limitIdx: usize, st: inout Span<usize>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= k && k < limitIdx && limitIdx <= src.count && st.count >= 3
        ensures result > k && result <= limitIdx
    } {
        let nxt: usize = FormatHelpers.scanNonCodeAt(src, at: k, to: limitIdx)
        if nxt > k {
            return nxt
        }
        let c: u8 = src[k]
        if c == 40 || c == 91 {
            if st[0] < 64 {
                st[0] = st[0] + 1
            }
            st[1] = 0
            return k + 1
        }
        if c == 41 || c == 93 {
            if st[0] > 0 {
                st[0] = st[0] - 1
            }
            return k + 1
        }
        st[0] != 0 ? k + 1 : FormatEmit.stepVoidPrefixTopLevel(src, lo: lo, at: k, to: limitIdx, &st)
    }

    /// Returns `true` iff `src[i..hi)` is a function's own redundant `-> void` return clause —
    /// NEVER matching function-type expressions like `_ cb: () -> void`, `let f: () -> void`,
    /// `typealias F = () -> void`, `fun make() -> () -> void`, or `{ () -> void in ... }`.
    pub static fun isReturnVoidAt(_ src: Span<u8>, from lo: usize, at i: usize, to hi: usize, startParenDepth: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= i && i < hi && hi <= src.count
    } {
        if !FormatEmit.isRedundantVoidAt(src, at: i, to: hi) {
            return false
        }
        let endVoid: usize = FormatEmit.skipRedundantVoid(src, at: i, to: hi)
        let after: usize = FormatHelpers.trimStart(src, from: endVoid, to: hi)
        if !FormatEmit.isVoidReturnFollower(src, at: after, to: hi) {
            return false
        }
        if startParenDepth == 0 && lo < i && src[lo] == 40 {
            return false
        }
        var st = Span<u64>(stack: 3)
        st[0] = startParenDepth <= 64 ? startParenDepth : 64
        st[1] = 0
        st[2] = 0
        var k: usize = lo
        for k < i invariant k >= lo && k <= i limit i - k {
            k = FormatEmit.stepVoidPrefixScan(src, lo: lo, at: k, to: i, &st)
        }
        st[0] == 0 && st[2] == 0
    }

    private static fun shouldSpaceBrace(_ prev: u8, _ next: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if prev == 0 || prev == 32 || prev == 40 || prev == 91 || prev == 123 {
            return false
        }
        next != 125 || prev != 123
    }

    private static fun shouldDropSpace(_ nc: u8) -> bool
    spec { effects no_alloc, no_recursion } { nc == 44 || nc == 41 || nc == 93 || nc == 59 }

    private static fun emitSpacedSpace(_ src: Span<u8>, at i: usize, to hi: usize, prev: u8, out: inout Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && i <= hi && hi <= src.count && pos <= 1_000_000_000
        ensures result >= pos && result <= pos + 1
    } {
        let nxt: usize = FormatHelpers.trimStart(src, from: i, to: hi)
        if nxt >= hi || prev == 0 || prev == 40 || prev == 91 || prev == 32 {
            return pos
        }
        FormatEmit.shouldDropSpace(src[nxt]) ? pos : FormatHelpers.emitByte(&out, at: pos, 32)
    }

    /// Returns `true` when `src[lo..hi)` begins with `///` (doc comment) or `pub ` (public declaration).
    pub static fun startsWithDocComment(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        hi - lo >= 3 && src[lo] == 47 && src[lo + 1] == 47 && src[lo + 2] == 47
    }
    pub static fun startsWithPubDecl(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        hi - lo >= 4 && src[lo] == 112 && src[lo + 1] == 117 && src[lo + 2] == 98 && src[lo + 3] == 32
    }

    private static fun equalsLit(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && len <= 64
    } {
        if hi - lo != len {
            return false
        }
        for i in 0..len {
            if src[lo + i] != unsafe { UnsafeRawBuffer.stringByte(pat, i) } {
                return false
            }
        }
        true
    }

    private static fun startsWithLitBytes(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && len <= 64
    } {
        if hi - lo < len {
            return false
        }
        for i in 0..len {
            if src[lo + i] != unsafe { UnsafeRawBuffer.stringByte(pat, i) } {
                return false
            }
        }
        true
    }

    /// Returns `true` when `src[lo..hi)` is a standalone declaration modifier line (`nonisolated`,
    /// `concurrent`, `serialized`, `observable`, `target(...)`, or `isolated(...)`) that preserves
    /// a preceding `///` doc comment for the declaration on the following line.
    pub static fun isStandaloneModifierLine(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count
    } {
        if FormatEmit.equalsLit(src, from: lo, to: hi, "nonisolated", len: 11) {
            return true
        }
        if FormatEmit.equalsLit(src, from: lo, to: hi, "concurrent", len: 10) {
            return true
        }
        if FormatEmit.equalsLit(src, from: lo, to: hi, "serialized", len: 10) {
            return true
        }
        if FormatEmit.equalsLit(src, from: lo, to: hi, "observable", len: 10) {
            return true
        }
        if hi > lo && src[hi - 1] == 41 {
            if FormatEmit.startsWithLitBytes(src, from: lo, to: hi, "target(", len: 7) {
                return true
            }
            if FormatEmit.startsWithLitBytes(src, from: lo, to: hi, "isolated(", len: 9) {
                return true
            }
        }
        false
    }

    pub static fun isClosingDelim(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == 41 || b == 93 || b == 125 }

    /// Returns `true` when `src[i..hi)` is a trailing comma before `)`, `]`, or `}`.
    pub static fun isTrailingCommaBeforeClose(_ src: Span<u8>, at i: usize, to hi: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count
    } {
        if src[i] != 44 {
            return false
        }
        let nxt: usize = FormatHelpers.trimStart(src, from: i + 1, to: hi)
        nxt < hi && (src[nxt] == 41 || src[nxt] == 93 || src[nxt] == 125)
    }

    /// Returns `true` when code range `src[lo..hi)` contains a trailing comma before `)`, `]`, or `}` outside literals/comments.
    pub static fun lineHasTrailingComma(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool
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
            else if FormatEmit.isTrailingCommaBeforeClose(src, at: i, to: hi) {
                return true
            }
            else {
                i += 1
            }
        }
        false
    }

    private static fun emitCodeByte(_ src: Span<u8>, at i: usize, to hi: usize, prev: u8, stripComma: bool, out: inout Span<u8>, at startPos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && i < hi && hi <= src.count && startPos <= 999_999_990
        ensures result >= startPos && result <= startPos + 2
    } {
        if stripComma && FormatEmit.isTrailingCommaBeforeClose(src, at: i, to: hi) {
            return startPos
        }
        let c: u8 = src[i]
        var pos: usize = startPos
        let nb: u8 = i + 1 < hi ? src[i + 1] : 0
        if c == 123 && FormatEmit.shouldSpaceBrace(prev, nb) {
            pos = FormatHelpers.emitByte(&out, at: pos, 32)
        }
        pos = FormatHelpers.emitByte(&out, at: pos, c)
        let addAfterComma: bool = c == 44 && i + 1 < hi && !FormatHelpers.isHorizSpace(nb) && nb != 41 && nb != 93 && nb != 125
        if addAfterComma {
            pos = FormatHelpers.emitByte(&out, at: pos, 32)
        }
        pos
    }

    private static fun shouldStripVoid(_ src: Span<u8>, from lo: usize, at i: usize, to hi: usize, enabled: bool, startParenDepth: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= i && i < hi && hi <= src.count
    } {
        enabled && FormatEmit.isReturnVoidAt(src, from: lo, at: i, to: hi, startParenDepth: startParenDepth)
    }

    private static fun clampPos(_ v: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= 900_000_000
    } {
        v <= 900_000_000 ? v : 900_000_000
    }

    private static fun nextPrevAfterCode(_ c: u8, oldPos: usize, newPos: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        (c == 44 && newPos == (oldPos +% 2)) ? 32 : c
    }

    /// Emits a single code slice `src[lo..hi)` (before any `//` comment) with canonical token spacing,
    /// preserving all string/char literals verbatim.
    /// `codeFlags`: bit 0 = strip `-> void`, bit 1 = strip trailing `,`, bits 8..15 = starting paren depth.
    pub static fun emitSpacedCode(
        _ src: Span<u8>,
        from lo: usize,
        to hi: usize,
        out: inout Span<u8>,
        at startPos: usize,
        codeFlags: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && lo <= hi && hi <= src.count && startPos <= 500_000_000
    } {
        let stripVoid: bool = (codeFlags & 1) != 0
        let stripComma: bool = (codeFlags & 2) != 0
        let startParen = ((codeFlags >> 8) & 0xFF) as usize
        var pos: usize = startPos
        var i: usize = lo
        var prev: u8 = 0
        for i < hi invariant i >= lo && i <= hi && pos <= 900_000_000 limit hi - i {
            let endSkip: usize = FormatHelpers.scanNonCodeAt(src, at: i, to: hi)
            if endSkip > i {
                pos = FormatEmit.clampPos(FormatHelpers.emitRange(src, from: i, to: endSkip, &out, at: pos))
                prev = src[endSkip - 1]
                i = endSkip
            } else if FormatHelpers.isHorizSpace(src[i]) {
                let np: usize = FormatEmit.emitSpacedSpace(src, at: i, to: hi, prev: prev, &out, at: pos)
                if np > pos {
                    prev = 32
                }
                pos = FormatEmit.clampPos(np)
                i = FormatHelpers.trimStart(src, from: i + 1, to: hi)
            } else if FormatEmit.shouldStripVoid(src, from: lo, at: i, to: hi, enabled: stripVoid, startParenDepth: startParen) {
                if pos > startPos && prev == 32 {
                    pos -= 1
                    prev = 41
                }
                i = FormatEmit.skipRedundantVoid(src, at: i, to: hi)
            } else {
                let c: u8 = src[i]
                let np: usize = FormatEmit.emitCodeByte(src, at: i, to: hi, prev: prev, stripComma: stripComma, &out, at: pos)
                prev = FormatEmit.nextPrevAfterCode(c, oldPos: pos, newPos: np)
                pos = FormatEmit.clampPos(np)
                i += 1
            }
        }
        pos
    }

    private static fun clampOff(_ raw: u32, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= cap
    } {
        let v = raw as usize
        v <= cap ? v : cap
    }

    private static fun clampEnd(_ raw: u32, lo: usize, cap: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires lo <= cap
        ensures result >= lo && result <= cap
    } {
        let v = raw as usize
        (v <= cap && v >= lo) ? v : lo
    }

    private static fun sortRangePairs(_ src: Span<u8>, starts: inout Span<u32>, ends: inout Span<u32>, count: usize)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && count <= 64 && count <= starts.count && count <= ends.count
    } {
        for i in 0..count {
            for j in (i + 1)..count {
                let aLo: usize = FormatEmit.clampOff(starts[i], cap: src.count)
                let aHi: usize = FormatEmit.clampEnd(ends[i], lo: aLo, cap: src.count)
                let bLo: usize = FormatEmit.clampOff(starts[j], cap: src.count)
                let bHi: usize = FormatEmit.clampEnd(ends[j], lo: bLo, cap: src.count)
                if FormatHelpers.compareRanges(src, aLo, aHi, bLo, bHi) > 0 {
                    let ts: u32 = starts[i]
                    let te: u32 = ends[i]
                    starts[i] = starts[j]
                    ends[i] = ends[j]
                    starts[j] = ts
                    ends[j] = te
                }
            }
        }
    }

    /// Insertion-sorts and deduplicates a contiguous block of `use ...` import lines (`count <= 64`)
    /// and emits them cleanly into `out`.
    pub static fun emitSortedImports(
        _ src: Span<u8>,
        starts: inout Span<u32>,
        ends: inout Span<u32>,
        count: usize,
        out: inout Span<u8>,
        at startPos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && count <= 64 && count <= starts.count && count <= ends.count
        requires startPos <= 500_000_000
    } {
        FormatEmit.sortRangePairs(src, &starts, &ends, count: count)
        var pos: usize = startPos
        var prevLo: usize = 0
        var prevHi: usize = 0
        var hasPrev = false
        for k in 0..count {
            let lo: usize = FormatEmit.clampOff(starts[k], cap: src.count)
            let hi: usize = FormatEmit.clampEnd(ends[k], lo: lo, cap: src.count)
            let pLo: usize = prevLo <= src.count ? prevLo : src.count
            let pHi: usize = (prevHi <= src.count && prevHi >= pLo) ? prevHi : pLo
            let isDup: bool = hasPrev && FormatHelpers.compareRanges(src, pLo, pHi, lo, hi) == 0
            if !isDup && pos <= 500_000_000 {
                pos = FormatEmit.emitSpacedCode(src, from: lo, to: hi, &out, at: pos, codeFlags: 0)
                if pos <= 1_000_000_000 {
                    pos = FormatHelpers.emitByte(&out, at: pos, 10)
                }
                prevLo = lo
                prevHi = hi
                hasPrev = true
            }
        }
        pos
    }
}

test "FormatEmit detects redundant void return, doc comments, pub decls and closing delims" {
    let v: Span<u8> = b"-> void {"
    expect(FormatEmit.isRedundantVoidAt(v, at: 0, to: v.count))
    expect(FormatEmit.skipRedundantVoid(v, at: 0, to: v.count) == 7)
    let d: Span<u8> = b"/// doc"
    let p: Span<u8> = b"pub fun f()"
    expect(FormatEmit.startsWithDocComment(d, from: 0, to: d.count))
    expect(FormatEmit.startsWithPubDecl(p, from: 0, to: p.count))
    expect(FormatEmit.isClosingDelim(125) && FormatEmit.isClosingDelim(41) && !FormatEmit.isClosingDelim(65))
}
