/// XSS-proof SVG & ANSI-injection-proof TTY data visualization (`al.std.data.plot`, `proven mod`, zero leaks).
///
/// - **SVG (`barChartSvg`, `lineChartSvg`, `scatterChartSvg`):** Emits ONLY an allowlisted static geometric
///   subset (`<svg>`, `<title>`, `<g>`, `<rect>`, `<line>`, `<polyline>`, `<circle>`, `<text>`) through
///   `XMLWriter` (XML 1.0 §2.2 C0-filtered & entity-escaped), typed `PlotColor` enum hex palette (zero raw CSS
///   or user color strings!), finite-coordinate validation, and ZERO `<script>`, `on*`, `<style>`, `href`,
///   or `<foreignObject>`.
/// - **TTY (`barChartTty`, `sparklineTty`):** Passes every title and category label through `TerminalSanitizer`
///   (blocking `CSI`/`OSC 52`/C0/C1/BiDi spoofing) and guards all values against `NaN`/`+-Inf`.
///
/// ```al
/// let vals: Span<f64> = [1.0, 4.0, 2.0, 8.0, 5.0]
/// var sp: String = Plot.sparklineTty(vals)
/// expect(sp.count > 0 && TerminalSanitizer.isClean(sp.asSpan()))
/// sp.release()
/// ```
proven mod al.std.data.plot

use al.std.data.column
use al.std.math.stats
use al.std.text.markup.xml_writer
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.terminal_sanitize
use al.std.text.text_stream

/// Strictly typed WCAG-friendly SVG color palette (zero raw CSS or user-supplied color strings -> zero CSS injection).
pub enum PlotColor: u32 {
    case blue = 0
    case teal = 1
    case amber = 2
    case coral = 3
    case purple = 4
    case slate = 5
    case green = 6
    case crimson = 7

    /// Returns the static validated `#RRGGBB` hex string for this palette entry.
    pub fun hex() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .blue { b"#0f68a0" }
            case .teal { b"#2c666d" }
            case .amber { b"#b45309" }
            case .coral { b"#c41a16" }
            case .purple { b"#6d28d9" }
            case .slate { b"#475569" }
            case .green { b"#15803d" }
            case .crimson { b"#be123c" }
        }
    }
}

/// Hardened SVG (allowlisted `XMLWriter`) and TTY (`TerminalSanitizer`) chart renderers (`proven mod`).
pub struct Plot: Sendable {
    private static fun writeIntAttr(out: inout Span<u8>, st: inout Span<usize>, name: Span<u8>, val: i64) {
        var tmp = String(capacity: 24)
        defer { tmp.release() }
        tmp.appendI64(val)
        let sp: Span<u8> = tmp.asSpan()
        XMLWriter.writeAttribute(&out, &st, name: name, nameLen: name.count, value: sp, valueLen: sp.count)
    }

    private static fun writeFixedAttr(out: inout Span<u8>, st: inout Span<usize>, name: Span<u8>, val: f64) {
        let clean: f64 = Stats.isFinite(val) ? val : 0.0
        var tmp = String(capacity: 32)
        defer { tmp.release() }
        tmp.appendFixed(clean, decimals: 2)
        let sp: Span<u8> = tmp.asSpan()
        XMLWriter.writeAttribute(&out, &st, name: name, nameLen: name.count, value: sp, valueLen: sp.count)
    }

