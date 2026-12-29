/// `al.std.diagnostics.dolly` — Zero-allocation Type-1 (exact), Type-2 (renamed-identifier), and
/// Type-3 (structural Jaccard similarity) code clone detector (`proven`, `no_alloc`, `no_recursion`),
/// providing `dolly` parity over tokenized source streams.
///
/// ```al
/// let kinds: Span<u8> = [1, 2, 3, 4, 1, 2, 3, 4]
/// let hashes: Span<u64> = [10, 20, 30, 40, 10, 20, 30, 40]
/// var out = Span<CloneFinding>(stack: 4)
/// CloneDetector.detect(kinds, hashes, tokenCount: 8, windowLen: 4, minSimilarityBps: 7_500, &out) >= 1
/// ```
proven mod al.std.diagnostics.dolly

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Clone class discriminator matching Bellon / `dolly` taxonomy.
pub struct CloneKind: Sendable {
    /// Identical token sequence (Type-1 exact clone) (`1`).
    pub static let exact: u8 = 1
    /// Identical token kinds with renamed identifiers or changed literals (Type-2 parameterized clone) (`2`).
    pub static let renamed: u8 = 2
    /// Structurally similar windows exceeding Jaccard similarity threshold (Type-3 near clone) (`3`).
    pub static let structural: u8 = 3

    /// Human-readable clone category label (`exact`, `renamed`, `structural`, `none`).
    pub static fun name(_ kind: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        kind == 1 ? b"exact" : (kind == 2 ? b"renamed" : (kind == 3 ? b"structural" : b"none"))
    }
}

/// One detected clone pair between window `[aStart..aStart+len)` and `[bStart..bStart+len)`.
pub struct CloneFinding: Equatable, TextOutputStreamable, Sendable {
    /// Clone category (`CloneKind.*`).
    pub let kind: u8
    /// Start token index of the first clone occurrence.
    pub let aStart: u32
    /// Start token index of the second clone occurrence.
    pub let bStart: u32
    /// Window length in tokens.
    pub let length: u32
    /// Similarity score in basis points (`0..=10_000`; `10_000` = 100.00%).
    pub let similarityBps: u32

