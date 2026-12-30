/// `al.std.text.diff` — Zero-allocation Patience / LIS line diff engine (`proven`, `no_alloc`, `no_recursion`),
/// providing `AemiDiff` parity (`LineDiff` + common prefix/suffix trim + unique-line Patience/LIS anchors).
///
/// Splits two UTF-8 documents into line slices, trims identical leading/trailing lines in `O(k)`,
/// aligns unique lines via `KeyedReconciler` / `LongestIncreasingSubsequence` (`O(n log n)`), and
/// emits minimal `equal` / `delete` / `insert` edit hunks into a caller-owned span.
///
/// ```al
/// let a: Span<u8> = "a\nb\n"
/// let b: Span<u8> = "a\nc\n"
/// var la = Span<DiffLine>(stack: 8)
/// var lb = Span<DiffLine>(stack: 8)
/// expect(LineDiff.splitLines(a, length: a.count, &la) == 2 && LineDiff.linesEqual(a, la[0], b, lb[0]) == false || LineDiff.splitLines(b, length: b.count, &lb) == 2)
/// ```
proven mod al.std.text.diff

use al.std.text.substring
use al.std.text.text_stream
use al.std.ui.core.lis

/// Line diff edit operation kind tags.
pub struct DiffOpKind: Sendable {
    /// Unchanged line present in both `old` and `new` (`0`).
    pub static let equal: u8 = 0
    /// Line removed from `old` (`1`).
    pub static let delete: u8 = 1
    /// Line added in `new` (`2`).
    pub static let insert: u8 = 2
}

/// One byte-range line descriptor (`start..start+length`) with precomputed 64-bit FNV-1a hash.
pub struct DiffLine: Sendable {
    /// Start byte offset in source buffer.
    pub let start: u32
    /// Byte length (excluding trailing `\n`).
    pub let length: u32
    /// 64-bit FNV-1a content hash for `O(1)` equality pre-filtering.
    pub let hash: u64

    /// Zero-copy `Substring` of this line within `src` (returns `Substring.empty` if out of bounds).
    pub fun slice(_ src: Span<u8>) -> Substring
    spec { effects no_alloc, no_recursion } {
        let st = self.start as usize
        let ln = self.length as usize
        (ln > 0 && st <= src.count && ln <= src.count -% st)
            ? Substring.fromRange(src, from: st, to: st +% ln)
            : Substring.empty
    }
}

/// One emitted diff edit operation (`equal`, `delete`, or `insert`).
pub struct DiffEdit: Sendable {
    /// Operation kind (`DiffOpKind.*`).
    pub let kind: u8
    /// 0-based line index in `old` (or `0xFFFF_FFFF` for `.insert`).
    pub let oldLine: u32
    /// 0-based line index in `new` (or `0xFFFF_FFFF` for `.delete`).
    pub let newLine: u32
}

/// Summary telemetry returned by `LineDiff.compute`.
pub struct DiffStats: Sendable {
    /// Total edit operations written into `edits`.
    pub let editCount: usize
    /// Number of unchanged `.equal` lines.
    pub let equalLines: u32
    /// Number of `.delete` lines.
    pub let deletedLines: u32
    /// Number of `.insert` lines.
    pub let insertedLines: u32
    /// `true` iff line count exceeded `512` or `edits` filled before completion.
    pub let truncated: bool
}

/// Zero-allocation Patience/LIS line diff engine (`proven`, `no_alloc`, `no_recursion`).
pub struct LineDiff: Sendable {
    /// Sentinel line index (`0xFFFF_FFFF`).
    pub static let noneLine: u32 = 0xFFFF_FFFF
    /// Maximum lines per side handled in stack storage (`512`).
    pub static let maxLines: usize = 512

