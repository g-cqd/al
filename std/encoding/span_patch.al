/// Surgical Byte-Range Splicer `SpanPatch` for Lossless Comment-Preserving Edits (`al.std.encoding.span_patch`).
///
/// Applies up to `64` non-overlapping `(start, end, replacement)` edits onto any UTF-8 source buffer
/// (`al.toml`, XML, JSON, YAML) into a `String` while preserving 100% of surrounding comments, blank
/// lines, indentation, and key ordering — without paying for a 5,000-LOC lossless CST!
///
/// ```al
/// var patch = SpanPatch()
/// defer { patch.release() }
/// let _ok: bool = patch.addReplace(start: 6, end: 11, replacement: b"al")
/// var out = String(capacity: 32)
/// defer { out.release() }
/// patch.apply(to: b"hello world!", into: &out) == SpanPatchStatus.ok && out.equalsString("hello al!", count: 9)
/// ```
proven mod al.std.encoding.span_patch

use al.std.collections.array
use al.std.text.string
use al.std.text.text_stream

/// Outcome status codes returned by `SpanPatch.apply`.
pub struct SpanPatchStatus: Sendable {
    /// All edits validated and applied cleanly (`0`).
    pub static var ok: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    /// One or more edit spans are out of bounds (`start > end || end > source.count`) (`1`).
    pub static var outOfBounds: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// Two edits overlap (`prev.end > next.start`) — rejected fail-closed (`2`).
    pub static var overlappingSpans: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    /// Patch exceeded the `64`-edit capacity (`3`).
    pub static var limitExceeded: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
}

