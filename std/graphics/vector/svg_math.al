/// Hardened zero-allocation SVG numeric, 2D affine transform, and color parser (`al.std.graphics.vector.svg_math`).
mod al.std.graphics.vector.svg_math

use al.std.math.float_math

/// 2D SVG affine transformation matrix (`x' = a*x + c*y + e`, `y' = b*x + d*y + f`).
pub struct SVGMatrix: Sendable {
    /// X scale / cos component.
    pub let a: f32
    /// Y skew / sin component.
    pub let b: f32
    /// X skew / -sin component.
    pub let c: f32
    /// Y scale / cos component.
    pub let d: f32
    /// X translation.
    pub let e: f32
    /// Y translation.
    pub let f: f32

    /// Identity 2D affine matrix.
    pub static fun identity() -> SVGMatrix {
        SVGMatrix(a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0)
    }

    /// Multiplies `self * rhs` (applies `rhs` first, then `self`, matching SVG transform stacking).
    pub fun concat(_ rhs: SVGMatrix) -> SVGMatrix {
        SVGMatrix(
            a: self.a * rhs.a + self.c * rhs.b,
            b: self.b * rhs.a + self.d * rhs.b,
            c: self.a * rhs.c + self.c * rhs.d,
            d: self.b * rhs.c + self.d * rhs.d,
            e: self.a * rhs.e + self.c * rhs.f + self.e,
            f: self.b * rhs.e + self.d * rhs.f + self.f
        )
    }

    /// Transforms X coordinate of `(x, y)`.
    pub fun mapX(x: f32, y: f32) -> f32 {
        FloatMath.sanitize(self.a * x + self.c * y + self.e, fallback: 0.0)
    }
    /// Transforms Y coordinate of `(x, y)`.
    pub fun mapY(x: f32, y: f32) -> f32 {
        FloatMath.sanitize(self.b * x + self.d * y + self.f, fallback: 0.0)
    }
}

/// Hardened SVG color and `transform="..."` attribute parser.
pub struct SVGAttrParser: Sendable {
    private static fun hexNibble(_ b: u8) -> u32 {
        if b >= '0' && b <= '9' {
            return (b - '0') as u32
        }
        if b >= 'A' && b <= 'F' {
            return ((b - 'A') as u32) + 10
        }
        if b >= 'a' && b <= 'f' {
            return ((b - 'a') as u32) + 10
        }
        0
    }