    private static fun writeSvgHeader(out: inout Span<u8>, st: inout Span<usize>, width: u32, height: u32, title: Span<u8>) {
        XMLWriter.writeDeclaration(&out, &st)
        XMLWriter.startTag(&out, &st, name: b"svg", nameLen: 3)
        XMLWriter.writeAttribute(&out, &st, name: b"xmlns", nameLen: 5, value: b"http://www.w3.org/2000/svg", valueLen: 26)
        Plot.writeIntAttr(&out, &st, name: b"width", val: width as i64)
        Plot.writeIntAttr(&out, &st, name: b"height", val: height as i64)
        var vb = String(capacity: 32)
        defer { vb.release() }
        vb.appendBytes(b"0 0 ")
        vb.appendI64(width as i64)
        vb.append(' ')
        vb.appendI64(height as i64)
        let vbs: Span<u8> = vb.asSpan()
        XMLWriter.writeAttribute(&out, &st, name: b"viewBox", nameLen: 7, value: vbs, valueLen: vbs.count)
        XMLWriter.finishStartTag(&out, &st)
        XMLWriter.startTag(&out, &st, name: b"title", nameLen: 5)
        XMLWriter.finishStartTag(&out, &st)
        XMLWriter.writeEscaped(&out, &st, title, length: title.count)
        XMLWriter.endTag(&out, &st, name: b"title", nameLen: 5)
        // Neutral white canvas backdrop
        XMLWriter.startTag(&out, &st, name: b"rect", nameLen: 4)
        XMLWriter.writeAttribute(&out, &st, name: b"x", nameLen: 1, value: b"0", valueLen: 1)
        XMLWriter.writeAttribute(&out, &st, name: b"y", nameLen: 1, value: b"0", valueLen: 1)
        Plot.writeIntAttr(&out, &st, name: b"width", val: width as i64)
        Plot.writeIntAttr(&out, &st, name: b"height", val: height as i64)
        XMLWriter.writeAttribute(&out, &st, name: b"fill", nameLen: 4, value: b"#ffffff", valueLen: 7)
        XMLWriter.closeEmptyTag(&out, &st)
        // Escaped visible chart title
        XMLWriter.startTag(&out, &st, name: b"text", nameLen: 4)
        Plot.writeIntAttr(&out, &st, name: b"x", val: 16)
        Plot.writeIntAttr(&out, &st, name: b"y", val: 24)
        XMLWriter.writeAttribute(&out, &st, name: b"fill", nameLen: 4, value: b"#1f2328", valueLen: 7)
        XMLWriter.finishStartTag(&out, &st)
        XMLWriter.writeEscaped(&out, &st, title, length: title.count)
        XMLWriter.endTag(&out, &st, name: b"text", nameLen: 4)
    }

    private static fun writeAxes(out: inout Span<u8>, st: inout Span<usize>, x0: f64, y0: f64, x1: f64, y1: f64) {
        XMLWriter.startTag(&out, &st, name: b"line", nameLen: 4)
        Plot.writeFixedAttr(&out, &st, name: b"x1", val: x0)
        Plot.writeFixedAttr(&out, &st, name: b"y1", val: y1)
        Plot.writeFixedAttr(&out, &st, name: b"x2", val: x1)
        Plot.writeFixedAttr(&out, &st, name: b"y2", val: y1)
        XMLWriter.writeAttribute(&out, &st, name: b"stroke", nameLen: 6, value: b"#64748b", valueLen: 7)
        XMLWriter.closeEmptyTag(&out, &st)
        XMLWriter.startTag(&out, &st, name: b"line", nameLen: 4)
        Plot.writeFixedAttr(&out, &st, name: b"x1", val: x0)
        Plot.writeFixedAttr(&out, &st, name: b"y1", val: y0)
        Plot.writeFixedAttr(&out, &st, name: b"x2", val: x0)
        Plot.writeFixedAttr(&out, &st, name: b"y2", val: y1)
        XMLWriter.writeAttribute(&out, &st, name: b"stroke", nameLen: 6, value: b"#64748b", valueLen: 7)
        XMLWriter.closeEmptyTag(&out, &st)
    }

    private static fun finishSvg(_ buf: Span<u8>, _ st: Span<usize>) -> String {
        var res = String(capacity: st[0] +% 16)
        if st[1] == 0 { res.appendBytes(buf[0..st[0]]) }
        res
    }

    private static fun writeOneBar(
        buf: inout Span<u8>, st: inout Span<usize>,
        bx: f64, by: f64, barW: f64, bh: f64, lblY: f64, fill: Span<u8>, lbl: Span<u8>
    ) {
        XMLWriter.startTag(&buf, &st, name: b"rect", nameLen: 4)
        Plot.writeFixedAttr(&buf, &st, name: b"x", val: bx)
        Plot.writeFixedAttr(&buf, &st, name: b"y", val: by)
        Plot.writeFixedAttr(&buf, &st, name: b"width", val: barW)
        Plot.writeFixedAttr(&buf, &st, name: b"height", val: bh)
        XMLWriter.writeAttribute(&buf, &st, name: b"fill", nameLen: 4, value: fill, valueLen: fill.count)
        XMLWriter.closeEmptyTag(&buf, &st)
        XMLWriter.startTag(&buf, &st, name: b"text", nameLen: 4)
        Plot.writeFixedAttr(&buf, &st, name: b"x", val: bx)
        Plot.writeFixedAttr(&buf, &st, name: b"y", val: lblY)
        XMLWriter.writeAttribute(&buf, &st, name: b"fill", nameLen: 4, value: b"#1f2328", valueLen: 7)
        XMLWriter.finishStartTag(&buf, &st)
        XMLWriter.writeEscaped(&buf, &st, lbl, length: lbl.count)
        XMLWriter.endTag(&buf, &st, name: b"text", nameLen: 4)
    }

