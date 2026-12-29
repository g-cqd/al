/// Zero-allocation editable `TextBuffer` and Apple macOS 26 `TextField` (`al.std.ui.controls.text_field`).
///
/// Exact macOS 26 `ControlSize.regular` geometry (`28 pt` height, `6 pt` corner radius, `13 pt` body font,
/// `10 pt` horizontal padding, `1 pt` border / `2 pt` focus ring), live macOS US-QWERTY typing, Shift,
/// Backspace, Left/Right/Home/End caret movement, Cmd+Backspace clear, and optional `isSecure: true`
/// bullet masking (`*`) that never leaks plaintext bytes into the render buffer.
///
/// ```al
/// let buf = TextBuffer(capacity: 32)
/// defer { buf.release() }
/// let ok: bool = buf.handleMacKey(keyCode: 0, modifiers: 0)
/// ok && buf.length == 1
/// ```
proven mod al.std.ui.controls.text_field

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
            'a', 's', 'd', 'f', 'h', 'g', 'z', 'x', 'c', 'v', 0, 'b', 'q', 'w', 'e', 'r',
            'y', 't', '1', '2', '3', '4', '6', '5', '=', '9', '7', '-', '8', '0', ']', 'o',
            'u', '[', 'i', 'p', 0, 'l', 'j', '\'', 'k', ';', '\\', ',', '/', 'n', 'm', '.',
            0, ' ', '`'
        ]
        let upper: Span<u8> = [
            'A', 'S', 'D', 'F', 'H', 'G', 'Z', 'X', 'C', 'V', 0, 'B', 'Q', 'W', 'E', 'R',
            'Y', 'T', '!', '@', '#', '$', '^', '%', '+', '(', '&', '_', '*', ')', '}', 'O',
            'U', '{', 'I', 'P', 0, 'L', 'J', '"', 'K', ':', '|', '<', '?', 'N', 'M', '>',
            0, ' ', '~'
        ]
        if (keyCode as usize) >= lower.count { return 0 }
        shift ? upper[keyCode as usize] : lower[keyCode as usize]
    }
}

