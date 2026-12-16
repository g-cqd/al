/// Hardened zero-allocation SVG numeric, 2D affine transform, and color parser (`al.std.ui.svg_math`).
mod al.std.ui.svg_math

use al.std.ui.float_math

/// 2D SVG affine transformation matrix (`x' = a*x + c*y + e`, `y' = b*x + d*y + f`).
pub struct SVGMatrix {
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
    pub fun identity() -> SVGMatrix { SVGMatrix(a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0) }

    /// Multiplies `self * rhs` (applies `rhs` first, then `self`, matching SVG transform stacking).
    pub fun concat(self, _ rhs: SVGMatrix) -> SVGMatrix {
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
    pub fun mapX(self, x: f32, y: f32) -> f32 { FloatMath.sanitize(self.a * x + self.c * y + self.e, fallback: 0.0) }
    /// Transforms Y coordinate of `(x, y)`.
    pub fun mapY(self, x: f32, y: f32) -> f32 { FloatMath.sanitize(self.b * x + self.d * y + self.f, fallback: 0.0) }
}

/// Hardened SVG color and `transform="..."` attribute parser.
pub struct SVGAttrParser {
    private fun hexNibble(_ b: u8) -> u32 {
        if b >= 48 && b <= 57 { return (b - 48) as u32 }
        if b >= 65 && b <= 70 { return (b - 55) as u32 }
        if b >= 97 && b <= 102 { return (b - 87) as u32 }
        0
    }

    private fun hexPair(_ ptr: u64, _ off: u64) -> u32
    spec { effects unsafe } {
        (SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: off)) << 4)
        | SVGAttrParser.hexNibble(UnsafeRawBuffer.load<u8>(ptr, at: off +% 1))
    }

    private fun parseHexColor(_ ptr: u64, pos: u64, hexLen: u64, fallback: u32) -> u32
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

    /// Parses SVG color strings (`#RGB`, `#RRGGBB`, `#RRGGBBAA`, `black`, `white`, `none` -> `0`).
    pub fun parseColor(_ ptr: u64, start: u64, end: u64, fallback: u32) -> u32
    spec { effects unsafe } {
        var pos: u64 = start
        SVGScanner.skipSep(ptr, mut pos, end: end)
        if pos >= end { return fallback }
        let len: u64 = end -% pos
        let b0: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if b0 == 35 { return SVGAttrParser.parseHexColor(ptr, pos: pos +% 1, hexLen: len -% 1, fallback: fallback) }
        if len < 4 { return fallback }
        let b1: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos +% 1)
        if b0 == 110 && b1 == 111 { return 0 }
        if b0 == 98 && b1 == 108 { return 0x0000_00FF }
        if b0 == 119 && b1 == 104 { return 0xFFFF_FFFF }
        fallback
    }

    private fun buildTransform(c0: u8, v0: f32, v1: f32, v2: f32, v3: f32, v4: f32, v5: f32, mask: u32) -> SVGMatrix {
        if c0 == 116 { return SVGMatrix(a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: v0, f: (mask & 2) != 0 ? v1 : 0.0) }
        if c0 == 115 { return SVGMatrix(a: v0, b: 0.0, c: 0.0, d: (mask & 2) != 0 ? v1 : v0, e: 0.0, f: 0.0) }
        if c0 == 109 && (mask & 32) != 0 { return SVGMatrix(a: v0, b: v1, c: v2, d: v3, e: v4, f: v5) }
        if c0 == 114 {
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

    private fun parseOneTransform(_ ptr: u64, mut pos: u64, end: u64) -> SVGMatrix
    spec { effects unsafe } {
        SVGScanner.skipSep(ptr, mut pos, end: end)
        if pos >= end { return SVGMatrix.identity() }
        let c0: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        for pos < end limit 32 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            pos = pos +% 1
            if b == 40 { break }
        }
        var ok: bool = false
        let v0: f32 = SVGScanner.parseFloat(ptr, mut pos, end: end, mut ok)
        var mask: u32 = ok ? 1 : 0
        let v1: f32 = SVGScanner.parseFloat(ptr, mut pos, end: end, mut ok)
        if ok { mask = mask | 2 }
        let v2: f32 = SVGScanner.parseFloat(ptr, mut pos, end: end, mut ok)
        if ok { mask = mask | 4 }
        let v3: f32 = SVGScanner.parseFloat(ptr, mut pos, end: end, mut ok)
        let v4: f32 = SVGScanner.parseFloat(ptr, mut pos, end: end, mut ok)
        let v5: f32 = SVGScanner.parseFloat(ptr, mut pos, end: end, mut ok)
        if ok { mask = mask | 32 }
        for pos < end limit 32 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            pos = pos +% 1
            if b == 41 { break }
        }
        SVGAttrParser.buildTransform(c0: c0, v0: v0, v1: v1, v2: v2, v3: v3, v4: v4, v5: v5, mask: mask)
    }

    /// Parses an SVG `transform="..."` attribute list (`translate`, `scale`, `rotate`, `matrix`).
    pub fun parseTransform(_ ptr: u64, start: u64, end: u64) -> SVGMatrix
    spec { effects unsafe } {
        var acc: SVGMatrix = SVGMatrix.identity()
        var pos: u64 = start
        for _ in 0..16 {
            SVGScanner.skipSep(ptr, mut pos, end: end)
            if pos >= end { break }
            let prev: u64 = pos
            acc = acc.concat(SVGAttrParser.parseOneTransform(ptr, mut pos, end: end))
            if pos <= prev { break }
        }
        acc
    }
}