/// Linear surgical byte-span patcher (`<= 64` non-overlapping edits, flat SoA scalar `Array<usize>`s, `0` leaks).
pub linear struct SpanPatch: Releasable {
    var starts: Array<usize>
    var ends: Array<usize>
    var repOffs: Array<usize>
    var repLens: Array<usize>
    var repArena: String
    var overflowed: bool

    /// Maximum edits per `SpanPatch` batch (`64`).
    pub static var maxEdits: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    /// Creates an empty `SpanPatch`.
    pub init() {
        Self(
            starts: Array<usize>(), ends: Array<usize>(),
            repOffs: Array<usize>(), repLens: Array<usize>(),
            repArena: String(capacity: 128), overflowed: false
        )
    }

    /// Releases all internal edit arrays and replacement byte arena cleanly.
    pub consuming fun release() {
        self.starts.release()
        self.ends.release()
        self.repOffs.release()
        self.repLens.release()
        self.repArena.release()
    }

    /// Number of queued edits.
    pub var count: usize { self.starts.count }

    /// Queues replacing `source[start..end)` with `replacement`. Returns `false` if full or `start > end`.
    pub mutating fun addReplace(start: usize, end: usize, replacement: Span<u8>) -> bool {
        if start > end || self.starts.count >= SpanPatch.maxEdits {
            if self.starts.count >= SpanPatch.maxEdits { self.overflowed = true }
            return false
        }
        let off: usize = self.repArena.count
        self.repArena.appendBytes(replacement)
        self.starts.append(start)
        self.ends.append(end)
        self.repOffs.append(off)
        self.repLens.append(replacement.count)
        true
    }

    /// Queues inserting `text` at byte offset `at` (zero-width span `at..at`).
    pub mutating fun addInsert(at offset: usize, text: Span<u8>) -> bool {
        self.addReplace(start: offset, end: offset, replacement: text)
    }

    /// Queues deleting `source[start..end)` (empty replacement).
    pub mutating fun addDelete(start: usize, end: usize) -> bool {
        self.addReplace(start: start, end: end, replacement: b"")
    }

    /// Sorts edit indices ascending by `(start, end)` using stable insertion sort into `order[0..n)`.
    private fun sortOrder(_ order: inout Span<usize>, n: usize) {
        for i in 0..n { order[i] = i }
        for i in 1..n {
            let keyIdx: usize = order[i]
            let ks: usize = self.starts.get(keyIdx)
            let ke: usize = self.ends.get(keyIdx)
            var j: usize = i
            while j > 0 limit 64 {
                let pIdx: usize = order[j -% 1]
                let ps: usize = self.starts.get(pIdx)
                let pe: usize = self.ends.get(pIdx)
                if ps < ks || (ps == ks && pe <= ke) { break }
                order[j] = pIdx
                j -%= 1
            }
            order[j] = keyIdx
        }
    }

    /// Validates all queued edits against `sourceLen` in sorted order (rejects OOB & overlapping spans).
    private fun validateSorted(_ order: Span<usize>, n: usize, sourceLen: usize) -> u32 {
        if self.overflowed { return SpanPatchStatus.limitExceeded }
        var prevEnd: usize = 0
        for i in 0..n {
            let idx: usize = order[i]
            let s: usize = self.starts.get(idx)
            let e: usize = self.ends.get(idx)
            if s > e || e > sourceLen { return SpanPatchStatus.outOfBounds }
            if i > 0 && s < prevEnd { return SpanPatchStatus.overlappingSpans }
            prevEnd = e
        }
        SpanPatchStatus.ok
    }

    /// Applies all queued non-overlapping edits onto `source`, appending the patched document into `out`.
    /// Preserves 100% of untouched bytes (comments, whitespace, key order); leaves `out` untouched on error!
    pub fun apply(to source: Span<u8>, into out: inout String) -> u32 {
        let n: usize = self.starts.count
        if self.overflowed { return SpanPatchStatus.limitExceeded }
        if n == 0 {
            out.appendBytes(source)
            return SpanPatchStatus.ok
        }
        var order = Span<usize>(stack: 64)
        self.sortOrder(&order, n: n)
        let vStatus: u32 = self.validateSorted(order, n: n, sourceLen: source.count)
        if vStatus != SpanPatchStatus.ok { return vStatus }

        var cursor: usize = 0
        for i in 0..n {
            let idx: usize = order[i]
            let s: usize = self.starts.get(idx)
            let e: usize = self.ends.get(idx)
            let rOff: usize = self.repOffs.get(idx)
            let rLen: usize = self.repLens.get(idx)
            if s > cursor { out.appendBytes(source[cursor..s]) }
            if rLen > 0 { out.appendSubstring(self.repArena.asSubstring().slice(from: rOff, to: rOff +% rLen)) }
            cursor = e
        }
        if cursor < source.count { out.appendBytes(source[cursor..source.count]) }
        SpanPatchStatus.ok
    }

    /// Streams all queued non-overlapping edits onto `source` directly into any `TextOutputStream`
    /// (`TextSpanSink` 0-alloc, `OutputRawSpan`, `String`, `File`), leaving `out` untouched on validation error!
    pub fun writeApplied(to out: inout some TextOutputStream, _ src: Span<u8>) -> bool {
        let n: usize = self.starts.count
        guard !self.overflowed else { return false }
        if n == 0 { return out.write(text: src) }
        var order = Span<usize>(stack: 64)
        self.sortOrder(&order, n: n)
        guard self.validateSorted(order, n: n, sourceLen: src.count) == SpanPatchStatus.ok else { return false }

        let repSpan: Span<u8> = self.repArena.utf8
        var cursor: usize = 0
        for i in 0..n {
            let idx: usize = order[i]
            let s: usize = self.starts.get(idx)
            let e: usize = self.ends.get(idx)
            let rOff: usize = self.repOffs.get(idx)
            let rLen: usize = self.repLens.get(idx)
            if s > cursor { guard out.write(text: src[cursor..s]) else { return false } }
            if rLen > 0 { guard out.write(text: repSpan[rOff..(rOff +% rLen)]) else { return false } }
            cursor = e
        }
        cursor < src.count ? out.write(text: src[cursor..src.count]) : true
    }

    /// Buffer-free helper returning a freshly patched owned `String?` (`nil` on out-of-bounds, overlap, or overflow).
    pub fun applyString(_ src: Span<u8>) -> String? {
        var out = String(capacity: src.count +% self.repArena.count)
        if self.apply(to: src, into: &out) != SpanPatchStatus.ok {
            out.release()
            return nil
        }
        out
    }
}

suite "al.std.encoding.span_patch — Comment-Preserving Surgical Byte-Span Splicing" {
    test "applies out-of-order replace/insert/delete edits preserving comments and rejects overlapping spans" {
        let toml: Span<u8> = b"# Header comment\n[package]\nname = \"demo\"\nversion = \"0.1.0\" # keep!\n"
        var p = SpanPatch()
        defer { p.release() }
        // Add edits intentionally out of offset order (version before name)
        expect(p.addReplace(start: 52, end: 57, replacement: b"0.70.0"))
        expect(p.addReplace(start: 35, end: 39, replacement: b"keystone"))
        var out = String(capacity: 128)
        defer { out.release() }
        expect(p.apply(to: toml, into: &out) == SpanPatchStatus.ok)
        let want: Str = "# Header comment\n[package]\nname = \"keystone\"\nversion = \"0.70.0\" # keep!\n"
        expect(out.equalsString(want, count: 72))

        // Overlapping spans MUST fail closed with SpanPatchStatus.overlappingSpans!
        var bad = SpanPatch()
        defer { bad.release() }
        let _a: bool = bad.addReplace(start: 5, end: 15, replacement: b"X")
        let _b: bool = bad.addReplace(start: 10, end: 20, replacement: b"Y")
        var out2 = String(capacity: 32)
        defer { out2.release() }
        expect(bad.apply(to: toml, into: &out2) == SpanPatchStatus.overlappingSpans && out2.count == 0)
    }
}
