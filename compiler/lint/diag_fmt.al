/// Formally verified compiler diagnostic formatter (`proven mod`, zero alloc, zero recursion).
///
/// Renders `file:line:col` diagnostics with structured `E`/`W` codes, source snippets,
/// caret underlines, optional `help:`/`note:` fix-it lines, ANSI color, and four formats:
/// - `0 = human`: multi-line snippet with line gutter, `^^^` carets, and `= help:` line
/// - `1 = short`: single-line `file:line:col: level[CODE]: message`
/// - `2 = json`:  JSON object `{"level":...,"code":...,"message":...,"help":...,"file":...,"line":N,"column":N,"length":N}`
/// - `3 = xcode`: Apple Xcode / Clang issue matcher `file:line:col: level: message [CODE]`
proven mod compiler.lint.diag_fmt

/// Pure verified diagnostic layout and rendering helpers.
pub struct DiagFmt {
    /// Format code for multi-line human output with snippet & carets (`0`).
    pub static fun fmtHuman() -> u32 { 0 }
    /// Format code for single-line concise output (`1`).
    pub static fun fmtShort() -> u32 { 1 }
    /// Format code for newline-delimited JSON output (`2`).
    pub static fun fmtJson() -> u32 { 2 }
    /// Format code for Xcode issue matcher output (`3`).
    pub static fun fmtXcode() -> u32 { 3 }

    /// Severity code for fatal/compile error (`0`).
    pub static fun sevError() -> u32 { 0 }
    /// Severity code for warning (`1`).
    pub static fun sevWarning() -> u32 { 1 }
    /// Severity code for informational note (`2`).
    pub static fun sevNote() -> u32 { 2 }

    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p < out.count {
            out[p] = b
            pos[0] = p +% 1
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && s.count <= 65_536 } {
        var i: usize = 0
        for i < s.count invariant i <= s.count limit s.count - i {
            DiagFmt.pushByte(s[i], &out, &pos)
            i += 1
        }
    }

    private static fun pushSlice(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && lo <= hi && hi <= s.count && hi - lo <= 65_536 } {
        var i: usize = lo
        for i < hi invariant i >= lo && i <= hi limit hi - i {
            DiagFmt.pushByte(s[i], &out, &pos)
            i += 1
        }
    }

    private static fun pushU32(_ n: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if n == 0 { DiagFmt.pushByte(48, &out, &pos)
            return }
        var tmp = Span<u8>(stack: 12)
        var cnt: usize = 0
        var v: u32 = n
        for _step in 0..10 {
            if v == 0 { break }
            if cnt < 12 { tmp[cnt] = 48 +% ((v % 10) as u8)
                cnt +%= 1 }
            v = v / 10
        }
        var k: usize = cnt
        for _step in 0..10 {
            if k == 0 { break }
            k -%= 1
            if k < 12 { DiagFmt.pushByte(tmp[k], &out, &pos) }
        }
    }

    private static fun digitCount(_ n: u32) -> usize
    spec { effects no_alloc, no_recursion; ensures result >= 1 && result <= 10 } {
        var v: u32 = n
        var d: usize = 1
        for _step in 0..9 {
            if v < 10 { break }
            v = v / 10
            d += 1
        }
        d
    }

    private static fun pushRepeat(_ ch: u8, count: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let lim: usize = count <= 256 ? count : 256
        var i: usize = 0
        for i < lim invariant i <= lim limit lim - i {
            DiagFmt.pushByte(ch, &out, &pos)
            i += 1
        }
    }

    private static fun hexDigit(_ nibble: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let v: u8 = nibble & 15
        v < 10 ? (48 +% v) : (87 +% v)
    }

