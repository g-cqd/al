/// Zero-allocation UTF-8 codepoint-boundary `TextEditBuffer`, bounded clipboard insertion, and
/// IME marked-text composition (`proven mod al.std.ui.controls.text_edit`).
///
/// Guarantees caret movement (`moveLeft`, `moveRight`, `moveWordLeft`, `moveWordRight`),
/// selection (`anchorByte`, `caretByte`), bounded paste (`<= 65_536` bytes), and IME marked-text
/// composition never split a multi-byte UTF-8 sequence (`é`, `🚀`, CJK) and never allocate per keystroke.
///
/// ```al
/// let ed = TextEditBuffer(capacity: 128)
/// defer { ed.release() }
/// let n: u32 = ed.insertBytes("héllo 🚀")
/// ed.moveLeft()
/// n == 11 && ed.caretByte == 7
/// ```
proven mod al.std.ui.controls.text_edit

use al.std.graphics.render.render
use al.std.text.utf8_decoder

/// Immutable snapshot of active IME marked-text composition inside a `TextEditBuffer`.
pub struct ImeComposition: Equatable, Sendable {
    /// `true` while an IME composition session is active.
    pub let active: bool
    /// UTF-8 byte offset where the marked composition range begins.
    pub let markedStart: u32
    /// UTF-8 byte length of the marked composition range.
    pub let markedLen: u32
    /// Caret byte offset relative to `markedStart` (`0..markedLen`).
    pub let selectedOffset: u32

    /// Exclusive UTF-8 byte end offset of the marked composition range.
    pub var markedEnd: u32 { self.markedStart +% self.markedLen }

    /// Empty / inactive IME composition snapshot.
    pub static fun none() -> ImeComposition spec { effects no_alloc, no_recursion } {
        ImeComposition(active: false, markedStart: 0, markedLen: 0, selectedOffset: 0)
    }
}

/// Pure RUP-certified selection, bounded-paste, and UTF-8 / BiDi classification helpers (`no_alloc`, `no_recursion`).
pub struct TextEditMath: Sendable {
    /// Maximum bounded clipboard paste size in UTF-8 bytes (`64 KiB`).
    pub static let maxPasteCap: i64 = 65_536

    /// Returns the lower selection byte offset `min(anchor, caret)` formally proved within `[0, byteLen]`.
    pub static fun selStart(anchor: i64, caret: i64, byteLen: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires anchor >= 0 && caret >= 0 && byteLen >= 0 && anchor <= byteLen && caret <= byteLen
        ensures result >= 0 && result <= byteLen
    } { anchor <= caret ? anchor : caret }

    /// Returns the upper selection byte offset `max(anchor, caret)` formally proved within `[0, byteLen]`.
    pub static fun selEnd(anchor: i64, caret: i64, byteLen: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires anchor >= 0 && caret >= 0 && byteLen >= 0 && anchor <= byteLen && caret <= byteLen
        ensures result >= 0 && result <= byteLen
    } { anchor >= caret ? anchor : caret }

    /// Clamps requested clipboard paste byte length into `[0, min(requested, maxPaste)]` (`<= 65_536`).
    pub static fun clampedPasteBytes(requested: i64, maxPaste: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires requested >= 0 && maxPaste >= 0 && maxPaste <= 65_536
        ensures result >= 0 && result <= 65_536
    } { requested <= maxPaste ? requested : maxPaste }

    /// Returns `true` iff `byte` is a UTF-8 continuation byte (`0b10xx_xxxx`).
    pub static fun isUtf8Continuation(_ byte: u8) -> bool spec { effects no_alloc, no_recursion } {
        (byte & 0xC0) == 0x80
    }

    /// Returns `true` iff `byte` belongs to an identifier/word (ASCII `[A-Za-z0-9_]` or non-ASCII UTF-8).
    pub static fun isWordByte(_ byte: u8) -> bool spec { effects no_alloc, no_recursion } {
        byte >= 0x80 || (byte >= 'a' && byte <= 'z') || (byte >= 'A' && byte <= 'Z')
            || (byte >= '0' && byte <= '9') || byte == '_'
    }