    /// `TextOutputStreamable`: streams `"CloneFinding(kind=<k>, a=<a>, b=<b>, len=<l>, simBps=<s>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CloneFinding(kind=")
            && TextStreamFmt.writeText(to: &out, CloneKind.name(self.kind))
            && TextStreamFmt.writeText(to: &out, b", a=")
            && TextStreamFmt.writeU64(to: &out, self.aStart as u64)
            && TextStreamFmt.writeText(to: &out, b", b=")
            && TextStreamFmt.writeU64(to: &out, self.bStart as u64)
            && TextStreamFmt.writeText(to: &out, b", len=")
            && TextStreamFmt.writeU64(to: &out, self.length as u64)
            && TextStreamFmt.writeText(to: &out, b", simBps=")
            && TextStreamFmt.writeU64(to: &out, self.similarityBps as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this clone finding into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-allocation Type-1 / Type-2 / Type-3 clone detection engine (`proven`, `no_alloc`, `no_recursion`).
///
/// Operates on parallel `tokenKinds: Span<u8>` (structural kind, e.g. keyword/operator/ident/literal)
/// and `tokenHashes: Span<u64>` (exact lexeme hash).
pub struct CloneDetector: Sendable {
    /// Computes rolling 64-bit FNV-1a fingerprint of `hashes[start..start+windowLen)`.
    pub static fun hashWindow(_ hashes: Span<u64>, start: usize, windowLen: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= hashes.count && windowLen <= hashes.count -% start && windowLen <= 1_000_000
    } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..windowLen {
            h = (h ^ hashes[start +% i]) *% 1_099_511_628_211
        }
        h
    }

    /// Computes rolling 64-bit FNV-1a fingerprint of structural token kinds `kinds[start..start+windowLen)`
    /// (identifier/literal spelling erased for Type-2 clone detection).
    pub static fun hashKindsWindow(_ kinds: Span<u8>, start: usize, windowLen: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= kinds.count && windowLen <= kinds.count -% start && windowLen <= 1_000_000
    } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..windowLen {
            h = (h ^ (kinds[start +% i] as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Returns `true` when `hashes[a..a+len)` and `hashes[b..b+len)` match element-for-element.
    private static fun exactMatch(_ hashes: Span<u64>, a: usize, b: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a <= hashes.count && len <= hashes.count -% a && b <= hashes.count && len <= hashes.count -% b
    } {
        for i in 0..len {
            if hashes[a +% i] != hashes[b +% i] {
                return false
            }
        }
        true
    }

    /// Computes positional structural similarity (`0..=10_000` bps) between two token-kind windows
    /// `kindsA[aStart..aStart+len)` and `kindsB[bStart..bStart+len)`.
    pub static fun structuralSimilarityBps(
        _ kindsA: Span<u8>,
        aStart: usize,
        _ kindsB: Span<u8>,
        bStart: usize,
        len: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires len <= 1_000_000 && aStart <= kindsA.count && len <= kindsA.count -% aStart
        requires bStart <= kindsB.count && len <= kindsB.count -% bStart
        ensures result <= 10_000
    } {
        if len == 0 {
            return 10_000
        }
        var same: u64 = 0
        for i in 0..len invariant same <= (i as u64) {
            if kindsA[aStart +% i] == kindsB[bStart +% i] {
                same +%= 1
            }
        }
        let bps: u64 = (same *% 10_000) / (len as u64)
        bps > 10_000 ? 10_000 : (bps as u32)
    }

    /// Classifies a candidate window pair `(i, j)` of length `windowLen` into a `CloneFinding` (`kind == 0` when below threshold).
    private static fun classifyPair(
        _ kinds: Span<u8>,
        _ hashes: Span<u64>,
        i: usize,
        j: usize,
        windowLen: usize,
        hExactA: u64,
        hKindA: u64,
        minSimilarityBps: u32
    ) -> CloneFinding
    spec {
        effects no_alloc, no_recursion
        requires windowLen <= 4_096 && i <= kinds.count && windowLen <= kinds.count -% i
        requires j <= kinds.count && windowLen <= kinds.count -% j
        requires i <= hashes.count && windowLen <= hashes.count -% i
        requires j <= hashes.count && windowLen <= hashes.count -% j
        requires minSimilarityBps <= 10_000
    } {
        let hExactB: u64 = CloneDetector.hashWindow(hashes, start: j, windowLen: windowLen)
        if hExactA == hExactB && CloneDetector.exactMatch(hashes, a: i, b: j, len: windowLen) {
            return CloneFinding(kind: CloneKind.exact, aStart: i as u32, bStart: j as u32, length: windowLen as u32, similarityBps: 10_000)
        }
        let hKindB: u64 = CloneDetector.hashKindsWindow(kinds, start: j, windowLen: windowLen)
        let sim: u32 = CloneDetector.structuralSimilarityBps(kinds, aStart: i, kinds, bStart: j, len: windowLen)
        if hKindA == hKindB && sim == 10_000 {
            return CloneFinding(kind: CloneKind.renamed, aStart: i as u32, bStart: j as u32, length: windowLen as u32, similarityBps: 10_000)
        }
        if sim >= minSimilarityBps {
            return CloneFinding(kind: CloneKind.structural, aStart: i as u32, bStart: j as u32, length: windowLen as u32, similarityBps: sim)
        }
        CloneFinding(kind: 0, aStart: 0, bStart: 0, length: 0, similarityBps: 0)
    }

    /// Scans non-overlapping token windows of length `windowLen` in `0..tokenCount` for Type-1 exact,
    /// Type-2 renamed-identifier, and Type-3 structural clones (`similarityBps >= minSimilarityBps`).
    /// Returns the number of findings written into `outFindings`.
    pub static fun detect(
        _ kinds: Span<u8>,
        _ hashes: Span<u64>,
        tokenCount: usize,
        windowLen: usize,
        minSimilarityBps: u32,
        outFindings: inout Span<CloneFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokenCount <= kinds.count && tokenCount <= hashes.count && tokenCount <= 4_096
        requires minSimilarityBps <= 10_000
        ensures result <= outFindings.count
    } {
        if windowLen == 0 || tokenCount < windowLen *% 2 || outFindings.count == 0 {
            return 0
        }
        let limit: usize = tokenCount -% windowLen +% 1
        var found: usize = 0
        var i: usize = 0
        while i < limit invariant i <= limit && found <= outFindings.count limit (limit -% i) +% 1 {
            let hExactA: u64 = CloneDetector.hashWindow(hashes, start: i, windowLen: windowLen)
            let hKindA: u64 = CloneDetector.hashKindsWindow(kinds, start: i, windowLen: windowLen)
            var j: usize = i +% windowLen
            while j < limit invariant j <= limit && found <= outFindings.count limit (limit -% j) +% 1 {
                if found >= outFindings.count {
                    return found
                }
                let f: CloneFinding = CloneDetector.classifyPair(kinds, hashes, i: i, j: j, windowLen: windowLen, hExactA: hExactA, hKindA: hKindA, minSimilarityBps: minSimilarityBps)
                if f.kind != 0 {
                    outFindings[found] = f
                    found +%= 1
                    j +%= windowLen
                } else {
                    j +%= 1
                }
            }
            i +%= windowLen
        }
        found
    }
}

suite "al.std.diagnostics.dolly — Type-1, Type-2 & Type-3 Code Clone Detector" {
    test "detects exact Type-1, renamed-identifier Type-2 & structural Type-3 clones accurately" {
        // Window 0 (0..4): kinds=[1,2,3,4], hashes=[10,20,30,40]
        // Window 1 (4..8): exact copy (Type-1)
        // Window 2 (8..12): same kinds [1,2,3,4], renamed hashes [10,99,30,88] (Type-2)
        // Window 3 (12..16): 3/4 kinds match [1,2,3,9] -> 7500 bps (Type-3)
        let kinds: Span<u8> = [1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 9]
        let hashes: Span<u64> = [10, 20, 30, 40, 10, 20, 30, 40, 10, 99, 30, 88, 10, 77, 30, 55]
        var out = Span<CloneFinding>(stack: 16)
        let n: usize = CloneDetector.detect(kinds, hashes, tokenCount: 16, windowLen: 4, minSimilarityBps: 7_500, &out)
        expect(n >= 3)
        let f0: CloneFinding = out[0]
        let f1: CloneFinding = out[1]
        let f2: CloneFinding = out[2]
        expect(f0.kind == CloneKind.exact && f0.aStart == 0 && f0.bStart == 4 && f0.similarityBps == 10_000)
        expect(f1.kind == CloneKind.renamed && f1.aStart == 0 && f1.bStart == 8 && f1.similarityBps == 10_000)
        expect(f2.kind == CloneKind.structural && f2.aStart == 0 && f2.bStart == 12 && f2.similarityBps == 7_500)
    }

    test "returns 0 findings when all windows are distinct below threshold" {
        let kinds: Span<u8> = [1, 2, 3, 4, 5, 6, 7, 8]
        let hashes: Span<u64> = [1, 2, 3, 4, 5, 6, 7, 8]
        var out = Span<CloneFinding>(stack: 8)
        expect(CloneDetector.detect(kinds, hashes, tokenCount: 8, windowLen: 4, minSimilarityBps: 7_500, &out) == 0)
    }
}