    private static fun pushJsonEscaped(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && s.count <= 65_536 } {
        var i: usize = 0
        for i < s.count invariant i <= s.count limit s.count - i {
            let b: u8 = s[i]
            if b == 34 { DiagFmt.pushBytes(b"\\\"", &out, &pos) }
            else if b == 92 { DiagFmt.pushBytes(b"\\\\", &out, &pos) }
            else if b == 10 { DiagFmt.pushBytes(b"\\n", &out, &pos) }
            else if b == 13 { DiagFmt.pushBytes(b"\\r", &out, &pos) }
            else if b == 9 { DiagFmt.pushBytes(b"\\t", &out, &pos) }
            else if b < 32 {
                DiagFmt.pushBytes(b"\\u00", &out, &pos)
                DiagFmt.pushByte(DiagFmt.hexDigit(b >> 4), &out, &pos)
                DiagFmt.pushByte(DiagFmt.hexDigit(b & 15), &out, &pos)
            } else { DiagFmt.pushByte(b, &out, &pos) }
            i += 1
        }
    }

    /// Computes 1-based `(line, utf8_scalar_col)` and source line span `[lineStart..lineEnd)` for `byteOff`.
    /// Writes `outMeta[0]=line`, `outMeta[1]=col`, `outMeta[2]=lineStart`, `outMeta[3]=lineEnd`.
    pub static fun locateLineCol(_ src: Span<u8>, byteOff: usize, outMeta: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && outMeta.count >= 4
    } {
        let target: usize = byteOff <= src.count ? byteOff : src.count
        var line: usize = 1
        var lineStart: usize = 0
        var col: usize = 1
        var i: usize = 0
        for i < target invariant i <= target && lineStart <= i limit target - i {
            let b: u8 = src[i]
            if b == 10 {
                line +%= 1
                lineStart = i + 1
                col = 1
            } else if (b & 0xC0) != 0x80 {
                col +%= 1
            }
            i += 1
        }
        var lineEnd: usize = target
        for lineEnd < src.count && src[lineEnd] != 10 invariant lineEnd <= src.count limit src.count - lineEnd {
            lineEnd += 1
        }
        if lineEnd > lineStart && lineEnd <= src.count && src[lineEnd - 1] == 13 {
            lineEnd -= 1
        }
        outMeta[0] = line
        outMeta[1] = col
        outMeta[2] = lineStart
        outMeta[3] = lineEnd
    }

    private static fun pushAnsi(_ code: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && code.count <= 16 } {
        DiagFmt.pushByte(27, &out, &pos)
        DiagFmt.pushByte(91, &out, &pos)
        DiagFmt.pushBytes(code, &out, &pos)
        DiagFmt.pushByte(109, &out, &pos)
    }

    private static fun pushColoredToken(_ text: Span<u8>, _ code: Span<u8>, useColor: bool, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && text.count <= 65_536 && code.count <= 16 } {
        if useColor { DiagFmt.pushAnsi(code, &out, &pos) }
        DiagFmt.pushBytes(text, &out, &pos)
        if useColor { DiagFmt.pushAnsi(b"0", &out, &pos) }
    }

    private static fun pushLevelLabel(level: u32, _ code: Span<u8>, useColor: bool, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && code.count <= 32 } {
        if useColor { DiagFmt.pushAnsi(level == DiagFmt.sevWarning() ? b"1;33" : (level == DiagFmt.sevNote() ? b"1;36" : b"1;31"), &out, &pos) }
        if level == DiagFmt.sevWarning() { DiagFmt.pushBytes(b"warning", &out, &pos) }
        else if level == DiagFmt.sevNote() { DiagFmt.pushBytes(b"note", &out, &pos) }
        else { DiagFmt.pushBytes(b"error", &out, &pos) }
        if code.count > 0 {
            DiagFmt.pushByte(91, &out, &pos)
            DiagFmt.pushBytes(code, &out, &pos)
            DiagFmt.pushByte(93, &out, &pos)
        }
        if useColor { DiagFmt.pushAnsi(b"0", &out, &pos) }
    }

