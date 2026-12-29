/// Platform-neutral UI input events (`EventKind`, `KeyCode`, `UIEvent`) with NaN/Inf sanitization
/// and AppKit (bottom-left) -> top-left coordinate normalization.
proven mod al.std.ui.core.input

use al.std.core.protocols
use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Normalized platform-neutral UI event kinds.
pub struct EventKind: Sendable {
    /// No pending event (`0`).
    pub static let none: u32 = 0
    /// Primary pointer button pressed (`1`).
    pub static let pointerDown: u32 = 1
    /// Primary pointer button released (`2`).
    pub static let pointerUp: u32 = 2
    /// Pointer cursor moved (`3`).
    pub static let pointerMoved: u32 = 3
    /// Trackpad or mouse-wheel scroll event (`4`).
    pub static let scroll: u32 = 4
    /// Hardware key pressed (`5`).
    pub static let keyDown: u32 = 5
    /// Host window closed (`6`).
    pub static let windowClosed: u32 = 6

    /// Human-readable event kind label (`none`, `pointerDown`, `pointerUp`, `pointerMoved`, `scroll`, `keyDown`, `windowClosed`).
    pub static fun name(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 0 { b"none" }
            case 1 { b"pointerDown" }
            case 2 { b"pointerUp" }
            case 3 { b"pointerMoved" }
            case 4 { b"scroll" }
            case 5 { b"keyDown" }
            case 6 { b"windowClosed" }
            default { b"unknown" }
        }
    }
}

/// Platform-neutral virtual key codes (macOS hardware keycodes normalized where needed).
pub struct KeyCode: Sendable {
    /// Key `A` (`0`).
    pub static let keyA: u32 = 0
    /// Key `Z` (`6`).
    pub static let keyZ: u32 = 6
    /// Key `C` (`8`).
    pub static let keyC: u32 = 8
    /// Key `V` (`9`).
    pub static let keyV: u32 = 9
    /// Key `Q` (`12`).
    pub static let keyQ: u32 = 12
    /// Key `W` (`13`).
    pub static let keyW: u32 = 13
    /// Digit `1` (`18`).
    pub static let digit1: u32 = 18
    /// Digit `2` (`19`).
    pub static let digit2: u32 = 19
    /// Digit `3` (`20`).
    pub static let digit3: u32 = 20
    /// Digit `4` (`21`).
    pub static let digit4: u32 = 21
    /// Equal / Plus key (`24`).
    pub static let equal: u32 = 24
    /// Minus key (`27`).
    pub static let minus: u32 = 27
    /// Return / Enter key (`36`).
    pub static let returnKey: u32 = 36
    /// Key `M` (`46`).
    pub static let keyM: u32 = 46
    /// Tab key (`48`).
    pub static let tab: u32 = 48
    /// Space bar (`49`).
    pub static let space: u32 = 49
    /// Backspace / Delete (`51`).
    pub static let delete: u32 = 51
    /// Escape key (`53`).
    pub static let escape: u32 = 53
    /// Left Arrow (`123`).
    pub static let arrowLeft: u32 = 123
    /// Right Arrow (`124`).
    pub static let arrowRight: u32 = 124
    /// Down Arrow (`125`).
    pub static let arrowDown: u32 = 125
    /// Up Arrow (`126`).
    pub static let arrowUp: u32 = 126
}

/// Normalized UI event in top-left logical points (all floats guaranteed finite).
/// `Equatable` is compiler-synthesized directly from the protocol conformance.
pub struct UIEvent: Equatable, TextOutputStreamable, Sendable {
    /// Event kind discriminator (see `EventKind`).
    pub let kind: u32
    /// Pointer X coordinate in top-left logical points.
    pub let x: f32
    /// Pointer Y coordinate in top-left logical points.
    pub let y: f32
    /// Vertical scroll delta in logical points.
    pub let deltaY: f32
    /// Virtual key code for `EventKind.keyDown` events.
    pub let keyCode: u32
    /// Bitmask of keyboard modifiers or packed scroll phase metadata.
    pub let modifiers: u32

