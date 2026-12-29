/// Formally verified UI geometry and RGBA8 color kernel: 26.6 fixed point (`FixedPoint`), proven 1-D
/// interval math (`Extent`), integer `IntegerRect`, floating-point `Point2D`/`Size`/`Rect`, and
/// `FormalSAT`-proven 8-bit source-over channel arithmetic (`Color8`).
///
/// ```al
/// expect(FixedPoint.fromPoints(16) == 1024)
/// let r = Rect(x: 10.0, y: 20.0, width: 100.0, height: 40.0)
/// expect(r.contains(x: 10.0, y: 20.0) && r.area == 4000.0)
/// ```
proven mod al.std.math.geometry

use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// 26.6 fixed-point layout units (`64` units = 1 point). Max extent is `2^26` units (1,048,576 pt).
pub struct FixedPoint: Sendable {
    /// One whole point in 26.6 fixed-point units (`64`).
    pub static fun one() -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    /// Maximum representable 26.6 magnitude (`67_108_864` = `1_048_576` pt).
    pub static fun maxExtent() -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result == 67_108_864
    } { 67_108_864 }

    /// Converts whole points to 26.6 (`points * 64`), proven overflow-free in `[-1_048_576, 1_048_576]`.
    pub static fun fromPoints(_ points: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires points >= -1_048_576 && points <= 1_048_576
        ensures result == points * 64
    } {
        points * 64
    }

    /// Rounds a finite `f32` point value to 26.6, saturating into `[-maxExtent, maxExtent]`.
    pub static fun fromFloat32(_ value: f32) -> i32 {
        let rounded: i32 = FloatMath.roundToInt32(FloatMath.sanitize(value, fallback: 0.0) * 64.0)
        FixedPoint.clamp(rounded, lower: -67_108_864, upper: 67_108_864)
    }

    /// Converts 26.6 fixed-point units to `f32` points.
    pub static fun toFloat32(_ value: i32) -> f32 { (value as f32) * 0.015625 }

    /// Clamps `value` into `[lower, upper]`.
    pub static fun clamp(_ value: i32, lower: i32, upper: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires lower <= upper
        ensures result >= lower && result <= upper
    } {
        value < lower ? lower : (value > upper ? upper : value)
    }

    /// Floors negative extents to zero.
    pub static fun nonNegative(_ value: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0 && (value < 0 || result == value)
    } {
        value < 0 ? 0 : value
    }

    /// Saturating subtraction `max(lhs - rhs, 0)` for non-negative extents.
    pub static fun saturatingSubtract(_ lhs: i32, _ rhs: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires lhs >= 0 && rhs >= 0
        ensures result >= 0 && result <= lhs
    } {
        rhs >= lhs ? 0 : lhs - rhs
    }

    /// Saturating addition capped at `67_108_864` (`maxExtent`).
    pub static fun saturatingAdd(_ lhs: i32, _ rhs: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires lhs >= 0 && rhs >= 0 && lhs <= 67_108_864 && rhs <= 67_108_864
        ensures result >= 0 && result <= 67_108_864 && result >= lhs
    } {
        lhs > 67_108_864 - rhs ? 67_108_864 : lhs + rhs
    }
}

/// Proven 1-D interval arithmetic shared by `IntegerRect`, layout, damage tracking, and scissors.
pub struct Extent: Sendable {
    /// Length of `[firstStart, firstStart + firstLength) intersect [secondStart, secondStart + secondLength)`.
    pub static fun overlap(_ firstStart: i32, _ firstLength: i32, _ secondStart: i32, _ secondLength: i32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires firstLength >= 0 && secondLength >= 0 && firstLength <= 67_108_864 && secondLength <= 67_108_864
        requires firstStart >= -67_108_864 && firstStart <= 67_108_864
        requires secondStart >= -67_108_864 && secondStart <= 67_108_864
        ensures result >= 0 && result <= firstLength && result <= secondLength
    } {
        let lower: i32 = firstStart > secondStart ? firstStart : secondStart
        let endFirst: i32 = firstStart + firstLength
        let endSecond: i32 = secondStart + secondLength
        let upper: i32 = endFirst < endSecond ? endFirst : endSecond
        upper > lower ? upper - lower : 0
    }

    /// Half-open containment `origin <= point < origin + length`.
    pub static fun contains(_ point: i32, origin: i32, length: i32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length >= 0 && length <= 67_108_864 && origin >= -67_108_864 && origin <= 67_108_864
        ensures result == (point >= origin && point < origin + length)
    } {
        point >= origin && point < origin + length
    }
}

/// Integer pixel / 26.6 rectangle with non-negative extents.
pub struct IntegerRect: Sendable {
    /// Origin X coordinate in pixels or 26.6 fixed-point units.
    pub let x: i32
    /// Origin Y coordinate in pixels or 26.6 fixed-point units.
    pub let y: i32
    /// Non-negative horizontal extent (`>= 0`).
    pub let width: i32
    /// Non-negative vertical extent (`>= 0`).
    pub let height: i32