    private static fun formatJsonCore(
        level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>,
        line: u32, col: u32, spanLen: u32, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1 && code.count <= 32 && msg.count <= 65_536 && help.count <= 65_536 && path.count <= 65_536
    } {
        DiagFmt.pushBytes(b"{\"level\":\"", &out, &pos)
        DiagFmt.pushLevelLabel(level: level, b"", useColor: false, &out, &pos)
        if code.count > 0 {
            DiagFmt.pushBytes(b"\",\"code\":\"", &out, &pos)
            DiagFmt.pushJsonEscaped(code, &out, &pos)
        }
        DiagFmt.pushBytes(b"\",\"message\":\"", &out, &pos)
        DiagFmt.pushJsonEscaped(msg, &out, &pos)
        if help.count > 0 {
            DiagFmt.pushBytes(b"\",\"help\":\"", &out, &pos)
            DiagFmt.pushJsonEscaped(help, &out, &pos)
        }
        DiagFmt.pushBytes(b"\",\"file\":\"", &out, &pos)
        DiagFmt.pushJsonEscaped(path, &out, &pos)
        DiagFmt.pushBytes(b"\",\"line\":", &out, &pos)
        DiagFmt.pushU32(line, &out, &pos)
        DiagFmt.pushBytes(b",\"column\":", &out, &pos)
        DiagFmt.pushU32(col, &out, &pos)
        DiagFmt.pushBytes(b",\"length\":", &out, &pos)
        DiagFmt.pushU32(spanLen > 0 ? spanLen : 1, &out, &pos)
    }

    private static fun formatJson(
        level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>,
        line: u32, col: u32, spanLen: u32, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1 && code.count <= 32 && msg.count <= 65_536 && help.count <= 65_536 && path.count <= 65_536
    } {
        DiagFmt.formatJsonCore(level: level, code, msg, help, path, line: line, col: col, spanLen: spanLen, &out, &pos)
        DiagFmt.pushBytes(b"}\n", &out, &pos)
    }

    private static fun pushCaretLine(
        level: u32, gw: usize, col: u32, showLen: usize, spanLen: usize,
        useColor: bool, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        DiagFmt.pushRepeat(32, count: gw +% 1, &out, &pos)
        DiagFmt.pushColoredToken(b"|", b"1;34", useColor: useColor, &out, &pos)
        DiagFmt.pushByte(32, &out, &pos)
        let padCols: usize = col > 1 ? ((col -% 1) as usize) : 0
        let clippedPad: usize = padCols <= 200 ? padCols : 200
        DiagFmt.pushRepeat(32, count: clippedPad, &out, &pos)
        let maxCarets: usize = showLen > clippedPad ? (showLen -% clippedPad) : 1
        let rawCarets: usize = spanLen > 0 ? spanLen : 1
        let carets: usize = rawCarets <= maxCarets ? rawCarets : maxCarets
        if useColor {
            DiagFmt.pushAnsi(level == DiagFmt.sevWarning() ? b"1;33" : b"1;31", &out, &pos)
        }
        DiagFmt.pushRepeat(94, count: carets > 0 ? carets : 1, &out, &pos)
        if useColor {
            DiagFmt.pushAnsi(b"0", &out, &pos)
        }
        DiagFmt.pushByte(10, &out, &pos)
    }

