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

/// BloodKit-smooth zero-allocation pointer drag capture state (`no_alloc`, `no_recursion`, `Sendable`).
///
/// Tracks `hotNodeID` (currently hovered node) and `heldNodeID` (captured drag owner) so dragging a
/// `Slider`, `SplitPane`, or scrollbar stays locked to `heldNodeID` even after the pointer leaves its
/// bounding box, releasing cleanly on `onPointerUp` or `cancel`.
pub struct PointerCaptureState: Equatable, Sendable {
    /// Currently hovered interactive node ID (`0` = none).
    pub var hotNodeID: u32
    /// Currently pointer-captured drag owner node ID (`0` = none).
    pub var heldNodeID: u32
    /// Pointer X coordinate at capture start (logical points).
    pub var startX: f32
    /// Pointer Y coordinate at capture start (logical points).
    pub var startY: f32
    /// Most recent sanitized pointer X coordinate.
    pub var lastX: f32
    /// Most recent sanitized pointer Y coordinate.
    pub var lastY: f32
    /// Captured control bounding box origin X (for `normalizedX`).
    pub var captureX: f32
    /// Captured control bounding box origin Y (for `normalizedY`).
    pub var captureY: f32
    /// Captured control width (`> 0` for normalized slider/split math).
    pub var captureWidth: f32
    /// Captured control height (`> 0` for normalized vertical drag math).
    pub var captureHeight: f32
    /// `true` once pointer has moved while `heldNodeID != 0`.
    pub var isDragging: bool

    /// Idle initial pointer-capture state (`hotNodeID = 0`, `heldNodeID = 0`).
    pub static fun idle() -> PointerCaptureState spec { effects no_alloc, no_recursion } {
        PointerCaptureState(
            hotNodeID: 0, heldNodeID: 0, startX: 0.0, startY: 0.0, lastX: 0.0, lastY: 0.0,
            captureX: 0.0, captureY: 0.0, captureWidth: 0.0, captureHeight: 0.0, isDragging: false
        )
    }

    /// Effective interaction owner (`heldNodeID` while captured, otherwise `hotNodeID`).
    pub var activeNodeID: u32 spec { effects no_alloc, no_recursion } {
        self.heldNodeID != 0 ? self.heldNodeID : self.hotNodeID
    }
    /// `true` when a control currently owns pointer capture.
    pub var isCaptured: bool spec { effects no_alloc, no_recursion } { self.heldNodeID != 0 }
    /// Total horizontal drag displacement since `onPointerDown`.
    pub var dragDeltaX: f32 spec { effects no_alloc, no_recursion } { self.lastX - self.startX }
    /// Total vertical drag displacement since `onPointerDown`.
    pub var dragDeltaY: f32 spec { effects no_alloc, no_recursion } { self.lastY - self.startY }

    /// Clamped `[0.0, 1.0]` horizontal position inside the captured control's bounds (NaN-safe).
    pub fun normalizedX() -> f32 spec { effects no_alloc, no_recursion } {
        if self.captureWidth <= 0.001 { return 0.0 }
        FloatMath.clamp((self.lastX - self.captureX) / self.captureWidth, lower: 0.0, upper: 1.0)
    }

    /// Clamped `[0.0, 1.0]` vertical position inside the captured control's bounds (NaN-safe).
    pub fun normalizedY() -> f32 spec { effects no_alloc, no_recursion } {
        if self.captureHeight <= 0.001 { return 0.0 }
        FloatMath.clamp((self.lastY - self.captureY) / self.captureHeight, lower: 0.0, upper: 1.0)
    }

    /// Begins pointer capture on `hitNodeID` with optional control bounds; returns `heldNodeID`.
    pub mutating fun onPointerDown(
        hitNodeID: u32, x: f32, y: f32,
        boundsX: f32 = 0.0, boundsY: f32 = 0.0, boundsW: f32 = 0.0, boundsH: f32 = 0.0
    ) -> u32 spec { effects no_alloc, no_recursion } {
        let sx: f32 = FloatMath.sanitize(x, fallback: 0.0)
        let sy: f32 = FloatMath.sanitize(y, fallback: 0.0)
        self.hotNodeID = hitNodeID
        self.heldNodeID = hitNodeID
        self.startX = sx
        self.startY = sy
        self.lastX = sx
        self.lastY = sy
        self.captureX = FloatMath.sanitize(boundsX, fallback: 0.0)
        self.captureY = FloatMath.sanitize(boundsY, fallback: 0.0)
        self.captureWidth = FloatMath.max(FloatMath.sanitize(boundsW, fallback: 0.0), 0.0)
        self.captureHeight = FloatMath.max(FloatMath.sanitize(boundsH, fallback: 0.0), 0.0)
        self.isDragging = false
        self.heldNodeID
    }

