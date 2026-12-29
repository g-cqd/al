/// Shared value types, role tags, and FNV-1a layer hashing for `al.std.graphics.vector.vector_outline`.
///
/// ```al
/// let a: VectorMetrics = .emptyMetrics
/// let b = VectorMetrics(minX: 0.0, minY: 0.0, maxX: 100.0, maxY: 200.0, unitsPerEm: 100.0, advanceWidth: 80.0, baselineY: 0.0, yUp: false)
/// VectorMetrics.lerp(from: a, to: b, progress: 0.5).maxX == 50.0
/// ```
proven mod al.std.graphics.vector.vector_types

use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Symbol source provenance tags stored on `VectorOutline`.
pub struct VectorSourceKind: Sendable {
    /// TrueType / OpenType (static or variable) font glyph outline.
    pub static let fontGlyph: u32 = 0
    /// Parsed SVG vector graphic / custom SF Symbol template.
    pub static let svg: u32 = 1
    /// Darwin SF Symbol runtime asset.
    pub static let sfSymbol: u32 = 2
}

/// Winding fill-rule constants for vector layers.
pub struct VectorFillRule: Sendable {
    /// Standard OpenType / SVG `nonzero` winding rule.
    pub static let nonZero: u8 = 0
    /// SVG `evenodd` parity winding rule.
    pub static let evenOdd: u8 = 1
}

/// Semantic tint role for hierarchical / palette / multicolor symbol rendering.
pub struct VectorTintRole: Sendable {
    /// Primary foreground accent / monochrome tint.
    pub static let primary: u8 = 0
    /// Secondary hierarchical layer tint.
    pub static let secondary: u8 = 1
    /// Tertiary hierarchical layer tint.
    pub static let tertiary: u8 = 2
    /// Explicit authored RGBA8 color (`layer.colorRGBA`).
    pub static let customRGBA: u8 = 3
}

/// Layer paint role constants (`fill`, `stroke`, `fillAndStroke`, or `drawOnCenterline`).
pub struct VectorRenderRole: Sendable {
    /// Filled closed contour(s).
    pub static let fill: u8 = 0
    /// Stroked path contour(s) using `strokeWidth`.
    pub static let stroke: u8 = 1
    /// Both filled and stroked contour(s).
    pub static let fillAndStroke: u8 = 2
    /// Open centerline guide path used for macOS 26 `DrawOn` / `DrawOff` trim reveals.
    pub static let drawOnCenterline: u8 = 3
}

/// Point curve tag constants in the flat SoA point stream.
pub struct VectorPointTag: Sendable {
    /// On-curve anchor vertex (`M`, `L`, endpoint of `Q`/`C`).
    pub static let onCurve: u8 = 0
    /// Off-curve quadratic Bézier control point (`glyf` / SVG `Q`).
    pub static let quadControl: u8 = 1
    /// Off-curve cubic Bézier control point (SVG `C`/`S`/`A`; always emitted in pairs).
    pub static let cubicControl: u8 = 2
}

/// Immutable descriptor for one named vector layer inside a `VectorOutline` (`TextOutputStreamable`, `Sendable`).
pub struct VectorLayer: TextOutputStreamable, Sendable {
    /// Stable 64-bit FNV-1a hash of the layer's `id` / semantic name (for `MagicReplace` matching).
    pub let idHash: u64
    /// First outline contour index in `VectorOutline`.
    pub let firstContour: u32
    /// Number of outline contours belonging to this layer.
    pub let contourCount: u32
    /// First optional `DrawOn` centerline contour index (`0` if `centerlineCount == 0`).
    pub let centerlineFirst: u32
    /// Number of optional `DrawOn` centerline contours belonging to this layer.
    pub let centerlineCount: u32
    /// Motion group index (`0..65535`) for staged `byLayer` / `DrawOn` reveals.
    pub let motionGroup: u16
    /// Semantic tint role (`VectorTintRole`).
    pub let tintRole: u8
    /// Winding fill rule (`VectorFillRule`).
    pub let fillRule: u8
    /// Render role (`VectorRenderRole`).
    pub let renderRole: u8
    /// Authored RGBA8 fill/stroke color (`0xRRGGBBAA`).
    pub let colorRGBA: u32
    /// Stroke width in outline coordinate units (`0.0` for pure fills).
    pub let strokeWidth: f32
    /// Layer opacity in `[0.0, 1.0]`.
    pub let opacity: f32