    /// Returns `true` for ASCII/C1 control chars (except `\t`, `\n`) and Trojan-Source BiDi formatting scalars.
    pub static fun isControlOrBidi(_ cp: u32) -> bool spec { effects no_alloc, no_recursion } {
        if cp < 0x20 { return cp != 0x09 && cp != 0x0A }
        if cp == 0x7F || (cp >= 0x80 && cp <= 0x9F) || cp == 0x061C || cp == 0x200E || cp == 0x200F { return true }
        (cp >= 0x202A && cp <= 0x202E) || (cp >= 0x2066 && cp <= 0x2069)
    }
}

/// Linear zero-allocation UTF-8 editable text buffer with selection, bounded paste, and IME composition.
pub linear struct TextEditBuffer {
    let storage: u64
    let meta: u64
    /// Maximum UTF-8 byte capacity (`16..65_536`).
    pub let capacity: u32

    invariant { self.capacity >= 16 && self.capacity <= 65_536 }

    /// Maximum paste byte limit (`65_536` bytes = `64 KiB`).
    pub static let maxPasteBytes: u32 = 65_536

    /// Creates an empty `TextEditBuffer` with `capacity` clamped to `[16, 65_536]` bytes.
    pub init(capacity: u32 = 4096) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 65_536 ? 65_536 : capacity)
        let metaPtr: u64 = unsafe { allocateZeroed(8, stride: 4) }
        unsafe {
            var mp: *u32 = metaPtr
            mp[7] = cap
        }
        Self(
            storage: unsafe { allocateZeroed(cap as u64, stride: 1) },
            meta: metaPtr,
            capacity: cap
        )
    }

    /// Consumes and frees all backing allocations cleanly (`defer { ed.release() }`).
    pub consuming fun release() {
        if self.storage != 0 { unsafe { UnsafeRawBuffer.free(self.storage) } }
        if self.meta != 0 { unsafe { UnsafeRawBuffer.free(self.meta) } }
    }
    /// Current UTF-8 byte length (`0..capacity`).
    pub var byteLen: u32 { self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[0] } }
    /// Canonical byte-count alias for `byteLen`.
    pub var count: u32 { self.byteLen }
    /// `true` iff `byteLen == 0`.
    pub var isEmpty: bool { self.byteLen == 0 }
    /// Current active caret byte offset (`0..byteLen`, always on a UTF-8 codepoint boundary).
    pub var caretByte: u32 { self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[1] } }
    /// Current selection anchor byte offset (`0..byteLen`, always on a UTF-8 codepoint boundary).
    pub var anchorByte: u32 { self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[2] } }
    /// Returns the lower selection bound (`selStart() <= selEnd() <= byteLen`).
    pub fun selStart() -> u32 {
        let len: u32 = self.byteLen
        let a: u32 = self.anchorByte <= len ? self.anchorByte : len
        let c: u32 = self.caretByte <= len ? self.caretByte : len
        TextEditMath.selStart(anchor: a as i64, caret: c as i64, byteLen: len as i64) as u32
    }
    /// Returns the upper selection bound (`selStart() <= selEnd() <= byteLen`).
    pub fun selEnd() -> u32 {
        let len: u32 = self.byteLen
        let a: u32 = self.anchorByte <= len ? self.anchorByte : len
        let c: u32 = self.caretByte <= len ? self.caretByte : len
        TextEditMath.selEnd(anchor: a as i64, caret: c as i64, byteLen: len as i64) as u32
    }
    /// `true` iff a non-empty selection range exists (`selStart() < selEnd()`).
    pub var hasSelection: bool { self.selStart() < self.selEnd() }
    /// Returns the current IME marked-text composition snapshot.
    pub fun imeState() -> ImeComposition {
        if self.meta == 0 { return ImeComposition.none() }
        unsafe {
            let mp: *u32 = self.meta
            ImeComposition(active: mp[3] != 0, markedStart: mp[4], markedLen: mp[5], selectedOffset: mp[6])
        }
    }
    /// Reads the UTF-8 byte at `index` (or `0` if out of range).
    pub fun byteAt(_ index: u32) -> u8 {
        if self.storage == 0 || index >= self.byteLen { return 0 }
        unsafe { (self.storage as *u8)[index as u64] }
    }

    private fun clearImeMeta() {
        if self.meta == 0 { return }
        unsafe {
            var mp: *u32 = self.meta
            mp[3] = 0
            mp[4] = 0
            mp[5] = 0
            mp[6] = 0
        }
    }
    private fun setCursor(_ pos: u32, extendSelection: bool) {
        if self.meta == 0 { return }
        let clamped: u32 = pos <= self.byteLen ? pos : self.byteLen
        unsafe {
            var mp: *u32 = self.meta
            mp[1] = clamped
            if !extendSelection { mp[2] = clamped }
        }
    }
    private fun prevCharBoundary(_ pos: u32) -> u32 {
        if pos == 0 || self.storage == 0 { return 0 }
        var cur: u32 = pos <= self.byteLen ? (pos - 1) : (self.byteLen > 0 ? self.byteLen - 1 : 0)
        var steps: u32 = 0
        while cur > 0 && steps < 3 && TextEditMath.isUtf8Continuation(self.byteAt(cur)) limit 4 {
            cur -= 1
            steps += 1
        }
        cur
    }
    private fun nextCharBoundary(_ pos: u32) -> u32 {
        let len: u32 = self.byteLen
        if pos >= len || self.storage == 0 { return len }
        var cur: u32 = pos + 1
        var steps: u32 = 0
        while cur < len && steps < 3 && TextEditMath.isUtf8Continuation(self.byteAt(cur)) limit 4 {
            cur += 1
            steps += 1
        }
        cur
    }
    /// Clears all text, resets caret/anchor to `0`, and clears any IME composition.
    pub fun clear() {
        if self.meta == 0 { return }
        unsafe {
            var mp: *u32 = self.meta
            mp[0] = 0
            mp[1] = 0
            mp[2] = 0
        }
        self.clearImeMeta()
    }
    /// Moves caret left by one UTF-8 scalar (or collapses an active selection to `selStart()` when not extending).
    pub fun moveLeft(extendSelection: bool = false) {
        let target: u32 = (!extendSelection && self.hasSelection) ? self.selStart() : self.prevCharBoundary(self.caretByte)
        self.setCursor(target, extendSelection: extendSelection)
    }
    /// Moves caret right by one UTF-8 scalar (or collapses an active selection to `selEnd()` when not extending).
    pub fun moveRight(extendSelection: bool = false) {
        let target: u32 = (!extendSelection && self.hasSelection) ? self.selEnd() : self.nextCharBoundary(self.caretByte)
        self.setCursor(target, extendSelection: extendSelection)
    }
    /// Moves caret left to the start of the previous word (always landing on a valid UTF-8 boundary).
    pub fun moveWordLeft(extendSelection: bool = false) {
        var cur: u32 = self.caretByte
        while cur > 0 limit 65_536 {
            let prev: u32 = self.prevCharBoundary(cur)
            if TextEditMath.isWordByte(self.byteAt(prev)) { break }
            cur = prev
        }
        while cur > 0 limit 65_536 {
            let prev: u32 = self.prevCharBoundary(cur)
            if !TextEditMath.isWordByte(self.byteAt(prev)) { break }
            cur = prev
        }
        self.setCursor(cur, extendSelection: extendSelection)
    }
    /// Moves caret right past the current/next word (always landing on a valid UTF-8 boundary).
    pub fun moveWordRight(extendSelection: bool = false) {
        let len: u32 = self.byteLen
        var cur: u32 = self.caretByte
        while cur < len && !TextEditMath.isWordByte(self.byteAt(cur)) limit 65_536 { cur = self.nextCharBoundary(cur) }
        while cur < len && TextEditMath.isWordByte(self.byteAt(cur)) limit 65_536 { cur = self.nextCharBoundary(cur) }
        self.setCursor(cur, extendSelection: extendSelection)
    }
    /// Moves caret to byte `0` (extending selection when `extendSelection == true`).
    pub fun home(extendSelection: bool = false) { self.setCursor(0, extendSelection: extendSelection) }
    /// Moves caret to `byteLen` (extending selection when `extendSelection == true`).
    pub fun end(extendSelection: bool = false) { self.setCursor(self.byteLen, extendSelection: extendSelection) }
    /// Selects the entire buffer `[0, byteLen)`.
    pub fun selectAll() {
        if self.meta == 0 { return }
        unsafe {
            var mp: *u32 = self.meta
            mp[2] = 0
            mp[1] = mp[0]
        }
    }

    /// Copies the entire buffer into `out` (`0` allocations); returns bytes written.
    pub fun copyAllInto(_ out: inout Span<u8>) -> usize {
        let len = self.byteLen as usize
        let n: usize = len <= out.count ? len : out.count
        for i in 0..n { out[i] = self.byteAt(i as u32) }
        n
    }
    /// Copies the active selection `[selStart..selEnd)` into `out` (`0` allocations); returns bytes written.
    pub fun copySelectionInto(_ out: inout Span<u8>) -> usize {
        let s0: u32 = self.selStart()
        let s1: u32 = self.selEnd()
        if s1 <= s0 { return 0 }
        let spanLen = (s1 - s0) as usize
        let n: usize = spanLen <= out.count ? spanLen : out.count
        for i in 0..n { out[i] = self.byteAt(s0 +% (i as u32)) }
        n
    }
    private fun eraseRange(start: u32, end: u32) -> bool {
        let len: u32 = self.byteLen
        if self.storage == 0 || self.meta == 0 || start >= end || end > len { return false }
        let tail: u32 = len - end
        unsafe {
            var bp: *u8 = self.storage
            var mp: *u32 = self.meta
            for i in 0..(tail as usize) { bp[(start as u64) +% (i as u64)] = bp[(end as u64) +% (i as u64)] }
            mp[0] = len - (end - start)
            mp[1] = start
            mp[2] = start
        }
        true
    }
    /// Deletes the active selection `[selStart..selEnd)` if non-empty; returns `true` iff modified.
    pub fun deleteSelection() -> bool {
        let s0: u32 = self.selStart()
        let s1: u32 = self.selEnd()
        if s1 <= s0 { return false }
        self.clearImeMeta()
        self.eraseRange(start: s0, end: s1)
    }
    /// Deletes the active selection, or the full UTF-8 scalar preceding `caretByte`.
    pub fun deleteBackward() -> bool {
        if self.hasSelection { return self.deleteSelection() }
        let c: u32 = self.caretByte
        if c == 0 { return false }
        self.clearImeMeta()
        self.eraseRange(start: self.prevCharBoundary(c), end: c)
    }
    /// Deletes the active selection, or the full UTF-8 scalar starting at `caretByte`.
    pub fun deleteForward() -> bool {
        if self.hasSelection { return self.deleteSelection() }
        let c: u32 = self.caretByte
        if c >= self.byteLen { return false }
        self.clearImeMeta()
        self.eraseRange(start: c, end: self.nextCharBoundary(c))
    }

    private fun countInsertableBytes(_ bytes: Span<u8>, capLim: usize, room: u32, sanitize: bool) -> u32 {
        var srcIdx: usize = 0
        var accepted: u32 = 0
        while srcIdx < capLim limit 65_536 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: srcIdx)
            if sc.byteLength == 0 || srcIdx +% (sc.byteLength as usize) > capLim { break }
            if !sanitize || !TextEditMath.isControlOrBidi(sc.codePoint) {
                if accepted +% sc.byteLength > room { break }
                accepted +%= sc.byteLength
            }
            srcIdx +%= sc.byteLength as usize
        }
        accepted
    }

    private fun writeInsertableBytes(_ bytes: Span<u8>, capLim: usize, pos: u32, accepted: u32, sanitize: bool) -> u32
    spec { effects unsafe } {
        var bp: *u8 = self.storage
        var srcIdx: usize = 0
        var dstOff: u32 = 0
        while srcIdx < capLim && dstOff < accepted limit 65_536 {
            let sc: UTF8Scalar = UTF8Decoder.nextSpan(bytes, at: srcIdx)
            if sc.byteLength == 0 || srcIdx +% (sc.byteLength as usize) > capLim { break }
            if (!sanitize || !TextEditMath.isControlOrBidi(sc.codePoint)) && dstOff +% sc.byteLength <= accepted {
                for b in 0..(sc.byteLength as usize) { bp[((pos +% dstOff) as u64) +% (b as u64)] = bytes[srcIdx +% b] }
                dstOff +%= sc.byteLength
            }
            srcIdx +%= sc.byteLength as usize
        }
        dstOff
    }

    private fun insertAtCaretRaw(_ bytes: Span<u8>, sanitize: bool) -> u32 {
        if self.storage == 0 || self.meta == 0 { return 0 }
        let len: u32 = self.byteLen
        let room: u32 = len < self.capacity ? (self.capacity - len) : 0
        let capLim = TextEditMath.clampedPasteBytes(requested: bytes.count as i64, maxPaste: TextEditMath.maxPasteCap) as usize
        let accepted: u32 = self.countInsertableBytes(bytes, capLim: capLim, room: room, sanitize: sanitize)
        if accepted == 0 { return 0 }
        let pos: u32 = self.caretByte <= len ? self.caretByte : len
        let tail: u32 = len - pos
        unsafe {
            var bp: *u8 = self.storage
            var mp: *u32 = self.meta
            for rev in 0..(tail as usize) {
                let src: u64 = ((len - 1) as u64) -% (rev as u64)
                bp[src +% (accepted as u64)] = bp[src]
            }
            let written: u32 = self.writeInsertableBytes(bytes, capLim: capLim, pos: pos, accepted: accepted, sanitize: sanitize)
            mp[0] = len +% written
            mp[1] = pos +% written
            mp[2] = pos +% written
            return written
        }
    }

    /// Inserts bounded UTF-8 `bytes` (`<= 65_536` bytes, replacing active selection if any, never splitting
    /// multi-byte UTF-8 scalars, and stripping control/BiDi chars when `sanitize == true`).
    pub fun insertBytes(_ bytes: Span<u8>, sanitize: bool = true) -> u32 {
        _ = self.deleteSelection()
        self.clearImeMeta()
        self.insertAtCaretRaw(bytes, sanitize: sanitize)
    }

    /// Starts or updates an active IME marked-text composition at the caret (replacing prior marked text or selection).
    pub fun setMarkedText(_ bytes: Span<u8>, selectedOffset: u32 = 0, sanitize: bool = true) -> u32 {
        let cur: ImeComposition = self.imeState()
        if cur.active && cur.markedLen > 0 { _ = self.eraseRange(start: cur.markedStart, end: cur.markedEnd) }
        else { _ = self.deleteSelection() }
        let startPos: u32 = self.caretByte
        let written: u32 = self.insertAtCaretRaw(bytes, sanitize: sanitize)
        if self.meta == 0 { return written }
        unsafe {
            var mp: *u32 = self.meta
            mp[3] = written > 0 ? 1 : 0
            mp[4] = startPos
            mp[5] = written
            mp[6] = selectedOffset <= written ? selectedOffset : written
        }
        written
    }

    /// Commits the active IME marked text as final text and clears IME composition state; returns committed bytes.
    pub fun commitMarkedText() -> u32 {
        let cur: ImeComposition = self.imeState()
        if !cur.active { return 0 }
        let committed: u32 = cur.markedLen
        self.setCursor(cur.markedEnd, extendSelection: false)
        self.clearImeMeta()
        committed
    }

    /// Cancels the active IME composition, erasing marked text and restoring the caret to `markedStart`.
    pub fun cancelMarkedText() -> bool {
        let cur: ImeComposition = self.imeState()
        if !cur.active { return false }
        let startPos: u32 = cur.markedStart
        if cur.markedLen > 0 { _ = self.eraseRange(start: startPos, end: cur.markedEnd) }
        self.setCursor(startPos, extendSelection: false)
        self.clearImeMeta()
        true
    }
}

suite "TextEditBuffer — UTF-8 Caret, Selection, Bounded Paste & IME Composition" {
    test "navigates multi-byte UTF-8 without splitting bytes, selects, sanitizes & commits IME" {
        let ed = TextEditBuffer(capacity: 128)
        defer { ed.release() }
        expect(ed.insertBytes("héllo 🚀") == 11)
        ed.moveLeft()
        expect(ed.caretByte == 7)
        ed.moveLeft(extendSelection: true)
        expect(ed.selStart() == 6 && ed.selEnd() == 7)
        var sel = Span<u8>(stack: 16)
        expect(ed.copySelectionInto(&sel) == 1 && sel[0] == ' ')
        expect(ed.setMarkedText("日本") == 6 && ed.imeState().active)
        expect(ed.commitMarkedText() == 6 && !ed.imeState().active)
    }
}