    private static fun maxPositiveFinite(_ values: Span<f64>, count: usize) -> f64
    spec { effects no_alloc, no_recursion; requires count <= values.count } {
        var maxV: f64 = 0.0
        for i in 0..count {
            if Stats.isFinite(values[i]) && values[i] > maxV { maxV = values[i] }
        }
        maxV
    }

    private static fun clampDim(_ v: u32, lo: u32, fallback: u32) -> u32
    spec { effects no_alloc, no_recursion } { (v >= lo && v <= 4096) ? v : fallback }

    private static fun barSvgCapacity(titleLen: usize, _ labels: StringColumn, n: usize) -> usize {
        var cap: usize = 2048 +% titleLen *% 12 +% n *% 320
        for i in 0..n { cap +%= labels.sliceAt(i).count *% 6 }
        cap > 16_777_216 ? 16_777_216 : cap
    }

    /// Renders an XSS-proof standalone SVG bar chart (`XMLWriter` + typed `PlotColor`, `0` `<script>`/`on*`/`<style>`).
    pub static fun barChartSvg(
        title: Span<u8>, labels: StringColumn, values: Span<f64>,
        width: u32 = 640, height: u32 = 360, color: PlotColor = .blue
    ) -> String {
        let w: u32 = Plot.clampDim(width, lo: 160, fallback: 640)
        let h: u32 = Plot.clampDim(height, lo: 120, fallback: 360)
        let n: usize = labels.count < values.count ? labels.count : values.count
        let maxV: f64 = Plot.maxPositiveFinite(values, count: n)
        var buf = Span<u8>(heap: Plot.barSvgCapacity(titleLen: title.count, labels, n: n))
        defer { buf.deallocate() }
        var st = Span<usize>(stack: 2)
        Plot.writeSvgHeader(&buf, &st, width: w, height: h, title: title)
        let padL: f64 = 48.0
        let padT: f64 = 40.0
        let plotW: f64 = (w as f64) - padL - 20.0
        let plotH: f64 = (h as f64) - padT - 40.0
        Plot.writeAxes(&buf, &st, x0: padL, y0: padT, x1: padL + plotW, y1: padT + plotH)
        if n > 0 && maxV > 0.0 {
            let slotW: f64 = plotW / (n as f64)
            let fill: Span<u8> = color.hex()
            for i in 0..n {
                let v: f64 = (Stats.isFinite(values[i]) && values[i] > 0.0) ? values[i] : 0.0
                let bh: f64 = (v / maxV) * plotH
                Plot.writeOneBar(
                    &buf, &st,
                    bx: padL + (i as f64) * slotW + slotW * 0.14,
                    by: padT + (plotH - bh),
                    barW: slotW * 0.72, bh: bh, lblY: padT + plotH + 16.0,
                    fill: fill, lbl: labels.sliceAt(i)
                )
            }
        }
        XMLWriter.endTag(&buf, &st, name: b"svg", nameLen: 3)
        Plot.finishSvg(buf, st)
    }

    private static fun scanBounds(_ xs: Span<f64>, _ ys: Span<f64>, n: usize, outB: inout Span<f64>) -> bool {
        var saw = false
        for i in 0..n {
            if !Stats.isFinite(xs[i]) || !Stats.isFinite(ys[i]) { continue }
            if !saw {
                outB[0] = xs[i]
                outB[1] = xs[i]
                outB[2] = ys[i]
                outB[3] = ys[i]
                saw = true
            } else {
                if xs[i] < outB[0] { outB[0] = xs[i] }
                if xs[i] > outB[1] { outB[1] = xs[i] }
                if ys[i] < outB[2] { outB[2] = ys[i] }
                if ys[i] > outB[3] { outB[3] = ys[i] }
            }
        }
        saw
    }

