/// Complete SVG 1.1 `<path d="...">` parser (`M/L/H/V/C/S/Q/T/A/Z`, absolute & relative) with exact
/// W3C F.6.5/F.6.6 endpoint-to-center elliptical arc -> cubic Bézier conversion (`al.std.graphics.vector.svg_path`).
///
/// ```al
/// let d: Span<u8> = "M 0 0 L 10 0 L 10 10 Z"
/// let out = VectorOutline(maxPoints: 32, maxContours: 4, maxLayers: 2)
/// let n: u32 = unsafe { SVGPathParser.parseData(d.rawPtr as u64, start: 0, end: d.count as u64, transform: SVGMatrix.identity(), into: out) }
/// n == 1 && out.contourCount() == 1
/// ```
proven mod al.std.graphics.vector.svg_path

use al.std.graphics.vector.svg_math
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math

/// Mutable cursor state while streaming one SVG `<path d="...">` attribute into a `VectorOutline`.
struct PathCursor {
    let startX: f32
    let startY: f32
    let curX: f32
    let curY: f32
    let ctrlX: f32
    let ctrlY: f32
    let prevCmd: u8
    let contourStart: u32
    let hasOpen: bool
}

/// W3C SVG 1.1 F.6.5/F.6.6 endpoint-to-center elliptical arc -> cubic Bézier emitter.
struct SVGArcConverter {
    static fun pushPt(_ out: VectorOutline, _ xf: SVGMatrix, x: f32, y: f32, tag: u8) {
        let _p: u32 = out.pushPoint(x: xf.mapX(x: x, y: y), y: xf.mapY(x: x, y: y), tag: tag)
    }

    static fun emitSegments(
        _ out: VectorOutline, _ xf: SVGMatrix,
        cx: f32, cy: f32, rx: f32, ry: f32, cp: f32, sp: f32, theta1: f32, dTheta: f32
    ) {
        let segsF: f32 = FloatMath.ceil(FloatMath.abs(dTheta) / 1.5707964)
        let segs = FloatMath.clamp(segsF, lower: 1.0, upper: 4.0) as usize
        let delta: f32 = dTheta / (segs as f32)
        let alpha: f32 = 1.3333334 * FloatMath.sin(delta * 0.5) / (1.0 + FloatMath.cos(delta * 0.5))
        for k in 0..segs {
            let a0: f32 = theta1 + (k as f32) * delta
            let a1: f32 = a0 + delta
            let c0: f32 = FloatMath.cos(a0)
            let s0: f32 = FloatMath.sin(a0)
            let c1: f32 = FloatMath.cos(a1)
            let s1: f32 = FloatMath.sin(a1)
            let q1x: f32 = rx * (c0 - alpha * s0)
            let q1y: f32 = ry * (s0 + alpha * c0)
            let q2x: f32 = rx * (c1 + alpha * s1)
            let q2y: f32 = ry * (s1 - alpha * c1)
            let q3x: f32 = rx * c1
            let q3y: f32 = ry * s1
            SVGArcConverter.pushPt(
                out, xf, x: cp * q1x - sp * q1y + cx, y: sp * q1x + cp * q1y + cy, tag: VectorPointTag.cubicControl
            )
            SVGArcConverter.pushPt(
                out, xf, x: cp * q2x - sp * q2y + cx, y: sp * q2x + cp * q2y + cy, tag: VectorPointTag.cubicControl
            )
            SVGArcConverter.pushPt(
                out, xf, x: cp * q3x - sp * q3y + cx, y: sp * q3x + cp * q3y + cy, tag: VectorPointTag.onCurve
            )
        }
    }

