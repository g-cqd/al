/// Wave 117 (`W117-B`) differential & adversarial verification suite for all 8 codebase-wide
/// 64B `anyNonzero + movemask64` & `Simd16<u8>` upgraded stdlib scanners/codecs:
/// `ASCII`, `UTF8`, `LogScan`, `JSONScan`, `JSONString`, `TOML`, `HTTP1Scanner`, `WebSocket`.
proven mod t_w117_generalized_simd64_scanners

use al.std.encoding.json.json_scan
use al.std.encoding.json.json_string
use al.std.encoding.toml
use al.std.http.h1.head_scan
use al.std.http.types
use al.std.net.websocket
use al.std.text.ascii
use al.std.text.log_scan
use al.std.text.utf8

private fun fillPattern(buf: inout Span<u8>, length n: usize)
spec { effects no_alloc, no_recursion; requires n <= buf.count } {
    for i in 0..n {
        buf[i] = (32 +% ((i *% 7 +% 3) % 95)) as u8
    }
}

suite "W117-B — Codebase-Wide 64B anyNonzero + movemask64 & Simd16 Generalization" {
    test "ASCII: 64B isAscii, firstNonAscii, toLowerAscii, toUpperAscii, eqIgnoreCaseAscii across 0..257 & every offset 0..64" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var buf = Span<u8>(stack: 260)
        var lo = Span<u8>(stack: 260)
        var up = Span<u8>(stack: 260)
        for li in 0..lens.count {
            let n: usize = lens[li]
            fillPattern(&buf, length: n)
            for k in 0..n {
                lo[k] = buf[k]
                up[k] = buf[k]
            }
            let s: Span<u8> = buf[0..n]
            var sLo: Span<u8> = lo[0..n]
            var sUp: Span<u8> = up[0..n]
            expect(ASCII.isAscii(s) && ASCII.firstNonAscii(s) == n)
            ASCII.toLowerAscii(&sLo)
            ASCII.toUpperAscii(&sUp)
            for k in 0..n {
                expect(sLo[k] == ASCII.lower(s[k]) && sUp[k] == ASCII.upper(s[k]))
            }
            expect(ASCII.eqIgnoreCaseAscii(s, sLo) && ASCII.eqIgnoreCaseAscii(s, sUp) && ASCII.eqIgnoreCaseAscii(sLo, sUp))
            if n >= 2 {
                expect(ASCII.isAscii(buf[1..n]) && ASCII.firstNonAscii(buf[1..n]) == n - 1)
                expect(ASCII.eqIgnoreCaseAscii(buf[1..n], lo[1..n]))
                lo[n - 1] = lo[n - 1] == 'a' ? 'b' : 'a'
                expect(!ASCII.eqIgnoreCaseAscii(s, lo[0..n]))
            }
        }
        // Hostile non-ASCII byte at every single offset 0..64 inside a 140-byte buffer
        fillPattern(&buf, length: 140)
        for pos in 0..65 {
            let saved: u8 = buf[pos]
            buf[pos] = (pos & 1) == 0 ? 0x80 : 0xFF
            expect(!ASCII.isAscii(buf[0..140]) && ASCII.firstNonAscii(buf[0..140]) == pos)
            buf[pos] = saved
        }
        buf[129] = 0xFE
        expect(!ASCII.isAscii(buf[0..140]) && ASCII.firstNonAscii(buf[0..140]) == 129)
    }

    test "UTF8: 64B ASCII fast-skip + Keiser-Lemire multi-byte & hostile invalid bytes at every offset 0..64 & 127..131" {
        var buf = Span<u8>(stack: 270)
        for i in 0..270 { buf[i] = ('a' as usize + (i % 26)) as u8 }
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        for li in 0..lens.count {
            expect(UTF8.isValid(buf[0..lens[li]]))
        }
        // Multi-byte valid UTF-8 after > 64B and > 128B pure ASCII runs
        buf[80] = 0xC3
        buf[81] = 0xA9
        buf[150] = 0xF0
        buf[151] = 0x9F
        buf[152] = 0x9A
        buf[153] = 0x80
        expect(UTF8.isValid(buf[0..257]))
        // Hostile lone continuation 0x80 & overlong 0xC0 at every offset 0..64 and around 64B/128B boundaries
        for i in 0..200 { buf[i] = 'x' }
        for pos in 0..65 {
            buf[pos] = 0x80
            expect(!UTF8.isValid(buf[0..200]))
            buf[pos] = 0xC0
            expect(!UTF8.isValid(buf[0..200]))
            buf[pos] = 'x'
        }
        let checkPos: Span<usize> = [63, 64, 65, 79, 80, 127, 128, 129, 199]
        for ci in 0..checkPos.count {
            let p: usize = checkPos[ci]
            buf[p] = 0x80
            expect(!UTF8.isValid(buf[0..200]))
            buf[p] = 'x'
        }
        // Surrogate U+D800 (ED A0 80) after 80B ASCII fast-skip must be rejected
        buf[84] = 0xED
        buf[85] = 0xA0
        buf[86] = 0x80
        expect(!UTF8.isValid(buf[0..200]))
    }

    test "LogScan: 64B countByteSimd, findLineFeed64, triageLines & nextLineSlice across 0..257 & every offset 0..64" {
        var buf = Span<u8>(stack: 260)
        for i in 0..260 { buf[i] = (i % 19 == 0) ? '\n' : ('a' as usize + (i % 26)) as u8 }
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        for li in 0..lens.count {
            let n: usize = lens[li]
            expect(LogScan.countByteSimd(buf, length: n, '\n') == LogScan.countByteScalar(buf, length: n, '\n'))
            expect(LogScan.countByteSimd(buf, length: n, 'a') == LogScan.countByteScalar(buf, length: n, 'a'))
        }
        // findLineFeed64 exact hit at every offset 0..64 inside a 140B buffer + absent
        for i in 0..140 { buf[i] = 'Z' }
        expect(LogScan.findLineFeed64(buf, from: 0, end: 140) == 140)
        for pos in 0..65 {
            buf[pos] = '\n'
            expect(LogScan.findLineFeed64(buf, from: 0, end: 140) == pos)
            buf[pos] = 'Z'
        }
        buf[129] = '\n'
        expect(LogScan.findLineFeed64(buf, from: 0, end: 140) == 129)
        // Long (> 80B) lines with ERROR / WARN + CRLF nextLineSlice
        let longLog: Span<u8> = "2026-04-20 INFO 0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ok\r\n2026-04-20 ERROR 0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 boom\n2026-04-20 WARN 0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 slow\n"
        let tc: LogTriageCounts = LogScan.triageLines(longLog, length: longLog.count)
        expect(tc.totalLines == 3 && tc.errorLines == 1 && tc.warnLines == 1)
        var cur: usize = 0
        var nLines: usize = 0
        while cur < longLog.count limit 8 {
            if let line = LogScan.nextLineSlice(longLog, from: &cur) {
                expect(line.count > 80)
                nLines += 1
            } else { break }
        }
        expect(nLines == 3)
    }

    test "JSONScan: 64B skipWhitespace & skipPlainStringBytes match scalar across 0..257 & hostile bytes at 0..64" {
        var ws = Span<u8>(stack: 260)
        var st = Span<u8>(stack: 260)
        for i in 0..260 {
            let r: usize = i & 3
            ws[i] = r == 0 ? ' ' : (r == 1 ? '\t' : (r == 2 ? '\n' : '\r'))
            st[i] = ('a' as usize + (i % 26)) as u8
        }
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        for li in 0..lens.count {
            let n: usize = lens[li]
            expect(JSONScan.skipWhitespace(ws, from: 0, end: n) == JSONScan.skipWhitespaceScalar(ws, from: 0, end: n))
            expect(JSONScan.skipPlainStringBytes(st, from: 0, end: n) == JSONScan.skipPlainStringBytesScalar(st, from: 0, end: n))
        }
        // Hostile non-WS and string stop bytes at every offset 0..64 (plus 127..129) in 140B span
        for pos in 0..65 {
            let savedW: u8 = ws[pos]
            ws[pos] = '{'
            expect(JSONScan.skipWhitespace(ws, from: 0, end: 140) == pos)
            ws[pos] = savedW
            let stop: u8 = (pos % 3 == 0) ? '"' : ((pos % 3 == 1) ? '\\' : 0x07)
            let savedS: u8 = st[pos]
            st[pos] = stop
            expect(JSONScan.skipPlainStringBytes(st, from: 0, end: 140) == pos)
            st[pos] = savedS
        }
        ws[129] = 'x'
        st[129] = 0x1F
        expect(JSONScan.skipWhitespace(ws, from: 0, end: 140) == 129)
        expect(JSONScan.skipPlainStringBytes(st, from: 0, end: 140) == 129)
    }

    test "JSONString: 64B copyPlainEscape & copyPlainUnescape match scalar across 0..257 & hostile bytes at 0..64" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var src = Span<u8>(stack: 260)
        var escA = Span<u8>(stack: 600)
        var escB = Span<u8>(stack: 600)
        var unA = Span<u8>(stack: 300)
        var unB = Span<u8>(stack: 300)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for i in 0..n { src[i] = ('a' as usize + (i % 26)) as u8 }
            if n > 64 { src[64] = '"' }
            if n > 127 { src[127] = '\\' }
            if n > 128 { src[128] = 0x05 }
            let nA: usize = JSONString.appendEscaped(&escA, at: 0, src, length: n)
            let nB: usize = JSONString.appendEscapedScalar(&escB, at: 0, src, length: n)
            expect(nA == nB && nA <= 600)
            for j in 0..nA { expect(escA[j] == escB[j]) }
            let uA: usize = JSONString.unescape(escA, start: 0, end: nA, &unA)
            let uB: usize = JSONString.unescapeScalar(escB, start: 0, end: nB, &unB)
            expect(uA == n && uB == n)
            for j in 0..n { expect(unA[j] == src[j] && unB[j] == src[j]) }
        }
        // Hostile byte at every offset 0..64 in a 135B plain buffer
        for i in 0..135 { src[i] = 'k' }
        for pos in 0..65 {
            src[pos] = (pos % 3 == 0) ? '"' : ((pos % 3 == 1) ? '\\' : 0x01)
            let nA: usize = JSONString.appendEscaped(&escA, at: 0, src, length: 135)
            let nB: usize = JSONString.appendEscapedScalar(&escB, at: 0, src, length: 135)
            expect(nA == nB)
            let uA: usize = JSONString.unescape(escA, start: 0, end: nA, &unA)
            expect(uA == 135 && unA[pos] == src[pos])
            src[pos] = 'k'
        }
    }

    test "TOML: 64B lineEnd & skipPlainQuotedSimd on > 130B comments/strings + hostile control bytes at 64B boundaries" {
        let doc: Span<u8> = "# long comment spanning well over one hundred and forty bytes to exercise the 64B movemask64 lineEnd fast loop twice cleanly without missing LF\n[service]\nendpoint = \"https://api-gateway-region-west-01.production.internal.example.com/v2/telemetry/ingest/batch/stream/0123456789abcdef#notcomment\" # comment\nliteral = 'raw-literal-string-longer-than-one-hundred-and-twenty-eight-bytes-0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'\n"
        let s: TOMLParseSummary = TOML.scanSummary(doc)
        expect(s.valid && s.tables == 1 && s.entries == 2 && s.bytesScanned == doc.count)
        let e1: TOMLEntry = TOML.nextEntry(doc, from: 0, end: doc.count)
        let e2: TOMLEntry = TOML.nextEntry(doc, from: e1.nextOffset, end: doc.count)
        let e3: TOMLEntry = TOML.nextEntry(doc, from: e2.nextOffset, end: doc.count)
        expect(e1.kind == TOMLLineKind.table && e2.kind == TOMLLineKind.keyValue && e3.kind == TOMLLineKind.keyValue)
        expect(doc[e2.valueEnd - 1] == '"' && doc[e3.valueEnd - 1] == '\'')
        // Hostile control byte 0x01 inside a > 130B quoted string at offsets 0..64 and 65..129 must be rejected
        var bad = Span<u8>(stack: 150)
        bad[0] = 'k'
        bad[1] = '='
        bad[2] = '"'
        for i in 3..148 { bad[i] = 'a' }
        bad[148] = '"'
        bad[149] = '\n'
        expect(TOML.nextEntry(bad, from: 0, end: 150).kind == TOMLLineKind.keyValue)
        let hostileOffsets: Span<usize> = [3, 18, 19, 35, 66, 67, 68, 130, 131, 147]
        for hi in 0..hostileOffsets.count {
            let p: usize = hostileOffsets[hi]
            bad[p] = 0x01
            expect(TOML.nextEntry(bad, from: 0, end: 150).kind == TOMLLineKind.invalid)
            bad[p] = 'a'
        }
    }

    test "HTTP1Scanner: 64B findByte & simdFindLineFeed match scalar across 0..257, every offset 0..64, & parseHeaders" {
        var buf = Span<u8>(stack: 260)
        for i in 0..260 { buf[i] = 'X' }
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        for li in 0..lens.count {
            let n: usize = lens[li]
            expect(HTTP1Scanner.findByte(buf, from: 0, limit: n, ':') == n)
            expect(HTTP1Scanner.simdFindLineFeed(buf, from: 0, limit: n) == n)
        }
        for pos in 0..65 {
            buf[pos] = '\n'
            expect(HTTP1Scanner.simdFindLineFeed(buf, from: 0, limit: 140) == pos)
            expect(HTTP1Scanner.findByte(buf, from: 0, limit: 140, '\n') == HTTP1Scanner.findByteScalar(buf, from: 0, limit: 140, '\n'))
            buf[pos] = ':'
            expect(HTTP1Scanner.findByte(buf, from: 0, limit: 140, ':') == pos)
            buf[pos] = 'X'
        }
        buf[129] = '\n'
        expect(HTTP1Scanner.simdFindLineFeed(buf, from: 0, limit: 140) == 129)
        let reqHdrs: Span<u8> = "Host: api.example.com\r\nX-Long-Header: 0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuvwxyz\r\nContent-Length: 42\r\n\r\n"
        var hdrs = Span<u64>(stack: 8)
        var meta = Span<u64>(stack: 9)
        for i in 0..9 { meta[i] = 0 }
        let rc: u32 = HTTP1Scanner.parseHeaders(reqHdrs, from: 0, limit: reqHdrs.count, limits: HTTPLimits.defaults, &hdrs, &meta)
        expect(rc == HTTPError.ok && meta[0] == 3 && meta[4] == 42 && meta[6] == (reqHdrs.count as u64))
    }

    test "WebSocket: 64B Simd16 applyMask & encodeFrame match scalar across 0..257, unaligned offsets & in-place aliasing" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var src = Span<u8>(stack: 270)
        var dstSimd = Span<u8>(stack: 270)
        var dstRef = Span<u8>(stack: 270)
        var key = Span<u8>(stack: 8)
        key[0] = 0xAA
        key[1] = 0x37
        key[2] = 0xFA
        key[3] = 0x21
        key[4] = 0x3D
        key[5] = 0x99
        for i in 0..270 { src[i] = ((i *% 31 +% 7) & 0xFF) as u8 }
        for li in 0..lens.count {
            let n: usize = lens[li]
            WebSocket.applyMask(src, at: 3, length: n, key, at: 1, &dstSimd)
            WebSocket.applyMaskScalar(src, at: 3, length: n, key, at: 1, &dstRef)
            for j in 0..n { expect(dstSimd[j] == dstRef[j]) }
        }
        // In-place / self-aliasing test at 140 bytes (verifies load-before-store safety!)
        var inPlace = Span<u8>(stack: 140)
        for i in 0..140 { inPlace[i] = src[i] }
        WebSocket.applyMask(inPlace, at: 0, length: 140, key, at: 1, &inPlace)
        WebSocket.applyMaskScalar(src, at: 0, length: 140, key, at: 1, &dstRef)
        for i in 0..140 { expect(inPlace[i] == dstRef[i]) }
        // Full 257B masked WebSocket frame encode -> decode -> unmask round-trip
        var wire = Span<u8>(stack: 280)
        var decoded = Span<u8>(stack: 280)
        let wLen: usize = WebSocket.encodeFrame(&wire, fin: true, opcode: WebSocketOpcode.binary, masked: true, key[1..5], src, payLen: 257)
        let f: WebSocketFrame = WebSocket.decodeFrame(wire, available: wLen, expectMasked: true, maxPayload: 512)
        expect(f.ok && f.payloadLength == 257 && f.masked)
        WebSocket.applyMask(wire, at: f.payloadOffset, length: f.payloadLength, wire, at: f.maskOffset, &decoded)
        for i in 0..257 { expect(decoded[i] == src[i]) }
    }
}