    /// Constructs an integer rectangle with `width` and `height` floored to `>= 0`.
    pub init(x: i32, y: i32, width: i32, height: i32) {
        Self(x: x, y: y, width: FixedPoint.nonNegative(width), height: FixedPoint.nonNegative(height))
    }

    /// Returns `true` when either extent is zero or negative.
    pub var isEmpty: bool { self.width <= 0 || self.height <= 0 }

    /// Overflow-safe union of two damage rectangles (for incremental dirty-rect tracking).
    pub fun union(_ other: IntegerRect) -> IntegerRect {
        if self.isEmpty {
            return other
        }
        if other.isEmpty {
            return self
        }
        let x0: i64 = (self.x as i64) < (other.x as i64) ? (self.x as i64) : (other.x as i64)
        let y0: i64 = (self.y as i64) < (other.y as i64) ? (self.y as i64) : (other.y as i64)
        let ax1: i64 = (self.x as i64) + (self.width as i64)
        let bx1: i64 = (other.x as i64) + (other.width as i64)
        let ay1: i64 = (self.y as i64) + (self.height as i64)
        let by1: i64 = (other.y as i64) + (other.height as i64)
        let x1: i64 = ax1 > bx1 ? ax1 : bx1
        let y1: i64 = ay1 > by1 ? ay1 : by1
        let w: i64 = x1 - x0 > 67_108_864 ? 67_108_864 : x1 - x0
        let h: i64 = y1 - y0 > 67_108_864 ? 67_108_864 : y1 - y0
        IntegerRect(x: x0 as i32, y: y0 as i32, width: w as i32, height: h as i32)
    }
}

/// 2-D floating-point point / vector (`TextOutputStreamable`, `Sendable`).
pub struct Point2D: TextOutputStreamable, Sendable {
    /// Horizontal X coordinate.
    pub let x: f32
    /// Vertical Y coordinate.
    pub let y: f32

    /// Origin point `(0, 0)`.
    pub static var zero: Point2D { Point2D(x: 0.0, y: 0.0) }

    /// `true` when both coordinates are zero.
    pub var isZero: bool { self.x == 0.0 && self.y == 0.0 }

    /// `TextOutputStreamable`: formats `(x, y)` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var xb = Span<u8>(stack: 32)
        var yb = Span<u8>(stack: 32)
        let xn: usize = StringFmt.formatFixed(self.x as f64, decimals: 2, &xb)
        let yn: usize = StringFmt.formatFixed(self.y as f64, decimals: 2, &yb)
        out.write(text: b"(") && out.write(text: xb[0..xn]) && out.write(text: b", ") && out.write(text: yb[0..yn]) && out.write(text: b")")
    }

    /// Formats `(x, y)` into an owned `String` (inline SSO for compact points).
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// 2-D floating-point size with non-negative extents (`TextOutputStreamable`, `Sendable`).
pub struct Size: TextOutputStreamable, Sendable {
    /// Non-negative width in logical points (`>= 0`).
    pub let width: f32
    /// Non-negative height in logical points (`>= 0`).
    pub let height: f32

    /// Zero size `(0, 0)`.
    pub static var zero: Size { Size(width: 0.0, height: 0.0) }

    /// Constructs a sanitized non-negative 2-D size.
    pub init(width: f32, height: f32) {
        Self(
            width: FloatMath.max(FloatMath.sanitize(width, fallback: 0.0), 0.0),
            height: FloatMath.max(FloatMath.sanitize(height, fallback: 0.0), 0.0)
        )
    }

    /// Surface area (`width * height`).
    pub var area: f32 { self.width * self.height }

    /// `true` when either dimension is `<= 0`.
    pub var isEmpty: bool { self.width <= 0.0 || self.height <= 0.0 }

    /// Aspect ratio (`width / height`), or `0.0` when `height <= 0`.
    pub var aspectRatio: f32 { self.height > 0.0 ? (self.width / self.height) : 0.0 }

    /// `TextOutputStreamable`: formats `width x height` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var wb = Span<u8>(stack: 32)
        var hb = Span<u8>(stack: 32)
        let wn: usize = StringFmt.formatFixed(self.width as f64, decimals: 2, &wb)
        let hn: usize = StringFmt.formatFixed(self.height as f64, decimals: 2, &hb)
        out.write(text: wb[0..wn]) && out.write(text: b"x") && out.write(text: hb[0..hn])
    }

    /// Formats `width x height` into an owned `String` (inline SSO for compact sizes).
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// Top-left floating-point rectangle in logical points (`TextOutputStreamable`, `Sendable`).
pub struct Rect: TextOutputStreamable, Sendable {
    /// Left edge X coordinate in logical points.
    pub let x: f32
    /// Top edge Y coordinate in logical points.
    pub let y: f32
    /// Non-negative rectangle width in logical points (`>= 0`).
    pub let width: f32
    /// Non-negative rectangle height in logical points (`>= 0`).
    pub let height: f32