    /// Renders an XSS-proof standalone SVG line chart (`<polyline>` + axes, skipping non-finite points).
    pub static fun lineChartSvg(
        title: Span<u8>, xs: Span<f64>, ys: Span<f64>,
        width: u32 = 640, height: u32 = 360, color: PlotColor = .teal
    ) -> String {
        let w: u32 = Plot.clampDim(width, lo: 160, fallback: 640)
        let h: u32 = Plot.clampDim(height, lo: 120, fallback: 360)
        let n: usize = xs.count < ys.count ? xs.count : ys.count
        var bnd = Span<f64>(stack: 4)
        let hasPts: bool = Plot.scanBounds(xs, ys, n: n, &bnd)
        let cap: usize = 2048 +% title.count *% 12 +% n *% 32
        var buf = Span<u8>(heap: cap > 16_777_216 ? 16_777_216 : cap)
        defer { buf.deallocate() }
        var st = Span<usize>(stack: 2)
        Plot.writeSvgHeader(&buf, &st, width: w, height: h, title: title)
        let padL: f64 = 48.0
        let padT: f64 = 40.0
        let plotW: f64 = (w as f64) - padL - 20.0
        let plotH: f64 = (h as f64) - padT - 40.0
        Plot.writeAxes(&buf, &st, x0: padL, y0: padT, x1: padL + plotW, y1: padT + plotH)
        if hasPts {
            let dx: f64 = bnd[1] > bnd[0] ? (bnd[1] - bnd[0]) : 1.0
            let dy: f64 = bnd[3] > bnd[2] ? (bnd[3] - bnd[2]) : 1.0
            var pts = String(capacity: n *% 18 +% 16)
            defer { pts.release() }
            for i in 0..n {
                if !Stats.isFinite(xs[i]) || !Stats.isFinite(ys[i]) { continue }
                if pts.count > 0 { pts.append(' ') }
                pts.appendFixed(padL + ((xs[i] - bnd[0]) / dx) * plotW, decimals: 2)
                pts.append(',')
                pts.appendFixed(padT + plotH - ((ys[i] - bnd[2]) / dy) * plotH, decimals: 2)
            }
            let pSpan: Span<u8> = pts.asSpan()
            let stroke: Span<u8> = color.hex()
            XMLWriter.startTag(&buf, &st, name: b"polyline", nameLen: 8)
            XMLWriter.writeAttribute(&buf, &st, name: b"fill", nameLen: 4, value: b"none", valueLen: 4)
            XMLWriter.writeAttribute(&buf, &st, name: b"stroke", nameLen: 6, value: stroke, valueLen: stroke.count)
            XMLWriter.writeAttribute(&buf, &st, name: b"stroke-width", nameLen: 12, value: b"2", valueLen: 1)
            XMLWriter.writeAttribute(&buf, &st, name: b"points", nameLen: 6, value: pSpan, valueLen: pSpan.count)
            XMLWriter.closeEmptyTag(&buf, &st)
        }
        XMLWriter.endTag(&buf, &st, name: b"svg", nameLen: 3)
        Plot.finishSvg(buf, st)
    }