    private static fun formatHumanSnippet(
        level: u32, _ src: Span<u8>, line: u32, col: u32, lineStart: usize, lineEnd: usize,
        spanLen: usize, _ help: Span<u8>, useColor: bool, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1 && lineStart <= lineEnd && lineEnd <= src.count && help.count <= 65_536
    } {
        let gw: usize = DiagFmt.digitCount(line)
        DiagFmt.pushRepeat(32, count: gw +% 1, &out, &pos)
        DiagFmt.pushColoredToken(b"|", b"1;34", useColor: useColor, &out, &pos)
        DiagFmt.pushByte(10, &out, &pos)
        if useColor {
            DiagFmt.pushAnsi(b"1;34", &out, &pos)
        }
        DiagFmt.pushU32(line, &out, &pos)
        DiagFmt.pushBytes(b" |", &out, &pos)
        if useColor {
            DiagFmt.pushAnsi(b"0", &out, &pos)
        }
        DiagFmt.pushByte(32, &out, &pos)
        let snipLen: usize = lineEnd - lineStart
        var showLen: usize = snipLen <= 200 ? snipLen : 200
        for _step in 0..4 {
            if showLen == 0 || lineStart + showLen >= lineEnd || (src[lineStart + showLen] & 0xC0) != 0x80 {
                break
            }
            showLen -= 1
        }
        DiagFmt.pushSlice(src, lo: lineStart, hi: lineStart + showLen, &out, &pos)
        DiagFmt.pushByte(10, &out, &pos)
        DiagFmt.pushCaretLine(level: level, gw: gw, col: col, showLen: showLen, spanLen: spanLen, useColor: useColor, &out, &pos)
        if help.count > 0 {
            DiagFmt.pushRepeat(32, count: gw +% 1, &out, &pos)
            DiagFmt.pushColoredToken(b"=", b"1;34", useColor: useColor, &out, &pos)
            DiagFmt.pushByte(32, &out, &pos)
            DiagFmt.pushColoredToken(b"help", b"1;32", useColor: useColor, &out, &pos)
            DiagFmt.pushBytes(b": ", &out, &pos)
            DiagFmt.pushBytes(help, &out, &pos)
            DiagFmt.pushByte(10, &out, &pos)
        }
    }

    private static fun formatShortOrXcode(
        level: u32, isXcode: bool, _ code: Span<u8>, _ msg: Span<u8>, _ path: Span<u8>,
        line: u32, col: u32, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1 && code.count <= 32 && msg.count <= 65_536 && path.count <= 65_536
    } {
        DiagFmt.pushBytes(path, &out, &pos)
        DiagFmt.pushByte(58, &out, &pos)
        DiagFmt.pushU32(line, &out, &pos)
        DiagFmt.pushByte(58, &out, &pos)
        DiagFmt.pushU32(col, &out, &pos)
        DiagFmt.pushBytes(b": ", &out, &pos)
        DiagFmt.pushLevelLabel(level: level, isXcode ? b"" : code, useColor: false, &out, &pos)
        DiagFmt.pushBytes(b": ", &out, &pos)
        DiagFmt.pushBytes(msg, &out, &pos)
        if isXcode && code.count > 0 {
            DiagFmt.pushBytes(b" [", &out, &pos)
            DiagFmt.pushBytes(code, &out, &pos)
            DiagFmt.pushByte(93, &out, &pos)
        }
        DiagFmt.pushByte(10, &out, &pos)
    }

    private static fun formatHumanHeader(
        level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ path: Span<u8>, line: u32, col: u32,
        useColor: bool, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1 && code.count <= 32 && msg.count <= 65_536 && path.count <= 65_536
    } {
        DiagFmt.pushLevelLabel(level: level, code, useColor: useColor, &out, &pos)
        DiagFmt.pushBytes(b": ", &out, &pos)
        DiagFmt.pushColoredToken(msg, b"1", useColor: useColor, &out, &pos)
        DiagFmt.pushByte(10, &out, &pos)
        DiagFmt.pushRepeat(32, count: DiagFmt.digitCount(line), &out, &pos)
        DiagFmt.pushColoredToken(b"-->", b"1;34", useColor: useColor, &out, &pos)
        DiagFmt.pushByte(32, &out, &pos)
        DiagFmt.pushBytes(path, &out, &pos)
        DiagFmt.pushByte(58, &out, &pos)
        DiagFmt.pushU32(line, &out, &pos)
        DiagFmt.pushByte(58, &out, &pos)
        DiagFmt.pushU32(col, &out, &pos)
        DiagFmt.pushByte(10, &out, &pos)
    }