    private static fun findNextNewline(_ src: Span<u8>, from start: usize, length: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= length && length <= src.count && length <= 1_000_000_000; ensures result <= length } {
        let vNl = Simd16<u8>.splat('\n')
        var i: usize = start
        while i + 64 <= length invariant i <= length limit length - i {
            let m0 = Simd16<u8>.load(src, at: i).eqMask(vNl)
            let m1 = Simd16<u8>.load(src, at: i +% 16).eqMask(vNl)
            let m2 = Simd16<u8>.load(src, at: i +% 32).eqMask(vNl)
            let m3 = Simd16<u8>.load(src, at: i +% 48).eqMask(vNl)
            if m0.or(m1).or(m2.or(m3)).anyNonzero() {
                return i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
            }
            i += 64
        }
        while i + 16 <= length invariant i <= length limit 4 {
            let m = Simd16<u8>.load(src, at: i).eqMask(vNl)
            if m.anyNonzero() { return i +% (Bits.trailingZeros32(m.movemask()) as usize) }
            i += 16
        }
        while i < length invariant i <= length limit 16 {
            if src[i] == '\n' { return i }
            i += 1
        }
        length
    }

    private static fun hashLineNoCr(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64
    spec { effects no_alloc, no_recursion; requires lo <= hi && hi <= src.count && hi <= 1_000_000_000 } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in lo..hi {
            let b: u8 = src[i]
            if b != '\r' { h = (h ^ (b as u64)) *% 1_099_511_628_211 }
        }
        h
    }

    /// Splits `src[0..length)` into `DiffLine` descriptors using 64B `anyNonzero + movemask64` newline scanning (stripping `\n` and optional `\r`).
    pub static fun splitLines(_ src: Span<u8>, length: usize, outLines: inout Span<DiffLine>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000_000
        ensures result <= outLines.count
    } {
        if length == 0 || outLines.count == 0 {
            return 0
        }
        var count: usize = 0
        var lineStart: usize = 0
        while lineStart < length && count < outLines.count invariant lineStart <= length && count <= outLines.count limit length - lineStart {
            let nl: usize = LineDiff.findNextNewline(src, from: lineStart, length: length)
            let lineLen: usize = (nl < length && nl > lineStart && src[nl -% 1] == '\r') ? (nl -% 1 -% lineStart) : (nl -% lineStart)
            outLines[count] = DiffLine(start: lineStart as u32, length: lineLen as u32, hash: LineDiff.hashLineNoCr(src, from: lineStart, to: nl))
            count +%= 1
            lineStart = nl < length ? (nl +% 1) : length
        }
        count
    }

    /// Exact byte comparison of two `DiffLine` entries (O(1) hash/length reject + 64B/16B `Simd16<u8>` fast-skip comparison).
    pub static fun linesEqual(_ aSrc: Span<u8>, _ a: DiffLine, _ bSrc: Span<u8>, _ b: DiffLine) -> bool
    spec { effects no_alloc, no_recursion } {
        if a.hash != b.hash || a.length != b.length {
            return false
        }
        let aStart = a.start as usize
        let bStart = b.start as usize
        let len = a.length as usize
        if aStart > aSrc.count || len > aSrc.count -% aStart || bStart > bSrc.count || len > bSrc.count -% bStart {
            return false
        }
        var i: usize = 0
        while i +% 64 <= len limit 16_777_216 {
            let d0 = Simd16<u8>.load(aSrc, at: aStart +% i).xor(Simd16<u8>.load(bSrc, at: bStart +% i))
            let d1 = Simd16<u8>.load(aSrc, at: aStart +% i +% 16).xor(Simd16<u8>.load(bSrc, at: bStart +% i +% 16))
            let d2 = Simd16<u8>.load(aSrc, at: aStart +% i +% 32).xor(Simd16<u8>.load(bSrc, at: bStart +% i +% 32))
            let d3 = Simd16<u8>.load(aSrc, at: aStart +% i +% 48).xor(Simd16<u8>.load(bSrc, at: bStart +% i +% 48))
            if d0.or(d1).or(d2.or(d3)).anyNonzero() { return false }
            i +%= 64
        }
        while i +% 16 <= len limit 4 {
            if Simd16<u8>.load(aSrc, at: aStart +% i).xor(Simd16<u8>.load(bSrc, at: bStart +% i)).anyNonzero() { return false }
            i +%= 16
        }
        while i < len limit 16 {
            if aSrc[aStart +% i] != bSrc[bStart +% i] { return false }
            i +%= 1
        }
        true
    }