    /// Renders an XSS-proof standalone SVG scatter plot (`<circle>` points + axes, skipping non-finite points).
    pub static fun scatterChartSvg(
        title: Span<u8>, xs: Span<f64>, ys: Span<f64>,
        width: u32 = 640, height: u32 = 360, color: PlotColor = .coral
    ) -> String {
        let w: u32 = Plot.clampDim(width, lo: 160, fallback: 640)
        let h: u32 = Plot.clampDim(height, lo: 120, fallback: 360)
        let n: usize = xs.count < ys.count ? xs.count : ys.count
        var bnd = Span<f64>(stack: 4)
        let hasPts: bool = Plot.scanBounds(xs, ys, n: n, &bnd)
        let cap: usize = 2048 +% title.count *% 12 +% n *% 96
        var buf = Span<u8>(heap: cap > 16_777_216 ? 16_777_216 : cap)
        defer { buf.deallocate() }
        var st = Span<usize>(stack: 2)
        Plot.writeSvgHeader(&buf, &st, width: w, height: h, title: title)
        let padL: f64 = 48.0
        let padT: f64 = 40.0
        let plotW: f64 = (w as f64) - padL - 20.0
        let plotH: f64 = (h as f64) - padT - 40.0
        Plot.writeAxes(&buf, &st, x0: padL, y0: padT, x1: padL + plotW, y1: padT + plotH)
        if hasPts {
            let dx: f64 = bnd[1] > bnd[0] ? (bnd[1] - bnd[0]) : 1.0
            let dy: f64 = bnd[3] > bnd[2] ? (bnd[3] - bnd[2]) : 1.0
            let fill: Span<u8> = color.hex()
            for i in 0..n {
                if !Stats.isFinite(xs[i]) || !Stats.isFinite(ys[i]) { continue }
                XMLWriter.startTag(&buf, &st, name: b"circle", nameLen: 6)
                Plot.writeFixedAttr(&buf, &st, name: b"cx", val: padL + ((xs[i] - bnd[0]) / dx) * plotW)
                Plot.writeFixedAttr(&buf, &st, name: b"cy", val: padT + plotH - ((ys[i] - bnd[2]) / dy) * plotH)
                XMLWriter.writeAttribute(&buf, &st, name: b"r", nameLen: 1, value: b"3.5", valueLen: 3)
                XMLWriter.writeAttribute(&buf, &st, name: b"fill", nameLen: 4, value: fill, valueLen: fill.count)
                XMLWriter.closeEmptyTag(&buf, &st)
            }
        }
        XMLWriter.endTag(&buf, &st, name: b"svg", nameLen: 3)
        Plot.finishSvg(buf, st)
    }

    /// Renders an ANSI/BiDi-injection-proof TTY horizontal bar chart (`TerminalSanitizer` on title & every label).
    pub static fun barChartTty(title: Span<u8>, labels: StringColumn, values: Span<f64>, barWidth: usize = 32) -> String {
        let width: usize = barWidth > 0 && barWidth <= 64 ? barWidth : 32
        let n: usize = labels.count < values.count ? labels.count : values.count
        let maxV: f64 = Plot.maxPositiveFinite(values, count: n)
        var sb = String(capacity: 256)
        var tmp = Span<u8>(stack: 128)
        let tn: usize = TerminalSanitizer.writeSafe(&tmp, at: 0, title)
        sb.appendBytes(tmp[0..tn])
        sb.append('\n')
        for i in 0..n {
            let ln: usize = TerminalSanitizer.writeSafe(&tmp, at: 0, labels.sliceAt(i))
            sb.appendBytes(tmp[0..ln])
            sb.appendBytes(b" |")
            var stars: usize = 0
            if Stats.isFinite(values[i]) && values[i] > 0.0 && maxV > 0.0 {
                let r: f64 = values[i] / maxV
                stars = ((r > 1.0 ? 1.0 : r) * (width as f64)) as usize
                if stars == 0 { stars = 1 }
            }
            sb.appendRepeated('#', count: stars)
            sb.append(' ')
            if Stats.isFinite(values[i]) { sb.appendFixed(values[i], decimals: 2) } else { sb.appendBytes(b"NaN") }
            sb.append('\n')
        }
        sb
    }

    private static fun sparkBounds(_ values: Span<f64>, outLoHi: inout Span<f64>) -> bool
    spec { effects no_alloc, no_recursion; requires outLoHi.count >= 2 } {
        var saw = false
        for i in 0..values.count {
            let v: f64 = values[i]
            if !Stats.isFinite(v) { continue }
            if !saw { outLoHi[0] = v
                outLoHi[1] = v
                saw = true }
            else {
                if v < outLoHi[0] { outLoHi[0] = v }
                if v > outLoHi[1] { outLoHi[1] = v }
            }
        }
        saw
    }

    /// Renders a 1-line 8-level UTF-8 block sparkline (`▁▂▃▄▅▆▇█`), safely skipping non-finite values & half-scaling `[-1e308, +1e308]` (`F-11`).
    pub static fun sparklineTty(values: Span<f64>) -> String {
        var sb = String(capacity: values.count *% 3 +% 8)
        var lh = Span<f64>(stack: 2)
        let _saw: bool = Plot.sparkBounds(values, &lh)
        let lo: f64 = lh[0]
        let hi: f64 = lh[1]
        let halfSpan: f64 = hi > lo ? (hi * 0.5 - lo * 0.5) : 1.0
        for i in 0..values.count {
            if !Stats.isFinite(values[i]) { sb.append('?')
                continue }
            let rawNorm: f64 = hi > lo ? ((values[i] * 0.5 - lo * 0.5) / halfSpan) : 0.5
            let norm: f64 = rawNorm < 0.0 ? 0.0 : (rawNorm > 1.0 ? 1.0 : rawNorm)
            let lvl: usize = ((norm * 7.0) as usize) <= 7 ? ((norm * 7.0) as usize) : 7
            sb.append(0xE2)
            sb.append(0x96)
            sb.append(0x81 +% (lvl as u8))
        }
        sb
    }

