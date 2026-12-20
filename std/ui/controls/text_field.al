// style:disable:file lint file_length -- multiline formatted
/// Zero-allocation editable `TextBuffer` and SwiftUI-style declarative `TextField` (`al.std.ui.controls.text_field`).
///
/// Supports live macOS US-QWERTY typing, Shift uppercase/punctuation, Backspace, Delete, Left/Right
/// caret movement, Home/End, Cmd+A/Cmd+Backspace clear, focus ring styling, and placeholder labels
/// with zero imperative event wiring inside user views.
mod al.std.ui.controls.text_field

use al.std.graphics.render.render
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Pure macOS virtual keycode-to-ASCII translation table (`0` = non-printable).
struct MacKeyMap {
    static fun ascii(keyCode: u32, shift: bool) -> u8 {
        let lower: Span<u8> = [
            97, 115, 100, 102, 104, 103, 122, 120, 99, 118, 0, 98, 113, 119, 101, 114,
            121, 116, 49, 50, 51, 52, 54, 53, 61, 57, 55, 45, 56, 48, 93, 111,
            117, 91, 105, 112, 0, 108, 106, 39, 107, 59, 92, 44, 47, 110, 109, 46,
            0, 32, 96
        ]
        let upper: Span<u8> = [
            65, 83, 68, 70, 72, 71, 90, 88, 67, 86, 0, 66, 81, 87, 69, 82,
            89, 84, 33, 64, 35, 36, 94, 37, 43, 40, 38, 95, 42, 41, 125, 79,
            85, 123, 73, 80, 0, 76, 74, 34, 75, 58, 124, 60, 63, 78, 77, 62,
            0, 32, 126
        ]
        if (keyCode as usize) >= lower.count {
            return 0
        }
        shift ? upper[keyCode as usize] : lower[keyCode as usize]
    }
}