    private static fun hexPair(_ ptr: u64, _ off: u64) -> u32
    spec { effects unsafe } {
        (SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: off)) << 4)
        | SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: off +% 1))
    }

    private static fun parseHexColor(_ ptr: u64, pos: u64, hexLen: u64, fallback: u32) -> u32
    spec { effects unsafe } {
        if hexLen >= 6 {
            let r: u32 = SVGAttrParser.hexPair(ptr, pos)
            let g: u32 = SVGAttrParser.hexPair(ptr, pos +% 2)
            let bl: u32 = SVGAttrParser.hexPair(ptr, pos +% 4)
            let a: u32 = hexLen >= 8 ? SVGAttrParser.hexPair(ptr, pos +% 6) : 255
            return (r << 24) | (g << 16) | (bl << 8) | a
        }
        if hexLen >= 3 {
            let r: u32 = SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: pos)) *% 17
            let g: u32 = SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: pos +% 1)) *% 17
            let bl: u32 = SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: pos +% 2)) *% 17
            return (r << 24) | (g << 16) | (bl << 8) | 255
        }
        fallback
    }

    private static fun eqLower(_ ptr: u64, start: u64, end: u64, _ lit: Str) -> bool
    spec { effects unsafe } {
        let len: u64 = end -% start
        for i in 0..32 {
            let b: u8 = UnsafeRawBuffer.stringByte(lit, at: i as u64)
            if b == 0 {
                return (i as u64) == len
            }
            if (i as u64) >= len {
                return false
            }
            let r: u8 = UnsafeRawBuffer.load<u8>(ptr, at: start +% (i as u64))
            let low: u8 = (r >= 'A' && r <= 'Z') ? (r + 32) : r
            if low != b {
                return false
            }
        }
        false
    }

    private static fun trimEnd(_ ptr: u64, start: u64, end: u64) -> u64
    spec { effects unsafe } {
        var e: u64 = end
        for e > start limit 256 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: e -% 1)
            if !SVGScanner.isSep(b) {
                break
            }
            e = e -% 1
        }
        e
    }

    /// Parses SVG color strings (`#RGB`, `#RRGGBB`, `#RRGGBBAA`, exact CSS/SVG named colors, `none` -> `0`).
    pub static fun parseColor(_ ptr: u64, start: u64, end: u64, fallback: u32) -> u32
    spec { effects unsafe } {
        var pos: u64 = start
        SVGScanner.skipSep(ptr, &pos, end: end)
        let stop: u64 = SVGAttrParser.trimEnd(ptr, start: pos, end: end)
        if pos >= stop {
            return fallback
        }
        if UnsafeRawBuffer.load<u8>(ptr, at: pos) == '#' {
            return SVGAttrParser.parseHexColor(ptr, pos: pos +% 1, hexLen: stop -% pos -% 1, fallback: fallback)
        }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "none")
            || SVGAttrParser.eqLower(ptr, start: pos, end: stop, "transparent") { return 0 }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "black") {
            return 0x0000_00FF
        }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "white") {
            return 0xFFFF_FFFF
        }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "red") {
            return 0xFF00_00FF
        }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "green") {
            return 0x0080_00FF
        }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "blue") {
            return 0x0000_FFFF
        }
        if SVGAttrParser.eqLower(ptr, start: pos, end: stop, "gray")
            || SVGAttrParser.eqLower(ptr, start: pos, end: stop, "grey") { return 0x8080_80FF }
        fallback
    }

    private static fun transformKind(_ ptr: u64, start: u64, end: u64) -> u32
    spec { effects unsafe } {
        let stop: u64 = SVGAttrParser.trimEnd(ptr, start: start, end: end)
        if SVGAttrParser.eqLower(ptr, start: start, end: stop, "translate") {
            return 1
        }
        if SVGAttrParser.eqLower(ptr, start: start, end: stop, "scale") {
            return 2
        }
        if SVGAttrParser.eqLower(ptr, start: start, end: stop, "rotate") {
            return 3
        }
        if SVGAttrParser.eqLower(ptr, start: start, end: stop, "matrix") {
            return 4
        }
        if SVGAttrParser.eqLower(ptr, start: start, end: stop, "skewx") {
            return 5
        }
        if SVGAttrParser.eqLower(ptr, start: start, end: stop, "skewy") {
            return 6
        }
        0
    }

    private static fun buildSkew(isX: bool, deg: f32) -> SVGMatrix {
        let rad: f32 = deg * 0.017453292
        let cs: f32 = FloatMath.cos(rad)
        let tn: f32 = FloatMath.abs(cs) > 0.000_1
        ? FloatMath.clamp(FloatMath.sin(rad) / cs, lower: -1000.0, upper: 1000.0)
        : 0.0
        isX
        ? SVGMatrix(a: 1.0, b: 0.0, c: tn, d: 1.0, e: 0.0, f: 0.0)
        : SVGMatrix(a: 1.0, b: tn, c: 0.0, d: 1.0, e: 0.0, f: 0.0)
    }

    private static fun buildTransform(
        kind: u32, v0: f32, v1: f32, v2: f32, v3: f32, v4: f32, v5: f32, mask: u32
    ) -> SVGMatrix {
        if kind == 1 {
            return SVGMatrix(a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: v0, f: (mask & 2) != 0 ? v1 : 0.0)
        }
        if kind == 2 {
            return SVGMatrix(a: v0, b: 0.0, c: 0.0, d: (mask & 2) != 0 ? v1 : v0, e: 0.0, f: 0.0)
        }
        if kind == 4 && (mask & 32) != 0 {
            return SVGMatrix(a: v0, b: v1, c: v2, d: v3, e: v4, f: v5)
        }
        if kind == 5 || kind == 6 {
            return SVGAttrParser.buildSkew(isX: kind == 5, deg: v0)
        }
        if kind == 3 {
            let rad: f32 = v0 * 0.017453292
            let cs: f32 = FloatMath.cos(rad)
            let sn: f32 = FloatMath.sin(rad)
            let cx: f32 = (mask & 4) != 0 ? v1 : 0.0
            let cy: f32 = (mask & 4) != 0 ? v2 : 0.0
            return SVGMatrix(
                a: cs, b: sn, c: 0.0 - sn, d: cs, e: cx - cs * cx + sn * cy, f: cy - sn * cx - cs * cy
            )
        }
        SVGMatrix.identity()
    }

    private static fun parseOneTransform(_ ptr: u64, pos: inout u64, end: u64) -> SVGMatrix
    spec { effects unsafe } {
        SVGScanner.skipSep(ptr, &pos, end: end)
        if pos >= end {
            return SVGMatrix.identity()
        }
        let nameStart: u64 = pos
        var nameEnd: u64 = pos
        for pos < end limit 32 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if b == '(' {
                nameEnd = pos
                pos = pos +% 1
                break
            }
            pos = pos +% 1
        }
        let kind: u32 = SVGAttrParser.transformKind(ptr, start: nameStart, end: nameEnd)
        var ok = false
        let v0: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &ok)
        var mask: u32 = ok ? 1 : 0
        let v1: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &ok)
        if ok {
            mask = mask | 2
        }
        let v2: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &ok)
        if ok {
            mask = mask | 4
        }
        let v3: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &ok)
        let v4: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &ok)
        let v5: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &ok)
        if ok {
            mask = mask | 32
        }
        for pos < end limit 32 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            pos = pos +% 1
            if b == ')' {
                break
            }
        }
        SVGAttrParser.buildTransform(kind: kind, v0: v0, v1: v1, v2: v2, v3: v3, v4: v4, v5: v5, mask: mask)
    }

    /// Parses an SVG `transform="..."` attribute list (`translate`, `scale`, `rotate`, `matrix`).
    pub static fun parseTransform(_ ptr: u64, start: u64, end: u64) -> SVGMatrix
    spec { effects unsafe } {
        var acc = SVGMatrix.identity()
        var pos: u64 = start
        for _ in 0..16 {
            SVGScanner.skipSep(ptr, &pos, end: end)
            if pos >= end {
                break
            }
            let prev: u64 = pos
            acc = acc.concat(SVGAttrParser.parseOneTransform(ptr, &pos, end: end))
            if pos <= prev {
                break
            }
        }
        acc
    }
}

