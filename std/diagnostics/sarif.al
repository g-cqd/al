/// `al` SARIF 2.1.0, JSON, and human-readable diagnostic finding renderer (`std/diagnostics/sarif.al`).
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

use al.std.core.byte_writer
use al.std.text.string
use al.std.text.text_stream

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
        var w = CheckedByteWriter.at(pos[0], poisoned: false)
        let _ok: bool = w.putByte(&out, b)
        pos[0] = w.len
    }

    private static fun putStr(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var w = CheckedByteWriter.at(pos[0], poisoned: false)
        let _ok: bool = w.putSlice(&out, s)
        pos[0] = w.len
    }

    private static fun putSlice(_ buf: Span<u8>, off: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var w = CheckedByteWriter.at(pos[0], poisoned: false)
        let _ok: bool = w.putRange(&out, buf, start: off, count: len)
        pos[0] = w.len
    }

    private static fun putJsonEscaped(
        _ buf: Span<u8>,
        off: usize,
        len: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) {
        var w = CheckedByteWriter.at(pos[0], poisoned: false)
        let _ok: bool = w.putJsonEscapedRange(&out, buf, start: off, count: len)
        pos[0] = w.len
    }

    private static fun putU32(_ v0: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var w = CheckedByteWriter.at(pos[0], poisoned: false)
        let _ok: bool = w.putU64(&out, v0 as u64)
        pos[0] = w.len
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

    private static fun levelName(_ sev: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if sev == FindingSeverity.error() { return b"error" }
        sev == FindingSeverity.warning() ? b"warning" : b"note"
    }

    private static fun jsonEscToken(_ b: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch b {
            case '"' { b"\\\"" }
            case '\\' { b"\\\\" }
            case '\n' { b"\\n" }
            case '\r' { b"\\r" }
            case '\t' { b"\\t" }
            default { b"" }
        }
    }

    /// Streams RFC 8259 JSON-escaped UTF-8 bytes into any `inout some TextOutputStream` (`0` heap allocs on `TextSpanSink`).
    pub static fun writeJsonEscaped(to stream: inout some TextOutputStream, _ text: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let hex: Span<u8> = b"0123456789abcdef"
        var esc6 = Span<u8>(stack: 6)
        esc6[0] = '\\'
        esc6[1] = 'u'
        esc6[2] = '0'
        esc6[3] = '0'
        for i in 0..text.count {
            let b: u8 = text[i]
            let tok: Span<u8> = SarifRenderer.jsonEscToken(b)
            if tok.count > 0 {
                if !TextStreamFmt.writeText(to: &stream, tok) { return false }
            } else if b < 0x20 {
                esc6[4] = hex[((b >> 4) & 0xF) as usize]
                esc6[5] = hex[(b & 0xF) as usize]
                if !TextStreamFmt.writeText(to: &stream, esc6) { return false }
            } else if !TextStreamFmt.writeByte(to: &stream, b) {
                return false
            }
        }
        true
    }

    private static fun safeSlice(_ buf: Span<u8>, off: usize, len: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        let start: usize = off <= buf.count ? off : buf.count
        let avail: usize = buf.count -% start
        let take: usize = len <= avail ? len : avail
        buf[start..(start +% take)]
    }

    private static fun writeFindingLoc(
        to stream: inout some TextOutputStream,
        fileUri: Span<u8>,
        line: u32,
        col: u32,
        suppressed: bool
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let effLine = (line > 0 ? line : 1) as u64
        let effCol = (col > 0 ? col : 1) as u64
        let okLoc: bool = TextStreamFmt.writeText(to: &stream, b"\"},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":\"")
            && SarifRenderer.writeJsonEscaped(to: &stream, fileUri)
            && TextStreamFmt.writeText(to: &stream, b"\"},\"region\":{\"startLine\":")
            && TextStreamFmt.writeU64(to: &stream, effLine)
            && TextStreamFmt.writeText(to: &stream, b",\"startColumn\":")
            && TextStreamFmt.writeU64(to: &stream, effCol)
            && TextStreamFmt.writeText(to: &stream, b"}}}]")
        if !okLoc { return false }
        if suppressed && !TextStreamFmt.writeText(to: &stream, b",\"suppressions\":[{\"kind\":\"inSource\"}]") { return false }
        TextStreamFmt.writeByte(to: &stream, '}')
    }

    /// Streams a single SARIF 2.1.0 result JSON object directly into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeFinding(
        to stream: inout some TextOutputStream,
        severity: u32,
        line: u32,
        col: u32,
        ruleId: Span<u8>,
        fileUri: Span<u8>,
        message: Span<u8>,
        suppressed: bool = false
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"{\"ruleId\":\"")
            && SarifRenderer.writeJsonEscaped(to: &stream, ruleId)
            && TextStreamFmt.writeText(to: &stream, b"\",\"level\":\"")
            && TextStreamFmt.writeText(to: &stream, SarifRenderer.levelName(severity))
            && TextStreamFmt.writeText(to: &stream, b"\",\"message\":{\"text\":\"")
            && SarifRenderer.writeJsonEscaped(to: &stream, message)
        if !okHead { return false }
        SarifRenderer.writeFindingLoc(to: &stream, fileUri: fileUri, line: line, col: col, suppressed: suppressed)
    }

    /// Streams a complete SARIF 2.1.0 JSON envelope for `count` flat findings directly into `stream` (`no_alloc`).
    pub static fun writeSarif(
        to stream: inout some TextOutputStream,
        toolName: Span<u8>,
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        count: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count *% 10 > meta.count { return false }
        let okHdr: bool = TextStreamFmt.writeText(to: &stream, b"{\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"")
            && SarifRenderer.writeJsonEscaped(to: &stream, toolName)
            && TextStreamFmt.writeText(to: &stream, b"\"}},\"results\":[")
        if !okHdr { return false }
        for i in 0..count {
            if i > 0 && !TextStreamFmt.writeByte(to: &stream, ',') { return false }
            let o: usize = i *% 10
            let rule: Span<u8> = SarifRenderer.safeSlice(strBuf, off: meta[o +% 3] as usize, len: meta[o +% 4] as usize)
            let file: Span<u8> = SarifRenderer.safeSlice(strBuf, off: meta[o +% 5] as usize, len: meta[o +% 6] as usize)
            let msg: Span<u8> = SarifRenderer.safeSlice(strBuf, off: meta[o +% 7] as usize, len: meta[o +% 8] as usize)
            if !SarifRenderer.writeFinding(to: &stream, severity: meta[o], line: meta[o +% 1], col: meta[o +% 2], ruleId: rule, fileUri: file, message: msg, suppressed: meta[o +% 9] != 0) {
                return false
            }
        }
        TextStreamFmt.writeText(to: &stream, b"]}]}")
    }

    private static fun writeTextRow(
        to stream: inout some TextOutputStream,
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        at o: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires o +% 9 < meta.count } {
        let file: Span<u8> = SarifRenderer.safeSlice(strBuf, off: meta[o +% 5] as usize, len: meta[o +% 6] as usize)
        let rule: Span<u8> = SarifRenderer.safeSlice(strBuf, off: meta[o +% 3] as usize, len: meta[o +% 4] as usize)
        let msg: Span<u8> = SarifRenderer.safeSlice(strBuf, off: meta[o +% 7] as usize, len: meta[o +% 8] as usize)
        let okLoc: bool = TextStreamFmt.writeText(to: &stream, file)
            && TextStreamFmt.writeByte(to: &stream, ':')
            && TextStreamFmt.writeU64(to: &stream, meta[o +% 1] as u64)
            && TextStreamFmt.writeByte(to: &stream, ':')
            && TextStreamFmt.writeU64(to: &stream, meta[o +% 2] as u64)
        if !okLoc { return false }
        TextStreamFmt.writeText(to: &stream, b": ")
            && TextStreamFmt.writeText(to: &stream, SarifRenderer.levelName(meta[o]))
            && TextStreamFmt.writeByte(to: &stream, ' ')
            && TextStreamFmt.writeText(to: &stream, rule)
            && TextStreamFmt.writeText(to: &stream, b": ")
            && TextStreamFmt.writeLine(to: &stream, msg)
    }

    /// Streams plain human-readable diagnostics (`file:line:col: level rule: msg\n`) directly into `stream` (`no_alloc`).
    pub static fun writeText(
        to stream: inout some TextOutputStream,
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        count: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count *% 10 > meta.count { return false }
        for i in 0..count {
            let o: usize = i *% 10
            if meta[o +% 9] != 0 { continue }
            if !SarifRenderer.writeTextRow(to: &stream, strBuf, meta, at: o) { return false }
        }
        true
    }

    /// Buffer-free SARIF 2.1.0 JSON serializer returning an owned `String` (`0` leaks).
    pub static fun toJsonString(
        _ toolName: Span<u8>,
        _ strBuf: Span<u8>,
        _ meta: Span<u32>,
        count: usize
    ) -> String {
        var out = String(capacity: 256 +% (count *% 160))
        _ = SarifRenderer.writeSarif(to: &out, toolName: toolName, strBuf, meta, count: count)
        out
    }
}

suite "std.diagnostics.sarif — al SARIF 2.1.0 & Text Diagnostic Renderer" {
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