    /// Formats a structured diagnostic with optional `code` (`E0001`/`W0001`) and `help` fix-it hint.
    pub static fun renderCoded(
        level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>,
        _ src: Span<u8>, byteOff: usize, spanLen: usize, formatMode: u32, useColor: bool, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 200_000_000 && code.count <= 32 && msg.count <= 65_536 && help.count <= 65_536 && path.count <= 65_536
    } {
        var meta = Span<usize>(stack: 4)
        DiagFmt.locateLineCol(src, byteOff: byteOff, &meta)
        let line = meta[0] as u32
        let col = meta[1] as u32
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if formatMode == DiagFmt.fmtJson() {
            DiagFmt.formatJson(level: level, code, msg, help, path, line: line, col: col, spanLen: spanLen as u32, &out, &pos)
            return pos[0]
        }
        if formatMode == DiagFmt.fmtShort() || formatMode == DiagFmt.fmtXcode() {
            DiagFmt.formatShortOrXcode(level: level, isXcode: formatMode == DiagFmt.fmtXcode(), code, msg, path, line: line, col: col, &out, &pos)
            return pos[0]
        }
        DiagFmt.formatHumanHeader(level: level, code, msg, path, line: line, col: col, useColor: useColor, &out, &pos)
        if meta[2] <= meta[3] && meta[3] <= src.count {
            DiagFmt.formatHumanSnippet(level: level, src, line: line, col: col, lineStart: meta[2], lineEnd: meta[3], spanLen: spanLen, help, useColor: useColor, &out, &pos)
        }
        pos[0]
    }
    private static fun pushI64(_ v: i64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        var u = v as u64
        if v < 0 {
            DiagFmt.pushByte(45, &out, &pos)
            u = 0 -% u
        }
        if u == 0 {
            DiagFmt.pushByte(48, &out, &pos)
            return
        }
        var tmp = Span<u8>(stack: 24)
        var cnt: usize = 0
        for _step in 0..20 {
            if u == 0 { break }
            if cnt < 24 {
                tmp[cnt] = 48 +% ((u % 10) as u8)
                cnt +%= 1
            }
            u = u / 10
        }
        var k: usize = cnt
        for _step in 0..20 {
            if k == 0 { break }
            k -%= 1
            if k < 24 { DiagFmt.pushByte(tmp[k], &out, &pos) }
        }
    }

    /// CWE-209 constant-time value-printing suppression guard: returns `true` whenever secret/CT values must be redacted.
    pub static fun shouldSuppressValuePrint(inCtScope: bool, isSecret: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        inCtScope || isSecret
    }

    /// Formats a typed `expect` failure with CWE-209 CT-safe suppression (`<redacted: constant_time>` in CT/secret scopes).
    pub static fun formatExpectFailure(inCtScope: bool, isSecret: bool, lhs: i64, rhs: i64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        if DiagFmt.shouldSuppressValuePrint(inCtScope: inCtScope, isSecret: isSecret) {
            DiagFmt.pushBytes(b"expect failed: <redacted: constant_time>", &out, &pos)
            return pos[0]
        }
        DiagFmt.pushBytes(b"expect failed: left = ", &out, &pos)
        DiagFmt.pushI64(lhs, &out, &pos)
        DiagFmt.pushBytes(b", right = ", &out, &pos)
        DiagFmt.pushI64(rhs, &out, &pos)
        pos[0]
    }

    /// Renders a multi-span JSON diagnostic into `out` (`>= 8 KiB` recommended) with a `"related": [...]` array.
    /// `loc = [line, col, spanLen]`, `relTriples = [line0, col0, len0, ...]` (3 `u32`s per related span).
    pub static fun renderJsonWithRelated(
        level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>,
        _ loc: Span<u32>, _ relPath: Span<u8>, _ relMsg: Span<u8>, _ relTriples: Span<u32>, relCount: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires code.count <= 32 && msg.count <= 65_536 && help.count <= 65_536 && path.count <= 65_536
            && relPath.count <= 65_536 && relMsg.count <= 65_536
            && loc.count >= 3 && relCount <= 16 && relCount *% 3 <= relTriples.count
    } {
        var pos = Span<usize>(stack: 1)
        DiagFmt.formatJsonCore(level: level, code, msg, help, path, line: loc[0], col: loc[1], spanLen: loc[2], &out, &pos)
        DiagFmt.pushBytes(b",\"related\":[", &out, &pos)
        for i in 0..relCount {
            let base: usize = i *% 3
            if i > 0 { DiagFmt.pushByte(44, &out, &pos) }
            DiagFmt.pushBytes(b"{\"file\":\"", &out, &pos)
            DiagFmt.pushJsonEscaped(relPath, &out, &pos)
            DiagFmt.pushBytes(b"\",\"line\":", &out, &pos)
            DiagFmt.pushU32(relTriples[base], &out, &pos)
            DiagFmt.pushBytes(b",\"column\":", &out, &pos)
            DiagFmt.pushU32(relTriples[base +% 1], &out, &pos)
            DiagFmt.pushBytes(b",\"length\":", &out, &pos)
            DiagFmt.pushU32(relTriples[base +% 2] > 0 ? relTriples[base +% 2] : 1, &out, &pos)
            DiagFmt.pushBytes(b",\"message\":\"", &out, &pos)
            DiagFmt.pushJsonEscaped(relMsg, &out, &pos)
            DiagFmt.pushBytes(b"\"}", &out, &pos)
        }
        DiagFmt.pushBytes(b"]}\n", &out, &pos)
        pos[0]
    }
}