/// Hardened SVG number and arc-flag scanner over raw UTF-8 bytes.
pub struct SVGScanner: Sendable {
    /// Returns `true` for ASCII whitespace or comma separator.
    pub static fun isSep(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\n' || b == '\r' || b == ',' }
    /// Returns `true` for ASCII decimal digit `'0'..'9'`.
    pub static fun isDigit(_ b: u8) -> bool { b >= '0' && b <= '9' }

    /// Advances `pos` past ASCII whitespace and commas inside `[pos..end]`.
    pub static fun skipSep(_ ptr: u64, pos: inout u64, end: u64)
    spec { effects unsafe } {
        for pos < end limit 8192 {
            if !SVGScanner.isSep(UnsafeRawBuffer.load<u8>(ptr, at: pos)) {
                break
            }
            pos = pos +% 1
        }
    }

    private static fun drainDigits(_ ptr: u64, pos: inout u64, end: u64)
    spec { effects unsafe } {
        for pos < end limit 1024 {
            if !SVGScanner.isDigit(UnsafeRawBuffer.load<u8>(ptr, at: pos)) {
                break
            }
            pos = pos +% 1
        }
    }

    private static fun readExponent(_ ptr: u64, pos: inout u64, end: u64) -> i32
    spec { effects unsafe } {
        if pos >= end {
            return 0
        }
        let eb: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if eb != 'e' && eb != 'E' {
            return 0
        }
        pos = pos +% 1
        var sign: i32 = 1
        if pos < end {
            let sb: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if sb == '-' {
                sign = -1
                pos = pos +% 1
            } else if sb == '+' {
                pos = pos +% 1
            }
        }
        var expVal: i32 = 0
        for pos < end limit 8 {
            let db: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if !SVGScanner.isDigit(db) {
                break
            }
            expVal = expVal *% 10 +% ((db - '0') as i32)
            pos = pos +% 1
        }
        SVGScanner.drainDigits(ptr, &pos, end: end)
        sign *% (expVal > 38 ? 38 : expVal)
    }

    private static fun readFraction(_ ptr: u64, pos: inout u64, end: u64, ok: inout bool) -> f32
    spec { effects unsafe } {
        if pos >= end || UnsafeRawBuffer.load<u8>(ptr, at: pos) != '.' {
            return 0.0
        }
        pos = pos +% 1
        var frac: f32 = 0.0
        var scale: f32 = 0.1
        for pos < end limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if !SVGScanner.isDigit(b) {
                break
            }
            frac = frac + ((b - '0') as f32) * scale
            scale = scale * 0.1
            ok = true
            pos = pos +% 1
        }
        SVGScanner.drainDigits(ptr, &pos, end: end)
        frac
    }

