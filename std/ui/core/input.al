/// Platform-neutral UI input events (`EventKind`, `KeyCode`, `UIEvent`) with NaN/Inf sanitization
/// and AppKit (bottom-left) -> top-left coordinate normalization.
mod al.std.ui.core.input

use al.std.math.float_math

/// Normalized platform-neutral UI event kinds.
pub struct EventKind {
    pub fun none() -> u32 { 0 }
    pub fun pointerDown() -> u32 { 1 }
    pub fun pointerUp() -> u32 { 2 }
    pub fun pointerMoved() -> u32 { 3 }
    pub fun scroll() -> u32 { 4 }
    pub fun keyDown() -> u32 { 5 }
    pub fun windowClosed() -> u32 { 6 }
}

/// Platform-neutral virtual key codes (macOS hardware keycodes normalized where needed).
pub struct KeyCode {
    pub fun tab() -> u32 { 48 }
    pub fun space() -> u32 { 49 }
    pub fun escape() -> u32 { 53 }
    pub fun returnKey() -> u32 { 36 }
    pub fun minus() -> u32 { 27 }
    pub fun equal() -> u32 { 24 }
}

/// Normalized UI event in top-left logical points (all floats guaranteed finite).
pub struct UIEvent {
    pub let kind: u32
    pub let x: f32
    pub let y: f32
    pub let deltaY: f32
    pub let keyCode: u32
    pub let modifiers: u32

    pub fun none() -> UIEvent {
        UIEvent(kind: EventKind.none(), x: 0.0, y: 0.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
    }

    pub fun pointer(_ kind: u32, x: f32, y: f32) -> UIEvent {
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
    pub fun fromAppKit(_ kind: u32, x: f32, y: f32, windowHeight: f32) -> UIEvent {
        let safeX: f32 = FloatMath.sanitize(x, fallback: 0.0)
        let safeY: f32 = FloatMath.sanitize(y, fallback: 0.0)
        let safeHeight: f32 = FloatMath.max(FloatMath.sanitize(windowHeight, fallback: 0.0), 0.0)
        UIEvent.pointer(kind, x: safeX, y: safeHeight - safeY)
    }

    pub fun keyDown(_ code: u32, modifiers: u32) -> UIEvent {
        UIEvent(kind: EventKind.keyDown(), x: 0.0, y: 0.0, deltaY: 0.0, keyCode: code, modifiers: modifiers)
    }

    pub fun wheel(x: f32, y: f32, deltaY: f32, modifiers: u32 = 0) -> UIEvent {
        UIEvent(
            kind: EventKind.scroll(),
            x: FloatMath.sanitize(x, fallback: 0.0),
            y: FloatMath.sanitize(y, fallback: 0.0),
            deltaY: FloatMath.sanitize(deltaY, fallback: 0.0),
            keyCode: 0,
            modifiers: modifiers
        )
    }

    /// Returns `true` if a scroll event came from a precise device (trackpad / Magic Mouse).
    pub fun isPreciseScroll(self) -> bool { (self.modifiers & 1) != 0 }

    /// Returns AppKit `NSEvent.phase` bitmask packed into a scroll event (`began=1, changed=4, ended=8, cancelled=16`).
    pub fun scrollPhase(self) -> u32 { (self.modifiers >> 1) & 63 }

    /// Returns AppKit `NSEvent.momentumPhase` bitmask packed into a scroll event.
    pub fun scrollMomentumPhase(self) -> u32 { (self.modifiers >> 7) & 63 }
}

suite "al.std.ui.core.input AppKit coordinate flip and NaN sanitization" {
    test "fromAppKit flips Y axis and sanitizes NaN" {
        let nan: f32 = 0.0 / 0.0
        let event: UIEvent = UIEvent.fromAppKit(EventKind.pointerDown(), x: 120.0, y: 100.0, windowHeight: 600.0)
        let invalid: UIEvent = UIEvent.fromAppKit(EventKind.pointerMoved(), x: nan, y: nan, windowHeight: 600.0)
        event.kind == EventKind.pointerDown()
            && event.x == 120.0
            && event.y == 500.0
            && invalid.x == 0.0
            && invalid.y == 600.0
    }
}