    private static fun writeBarRow(to out: inout some TextOutputStream, _ label: Span<u8>, val: f64, maxV: f64, width: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var tmp = Span<u8>(stack: 128)
        let ln: usize = TerminalSanitizer.writeSafe(&tmp, at: 0, label)
        guard out.write(text: tmp[0..ln]), out.write(text: b" |") else { return false }
        var stars: usize = 0
        if Stats.isFinite(val) && val > 0.0 && maxV > 0.0 {
            let r: f64 = val / maxV
            stars = ((r > 1.0 ? 1.0 : r) * (width as f64)) as usize
            if stars == 0 { stars = 1 }
        }
        var hashes = Span<u8>(stack: 64)
        for k in 0..stars { hashes[k] = '#' }
        if stars > 0 { guard out.write(text: hashes[0..stars]) else { return false } }
        guard out.write(text: b" ") else { return false }
        if Stats.isFinite(val) {
            var fb = Span<u8>(stack: 32)
            let fnLen: usize = StringFmt.formatFixed(val, decimals: 2, &fb)
            guard out.write(text: fb[0..fnLen]) else { return false }
        } else { guard out.write(text: b"NaN") else { return false } }
        out.write(text: b"\n")
    }

    /// Streams an ANSI/BiDi-injection-proof TTY horizontal bar chart straight into any `TextOutputStream`
    /// (`TextSpanSink` 0-alloc, `String`, `File`; matches `barChartTty` byte-for-byte!).
    pub static fun writeBarChartTty(
        to out: inout some TextOutputStream,
        title: Span<u8>, labels: StringColumn, values: Span<f64>, barWidth: usize = 32
    ) -> bool {
        let width: usize = barWidth > 0 && barWidth <= 64 ? barWidth : 32
        let n: usize = labels.count < values.count ? labels.count : values.count
        let maxV: f64 = Plot.maxPositiveFinite(values, count: n)
        var tmp = Span<u8>(stack: 128)
        let tn: usize = TerminalSanitizer.writeSafe(&tmp, at: 0, title)
        guard out.write(text: tmp[0..tn]), out.write(text: b"\n") else { return false }
        for i in 0..n {
            guard Plot.writeBarRow(to: &out, labels.sliceAt(i), val: values[i], maxV: maxV, width: width) else { return false }
        }
        true
    }

    /// Streams a 1-line 8-level UTF-8 block sparkline (`▁▂▃▄▅▆▇█`) straight into any `TextOutputStream`
    /// (`TextSpanSink` 0-alloc, `String`, `File`; matches `sparklineTty` byte-for-byte!).
    pub static fun writeSparkline(to out: inout some TextOutputStream, values: Span<f64>) -> bool
    spec { effects no_alloc, no_recursion } {
        var lh = Span<f64>(stack: 2)
        let _saw: bool = Plot.sparkBounds(values, &lh)
        let lo: f64 = lh[0]
        let hi: f64 = lh[1]
        let halfSpan: f64 = hi > lo ? (hi * 0.5 - lo * 0.5) : 1.0
        var glyph = Span<u8>(stack: 3)
        glyph[0] = 0xE2
        glyph[1] = 0x96
        for i in 0..values.count {
            if !Stats.isFinite(values[i]) {
                guard out.write(text: b"?") else { return false }
                continue
            }
            let rawNorm: f64 = hi > lo ? ((values[i] * 0.5 - lo * 0.5) / halfSpan) : 0.5
            let norm: f64 = rawNorm < 0.0 ? 0.0 : (rawNorm > 1.0 ? 1.0 : rawNorm)
            let lvl: usize = ((norm * 7.0) as usize) <= 7 ? ((norm * 7.0) as usize) : 7
            glyph[2] = 0x81 +% (lvl as u8)
            guard out.write(text: glyph) else { return false }
        }
        true
    }
}