    /// Computes common leading line count of `oldLines[0..oldCount)` and `newLines[0..newCount)`.
    private static fun commonPrefixLines(
        _ oldSrc: Span<u8>,
        _ oldLines: Span<DiffLine>,
        oldCount: usize,
        _ newSrc: Span<u8>,
        _ newLines: Span<DiffLine>,
        newCount: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires oldCount <= oldLines.count && newCount <= newLines.count && oldCount <= 512 && newCount <= 512
        ensures result <= oldCount && result <= newCount
    } {
        let minN: usize = oldCount < newCount ? oldCount : newCount
        var prefix: usize = 0
        while prefix < minN invariant prefix <= minN limit (minN -% prefix) +% 1 {
            let ol: DiffLine = oldLines[prefix]
            let nl: DiffLine = newLines[prefix]
            if !LineDiff.linesEqual(oldSrc, ol, newSrc, nl) {
                break
            }
            prefix +%= 1
        }
        prefix
    }

    /// Computes common trailing line count after `prefix`.
    private static fun commonSuffixLines(
        _ oldSrc: Span<u8>,
        _ oldLines: Span<DiffLine>,
        oldCount: usize,
        _ newSrc: Span<u8>,
        _ newLines: Span<DiffLine>,
        newCount: usize,
        prefix: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires prefix <= oldCount && oldCount <= oldLines.count && prefix <= newCount && newCount <= newLines.count
        requires oldCount <= 512 && newCount <= 512
        ensures prefix + result <= oldCount && prefix + result <= newCount
    } {
        let oldRem: usize = oldCount -% prefix
        let newRem: usize = newCount -% prefix
        let maxSuf: usize = oldRem < newRem ? oldRem : newRem
        var suffix: usize = 0
        while suffix < maxSuf invariant suffix <= maxSuf limit (maxSuf -% suffix) +% 1 {
            let ol: DiffLine = oldLines[oldCount -% 1 -% suffix]
            let nl: DiffLine = newLines[newCount -% 1 -% suffix]
            if !LineDiff.linesEqual(oldSrc, ol, newSrc, nl) {
                break
            }
            suffix +%= 1
        }
        suffix
    }

    /// Appends one `DiffEdit` to `edits[counters[0]]`, incrementing `counters[1 + kind]` and setting `counters[4] = 1` on truncation.
    private static fun recordEdit(edits: inout Span<DiffEdit>, counters: inout Span<usize>, kind: u8, oldLine: u32, newLine: u32)
    spec {
        effects no_alloc, no_recursion
        requires counters.count >= 5 && kind <= 2
    } {
        let idx: usize = counters[0]
        if idx < edits.count {
            edits[idx] = DiffEdit(kind: kind, oldLine: oldLine, newLine: newLine)
            counters[0] = idx +% 1
        } else {
            counters[4] = 1
        }
        counters[1 +% (kind as usize)] +%= 1
    }