    /// `TextOutputStreamable`: formats layer contour slice, RGBA hex color, and opacity (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 16)
        var b1 = Span<u8>(stack: 16)
        var hb = Span<u8>(stack: 16)
        var ob = Span<u8>(stack: 32)
        let n0: usize = TextFormatBuf.formatU64(self.firstContour as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.contourCount as u64, into: &b1)
        let hn: usize = TextFormatBuf.formatHex(self.colorRGBA as u64, into: &hb)
        let on: usize = StringFmt.formatFixed(self.opacity as f64, decimals: 2, &ob)
        out.write(text: b"VectorLayer(contours=") && out.write(text: b0[0..n0]) && out.write(text: b"+") && out.write(text: b1[0..n1])
            && out.write(text: b", rgba=0x") && out.write(text: hb[0..hn]) && out.write(text: b", op=") && out.write(text: ob[0..on])
            && out.write(text: b")")
    }

    /// Formats this layer descriptor into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Immutable descriptor for one contour slice inside a `VectorOutline` (`TextOutputStreamable`, `Sendable`).
pub struct VectorContour: TextOutputStreamable, Sendable {
    /// First point index in the outline's flat point arrays.
    pub let firstPoint: u32
    /// Number of points in this contour.
    pub let pointCount: u32
    /// `true` for closed fill contours, `false` for open strokes / `DrawOn` centerlines.
    pub let isClosed: bool
    /// Precomputed chordal arc length in outline units (for uniform-speed `DrawOn` trim).
    pub let arcLength: f32

    /// `TextOutputStreamable`: formats contour point range, closed flag, and arc length (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 16)
        var b1 = Span<u8>(stack: 16)
        var lb = Span<u8>(stack: 32)
        let n0: usize = TextFormatBuf.formatU64(self.firstPoint as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.pointCount as u64, into: &b1)
        let ln: usize = StringFmt.formatFixed(self.arcLength as f64, decimals: 2, &lb)
        out.write(text: b"VectorContour(first=") && out.write(text: b0[0..n0]) && out.write(text: b", pts=") && out.write(text: b1[0..n1])
            && out.write(text: b", closed=") && out.write(text: self.isClosed ? b"true" : b"false")
            && out.write(text: b", len=") && out.write(text: lb[0..ln]) && out.write(text: b")")
    }

    /// Formats this contour descriptor into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Bounding box and typographic metrics for a `VectorOutline` (`TextOutputStreamable`, `Sendable`).
pub struct VectorMetrics: TextOutputStreamable, Sendable {
    /// Minimum X coordinate in outline space.
    pub let minX: f32
    /// Minimum Y coordinate in outline space.
    pub let minY: f32
    /// Maximum X coordinate in outline space.
    pub let maxX: f32
    /// Maximum Y coordinate in outline space.
    pub let maxY: f32
    /// Design coordinate scale (`unitsPerEm` for fonts, `viewBox` max dim for SVGs).
    pub let unitsPerEm: f32
    /// Horizontal advance width in outline units (for text/variable-font layout).
    pub let advanceWidth: f32
    /// Baseline Y coordinate in outline units (`0.0` for Y-up fonts, `viewBox.height` for Y-down SVGs).
    pub let baselineY: f32
    /// `true` when Y increases upward (TrueType/OpenType), `false` when Y increases downward (SVG).
    pub let yUp: bool

    /// Empty metrics preset (`static var` enabling `let m: VectorMetrics = .emptyMetrics`).
    pub static var emptyMetrics: VectorMetrics { VectorMetrics.empty }

    /// Empty zero-initialized metrics sentinel.
    pub static var empty: VectorMetrics {
        VectorMetrics(
            minX: 0.0, minY: 0.0, maxX: 0.0, maxY: 0.0,
            unitsPerEm: 100.0, advanceWidth: 0.0, baselineY: 0.0, yUp: false
        )
    }