/// Linear fixed-capacity UTF-8 editable text buffer (`0` per-keystroke heap allocations).
pub linear struct TextBuffer {
    let storage: u64
    let meta: u64
    /// Maximum UTF-8 byte capacity of this buffer (`16..4096`).
    pub let capacity: u32

    invariant { self.capacity >= 16 && self.capacity <= 4096 }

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
        if self.storage != 0 { unsafe { UnsafeRawBuffer.free(self.storage) } }
        if self.meta != 0 { unsafe { UnsafeRawBuffer.free(self.meta) } }
    }

    /// Current text length in bytes.
    pub var length: u32 { self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[0] } }

    /// Canonical `std/` byte-count alias for `length`.
    pub var count: u32 { self.length }

    /// Canonical `std/` emptiness predicate (`count == 0`).
    pub var isEmpty: bool { self.length == 0 }

    /// Current caret byte offset (`0..length`).
    pub fun caret() -> u32 { self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[1] } }

    /// Clears all text and resets caret to `0`.
    pub fun clear() {
        if self.meta == 0 { return }
        unsafe {
            var mp: *u32 = self.meta
            mp[0] = 0
            mp[1] = 0
        }
    }

    /// Replaces the buffer contents with static string `text` and moves caret to end.
    pub fun setText(_ text: Str) {
        if self.storage == 0 || self.meta == 0 { return }
        let lim = self.capacity as usize
        unsafe {
            let src = text as *u8
            var dst: *u8 = self.storage
            var mp: *u32 = self.meta
            var n: u32 = 0
            for i in 0..lim {
                let b: u8 = src[i]
                if b == 0 { break }
                dst[n as u64] = b
                n += 1
            }
            mp[0] = n
            mp[1] = n
        }
    }

    /// Inserts a printable byte at the current caret position (no-op if full).
    pub fun insertByte(_ byte: u8) -> bool {
        if self.storage == 0 || self.meta == 0 { return false }
        let len: u32 = self.length
        if len >= self.capacity || len >= 4096 { return false }
        let pos: u32 = self.caret() <= len ? self.caret() : len
        let shiftCount = (len -% pos) as usize
        unsafe {
            var buf: *u8 = self.storage
            var mp: *u32 = self.meta
            for k in 0..shiftCount {
                let src = (len -% 1 -% (k as u32)) as u64
                buf[src +% 1] = buf[src]
            }
            buf[pos as u64] = byte
            mp[0] = len +% 1
            mp[1] = pos +% 1
        }
        true
    }

    /// Deletes one byte immediately before the caret (Backspace).
    pub fun backspace() -> bool {
        if self.storage == 0 || self.meta == 0 { return false }
        let len: u32 = self.length
        let pos: u32 = self.caret() <= len ? self.caret() : len
        if pos == 0 || len == 0 || len > 4096 { return false }
        let tail = (len -% pos) as usize
        let baseDst: u32 = pos - 1
        unsafe {
            var buf: *u8 = self.storage
            var mp: *u32 = self.meta
            for k in 0..tail {
                let dst = (baseDst +% (k as u32)) as u64
                buf[dst] = buf[dst +% 1]
            }
            mp[0] = len - 1
            mp[1] = baseDst
        }
        true
    }

    /// Moves caret one byte left/right (`delta = -1` or `+1`) clamped to `[0, length]`.
    pub fun moveCaret(delta: i32) {
        if self.meta == 0 { return }
        let len: u32 = self.length
        let cur: u32 = self.caret() <= len ? self.caret() : len
        let next: u32 = delta < 0
            ? (cur > 0 ? cur - 1 : 0)
            : (cur < len ? cur + 1 : len)
        unsafe {
            var mp: *u32 = self.meta
            mp[1] = next
        }
    }

    /// Applies one macOS virtual keystroke (`keyCode`, `modifiers`) and returns `true` if handled.
    pub fun handleMacKey(keyCode: u32, modifiers: u32) -> bool {
        let cmd: bool = (modifiers & 0x10_0000) != 0
        let shift: bool = (modifiers & 0x2_0000) != 0
        if cmd && keyCode == 51 {
            self.clear()
            return true
        }
        switch keyCode {
            case 51 { return self.backspace() }
            case 123 {
                self.moveCaret(delta: -1)
                return true
            }
            case 124 {
                self.moveCaret(delta: 1)
                return true
            }
            case 115 {
                if self.meta != 0 {
                    unsafe {
                        var mp: *u32 = self.meta
                        mp[1] = 0
                    }
                }
                return true
            }
            case 119 {
                if self.meta != 0 {
                    unsafe {
                        var mp: *u32 = self.meta
                        mp[1] = self.length
                    }
                }
                return true
            }
            default {}
        }
        if cmd { return false }
        let ch: u8 = MacKeyMap.ascii(keyCode: keyCode, shift: shift)
        ch != 0 ? self.insertByte(ch) : false
    }

    private static fun pushByteIfRoom(out: inout Span<u8>, dst: inout usize, _ b: u8) {
        if dst < out.count {
            out[dst] = b
            dst += 1
        }
    }

    /// Copies buffer contents into `out` (with optional `|` caret bar when `showCaret` is true, and `*` masking when `isSecure` is true).
    pub fun renderBytes(out: inout Span<u8>, showCaret: bool, isSecure: bool = false) -> usize {
        if self.storage == 0 || out.count == 0 { return 0 }
        let len: u32 = self.length
        let pos: u32 = self.caret() <= len ? self.caret() : len
        let src: *u8 = self.storage
        var dst: usize = 0
        for i in 0..(len as usize) {
            if showCaret && (i as u32) == pos { TextBuffer.pushByteIfRoom(&out, &dst, '|') }
            if dst >= out.count { break }
            TextBuffer.pushByteIfRoom(&out, &dst, isSecure ? '*' : unsafe { src[i] })
        }
        if showCaret && pos == len { TextBuffer.pushByteIfRoom(&out, &dst, '|') }
        dst
    }

    private static fun asciiLower(_ b: u8) -> u8 { b >= 'A' && b <= 'Z' ? (b + 32) : b }

    private fun matchAt(start: usize, _ needle: Str, nLen: usize) -> bool
    spec { effects unsafe } {
        let src: *u8 = self.storage
        let np = needle as *u8
        for k in 0..nLen {
            if TextBuffer.asciiLower(src[start +% k]) != TextBuffer.asciiLower(np[k]) { return false }
        }
        true
    }

    /// Returns `true` if `needle` (`Str`) is a case-insensitive ASCII substring of this buffer.
    pub fun containsInsensitive(_ needle: Str) -> bool {
        if self.storage == 0 { return false }
        let hayLen = self.length as usize
        let np = needle as *u8
        var nLen: usize = 0
        for i in 0..64 {
            if unsafe { np[i] } == 0 { break }
            nLen +%= 1
        }
        if nLen == 0 { return true }
        if nLen > hayLen { return false }
        let maxStart: usize = (hayLen -% nLen) +% 1
        for start in 0..maxStart {
            if unsafe { self.matchAt(start: start, needle, nLen: nLen) } { return true }
        }
        false
    }

    private fun matchQueryAt(_ hay: Str, start: usize, qLen: usize) -> bool
    spec { effects unsafe } {
        let hp = hay as *u8
        let qp: *u8 = self.storage
        for k in 0..qLen {
            if TextBuffer.asciiLower(hp[start +% k]) != TextBuffer.asciiLower(qp[k]) { return false }
        }
        true
    }

    /// Returns `true` if this buffer's current text matches `haystack` (case-insensitive substring).
    pub fun matchesText(_ haystack: Str) -> bool {
        let qLen = self.length as usize
        if qLen == 0 { return true }
        if self.storage == 0 { return false }
        let hp = haystack as *u8
        var hLen: usize = 0
        for i in 0..128 {
            if unsafe { hp[i] } == 0 { break }
            hLen +%= 1
        }
        if qLen > hLen { return false }
        let maxStart: usize = (hLen -% qLen) +% 1
        for start in 0..maxStart {
            if unsafe { self.matchQueryAt(haystack, start: start, qLen: qLen) } { return true }
        }
        false
    }
}