    static fun appendArc(
        _ out: VectorOutline, _ xf: SVGMatrix,
        x1: f32, y1: f32, rxIn: f32, ryIn: f32, xRotDeg: f32, largeArc: bool, sweep: bool, x2: f32, y2: f32
    ) {
        var rx: f32 = FloatMath.abs(rxIn)
        var ry: f32 = FloatMath.abs(ryIn)
        if rx < 0.0001 || ry < 0.0001 || (FloatMath.abs(x2 - x1) < 0.0001 && FloatMath.abs(y2 - y1) < 0.0001) {
            SVGArcConverter.pushPt(out, xf, x: x2, y: y2, tag: VectorPointTag.onCurve)
            return
        }
        let phi: f32 = xRotDeg * 0.017453292
        let cp: f32 = FloatMath.cos(phi)
        let sp: f32 = FloatMath.sin(phi)
        let dx2: f32 = (x1 - x2) * 0.5
        let dy2: f32 = (y1 - y2) * 0.5
        let x1p: f32 = cp * dx2 + sp * dy2
        let y1p: f32 = (0.0 - sp) * dx2 + cp * dy2
        let lam: f32 = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lam > 1.0 {
            let sl: f32 = FloatMath.sqrt(lam)
            rx *= sl
            ry *= sl
        }
        let rx2: f32 = rx * rx
        let ry2: f32 = ry * ry
        let x1p2: f32 = x1p * x1p
        let y1p2: f32 = y1p * y1p
        let num: f32 = FloatMath.max(rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2, 0.0)
        let den: f32 = FloatMath.max(rx2 * y1p2 + ry2 * x1p2, 0.000_001)
        let coef: f32 = (largeArc == sweep ? -1.0 : 1.0) * FloatMath.sqrt(num / den)
        let cxp: f32 = coef * (rx * y1p / ry)
        let cyp: f32 = coef * (0.0 - ry * x1p / rx)
        let cx: f32 = cp * cxp - sp * cyp + (x1 + x2) * 0.5
        let cy: f32 = sp * cxp + cp * cyp + (y1 + y2) * 0.5
        let ux: f32 = (x1p - cxp) / rx
        let uy: f32 = (y1p - cyp) / ry
        let vx: f32 = (0.0 - x1p - cxp) / rx
        let vy: f32 = (0.0 - y1p - cyp) / ry
        let theta1: f32 = FloatMath.atan2(uy, ux)
        var dTheta: f32 = FloatMath.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        if !sweep && dTheta > 0.0 {
            dTheta -= 6.2831853
        }
        if sweep && dTheta < 0.0 {
            dTheta += 6.2831853
        }
        SVGArcConverter.emitSegments(
            out, xf, cx: cx, cy: cy, rx: rx, ry: ry, cp: cp, sp: sp, theta1: theta1, dTheta: dTheta
        )
    }
}

/// Complete W3C SVG 1.1 path data (`M/L/H/V/C/S/Q/T/A/Z`) compiler into `VectorOutline`.
pub struct SVGPathParser: Sendable {
    private static fun finishContour(_ out: VectorOutline, _ st: PathCursor, closed: bool) {
        if !st.hasOpen {
            return
        }
        let cnt: u32 = out.pointCount() -% st.contourStart
        if cnt >= 2 {
            let _c: u32 = out.pushContour(firstPoint: st.contourStart, pointCount: cnt, isClosed: closed)
        }
    }

    private static fun reflect(_ cur: f32, _ ctrl: f32, valid: bool) -> f32 {
        valid ? (2.0 * cur - ctrl) : cur
    }