    /// Updates pointer position & hover target; stays locked to `heldNodeID` even when `hitNodeID == 0`!
    pub mutating fun onPointerMove(hitNodeID: u32, x: f32, y: f32) -> u32 spec { effects no_alloc, no_recursion } {
        let sx: f32 = FloatMath.sanitize(x, fallback: self.lastX)
        let sy: f32 = FloatMath.sanitize(y, fallback: self.lastY)
        self.hotNodeID = hitNodeID
        self.lastX = sx
        self.lastY = sy
        if self.heldNodeID != 0 {
            let dx: f32 = FloatMath.abs(sx - self.startX)
            let dy: f32 = FloatMath.abs(sy - self.startY)
            if dx > 0.25 || dy > 0.25 { self.isDragging = true }
            return self.heldNodeID
        }
        self.hotNodeID
    }

    /// Releases pointer capture cleanly and returns the previously captured `heldNodeID` (`0` if none).
    pub mutating fun onPointerUp(hitNodeID: u32, x: f32, y: f32) -> u32 spec { effects no_alloc, no_recursion } {
        let released: u32 = self.heldNodeID
        self.hotNodeID = hitNodeID
        self.lastX = FloatMath.sanitize(x, fallback: self.lastX)
        self.lastY = FloatMath.sanitize(y, fallback: self.lastY)
        self.heldNodeID = 0
        self.isDragging = false
        released
    }

    /// Cancels active pointer capture (e.g. on Escape or window focus loss).
    pub mutating fun cancel() spec { effects no_alloc, no_recursion } {
        self.heldNodeID = 0
        self.isDragging = false
    }

    /// Convenience dispatcher routing a `UIEvent` (`pointerDown`/`pointerMoved`/`pointerUp`) cleanly.
    pub mutating fun dispatch(_ ev: UIEvent, hitNodeID: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        self.dispatchInBounds(ev, hitNodeID: hitNodeID, boundsX: 0.0, boundsY: 0.0, boundsW: 0.0, boundsH: 0.0)
    }

    /// Dispatches a `UIEvent` with explicit control bounds (used on `pointerDown` for normalized `Slider`/`SplitPane` drags).
    pub mutating fun dispatchInBounds(_ ev: UIEvent, hitNodeID: u32, boundsX: f32, boundsY: f32, boundsW: f32, boundsH: f32) -> u32
    spec { effects no_alloc, no_recursion } {
        if ev.kind == EventKind.pointerDown {
            return self.onPointerDown(hitNodeID: hitNodeID, x: ev.x, y: ev.y, boundsX: boundsX, boundsY: boundsY, boundsW: boundsW, boundsH: boundsH)
        }
        if ev.kind == EventKind.pointerMoved { return self.onPointerMove(hitNodeID: hitNodeID, x: ev.x, y: ev.y) }
        if ev.kind == EventKind.pointerUp { return self.onPointerUp(hitNodeID: hitNodeID, x: ev.x, y: ev.y) }
        if ev.kind == EventKind.windowClosed { self.cancel() }
        self.activeNodeID
    }
}

suite "al.std.ui.core.input AppKit coordinate flip, NaN sanitization & BloodKit drag capture" {
    test "fromAppKit flips Y axis, sanitizes NaN, and PointerCaptureState stays locked across leave/move/up" {
        let nan: f32 = 0.0 / 0.0
        let event = UIEvent.fromAppKit(EventKind.pointerDown, x: 120.0, y: 100.0, windowHeight: 600.0)
        let invalid = UIEvent.fromAppKit(EventKind.pointerMoved, x: nan, y: nan, windowHeight: 600.0)
        expect(event.kind == EventKind.pointerDown && event.x == 120.0 && event.y == 500.0)
        expect(invalid.x == 0.0 && invalid.y == 600.0)

        var cap = PointerCaptureState.idle()
        expect(!cap.isCaptured && cap.activeNodeID == 0)
        let downTarget: u32 = cap.onPointerDown(hitNodeID: 500, x: 150.0, y: 20.0, boundsX: 100.0, boundsY: 10.0, boundsW: 200.0, boundsH: 20.0)
        expect(downTarget == 500 && cap.isCaptured && cap.heldNodeID == 500 && cap.normalizedX() > 0.24 && cap.normalizedX() < 0.26)
        // Pointer leaves slider bounds (hitNodeID == 0, y way outside!) — heldNodeID stays 500!
        let dragTarget: u32 = cap.onPointerMove(hitNodeID: 0, x: 250.0, y: 180.0)
        expect(dragTarget == 500 && cap.isDragging && cap.hotNodeID == 0 && cap.heldNodeID == 500 && cap.normalizedX() > 0.74 && cap.normalizedX() < 0.76)
        // Pointer up releases cleanly
        let upReleased: u32 = cap.onPointerUp(hitNodeID: 0, x: 350.0, y: 180.0)
        expect(upReleased == 500 && !cap.isCaptured && !cap.isDragging && cap.heldNodeID == 0 && cap.normalizedX() == 1.0)
    }
}