/// Interactive Apple macOS 26 single-line `TextField` (`28 pt` height, `6 pt` radius, `13 pt` body font, `10 pt` pad).
///
/// Pass `isSecure: true` for password/token masking (`*`) that never emits plaintext bytes into the
/// rendered display buffer. Clicking focuses the field automatically with a `2 pt` accent focus ring.
@discardableResult
pub fun TextField(
    _ placeholder: Str,
    _ buffer: TextBuffer,
    id: u32,
    theme: UITheme = .dark(),
    size: f32 = 13.0,
    isSecure: bool = false
) -> View {
    let focused: bool = id != 0 && UISceneInput.activeFocusedID() == id
    if focused {
        let key: u64 = UISceneInput.takeKeyIfFocused(targetID: id)
        if key != 0xFFFF_FFFF_FFFF_FFFF {
            _ = buffer.handleMacKey(
                keyCode: (key & 0xFFFF_FFFF) as u32,
                modifiers: (key >> 32) as u32
            )
        }
    }
    let hasText: bool = buffer.length > 0
    var viewBuf = Span<u8>(stack: 260)
    let count: usize = buffer.renderBytes(&viewBuf, showCaret: focused, isSecure: isSecure)
    let ring: u32 = focused ? (theme.isHighContrast ? theme.primaryText : theme.accent) : theme.cardBorder
    let ringW: f32 = focused ? (theme.isHighContrast ? 2.5 : 2.0) : 1.0
    let fill: u32 = focused ? theme.elevated : theme.surface
    ZStack {
        Button("", id: id) {}
            .frame(height: 28.0)
            .background(fill, cornerRadius: 6.0)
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
    }.frame(height: 28.0).clipped(true)
}

suite "al.std.ui.controls.text_field Apple macOS 26 TextBuffer and TextField" {
    test "TextBuffer typing, caret, backspace, secure masking, and 28pt TextField focus ring" {
        let buf = TextBuffer(capacity: 64)
        let scene = UIScene(capacity: 64)
        let dl = DisplayList(capacity: 128)
        defer { buf.release()
            scene.release()
            dl.release() }
        _ = buf.handleMacKey(keyCode: 4, modifiers: 0x2_0000)
        _ = buf.handleMacKey(keyCode: 34, modifiers: 0)
        _ = buf.handleMacKey(keyCode: 123, modifiers: 0)
        _ = buf.handleMacKey(keyCode: 0, modifiers: 0)
        _ = buf.handleMacKey(keyCode: 51, modifiers: 0)
        UISceneInput.setFocused(scene, id: 500)
        UISceneInput.setPendingKey(scene, keyCode: 18, modifiers: 0x2_0000)
        _ = renderScene(scene) { TextField("Type...", buf, id: 500, theme: .dark()) }
        _ = UISceneEngine.layout(scene, size: Size(width: 240.0, height: 48.0))
        _ = UISceneEngine.paint(scene, dl, size: Size(width: 240.0, height: 48.0))
        var masked = Span<u8>(stack: 16)
        let mLen: usize = buf.renderBytes(&masked, showCaret: false, isSecure: true)
        expect(buf.length == 3 && buf.containsInsensitive("h!i") && dl.count >= 3)
        expect(mLen == 3 && masked[0] == '*' && masked[1] == '*' && masked[2] == '*')
    }
}
