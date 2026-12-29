/// Wave 82 (`t1056` / `BSOTA-56 W82-B`): Scratch-Free & `TextOutputStream` Ergonomics for
/// `HeaderField` (`std/http/headers.al`), `HTTP1Serializer` (`std/http/h1/serializer.al`),
/// and `LineDiff` (`std/text/diff.al`) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_http_diff_ergonomics

use al.std.http.h1.serializer
use al.std.http.headers
use al.std.text.diff
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

private fun emitUnified(
    to out: inout some TextOutputStream,
    _ aSrc: Span<u8>, _ bSrc: Span<u8>,
    _ aLines: Span<DiffLine>, _ bLines: Span<DiffLine>,
    _ ops: Span<DiffEdit>, opCount: usize
) -> bool {
    for i in 0..opCount {
        let op: DiffEdit = ops[i]
        if op.kind == DiffOpKind.delete {
            let ln: DiffLine = aLines[op.oldLine as usize]
            let s = ln.start as usize
            let n = ln.length as usize
            guard out.write(text: b"-"), out.write(text: aSrc[s..(s +% n)]), out.write(text: b"\n") else { return false }
        } else if op.kind == DiffOpKind.insert {
            let ln: DiffLine = bLines[op.newLine as usize]
            let s = ln.start as usize
            let n = ln.length as usize
            guard out.write(text: b"+"), out.write(text: bSrc[s..(s +% n)]), out.write(text: b"\n") else { return false }
        } else {
            let ln: DiffLine = aLines[op.oldLine as usize]
            let s = ln.start as usize
            let n = ln.length as usize
            guard out.write(text: b" "), out.write(text: aSrc[s..(s +% n)]), out.write(text: b"\n") else { return false }
        }
    }
    true
}

suite "BSOTA-56 W82-B — HeaderField, HTTP1Serializer & LineDiff TextOutputStream Ergonomics" {
    test "HeaderField.parseContentLengthValue (u64?) & zero-copy nameSlice/valueSlice reject malformed & overflow" {
        let clOk: Span<u8> = b"987654321012345678"
        let clZero: Span<u8> = b"0"
        let clOver: Span<u8> = b"1234567890123456789"
        let clSign: Span<u8> = b"+42"
        let clAlpha: Span<u8> = b"42x"
        expect((HeaderField.parseContentLengthValue(clOk, offset: 0, length: clOk.count) ?? 0) == 987_654_321_012_345_678)
        expect((HeaderField.parseContentLengthValue(clZero, offset: 0, length: 1) ?? 9) == 0)
        expect(HeaderField.parseContentLengthValue(clOver, offset: 0, length: clOver.count) == nil)
        expect(HeaderField.parseContentLengthValue(clSign, offset: 0, length: clSign.count) == nil)
        expect(HeaderField.parseContentLengthValue(clAlpha, offset: 0, length: clAlpha.count) == nil)
        expect(HeaderField.parseContentLengthValue(b"", offset: 0, length: 0) == nil)

        let raw: Span<u8> = b"Content-Type: application/json\r\n"
        let entry: u64 = HeaderCodec.packEntry(nameOffset: 0, nameLength: 12, valueOffset: 14, valueLength: 16)
        expect(HeaderField.nameSlice(raw, entry: entry) == "Content-Type")
        expect(HeaderField.valueSlice(raw, entry: entry) == "application/json")
        expect(HeaderCodec.nameSlice(raw, entry: entry) == "Content-Type")
        expect(HeaderCodec.valueSlice(raw, entry: entry) == "application/json")
    }

    test "HTTP1Serializer.writeResponse streams cleanly to TextSpanSink (0-alloc) & String and blocks CR/LF injection" {
        let want: Span<u8> = b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 9\r\n\r\n{\"ok\": 1}"
        var sb = Span<u8>(stack: 128)
        var sink = TextSpanSink(buffer: sb)
        expect(HTTP1Serializer.writeResponse(to: &sink, status: 200, contentType: b"application/json", body: b"{\"ok\": 1}"))
        expect(sink.written == want)

        var strOut = String(capacity: 128)
        expect(HTTP1Serializer.writeResponse(to: &strOut, status: 200, contentType: b"application/json", body: b"{\"ok\": 1}"))
        expect(strOut.utf8 == want)
        strOut.release()

        // CR/LF & NUL header injection in contentType MUST fail closed before emitting any bytes!
        var badBuf = Span<u8>(stack: 128)
        var badSink = TextSpanSink(buffer: badBuf)
        expect(!HTTP1Serializer.writeResponse(to: &badSink, status: 200, contentType: b"text/plain\r\nX-Inject: 1", body: b"hi"))
        expect(badSink.count == 0)
        expect(!HTTP1Serializer.writeResponse(to: &badSink, status: 200, contentType: b"text/plain\nEvil: 1", body: b"hi"))
        expect(badSink.count == 0)
    }

    test "LineDiff.writeUnified streams identically to TextSpanSink (0-alloc) & String and DiffLine.slice borrows zero-copy" {
        let aDoc: Span<u8> = b"alpha\nbeta\ngamma\n"
        let bDoc: Span<u8> = b"alpha\nBETA\ngamma\ndelta\n"
        var aLines = Span<DiffLine>(stack: 8)
        var bLines = Span<DiffLine>(stack: 8)
        let aN: usize = LineDiff.splitLines(aDoc, length: aDoc.count, &aLines)
        let bN: usize = LineDiff.splitLines(bDoc, length: bDoc.count, &bLines)
        expect(aN == 3 && bN == 4)
        expect(aLines[0].slice(aDoc) == "alpha" && aLines[1].slice(aDoc) == "beta" && bLines[3].slice(bDoc) == "delta")

        var edits = Span<DiffEdit>(stack: 16)
        let st: DiffStats = LineDiff.compute(aDoc, oldLen: aDoc.count, bDoc, newLen: bDoc.count, &edits)
        expect(!st.truncated && st.equalLines == 2 && st.deletedLines == 1 && st.insertedLines == 2 && st.editCount == 5)

        let want: Span<u8> = b" alpha\n+BETA\n-beta\n gamma\n+delta\n"
        var sb = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: sb)
        expect(LineDiff.writeUnified(to: &sink, aDoc, bDoc, aLines, bLines, edits, opCount: st.editCount))
        expect(sink.written == want)

        var strOut = String(capacity: 64)
        expect(LineDiff.writeUnified(to: &strOut, aDoc, bDoc, aLines, bLines, edits, opCount: st.editCount))
        expect(strOut.utf8 == want)
        strOut.release()

        // Local generic TextOutputStream driver agrees identically with LineDiff.writeUnified
        var sb2 = Span<u8>(stack: 64)
        var sink2 = TextSpanSink(buffer: sb2)
        expect(emitUnified(to: &sink2, aDoc, bDoc, aLines, bLines, edits, opCount: st.editCount) && sink2.written == want)
    }
}