    /// Zero rectangle at `(0, 0, 0, 0)`.
    pub static var zero: Rect { Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0) }

    /// Constructs a sanitized top-left rectangle with non-negative `width` and `height`.
    pub init(x: f32, y: f32, width: f32, height: f32) {
        Self(
            x: FloatMath.sanitize(x, fallback: 0.0),
            y: FloatMath.sanitize(y, fallback: 0.0),
            width: FloatMath.max(FloatMath.sanitize(width, fallback: 0.0), 0.0),
            height: FloatMath.max(FloatMath.sanitize(height, fallback: 0.0), 0.0)
        )
    }

    /// Top-left origin point.
    pub var origin: Point2D { Point2D(x: self.x, y: self.y) }
    /// Dimensions as a [[Size]].
    pub var size: Size { Size(width: self.width, height: self.height) }
    /// Left-edge X coordinate.
    pub var minX: f32 { self.x }
    /// Top-edge Y coordinate.
    pub var minY: f32 { self.y }
    /// Horizontal center X coordinate (`x + width * 0.5`).
    pub var midX: f32 { self.x + self.width * 0.5 }
    /// Vertical center Y coordinate (`y + height * 0.5`).
    pub var midY: f32 { self.y + self.height * 0.5 }
    /// Surface area (`width * height`).
    pub var area: f32 { self.width * self.height }
    /// `true` when either dimension is `<= 0`.
    pub var isEmpty: bool { self.width <= 0.0 || self.height <= 0.0 }

    /// Right-edge X coordinate (`x + width`).
    pub var maxX: f32 { self.x + self.width }
    /// Bottom-edge Y coordinate (`y + height`).
    pub var maxY: f32 { self.y + self.height }

    /// Half-open point containment check (`[x, maxX) x [y, maxY)`).
    pub fun contains(x: f32, y: f32) -> bool {
        x >= self.x && x < self.x + self.width && y >= self.y && y < self.y + self.height
    }

    /// Returns a rectangle inset symmetrically by `dx` horizontally and `dy` vertically.
    pub fun inset(dx: f32, dy: f32) -> Rect {
        Rect(x: self.x + dx, y: self.y + dy, width: self.width - 2.0 * dx, height: self.height - 2.0 * dy)
    }

    /// `TextOutputStreamable`: formats `Rect(x, y, w, h)` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var xb = Span<u8>(stack: 32)
        var yb = Span<u8>(stack: 32)
        var wb = Span<u8>(stack: 32)
        var hb = Span<u8>(stack: 32)
        let xn: usize = StringFmt.formatFixed(self.x as f64, decimals: 2, &xb)
        let yn: usize = StringFmt.formatFixed(self.y as f64, decimals: 2, &yb)
        let wn: usize = StringFmt.formatFixed(self.width as f64, decimals: 2, &wb)
        let hn: usize = StringFmt.formatFixed(self.height as f64, decimals: 2, &hb)
        out.write(text: b"Rect(") && out.write(text: xb[0..xn]) && out.write(text: b", ") && out.write(text: yb[0..yn])
            && out.write(text: b", ") && out.write(text: wb[0..wn]) && out.write(text: b", ") && out.write(text: hb[0..hn])
            && out.write(text: b")")
    }

    /// Formats `Rect(x, y, w, h)` into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// Proven integer RGBA8 channel arithmetic (packed `0xRRGGBBAA`).
pub struct Color8: Sendable {
    /// Packs four 8-bit channels into `0xRRGGBBAA`.
    pub static fun pack(red: u32, green: u32, blue: u32, alpha: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        ((red & 255) << 24) | ((green & 255) << 16) | ((blue & 255) << 8) | (alpha & 255)
    }

    /// Extracts one 8-bit channel from packed `0xRRGGBBAA` at bit offset `shift`.
    pub static fun channel(_ color: u32, shift: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 255
    } {
        (color >> (shift & 31)) & 255
    }

    /// Source-over blend of one 8-bit channel with 8-bit coverage `alpha`, proven `<= 255`.
    pub static fun blend(source: u32, destination: u32, alpha: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires source <= 255 && destination <= 255 && alpha <= 255
        ensures result <= 255
    } {
        (source * alpha + destination * (255 - alpha) + 127) / 255
    }
}

suite "al.std.math.geometry proven geometry and RGBA8 color" {
    test "FixedPoint, Extent, Rect, and Color8 invariants" {
        let rect: Rect = .(x: 10.0, y: 20.0, width: 100.0, height: 40.0)
        expect(FixedPoint.fromPoints(16) == 1024)
        expect(Extent.overlap(0, 100, 60, 80) == 40)
        expect(Extent.contains(50, origin: 10, length: 41))
        expect(!Extent.contains(51, origin: 10, length: 41))
        expect(rect.contains(x: 10.0, y: 20.0))
        expect(!rect.contains(x: 110.0, y: 20.0))
        expect(rect.midX == 60.0 && rect.midY == 40.0 && rect.area == 4000.0 && !rect.isEmpty)
        let zeroPt: Point2D = .zero
        let zeroSz: Size = .zero
        expect(zeroPt.isZero && zeroSz.isEmpty && zeroSz.area == 0.0)
        expect(Color8.blend(source: 255, destination: 0, alpha: 128) == 128)
        expect(Color8.pack(red: 0x0A, green: 0x84, blue: 0xFF, alpha: 0xFF) == 0x0A84_FFFF)
    }
}