    /// Parses one signed SVG floating-point number (with optional exponent), advancing `pos`.
    pub static fun parseFloat(_ ptr: u64, pos: inout u64, end: u64, ok: inout bool) -> f32
    spec { effects unsafe } {
        SVGScanner.skipSep(ptr, &pos, end: end)
        ok = false
        if pos >= end {
            return 0.0
        }
        var sign: f32 = 1.0
        let first: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if first == '-' {
            sign = -1.0
            pos = pos +% 1
        } else if first == '+' {
            pos = pos +% 1
        }
        var val: f32 = 0.0
        for pos < end limit 32 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if !SVGScanner.isDigit(b) {
                break
            }
            val = val * 10.0 + ((b - '0') as f32)
            ok = true
            pos = pos +% 1
        }
        SVGScanner.drainDigits(ptr, &pos, end: end)
        val = val + SVGScanner.readFraction(ptr, &pos, end: end, &ok)
        if !ok {
            return 0.0
        }
        let exp: i32 = SVGScanner.readExponent(ptr, &pos, end: end)
        if exp != 0 {
            let sc: f32 = FloatMath.pow(10.0, (exp < 0 ? (0 -% exp) : exp) as f32)
            val = exp < 0 ? (val / FloatMath.max(sc, 1.0)) : (val * sc)
        }
        FloatMath.clamp(FloatMath.sanitize(sign * val, fallback: 0.0), lower: -1_000_000.0, upper: 1_000_000.0)
    }

    /// Parses one SVG arc boolean flag (`'0'` or `'1'`, tightly packed without spaces per SVG 1.1).
    pub static fun parseArcFlag(_ ptr: u64, pos: inout u64, end: u64, ok: inout bool) -> bool
    spec { effects unsafe } {
        SVGScanner.skipSep(ptr, &pos, end: end)
        ok = false
        if pos >= end {
            return false
        }
        let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if b == '0' || b == '1' {
            ok = true
            pos = pos +% 1
            return b == '1'
        }
        false
    }
}

suite "SVGScanner Float & Arc Flag Parsing" {
    test "parseFloat and parseArcFlag parse SVG path numbers and tight arc flags" {
        let src: Str = "-12.5,01"
        let ptr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(src) }
        var pos: u64 = 0
        var ok = false
        let num: f32 = unsafe { SVGScanner.parseFloat(ptr, &pos, end: 8, &ok) }
        expect(ok)
        expect(FloatMath.abs(num + 12.5) < 0.001)
        let f0: bool = unsafe { SVGScanner.parseArcFlag(ptr, &pos, end: 8, &ok) }
        expect(ok && !f0)
        let f1: bool = unsafe { SVGScanner.parseArcFlag(ptr, &pos, end: 8, &ok) }
        expect(ok && f1)
    }
}
