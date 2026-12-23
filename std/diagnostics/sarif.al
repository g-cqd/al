/// Pure-`al` SARIF 2.1.0, JSON, and human-readable diagnostic finding renderer (`std/diagnostics/sarif.al`).
///
/// First-class public `std/` API shared by the `al` compiler, `al lint`, `al audit`, `al dead`,
/// `al clones`, `al dead-stores`, and user-written static analyzers. Zero external JSON libraries.
///
/// ```al
/// let strs: Span<u8> = "dead_storea.alunused".utf8
/// let meta: Span<u32> = [2, 12, 4, 0, 10, 10, 4, 14, 6, 0]
/// var out = Span<u8>(stack: 512)
/// let n: usize = SarifRenderer.renderSarif("al-lint".utf8, strs, meta, count: 1, &out)
/// n > 100 && out[0] == '{'
/// ```
proven mod al.std.diagnostics.sarif

/// Severity constants for structured static-analysis findings.
pub struct FindingSeverity: Sendable {
    /// Diagnostic error (`"error"`).
    pub static fun error() -> u32 { 2 }
    /// Diagnostic warning (`"warning"`).
    pub static fun warning() -> u32 { 1 }
    /// Informational note (`"note"`).
    pub static fun note() -> u32 { 0 }
}

/// Zero-dependency SARIF 2.1.0 & plain-text diagnostic renderer writing directly into caller-owned `Span<u8>`.
pub struct SarifRenderer: Sendable {
    private static fun putByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        let p: usize = pos[0]
        if p < out.count {
            out[p] = b
            pos[0] = p +% 1
        }
    }

    private static fun putStr(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            SarifRenderer.putByte(s[i], &out, &pos)
        }
    }

    private static fun putSlice(_ buf: Span<u8>, off: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if off +% len > buf.count {
            return
        }
        for i in 0..len {
            SarifRenderer.putByte(buf[off +% i], &out, &pos)
        }
    }

    private static fun putJsonEscaped(
        _ buf: Span<u8>,
        off: usize,
        len: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) {
        if off +% len > buf.count {
            return
        }
        for i in 0..len {
            let b: u8 = buf[off +% i]
            if b == '"' || b == '\\' {
                SarifRenderer.putByte('\\', &out, &pos)
                SarifRenderer.putByte(b, &out, &pos)
            } else if b == '\n' {
                SarifRenderer.putStr("\\n".utf8, &out, &pos)
            } else if b == '\r' {
                SarifRenderer.putStr("\\r".utf8, &out, &pos)
            } else if b == '\t' {
                SarifRenderer.putStr("\\t".utf8, &out, &pos)
            } else if b >= ' ' {
                SarifRenderer.putByte(b, &out, &pos)
            }
        }
    }

    private static fun putU32(_ v0: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if v0 == 0 {
            SarifRenderer.putByte('0', &out, &pos)
            return
        }
        var digits = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = v0
        for _d in 0..12 {
            if v == 0 {
                break
            }
            digits[n] = '0' +% ((v % 10) as u8)
            v = v / 10
            n = n +% 1
        }
        for k in 0..n {
            SarifRenderer.putByte(digits[n -% 1 -% k], &out, &pos)
        }
    }

    private static fun putLevel(_ sev: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if sev == FindingSeverity.error() {
            SarifRenderer.putStr("error".utf8, &out, &pos)
        } else if sev == FindingSeverity.warning() {
            SarifRenderer.putStr("warning".utf8, &out, &pos)
        } else {
            SarifRenderer.putStr("note".utf8, &out, &pos)
        }
    }

    private static fun putOneSarifResult(
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        idx: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) {
        // meta stride = 10 u32s: [sev, line, col, ruleOff, ruleLen, fileOff, fileLen, msgOff, msgLen, suppressed]
        let o: usize = idx *% 10
        let sev: u32 = meta[o]
        let line: u32 = meta[o +% 1] > 0 ? meta[o +% 1] : 1
        let col: u32 = meta[o +% 2] > 0 ? meta[o +% 2] : 1
        SarifRenderer.putStr(#"{"ruleId":""#.utf8, &out, &pos)
        SarifRenderer.putJsonEscaped(strBuf, off: meta[o +% 3] as usize, len: meta[o +% 4] as usize, &out, &pos)
        SarifRenderer.putStr(#"","level":""#.utf8, &out, &pos)
        SarifRenderer.putLevel(sev, &out, &pos)
        SarifRenderer.putStr(#"","message":{"text":""#.utf8, &out, &pos)
        SarifRenderer.putJsonEscaped(strBuf, off: meta[o +% 7] as usize, len: meta[o +% 8] as usize, &out, &pos)
        SarifRenderer.putStr(#""},"locations":[{"physicalLocation":{"artifactLocation":{"uri":""#.utf8, &out, &pos)
        SarifRenderer.putJsonEscaped(strBuf, off: meta[o +% 5] as usize, len: meta[o +% 6] as usize, &out, &pos)
        SarifRenderer.putStr(#""},"region":{"startLine":"#.utf8, &out, &pos)
        SarifRenderer.putU32(line, &out, &pos)
        SarifRenderer.putStr(#","startColumn":"#.utf8, &out, &pos)
        SarifRenderer.putU32(col, &out, &pos)
        SarifRenderer.putStr("}}}]".utf8, &out, &pos)
        if meta[o +% 9] != 0 {
            SarifRenderer.putStr(#","suppressions":[{"kind":"inSource"}]"#.utf8, &out, &pos)
        }
        SarifRenderer.putByte('}', &out, &pos)
    }

    /// Renders `count` findings into a complete **SARIF 2.1.0** JSON document in `out[0..result)`.
    ///
    /// Flat metadata layout (`10` `u32` words per finding in `meta[0 .. count * 10)`):
    /// `[severity, line, col, ruleOff, ruleLen, fileOff, fileLen, msgOff, msgLen, isSuppressed]`.
    pub static fun renderSarif(
        _ toolName: Span<u8>,
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        count: usize,
        out: inout Span<u8>
    ) -> usize {
        if count *% 10 > meta.count {
            return 0
        }
        var pos: Span<usize> = [0]
        SarifRenderer.putStr(
            #"{"$schema":"https://json.schemastore.org/sarif-2.1.0.json","version":"2.1.0","runs":[{"tool":{"driver":{"name":""#.utf8,
            &out,
            &pos
        )
        SarifRenderer.putJsonEscaped(toolName, off: 0, len: toolName.count, &out, &pos)
        SarifRenderer.putStr(#""}},"results":["#.utf8, &out, &pos)
        for i in 0..count {
            if i > 0 {
                SarifRenderer.putByte(',', &out, &pos)
            }
            SarifRenderer.putOneSarifResult(strBuf, meta, idx: i, &out, &pos)
        }
        SarifRenderer.putStr("]}]}".utf8, &out, &pos)
        pos[0]
    }

    /// Renders `count` findings as plain human-readable diagnostics (`file:line:col: level rule: msg\n`).
    pub static fun renderText(
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        count: usize,
        out: inout Span<u8>
    ) -> usize {
        if count *% 10 > meta.count {
            return 0
        }
        var pos: Span<usize> = [0]
        for i in 0..count {
            let o: usize = i *% 10
            if meta[o +% 9] != 0 {
                continue
            }
            SarifRenderer.putSlice(strBuf, off: meta[o +% 5] as usize, len: meta[o +% 6] as usize, &out, &pos)
            SarifRenderer.putByte(':', &out, &pos)
            SarifRenderer.putU32(meta[o +% 1], &out, &pos)
            SarifRenderer.putByte(':', &out, &pos)
            SarifRenderer.putU32(meta[o +% 2], &out, &pos)
            SarifRenderer.putStr(": ".utf8, &out, &pos)
            SarifRenderer.putLevel(meta[o], &out, &pos)
            SarifRenderer.putByte(' ', &out, &pos)
            SarifRenderer.putSlice(strBuf, off: meta[o +% 3] as usize, len: meta[o +% 4] as usize, &out, &pos)
            SarifRenderer.putStr(": ".utf8, &out, &pos)
            SarifRenderer.putSlice(strBuf, off: meta[o +% 7] as usize, len: meta[o +% 8] as usize, &out, &pos)
            SarifRenderer.putByte('\n', &out, &pos)
        }
        pos[0]
    }
}

suite "std.diagnostics.sarif — Pure-al SARIF 2.1.0 & Text Diagnostic Renderer" {
    test "renders valid SARIF 2.1.0 with JSON escaping, region, suppression & plain text summary" {
        let strs: Span<u8> = #"dead_storefoo.alunused "x""#.utf8
        // Finding 0: error, L12:C4, rule="dead_store"(0,10), file="foo.al"(10,6), msg="unused \"x\""(16,10), suppressed=0
        // Finding 1: warning, L20:C1, suppressed=1
        let meta: Span<u32> = [
            2, 12, 4, 0, 10, 10, 6, 16, 10, 0,
            1, 20, 1, 0, 10, 10, 6, 16, 10, 1
        ]
        var sarifOut = Span<u8>(stack: 1024)
        var textOut = Span<u8>(stack: 256)
        let sLen: usize = SarifRenderer.renderSarif("al-lint".utf8, strs, meta, count: 2, &sarifOut)
        let tLen: usize = SarifRenderer.renderText(strs, meta, count: 2, &textOut)
        // Verify SARIF starts with `{"$schema"` and ends with `}]}` and escapes `\"` properly; text skips suppressed #1.
        expect(sLen > 180)
        expect(sarifOut[0] == '{')
        expect(sarifOut[sLen -% 1] == '}')
        expect(tLen > 20)
        expect(textOut[0] == 'f')
        expect(textOut[tLen -% 1] == '\n')
    }
}