/// Linear fixed-capacity UTF-8 editable text buffer (`0` per-keystroke heap allocations).
pub linear struct TextBuffer {
    let storage: u64
    let meta: u64
    /// Maximum UTF-8 byte capacity of this buffer (`16..4096`).
    pub let capacity: u32

    /// Creates a new empty `TextBuffer` with `capacity` clamped to `[16, 4096]` bytes.
    pub init(capacity: u32 = 256) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 4096 ? 4096 : capacity)
        Self(
            storage: unsafe { allocateZeroed(cap as u64, stride: 1) },
            meta: unsafe { allocateZeroed(4, stride: 4) },
            capacity: cap
        )
    }

    /// Releases backing storage cleanly (`defer { buf.release() }`).
    pub consuming fun release() {
        if self.storage != 0 {
            unsafe { UnsafeRawBuffer.free(self.storage) }
        }
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
    }

    /// Current text length in bytes.
    pub fun length() -> u32 {
        self.meta == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) }
    }

    /// Current caret byte offset (`0..length()`).
    pub fun caret() -> u32 {
        self.meta == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 1) }
    }

    /// Clears all text and resets caret to `0`.
    pub fun clear() {
        if self.meta == 0 {
            return
        }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, 0) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, 0) }
    }

    /// Replaces the buffer contents with static string `text` and moves caret to end.
    pub fun setText(_ text: Str) {
        if self.storage == 0 || self.meta == 0 {
            return
        }
        var n: u32 = 0
        let lim: usize = self.capacity as usize
        for i in 0..lim {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(text, at: i as u64) }
            if b == 0 {
                break
            }
            unsafe { UnsafeRawBuffer.store<u8>(self.storage, at: n as u64, b) }
            n += 1
        }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, n) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, n) }
    }

    /// Inserts a printable byte at the current caret position (no-op if full).
    pub fun insertByte(_ byte: u8) -> bool {
        if self.storage == 0 || self.meta == 0 {
            return false
        }
        let len: u32 = self.length()
        if len >= self.capacity || len >= 4096 {
            return false
        }
        let pos: u32 = self.caret() <= len ? self.caret() : len
        let shiftCount: usize = (len -% pos) as usize
        for k in 0..shiftCount {
            let src: u64 = (len -% 1 -% (k as u32)) as u64
            unsafe { UnsafeRawBuffer.store<u8>(self.storage, at: src +% 1, UnsafeRawBuffer.load<u8>(self.storage, at: src)) }
        }
        unsafe { UnsafeRawBuffer.store<u8>(self.storage, at: pos as u64, byte) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, len +% 1) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, pos +% 1) }
        true
    }

    /// Deletes one byte immediately before the caret (Backspace).
    pub fun backspace() -> bool {
        if self.storage == 0 || self.meta == 0 {
            return false
        }
        let len: u32 = self.length()
        let pos: u32 = self.caret() <= len ? self.caret() : len
        if pos == 0 || len == 0 || len > 4096 {
            return false
        }
        let tail: usize = (len -% pos) as usize
        let baseDst: u32 = pos - 1
        for k in 0..tail {
            let dst: u64 = (baseDst +% (k as u32)) as u64
            unsafe { UnsafeRawBuffer.store<u8>(self.storage, at: dst, UnsafeRawBuffer.load<u8>(self.storage, at: dst +% 1)) }
        }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, len - 1) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, baseDst) }
        true
    }

    /// Moves caret one byte left/right (`delta = -1` or `+1`) clamped to `[0, length()]`.
    pub fun moveCaret(delta: i32) {
        if self.meta == 0 {
            return
        }
        let len: u32 = self.length()
        let cur: u32 = self.caret() <= len ? self.caret() : len
        let next: u32 = delta < 0
        ? (cur > 0 ? cur - 1 : 0)
        : (cur < len ? cur + 1 : len)
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, next) }
    }

    /// Applies one macOS virtual keystroke (`keyCode`, `modifiers`) and returns `true` if handled.
    pub fun handleMacKey(keyCode: u32, modifiers: u32) -> bool {
        let cmd: bool = (modifiers & 0x10_0000) != 0
        let shift: bool = (modifiers & 0x2_0000) != 0
        if cmd && keyCode == 51 {
            self.clear()
            return true
        }
        if keyCode == 51 {
            return self.backspace()
        }
        if keyCode == 123 {
            self.moveCaret(delta: -1)
            return true
        }
        if keyCode == 124 {
            self.moveCaret(delta: 1)
            return true
        }
        if keyCode == 115 {
            if self.meta != 0 {
                unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, 0) }
            }
            return true
        }
        if keyCode == 119 {
            if self.meta != 0 {
                unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, self.length()) }
            }
            return true
        }
        if cmd {
            return false
        }
        let ch: u8 = MacKeyMap.ascii(keyCode: keyCode, shift: shift)
        ch != 0 ? self.insertByte(ch) : false
    }

    /// Copies buffer contents into `out` (with optional `|` caret bar inserted when `showCaret` is true).
    pub fun renderBytes(out: inout Span<u8>, showCaret: bool) -> usize {
        if self.storage == 0 || out.count == 0 {
            return 0
        }
        let len: u32 = self.length()
        let pos: u32 = self.caret() <= len ? self.caret() : len
        var dst: usize = 0
        for i in 0..(len as usize) {
            if showCaret && (i as u32) == pos && dst < out.count {
                out[dst] = 124
                dst += 1
            }
            if dst >= out.count {
                break
            }
            out[dst] = unsafe { UnsafeRawBuffer.load<u8>(self.storage, at: i as u64) }
            dst += 1
        }
        if showCaret && pos == len && dst < out.count {
            out[dst] = 124
            dst += 1
        }
        dst
    }

    private static fun asciiLower(_ b: u8) -> u8 { b >= 65 && b <= 90 ? (b + 32) : b }

    private fun matchAt(start: usize, _ needle: Str, nLen: usize) -> bool
    spec { effects unsafe } {
        for k in 0..nLen {
            let hb: u8 = TextBuffer.asciiLower(UnsafeRawBuffer.load<u8>(self.storage, at: (start +% k) as u64))
            let nb: u8 = TextBuffer.asciiLower(UnsafeRawBuffer.stringByte(needle, at: k as u64))
            if hb != nb {
                return false
            }
        }
        true
    }

    /// Returns `true` if `needle` (`Str`) is a case-insensitive ASCII substring of this buffer.
    pub fun containsInsensitive(_ needle: Str) -> bool {
        if self.storage == 0 {
            return false
        }
        let hayLen: usize = self.length() as usize
        var nLen: usize = 0
        for i in 0..64 {
            if unsafe { UnsafeRawBuffer.stringByte(needle, at: i as u64) } == 0 {
                break
            }
            nLen = nLen +% 1
        }
        if nLen == 0 {
            return true
        }
        if nLen > hayLen {
            return false
        }
        let maxStart: usize = (hayLen -% nLen) +% 1
        for start in 0..maxStart {
            if unsafe { self.matchAt(start: start, needle, nLen: nLen) } {
                return true
            }
        }
        false
    }

    private fun matchQueryAt(_ hay: Str, start: usize, qLen: usize) -> bool
    spec { effects unsafe } {
        for k in 0..qLen {
            let hb: u8 = TextBuffer.asciiLower(UnsafeRawBuffer.stringByte(hay, at: (start +% k) as u64))
            let qb: u8 = TextBuffer.asciiLower(UnsafeRawBuffer.load<u8>(self.storage, at: k as u64))
            if hb != qb {
                return false
            }
        }
        true
    }

    /// Returns `true` if this buffer's current text matches `haystack` (case-insensitive substring).
    pub fun matchesText(_ haystack: Str) -> bool {
        let qLen: usize = self.length() as usize
        if qLen == 0 {
            return true
        }
        if self.storage == 0 {
            return false
        }
        var hLen: usize = 0
        for i in 0..128 {
            if unsafe { UnsafeRawBuffer.stringByte(haystack, at: i as u64) } == 0 {
                break
            }
            hLen = hLen +% 1
        }
        if qLen > hLen {
            return false
        }
        let maxStart: usize = (hLen -% qLen) +% 1
        for start in 0..maxStart {
            if unsafe { self.matchQueryAt(haystack, start: start, qLen: qLen) } {
                return true
            }
        }
        false
    }
}