/// Hardened SVG number and arc-flag scanner over raw UTF-8 bytes.
pub struct SVGScanner {
    /// Returns `true` for ASCII whitespace or comma separator.
    pub fun isSep(_ b: u8) -> bool { b == 32 || b == 9 || b == 10 || b == 13 || b == 44 }
    /// Returns `true` for ASCII decimal digit `'0'..'9'`.
    pub fun isDigit(_ b: u8) -> bool { b >= 48 && b <= 57 }

    /// Advances `pos` past ASCII whitespace and commas inside `[pos..end]`.
    pub fun skipSep(_ ptr: u64, mut pos: u64, end: u64)
    spec { effects unsafe } {
        for pos < end limit 8192 {
            if !SVGScanner.isSep(UnsafeRawBuffer.load<u8>(ptr, at: pos)) { break }
            pos = pos +% 1
        }
    }

    private fun readExponent(_ ptr: u64, mut pos: u64, end: u64) -> i32
    spec { effects unsafe } {
        if pos >= end { return 0 }
        let eb: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if eb != 101 && eb != 69 { return 0 }
        pos = pos +% 1
        var sign: i32 = 1
        if pos < end {
            let sb: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if sb == 45 {
                sign = -1
                pos = pos +% 1
            } else if sb == 43 {
                pos = pos +% 1
            }
        }
        var expVal: i32 = 0
        for pos < end limit 8 {
            let db: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if !SVGScanner.isDigit(db) { break }
            expVal = expVal *% 10 +% ((db - 48) as i32)
            pos = pos +% 1
        }
        sign *% (expVal > 38 ? 38 : expVal)
    }

    private fun readFraction(_ ptr: u64, mut pos: u64, end: u64, mut ok: bool) -> f32
    spec { effects unsafe } {
        if pos >= end || UnsafeRawBuffer.load<u8>(ptr, at: pos) != 46 { return 0.0 }
        pos = pos +% 1
        var frac: f32 = 0.0
        var scale: f32 = 0.1
        for pos < end limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if !SVGScanner.isDigit(b) { break }
            frac = frac + ((b - 48) as f32) * scale
            scale = scale * 0.1
            ok = true
            pos = pos +% 1
        }
        frac
    }

    /// Parses one signed SVG floating-point number (with optional exponent), advancing `pos`.
    pub fun parseFloat(_ ptr: u64, mut pos: u64, end: u64, mut ok: bool) -> f32
    spec { effects unsafe } {
        SVGScanner.skipSep(ptr, mut pos, end: end)
        ok = false
        if pos >= end { return 0.0 }
        var sign: f32 = 1.0
        let first: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if first == 45 {
            sign = -1.0
            pos = pos +% 1
        } else if first == 43 {
            pos = pos +% 1
        }
        var val: f32 = 0.0
        for pos < end limit 32 {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
            if !SVGScanner.isDigit(b) { break }
            val = val * 10.0 + ((b - 48) as f32)
            ok = true
            pos = pos +% 1
        }
        val = val + SVGScanner.readFraction(ptr, mut pos, end: end, mut ok)
        if !ok { return 0.0 }
        let exp: i32 = SVGScanner.readExponent(ptr, mut pos, end: end)
        if exp != 0 {
            let sc: f32 = FloatMath.pow(10.0, (exp < 0 ? (0 -% exp) : exp) as f32)
            val = exp < 0 ? (val / FloatMath.max(sc, 1.0)) : (val * sc)
        }
        FloatMath.clamp(FloatMath.sanitize(sign * val, fallback: 0.0), lower: -1_000_000.0, upper: 1_000_000.0)
    }

    /// Parses one SVG arc boolean flag (`'0'` or `'1'`, tightly packed without spaces per SVG 1.1).
    pub fun parseArcFlag(_ ptr: u64, mut pos: u64, end: u64, mut ok: bool) -> bool
    spec { effects unsafe } {
        SVGScanner.skipSep(ptr, mut pos, end: end)
        ok = false
        if pos >= end { return false }
        let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if b == 48 || b == 49 {
            ok = true
            pos = pos +% 1
            return b == 49
        }
        false
    }
}