test "DiagFmt renders coded E/W diagnostics, multi-span JSON related array, and CWE-209 CT redaction" {
    let src: Span<u8> = b"mod app\n\npub fun bad(_ x: i64) -> i64 {\n    let y = foo(x)\n}\n"
    let path: Span<u8> = b"src/app.al"
    let msg: Span<u8> = b"unresolved call"
    let help: Span<u8> = b"declare `foo` or import its module"
    var out = Span<u8>(stack: 1024)
    let nH: usize = DiagFmt.renderCoded(level: DiagFmt.sevError(), b"E0201", msg, help, path, src, byteOff: 52, spanLen: 3, formatMode: DiagFmt.fmtHuman(), useColor: false, &out)
    expect(nH > 80 && out[0] == 101 && out[5] == 91 && out[6] == 69)
    let nS: usize = DiagFmt.renderCoded(level: DiagFmt.sevError(), b"E0201", msg, help, path, src, byteOff: 52, spanLen: 3, formatMode: DiagFmt.fmtShort(), useColor: false, &out)
    expect(nS > 25 && out[0] == 115)
    let nJ: usize = DiagFmt.renderCoded(level: DiagFmt.sevError(), b"E0201", msg, help, path, src, byteOff: 52, spanLen: 3, formatMode: DiagFmt.fmtJson(), useColor: false, &out)
    expect(nJ > 70 && out[0] == 123 && out[nJ -% 2] == 125)
    let nX: usize = DiagFmt.renderCoded(level: DiagFmt.sevWarning(), b"W0064", msg, help, path, src, byteOff: 52, spanLen: 3, formatMode: DiagFmt.fmtXcode(), useColor: false, &out)
    expect(nX > 25 && out[0] == 115)
    // Multi-span JSON "related": [...] array + CWE-209 CT-safe value redaction
    var loc = Span<u32>(stack: 3)
    loc[0] = 4
    loc[1] = 13
    loc[2] = 3
    var rel = Span<u32>(stack: 3)
    rel[0] = 3
    rel[1] = 9
    rel[2] = 3
    let nRel: usize = DiagFmt.renderJsonWithRelated(level: DiagFmt.sevError(), b"E0201", msg, help, path, loc, path, b"first declared here", rel, relCount: 1, &out)
    expect(nRel > nJ && out[nRel -% 3] == 93 && out[nRel -% 2] == 125)
    var ctBuf = Span<u8>(stack: 64)
    let nPub: usize = DiagFmt.formatExpectFailure(inCtScope: false, isSecret: false, lhs: 42, rhs: 7, &ctBuf)
    expect(nPub > 20 && ctBuf[22] == '4' && ctBuf[23] == '2')
    let nCt: usize = DiagFmt.formatExpectFailure(inCtScope: true, isSecret: false, lhs: 42, rhs: 7, &ctBuf)
    expect(nCt == 40 && ctBuf[15] == '<' && DiagFmt.shouldSuppressValuePrint(inCtScope: false, isSecret: true))
}