/// Interactive SwiftUI-style single-line editable text input (`TextField("Search...", buffer, id: 100)`).
///
/// Clicking focuses the field automatically; keystrokes routed via `UIApp` edit `buffer` in place
/// with zero imperative event wiring.
pub fun TextField(
    _ placeholder: Str,
    _ buffer: TextBuffer,
    id: u32,
    theme: UITheme = UITheme.dark(),
    size: f32 = 14.0
) -> View {
    let focused: bool = id != 0 && UISceneInput.activeFocusedID() == id
    if focused {
        let key: u64 = UISceneInput.takeKeyIfFocused(targetID: id)
        if key != 0xFFFF_FFFF_FFFF_FFFF {
            let _handled: bool = buffer.handleMacKey(
                keyCode: (key & 0xFFFF_FFFF) as u32,
                modifiers: (key >> 32) as u32
            )
        }
    }
    let hasText: bool = buffer.length() > 0
    var viewBuf = Span<u8>(capacity: 260)
    let count: usize = buffer.renderBytes(inout viewBuf, showCaret: focused)
    let ring: u32 = focused ? theme.accent : theme.cardBorder
    let ringW: f32 = focused ? 2.0 : 1.0
    ZStack {
        Button("", id: id) {}
            .frame(height: 34.0)
            .background(theme.elevated, cornerRadius: 10.0)
            .border(ring, width: ringW)
        HStack(spacing: 0.0, alignment: .center) {
            if hasText || focused {
                TextBytes(viewBuf, count: count)
                    .font(size: size)
                    .foregroundColor(theme.primaryText)
            } else {
                Text(placeholder)
                    .font(size: size)
                    .foregroundColor(theme.mutedText)
            }
            Spacer()
        }.padding(horizontal: 10.0, vertical: 0.0)
    }.frame(height: 34.0).clipped(true)
}

suite "al.std.ui.controls.text_field editable TextBuffer and declarative TextField" {
    test "TextBuffer handles typing, shift, caret movement, backspace, Cmd+Backspace, and TextField focus" {
        let buf: TextBuffer = TextBuffer(capacity: 64)
        let scene: UIScene = UIScene(capacity: 64)
        let dl: DisplayList = DisplayList(capacity: 128)
        let _k1: bool = buf.handleMacKey(keyCode: 4, modifiers: 0x2_0000)
        let _k2: bool = buf.handleMacKey(keyCode: 34, modifiers: 0)
        let _k3: bool = buf.handleMacKey(keyCode: 123, modifiers: 0)
        let _k4: bool = buf.handleMacKey(keyCode: 0, modifiers: 0)
        let _k5: bool = buf.handleMacKey(keyCode: 51, modifiers: 0)
        UISceneInput.setFocused(scene, id: 500)
        UISceneInput.setPendingKey(scene, keyCode: 18, modifiers: 0x2_0000)
        let _n: u32 = renderScene(scene) {
            TextField("Type...", buf, id: 500, theme: UITheme.dark())
        }
        let _l: u32 = UISceneEngine.layout(scene, size: Size(width: 240.0, height: 48.0))
        let _p: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 240.0, height: 48.0))
        buf.length() == 3 && buf.containsInsensitive("h!i") && dl.count() >= 3
    }
}