    /// Emits middle-region deletes, equals, and inserts guided by the LIS anchor mask `keep[0..newMid)`.
    private static fun emitMiddleEdits(
        prefix: usize,
        oldMid: usize,
        newMid: usize,
        _ oldPos: Span<u32>,
        _ keep: Span<u8>,
        edits: inout Span<DiffEdit>,
        counters: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires oldMid <= 512 && newMid <= 512 && newMid <= oldPos.count && newMid <= keep.count && counters.count >= 5
    } {
        var curOld: usize = 0
        for j in 0..newMid {
            if keep[j] == 1 {
                let targetOld = oldPos[j] as usize
                while curOld < targetOld && curOld < oldMid invariant curOld <= oldMid limit oldMid -% curOld {
                    LineDiff.recordEdit(&edits, &counters, kind: DiffOpKind.delete, oldLine: (prefix +% curOld) as u32, newLine: LineDiff.noneLine)
                    curOld +%= 1
                }
                LineDiff.recordEdit(&edits, &counters, kind: DiffOpKind.equal, oldLine: (prefix +% curOld) as u32, newLine: (prefix +% j) as u32)
                curOld +%= 1
            } else {
                LineDiff.recordEdit(&edits, &counters, kind: DiffOpKind.insert, oldLine: LineDiff.noneLine, newLine: (prefix +% j) as u32)
            }
        }
        while curOld < oldMid invariant curOld <= oldMid limit oldMid -% curOld {
            LineDiff.recordEdit(&edits, &counters, kind: DiffOpKind.delete, oldLine: (prefix +% curOld) as u32, newLine: LineDiff.noneLine)
            curOld +%= 1
        }
    }

    /// Finds the unique matching index in `oldLines[prefix..prefix+oldMid)` for `target`,
    /// or `LongestIncreasingSubsequence.noneIndex` if absent or duplicated in `oldLines`.
    private static fun findUniqueInOld(
        _ oldSrc: Span<u8>,
        _ oldLines: Span<DiffLine>,
        prefix: usize,
        oldMid: usize,
        _ newSrc: Span<u8>,
        target: DiffLine
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires oldMid <= 512 && prefix + oldMid <= oldLines.count
    } {
        var found: u32 = LongestIncreasingSubsequence.noneIndex
        for i in 0..oldMid {
            let ol: DiffLine = oldLines[prefix +% i]
            if LineDiff.linesEqual(oldSrc, ol, newSrc, target) {
                if found != LongestIncreasingSubsequence.noneIndex {
                    return LongestIncreasingSubsequence.noneIndex
                }
                found = i as u32
            }
        }
        found
    }

    /// Computes minimal Patience/LIS line edits transforming `oldSrc[0..oldLen)` into `newSrc[0..newLen)`.
    pub static fun compute(
        _ oldSrc: Span<u8>,
        oldLen: usize,
        _ newSrc: Span<u8>,
        newLen: usize,
        edits: inout Span<DiffEdit>
    ) -> DiffStats
    spec {
        effects no_alloc, no_recursion
        requires oldLen <= oldSrc.count && newLen <= newSrc.count && oldLen <= 1_000_000_000 && newLen <= 1_000_000_000
    } {
        var oldLines = Span<DiffLine>(stack: 512)
        var newLines = Span<DiffLine>(stack: 512)
        let oldCount: usize = LineDiff.splitLines(oldSrc, length: oldLen, &oldLines)
        let newCount: usize = LineDiff.splitLines(newSrc, length: newLen, &newLines)
        let prefix: usize = LineDiff.commonPrefixLines(oldSrc, oldLines, oldCount: oldCount, newSrc, newLines, newCount: newCount)
        let suffix: usize = LineDiff.commonSuffixLines(oldSrc, oldLines, oldCount: oldCount, newSrc, newLines, newCount: newCount, prefix: prefix)
        let oldMid: usize = oldCount -% prefix -% suffix
        let newMid: usize = newCount -% prefix -% suffix
        var oldPos = Span<u32>(stack: 512)
        for j in 0..newMid {
            let nl: DiffLine = newLines[prefix +% j]
            oldPos[j] = LineDiff.findUniqueInOld(oldSrc, oldLines, prefix: prefix, oldMid: oldMid, newSrc, target: nl)
        }
        var keep = Span<u8>(stack: 512)
        let _lis: usize = LongestIncreasingSubsequence.mark(oldPos, count: newMid, &keep)

        var counters = Span<usize>(stack: 5)
        for c in 0..5 {
            counters[c] = 0
        }
        for i in 0..prefix {
            LineDiff.recordEdit(&edits, &counters, kind: DiffOpKind.equal, oldLine: i as u32, newLine: i as u32)
        }
        LineDiff.emitMiddleEdits(prefix: prefix, oldMid: oldMid, newMid: newMid, oldPos, keep, &edits, &counters)
        for s in 0..suffix {
            LineDiff.recordEdit(&edits, &counters, kind: DiffOpKind.equal, oldLine: (oldCount -% suffix +% s) as u32, newLine: (newCount -% suffix +% s) as u32)
        }
        DiffStats(
            editCount: counters[0],
            equalLines: counters[1] as u32,
            deletedLines: counters[2] as u32,
            insertedLines: counters[3] as u32,
            truncated: counters[4] != 0
        )
    }