    private static fun readCoord(_ ptr: u64, pos: inout u64, end: u64, base: f32, rel: bool, allOK: inout bool) -> f32
    spec { effects unsafe } {
        var o = false
        let v: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &o)
        if !o {
            allOK = false
        }
        v + (rel ? base : 0.0)
    }

    private static fun stepCubic(
        _ ptr: u64, pos: inout u64, end: u64, cmd: u8, smooth: bool, rel: bool,
        _ out: VectorOutline, _ xf: SVGMatrix, st: PathCursor, ok: inout bool
    ) -> PathCursor
    spec { effects unsafe } {
        ok = true
        let isPrevC: bool = (st.prevCmd | 32) == 'c' || (st.prevCmd | 32) == 's'
        let c1x: f32 = smooth
        ? SVGPathParser.reflect(st.curX, st.ctrlX, valid: isPrevC)
        : SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let c1y: f32 = smooth
        ? SVGPathParser.reflect(st.curY, st.ctrlY, valid: isPrevC)
        : SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        let c2x: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let c2y: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        let x: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let y: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        if !ok {
            return st
        }
        SVGArcConverter.pushPt(out, xf, x: c1x, y: c1y, tag: VectorPointTag.cubicControl)
        SVGArcConverter.pushPt(out, xf, x: c2x, y: c2y, tag: VectorPointTag.cubicControl)
        SVGArcConverter.pushPt(out, xf, x: x, y: y, tag: VectorPointTag.onCurve)
        PathCursor(
            startX: st.startX, startY: st.startY, curX: x, curY: y, ctrlX: c2x, ctrlY: c2y,
            prevCmd: cmd, contourStart: st.contourStart, hasOpen: true
        )
    }

    private static fun stepQuad(
        _ ptr: u64, pos: inout u64, end: u64, cmd: u8, smooth: bool, rel: bool,
        _ out: VectorOutline, _ xf: SVGMatrix, st: PathCursor, ok: inout bool
    ) -> PathCursor
    spec { effects unsafe } {
        ok = true
        let isPrevQ: bool = (st.prevCmd | 32) == 'q' || (st.prevCmd | 32) == 't'
        let qx: f32 = smooth
        ? SVGPathParser.reflect(st.curX, st.ctrlX, valid: isPrevQ)
        : SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let qy: f32 = smooth
        ? SVGPathParser.reflect(st.curY, st.ctrlY, valid: isPrevQ)
        : SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        let x: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let y: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        if !ok {
            return st
        }
        SVGArcConverter.pushPt(out, xf, x: qx, y: qy, tag: VectorPointTag.quadControl)
        SVGArcConverter.pushPt(out, xf, x: x, y: y, tag: VectorPointTag.onCurve)
        PathCursor(
            startX: st.startX, startY: st.startY, curX: x, curY: y, ctrlX: qx, ctrlY: qy,
            prevCmd: cmd, contourStart: st.contourStart, hasOpen: true
        )
    }

    private static fun stepArc(
        _ ptr: u64, pos: inout u64, end: u64, cmd: u8, rel: bool,
        _ out: VectorOutline, _ xf: SVGMatrix, st: PathCursor, ok: inout bool
    ) -> PathCursor
    spec { effects unsafe } {
        ok = true
        let rx: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: 0.0, rel: false, &ok)
        let ry: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: 0.0, rel: false, &ok)
        let rot: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: 0.0, rel: false, &ok)
        var f1 = false
        var f2 = false
        let la: bool = SVGScanner.parseArcFlag(ptr, &pos, end: end, &f1)
        let sw: bool = SVGScanner.parseArcFlag(ptr, &pos, end: end, &f2)
        let x: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let y: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        ok = ok && f1 && f2
        if !ok {
            return st
        }
        SVGArcConverter.appendArc(
            out, xf, x1: st.curX, y1: st.curY, rxIn: rx, ryIn: ry, xRotDeg: rot, largeArc: la, sweep: sw, x2: x, y2: y
        )
        PathCursor(
            startX: st.startX, startY: st.startY, curX: x, curY: y, ctrlX: x, ctrlY: y,
            prevCmd: cmd, contourStart: st.contourStart, hasOpen: true
        )
    }

    private static fun stepLinear(
        _ ptr: u64, pos: inout u64, end: u64, cmd: u8, upper: u8, rel: bool,
        _ out: VectorOutline, _ xf: SVGMatrix, st: PathCursor, ok: inout bool
    ) -> PathCursor
    spec { effects unsafe } {
        ok = true
        if upper == 'H' || upper == 'V' {
            let nx: f32 = upper == 'H'
            ? SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
            : st.curX
            let ny: f32 = upper == 'V'
            ? SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
            : st.curY
            if !ok {
                return st
            }
            SVGArcConverter.pushPt(out, xf, x: nx, y: ny, tag: VectorPointTag.onCurve)
            return PathCursor(
                startX: st.startX, startY: st.startY, curX: nx, curY: ny, ctrlX: nx, ctrlY: ny,
                prevCmd: cmd, contourStart: st.contourStart, hasOpen: true
            )
        }
        let x: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curX, rel: rel, &ok)
        let y: f32 = SVGPathParser.readCoord(ptr, &pos, end: end, base: st.curY, rel: rel, &ok)
        if !ok {
            return st
        }
        if upper == 'M' {
            SVGPathParser.finishContour(out, st, closed: false)
            let cStart: u32 = out.pointCount()
            SVGArcConverter.pushPt(out, xf, x: x, y: y, tag: VectorPointTag.onCurve)
            return PathCursor(
                startX: x, startY: y, curX: x, curY: y, ctrlX: x, ctrlY: y,
                prevCmd: cmd, contourStart: cStart, hasOpen: true
            )
        }
        SVGArcConverter.pushPt(out, xf, x: x, y: y, tag: VectorPointTag.onCurve)
        PathCursor(
            startX: st.startX, startY: st.startY, curX: x, curY: y, ctrlX: x, ctrlY: y,
            prevCmd: cmd, contourStart: st.contourStart, hasOpen: true
        )
    }

    private static fun dispatchCmd(
        _ ptr: u64, pos: inout u64, end: u64, cmd: u8, _ out: VectorOutline, _ xf: SVGMatrix, st: PathCursor, ok: inout bool
    ) -> PathCursor
    spec { effects unsafe } {
        let rel: bool = cmd >= 'a'
        let upper: u8 = rel ? (cmd - 32) : cmd
        if upper == 'C' || upper == 'S' {
            return SVGPathParser.stepCubic(
                ptr, &pos, end: end, cmd: cmd, smooth: upper == 'S', rel: rel, out, xf, st: st, &ok
            )
        }
        if upper == 'Q' || upper == 'T' {
            return SVGPathParser.stepQuad(
                ptr, &pos, end: end, cmd: cmd, smooth: upper == 'T', rel: rel, out, xf, st: st, &ok
            )
        }
        if upper == 'A' {
            return SVGPathParser.stepArc(ptr, &pos, end: end, cmd: cmd, rel: rel, out, xf, st: st, &ok)
        }
        SVGPathParser.stepLinear(ptr, &pos, end: end, cmd: cmd, upper: upper, rel: rel, out, xf, st: st, &ok)
    }

    /// Parses SVG `<path d="...">` byte range `ptr[start..end]` with transform `xf` into `out`.
    pub static fun parseData(_ ptr: u64, start: u64, end: u64, transform xf: SVGMatrix, into out: VectorOutline) -> u32
    spec { effects unsafe } {
        let initialContours: u32 = out.contourCount()
        var pos: u64 = start
        var cmd: u8 = 0
        var st = PathCursor(
            startX: 0.0, startY: 0.0, curX: 0.0, curY: 0.0, ctrlX: 0.0, ctrlY: 0.0,
            prevCmd: 0, contourStart: out.pointCount(), hasOpen: false
        )
        while pos < end limit 8192 {
            SVGScanner.skipSep(ptr, &pos, end: end)
            if pos >= end {
                break
            }
            let ch: u8 = (ptr as *u8)[pos]
            if (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') {
                cmd = ch
                pos +%= 1
            } else if cmd == 0 {
                break
            }
            if (cmd | 32) == 'z' {
                SVGPathParser.finishContour(out, st, closed: true)
                st = PathCursor(
                    startX: st.startX, startY: st.startY, curX: st.startX, curY: st.startY,
                    ctrlX: st.startX, ctrlY: st.startY, prevCmd: cmd, contourStart: out.pointCount(), hasOpen: false
                )
                cmd = 0
                continue
            }
            var ok = false
            st = SVGPathParser.dispatchCmd(ptr, &pos, end: end, cmd: cmd, out, xf, st: st, &ok)
            if !ok {
                break
            }
            if cmd == 'M' {
                cmd = 'L'
            }
            if cmd == 'm' {
                cmd = 'l'
            }
        }
        SVGPathParser.finishContour(out, st, closed: false)
        out.contourCount() -% initialContours
    }
}

suite "SVGPathParser Path Data Parsing (M/L/Q/C/Z)" {
    test "parses closed triangle and quadratic curve SVG path commands into VectorOutline" {
        let pathData: Span<u8> = "M 0 0 L 10 0 L 10 10 Z M 0 0 Q 5 10 10 0 Z"
        let out = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
        let n: u32 = unsafe {
            SVGPathParser.parseData(pathData.rawPtr as u64, start: 0, end: pathData.count as u64, transform: SVGMatrix.identity(), into: out)
        }
        expect(n == 2 && out.contourCount() == 2 && out.pointCount() >= 6)
    }
}