    /// Interpolates two `VectorMetrics` snapshots at `t` (safe for spring overshoot).
    pub static fun lerp(from a: VectorMetrics, to b: VectorMetrics, progress t: f32) -> VectorMetrics {
        let u: f32 = 1.0 - t
        VectorMetrics(
            minX: a.minX * u + b.minX * t, minY: a.minY * u + b.minY * t,
            maxX: a.maxX * u + b.maxX * t, maxY: a.maxY * u + b.maxY * t,
            unitsPerEm: FloatMath.max(a.unitsPerEm * u + b.unitsPerEm * t, 1.0),
            advanceWidth: a.advanceWidth * u + b.advanceWidth * t,
            baselineY: a.baselineY * u + b.baselineY * t, yUp: a.yUp
        )
    }

    /// `TextOutputStreamable`: formats bounds, `unitsPerEm`, and `advanceWidth` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 32)
        var b1 = Span<u8>(stack: 32)
        var b2 = Span<u8>(stack: 32)
        var b3 = Span<u8>(stack: 32)
        var bu = Span<u8>(stack: 32)
        let n0: usize = StringFmt.formatFixed(self.minX as f64, decimals: 2, &b0)
        let n1: usize = StringFmt.formatFixed(self.minY as f64, decimals: 2, &b1)
        let n2: usize = StringFmt.formatFixed(self.maxX as f64, decimals: 2, &b2)
        let n3: usize = StringFmt.formatFixed(self.maxY as f64, decimals: 2, &b3)
        let nu: usize = StringFmt.formatFixed(self.unitsPerEm as f64, decimals: 2, &bu)
        out.write(text: b"VectorMetrics([") && out.write(text: b0[0..n0]) && out.write(text: b", ") && out.write(text: b1[0..n1])
            && out.write(text: b", ") && out.write(text: b2[0..n2]) && out.write(text: b", ") && out.write(text: b3[0..n3])
            && out.write(text: b"], upem=") && out.write(text: bu[0..nu]) && out.write(text: b")")
    }

    /// Formats these metrics into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

/// Deterministic FNV-1a 64-bit hashing helpers for stable cross-frame / `MagicReplace` layer IDs.
pub struct VectorHash: Sendable {
    /// Computes deterministic 64-bit FNV-1a hash of a static string `name` (layer `idHash`).
    pub static fun str64(_ name: Str) -> u64 {
        let np = name as *u8
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..256 {
            let b: u8 = unsafe { np[i] }
            if b == 0 {
                break
            }
            h = (h ^ (b as u64)) *% 0x0000_0100_0000_01B3
        }
        h
    }

    /// Computes deterministic 64-bit FNV-1a hash of a raw byte slice `ptr[offset..offset+length]`.
    pub static fun raw64(_ ptr: u64, offset: u64, length: u64) -> u64
    spec { effects unsafe } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        if ptr == 0 {
            return h
        }
        let bytes: *u8 = ptr
        let lim: usize = length <= 256 ? (length as usize) : 256
        for i in 0..lim {
            h = (h ^ (bytes[offset +% (i as u64)] as u64)) *% 0x0000_0100_0000_01B3
        }
        h
    }
}

suite "VectorMetrics Interpolation & VectorHash FNV-1a" {
    test "lerp interpolates bounds and VectorHash.str64 agrees with raw64" {
        let a: VectorMetrics = .emptyMetrics
        let b = VectorMetrics(minX: 0.0, minY: 0.0, maxX: 100.0, maxY: 200.0, unitsPerEm: 100.0, advanceWidth: 80.0, baselineY: 0.0, yUp: false)
        let mid: VectorMetrics = VectorMetrics.lerp(from: a, to: b, progress: 0.5)
        expect(mid.maxX == 50.0 && mid.maxY == 100.0 && mid.advanceWidth == 40.0)
        let s: Str = "layer0"
        let h1: u64 = VectorHash.str64(s)
        let h2: u64 = unsafe { VectorHash.raw64(s as u64, offset: 0, length: 6) }
        expect(h1 == h2 && h1 != VectorHash.str64("layer1"))
    }
}