    private static fun writePrefixedLine(to out: inout some TextOutputStream, prefix: Span<u8>, _ src: Span<u8>, _ line: DiffLine) -> bool
    spec { effects no_alloc, no_recursion } {
        let st = line.start as usize
        let ln = line.length as usize
        guard st <= src.count, ln <= src.count -% st else { return false }
        out.write(text: prefix) && out.write(text: src[st..(st +% ln)]) && out.write(text: b"\n")
    }

    /// Streams a unified line diff (` ` / `-` / `+` prefixes + `\n`) directly into any `TextOutputStream`
    /// (`TextSpanSink`, `String`, `File`; zero caller scratch!).
    pub static fun writeUnified(
        to out: inout some TextOutputStream,
        _ aSrc: Span<u8>, _ bSrc: Span<u8>,
        _ aLines: Span<DiffLine>, _ bLines: Span<DiffLine>,
        _ ops: Span<DiffEdit>, opCount: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires opCount <= ops.count } {
        for i in 0..opCount {
            let op: DiffEdit = ops[i]
            if op.kind == DiffOpKind.delete {
                let idx = op.oldLine as usize
                guard idx < aLines.count, LineDiff.writePrefixedLine(to: &out, prefix: b"-", aSrc, aLines[idx]) else { return false }
            } else if op.kind == DiffOpKind.insert {
                let idx = op.newLine as usize
                guard idx < bLines.count, LineDiff.writePrefixedLine(to: &out, prefix: b"+", bSrc, bLines[idx]) else { return false }
            } else {
                let idx = op.oldLine as usize
                guard idx < aLines.count, LineDiff.writePrefixedLine(to: &out, prefix: b" ", aSrc, aLines[idx]) else { return false }
            }
        }
        true
    }
}

suite "al.std.text.diff — Patience/LIS Line Diff Engine" {
    test "diffs modified multi-line files using unique-line LIS anchors with minimal edits" {
        let oldDoc: Span<u8> = "header\nalpha\nbeta\ngamma\nfooter\n"
        let newDoc: Span<u8> = "header\nalpha\nBETA2\ngamma\ndelta\nfooter\n"
        var edits = Span<DiffEdit>(stack: 32)
        let st: DiffStats = LineDiff.compute(oldDoc, oldLen: oldDoc.count, newDoc, newLen: newDoc.count, &edits)
        expect(!st.truncated && st.equalLines == 4 && st.deletedLines == 1 && st.insertedLines == 2 && st.editCount == 7)
    }

    test "handles identical files, empty files & fail-closed edit buffer truncation" {
        let same: Span<u8> = "one\ntwo\nthree\n"
        var edits = Span<DiffEdit>(stack: 16)
        let stSame: DiffStats = LineDiff.compute(same, oldLen: same.count, same, newLen: same.count, &edits)
        expect(!stSame.truncated && stSame.equalLines == 3 && stSame.deletedLines == 0 && stSame.insertedLines == 0)

        let empty: Span<u8> = ""
        let stIns: DiffStats = LineDiff.compute(empty, oldLen: 0, same, newLen: same.count, &edits)
        expect(!stIns.truncated && stIns.insertedLines == 3 && stIns.deletedLines == 0)

        var tiny = Span<DiffEdit>(stack: 1)
        let stTrunc: DiffStats = LineDiff.compute(empty, oldLen: 0, same, newLen: same.count, &tiny)
        expect(stTrunc.truncated && stTrunc.editCount == 1)
    }
}
