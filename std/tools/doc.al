/// Pure-`al` symbol-graph collector & JSON/HTML documentation emitter (`std/tools/doc.al`).
///
/// Emits structured JSON symbol graphs and XSS-safe HTML-escaped documentation entries into
/// caller-owned `Span<u8>` buffers with zero dynamic heap allocation.
///
/// ```al
/// var out = Span<u8>(stack: 256)
/// var pos: Span<usize> = [0]
/// DocEmitter.emitJsonSymbol("fun".utf8, "add".utf8, "adds two ints".utf8, &out, &pos) && out[0] == '{'
/// ```
proven mod al.std.tools.doc

/// Pure-`al` documentation symbol-graph & HTML/JSON emitter.
pub struct DocEmitter: Sendable {
    private static fun pushSlice(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p +% s.count > out.count {
            return false
        }
        for i in 0..s.count {
            out[p +% i] = s[i]
        }
        pos[0] = p +% s.count
        true
    }

    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p >= out.count {
            return false
        }
        out[p] = b
        pos[0] = p +% 1
        true
    }

    /// Emits HTML-escaped bytes (`&`, `<`, `>`, `"`) to prevent XSS in generated doc pages.
    pub static fun emitHtmlEscaped(_ text: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        for i in 0..text.count {
            let b: u8 = text[i]
            let ok: bool = switch b {
                case '&' { DocEmitter.pushSlice("&amp;".utf8, &out, &pos) }
                case '<' { DocEmitter.pushSlice("&lt;".utf8, &out, &pos) }
                case '>' { DocEmitter.pushSlice("&gt;".utf8, &out, &pos) }
                case '"' { DocEmitter.pushSlice("&quot;".utf8, &out, &pos) }
                default { DocEmitter.pushByte(b, &out, &pos) }
            }
            if !ok {
                return false
            }
        }
        true
    }

    /// Emits a JSON symbol-graph entry `{"kind":"...","name":"...","doc":"..."}` into `out[pos[0]..]`.
    pub static fun emitJsonSymbol(
        _ kind: Span<u8>,
        _ name: Span<u8>,
        _ doc: Span<u8>,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        DocEmitter.pushSlice(#"{"kind":""#.utf8, &out, &pos)
            && DocEmitter.pushSlice(kind, &out, &pos)
            && DocEmitter.pushSlice(#"","name":""#.utf8, &out, &pos)
            && DocEmitter.pushSlice(name, &out, &pos)
            && DocEmitter.pushSlice(#"","doc":""#.utf8, &out, &pos)
            && DocEmitter.pushSlice(doc, &out, &pos)
            && DocEmitter.pushSlice(#""}"#.utf8, &out, &pos)
    }

    /// Emits an XSS-safe HTML `<section>` card for a documented symbol into `out[pos[0]..]`.
    pub static fun emitHtmlCard(
        _ kind: Span<u8>,
        _ name: Span<u8>,
        _ doc: Span<u8>,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        DocEmitter.pushSlice(#"<section class="sym"><h3>"#.utf8, &out, &pos)
            && DocEmitter.emitHtmlEscaped(kind, &out, &pos)
            && DocEmitter.pushByte(' ', &out, &pos)
            && DocEmitter.emitHtmlEscaped(name, &out, &pos)
            && DocEmitter.pushSlice("</h3><p>".utf8, &out, &pos)
            && DocEmitter.emitHtmlEscaped(doc, &out, &pos)
            && DocEmitter.pushSlice("</p></section>".utf8, &out, &pos)
    }
}

suite "std.tools.doc — Pure-al Symbol Graph JSON & XSS-Safe HTML Doc Emitter" {
    test "emits valid JSON symbol entry and HTML-escapes <script> in doc comments" {
        var jOut = Span<u8>(stack: 256)
        var jPos: Span<usize> = [0]
        let okJ: bool = DocEmitter.emitJsonSymbol("fun".utf8, "add".utf8, "adds two ints".utf8, &jOut, &jPos)
        var hOut = Span<u8>(stack: 256)
        var hPos: Span<usize> = [0]
        let okH: bool = DocEmitter.emitHtmlCard("fun".utf8, "f<T>".utf8, "a < b & c".utf8, &hOut, &hPos)
        var hasRawLt = false
        for i in 25..hPos[0] {
            // Inside `<h3>...</h3><p>...</p>` check that `<T>` was escaped (no raw `T>`!)
            if i +% 1 < hPos[0] && hOut[i] == 'T' && hOut[i +% 1] == '>' {
                hasRawLt = true
            }
        }
        expect(okJ)
        expect(okH)
        expect(jOut[0] == '{')
        expect(jPos[0] > 40)
        expect(hPos[0] > 60)
        expect(!hasRawLt)
    }
}