    /// Constructs an empty `EventKind.none` sentinel event.
    pub static fun none() -> UIEvent {
        UIEvent(kind: EventKind.none, x: 0.0, y: 0.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
    }

    /// Constructs a NaN-sanitized pointer event at `(x, y)` in top-left logical points.
    pub static fun pointer(_ kind: u32, x: f32, y: f32) -> UIEvent {
        UIEvent(
            kind: kind,
            x: FloatMath.sanitize(x, fallback: 0.0),
            y: FloatMath.sanitize(y, fallback: 0.0),
            deltaY: 0.0,
            keyCode: 0,
            modifiers: 0
        )
    }

    /// Converts AppKit `NSEvent.locationInWindow` (bottom-left origin) to top-left logical points.
    ///
    /// ```al
    /// let ev: UIEvent = UIEvent.fromAppKit(EventKind.pointerDown, x: 42.0, y: 100.0, windowHeight: 600.0)
    /// ev.kind == EventKind.pointerDown && ev.x == 42.0 && ev.y == 500.0
    /// ```
    pub static fun fromAppKit(_ kind: u32, x: f32, y: f32, windowHeight: f32) -> UIEvent {
        let safeX: f32 = FloatMath.sanitize(x, fallback: 0.0)
        let safeY: f32 = FloatMath.sanitize(y, fallback: 0.0)
        let safeHeight: f32 = FloatMath.max(FloatMath.sanitize(windowHeight, fallback: 0.0), 0.0)
        UIEvent.pointer(kind, x: safeX, y: safeHeight - safeY)
    }

    /// Constructs a key-down event for virtual key `code` and modifier mask `modifiers`.
    pub static fun keyDown(_ code: u32, modifiers: u32) -> UIEvent {
        UIEvent(kind: EventKind.keyDown, x: 0.0, y: 0.0, deltaY: 0.0, keyCode: code, modifiers: modifiers)
    }

    /// Constructs a NaN-sanitized scroll-wheel or trackpad event at `(x, y)`.
    pub static fun wheel(x: f32, y: f32, deltaY: f32, modifiers: u32 = 0) -> UIEvent {
        UIEvent(
            kind: EventKind.scroll,
            x: FloatMath.sanitize(x, fallback: 0.0),
            y: FloatMath.sanitize(y, fallback: 0.0),
            deltaY: FloatMath.sanitize(deltaY, fallback: 0.0),
            keyCode: 0,
            modifiers: modifiers
        )
    }

    /// Returns `true` if a scroll event came from a precise device (trackpad / Magic Mouse).
    pub var isPreciseScroll: bool { (self.modifiers & 1) != 0 }

    /// Returns AppKit `NSEvent.phase` bitmask packed into a scroll event (`began=1, changed=4, ended=8, cancelled=16`).
    pub var scrollPhase: u32 { (self.modifiers >> 1) & 63 }

    /// Returns AppKit `NSEvent.momentumPhase` bitmask packed into a scroll event.
    pub var scrollMomentumPhase: u32 { (self.modifiers >> 7) & 63 }

    private static fun writeFixed1(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 1, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    private fun writeKeyDetails(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b", key=")
            && TextStreamFmt.writeU64(to: &out, self.keyCode as u64)
            && TextStreamFmt.writeText(to: &out, b", mods=0x")
            && TextStreamFmt.writeHex(to: &out, self.modifiers as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    private fun writePointerDetails(to out: inout some TextOutputStream) -> bool {
        let okXY: bool = TextStreamFmt.writeText(to: &out, b", x=")
            && UIEvent.writeFixed1(to: &out, self.x)
            && TextStreamFmt.writeText(to: &out, b", y=")
            && UIEvent.writeFixed1(to: &out, self.y)
        if !okXY { return false }
        if self.kind == EventKind.scroll {
            return TextStreamFmt.writeText(to: &out, b", dy=")
                && UIEvent.writeFixed1(to: &out, self.deltaY)
                && TextStreamFmt.writeByte(to: &out, ')')
        }
        TextStreamFmt.writeByte(to: &out, ')')
    }

    /// `TextOutputStreamable`: streams structured `UIEvent(kind=..., ...)` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !TextStreamFmt.writeText(to: &out, b"UIEvent(kind=") || !TextStreamFmt.writeText(to: &out, EventKind.name(self.kind)) { return false }
        self.kind == EventKind.keyDown ? self.writeKeyDetails(to: &out) : self.writePointerDetails(to: &out)
    }

    /// Formats this UI input event into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

suite "al.std.ui.core.input AppKit coordinate flip and NaN sanitization" {
    test "fromAppKit flips Y axis and sanitizes NaN" {
        let nan: f32 = 0.0 / 0.0
        let event = UIEvent.fromAppKit(EventKind.pointerDown, x: 120.0, y: 100.0, windowHeight: 600.0)
        let invalid = UIEvent.fromAppKit(EventKind.pointerMoved, x: nan, y: nan, windowHeight: 600.0)
        expect(event.kind == EventKind.pointerDown)
        expect(event.x == 120.0)
        expect(event.y == 500.0)
        expect(invalid.x == 0.0)
        expect(invalid.y == 600.0)
    }
}
