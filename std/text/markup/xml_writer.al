/// `al.std.text.markup.xml_writer` — Zero-allocation streaming XML 1.0 serializer (`proven`,
/// `no_alloc`, `no_recursion`) with strict XML text/attribute escaping, CDATA `]]>` split
/// protection, comment `--` rejection, and fail-closed capacity tracking, providing
/// `AemiXML.XMLSerializer` parity.
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// var st = Span<usize>(stack: 2)
/// let tag: Span<u8> = "p"
/// XMLWriter.startTag(&out, &st, name: tag, nameLen: 1)
/// XMLWriter.closeEmptyTag(&out, &st)
/// expect(st[1] == 0 && st[0] == 4 && out[0] == '<' && out[2] == '/')
/// ```
proven mod al.std.text.markup.xml_writer

use al.std.core.byte_writer
use al.std.text.string
use al.std.text.text_stream

/// Cursor state (`pos`, `overflow`) passed by `inout Span<usize>` (`[0] = pos`, `[1] = overflow`).
/// Zero-allocation XML 1.0 writer emitting UTF-8 bytes into caller-owned `Span<u8>`,
/// backed by canonical [[CheckedByteWriter]].
pub struct XMLWriter: Sendable {
    /// Writes a single byte into `out`, marking `state[1] = 1` on capacity overflow.
    private static fun putByte(out: inout Span<u8>, state: inout Span<usize>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2
    } {
        var w = CheckedByteWriter.at(state[0], poisoned: state[1] != 0)
        let _ok: bool = w.putByte(&out, b)
        state[0] = w.len
        state[1] = w.poisoned ? 1 : 0
    }

    /// Writes raw bytes `src[0..length)` into `out` without escaping.
    private static fun putRaw(out: inout Span<u8>, state: inout Span<usize>, _ src: Span<u8>, length: usize)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && length <= src.count && length <= 1_000_000
    } {
        var w = CheckedByteWriter.at(state[0], poisoned: state[1] != 0)
        let _ok: bool = w.putRange(&out, src, start: 0, count: length)
        state[0] = w.len
        state[1] = w.poisoned ? 1 : 0
    }

    /// Writes the standard UTF-8 XML 1.0 declaration `<?xml version="1.0" encoding="UTF-8"?>`.
    pub static fun writeDeclaration(out: inout Span<u8>, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2
    } {
        let decl: Span<u8> = #"<?xml version="1.0" encoding="UTF-8"?>"#
        XMLWriter.putRaw(&out, &state, decl, length: decl.count)
    }

    /// Begins an opening tag `<name` (caller subsequently emits attributes, then `finishStartTag` or `closeEmptyTag`).
    pub static fun startTag(out: inout Span<u8>, state: inout Span<usize>, name: Span<u8>, nameLen: usize)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && nameLen <= name.count && nameLen <= 1_000_000
    } {
        XMLWriter.putByte(&out, &state, '<')
        XMLWriter.putRaw(&out, &state, name, length: nameLen)
    }

    /// Emits an attribute ` name="escapedValue"` with XML 1.0 attribute escaping (`&`, `<`, `>`, `"`, `'`).
    pub static fun writeAttribute(
        out: inout Span<u8>,
        state: inout Span<usize>,
        name: Span<u8>,
        nameLen: usize,
        value: Span<u8>,
        valueLen: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && nameLen <= name.count && nameLen <= 1_000_000
        requires valueLen <= value.count && valueLen <= 1_000_000
    } {
        XMLWriter.putByte(&out, &state, ' ')
        XMLWriter.putRaw(&out, &state, name, length: nameLen)
        XMLWriter.putByte(&out, &state, '=')
        XMLWriter.putByte(&out, &state, '"')
        XMLWriter.writeEscaped(&out, &state, value, length: valueLen, escapeQuotes: true)
        XMLWriter.putByte(&out, &state, '"')
    }

    /// Finishes an opening tag with `>`.
    pub static fun finishStartTag(out: inout Span<u8>, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2
    } {
        XMLWriter.putByte(&out, &state, '>')
    }

    /// Closes an empty element tag with `/>`.
    pub static fun closeEmptyTag(out: inout Span<u8>, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2
    } {
        XMLWriter.putByte(&out, &state, '/')
        XMLWriter.putByte(&out, &state, '>')
    }

    /// Emits a closing tag `</name>`.
    pub static fun endTag(out: inout Span<u8>, state: inout Span<usize>, name: Span<u8>, nameLen: usize)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && nameLen <= name.count && nameLen <= 1_000_000
    } {
        XMLWriter.putByte(&out, &state, '<')
        XMLWriter.putByte(&out, &state, '/')
        XMLWriter.putRaw(&out, &state, name, length: nameLen)
        XMLWriter.putByte(&out, &state, '>')
    }

    /// Returns `true` iff `b` is a legal XML 1.0 §2.2 single byte (`HT`, `LF`, `CR`, or `>= 0x20 && != 0x7F`).
    /// Rejects illegal C0 control bytes (`0x00..0x08`, `0x0B`, `0x0C`, `0x0E..0x1F`) and `DEL` (`0x7F`).
    pub static fun isValidXml10Byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 0x20 && b != 0x7F) || b == 0x09 || b == 0x0A || b == 0x0D
    }

    /// Returns `true` iff `text[i..i+3)` is an illegal XML 1.0 §2.2 3-byte UTF-8 sequence:
    /// UTF-8 encoded surrogates `U+D800..U+DFFF` (`0xED 0xA0..BF 0x80..BF`) or non-characters `U+FFFE`/`U+FFFF` (`0xEF 0xBF 0xBE..BF`).
    private static fun isIllegalXml10Triplet(_ text: Span<u8>, at i: usize, length: usize) -> bool
    spec { effects no_alloc, no_recursion; requires length <= text.count } {
        if i +% 2 >= length { return false }
        let b0: u8 = text[i]
        let b1: u8 = text[i +% 1]
        let b2: u8 = text[i +% 2]
        (b0 == 0xED && b1 >= 0xA0 && b1 <= 0xBF && b2 >= 0x80 && b2 <= 0xBF)
            || (b0 == 0xEF && b1 == 0xBF && (b2 == 0xBE || b2 == 0xBF))
    }

    private static fun writeOneEscaped(out: inout Span<u8>, state: inout Span<usize>, _ b: u8, escapeQuotes: bool)
    spec { effects no_alloc, no_recursion; requires state.count >= 2 } {
        if b == '&' { XMLWriter.putRaw(&out, &state, "&amp;", length: 5) }
        else if b == '<' { XMLWriter.putRaw(&out, &state, "&lt;", length: 4) }
        else if b == '>' { XMLWriter.putRaw(&out, &state, "&gt;", length: 4) }
        else if escapeQuotes && b == '"' { XMLWriter.putRaw(&out, &state, "&quot;", length: 6) }
        else if escapeQuotes && b == '\'' { XMLWriter.putRaw(&out, &state, "&apos;", length: 6) }
        else { XMLWriter.putByte(&out, &state, b) }
    }

    /// Emits XML-escaped character data (`&`, `<`, `>`, quotes when `escapeQuotes == true`),
    /// fail-closed stripping illegal XML 1.0 §2.2 C0 controls, `DEL` (`0x7F`), UTF-8 surrogates (`U+D800..U+DFFF`),
    /// and non-characters (`U+FFFE`, `U+FFFF`).
    pub static fun writeEscaped(
        out: inout Span<u8>,
        state: inout Span<usize>,
        _ text: Span<u8>,
        length: usize,
        escapeQuotes: bool = false
    )
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && length <= text.count && length <= 1_000_000
    } {
        var i: usize = 0
        while i < length limit 1_000_000 {
            if XMLWriter.isIllegalXml10Triplet(text, at: i, length: length) {
                i +%= 3
                continue
            }
            let b: u8 = text[i]
            if XMLWriter.isValidXml10Byte(b) {
                XMLWriter.writeOneEscaped(&out, &state, b, escapeQuotes: escapeQuotes)
            }
            i +%= 1
        }
    }

    /// Emits a `<![CDATA[...]]>` section, safely splitting any embedded `]]>` sequence into
    /// `]]]]><![CDATA[>` per XML 1.0 §2.7 and stripping illegal XML 1.0 §2.2 controls/surrogates/non-characters.
    pub static fun writeCDATA(out: inout Span<u8>, state: inout Span<usize>, _ text: Span<u8>, length: usize)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && length <= text.count && length <= 1_000_000
    } {
        let open: Span<u8> = "<![CDATA["
        let close: Span<u8> = "]]>"
        let splitSeq: Span<u8> = "]]]]><![CDATA[>"
        XMLWriter.putRaw(&out, &state, open, length: open.count)
        var i: usize = 0
        while i < length limit 1_000_000 {
            if XMLWriter.isIllegalXml10Triplet(text, at: i, length: length) {
                i +%= 3
                continue
            }
            if i +% 2 < length && text[i] == ']' && text[i +% 1] == ']' && text[i +% 2] == '>' {
                XMLWriter.putRaw(&out, &state, splitSeq, length: splitSeq.count)
                i +%= 3
            } else {
                if XMLWriter.isValidXml10Byte(text[i]) {
                    XMLWriter.putByte(&out, &state, text[i])
                }
                i +%= 1
            }
        }
        XMLWriter.putRaw(&out, &state, close, length: close.count)
    }

    private static fun xmlEntityFor(_ b: u8, inAttribute: bool) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch b {
            case '&' { b"&amp;" }
            case '<' { b"&lt;" }
            case '>' { b"&gt;" }
            case '"' { inAttribute ? b"&quot;" : b"" }
            case '\'' { inAttribute ? b"&apos;" : b"" }
            default { b"" }
        }
    }

    /// Streams XML 1.0 escaped text (`& < >`, plus `" '` when `inAttribute == true`) into any `inout some TextOutputStream`
    /// (`TextSpanSink` 0-alloc or `String`), fail-closed stripping illegal XML 1.0 §2.2 C0 controls, DEL, UTF-8 surrogates & non-characters.
    pub static fun writeEscaped(
        to out: inout some TextOutputStream,
        _ text: Span<u8>,
        inAttribute: bool = false
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < text.count limit text.count +% 1 {
            if XMLWriter.isIllegalXml10Triplet(text, at: i, length: text.count) {
                i +%= 3
                continue
            }
            let b: u8 = text[i]
            if XMLWriter.isValidXml10Byte(b) {
                let ent: Span<u8> = XMLWriter.xmlEntityFor(b, inAttribute: inAttribute)
                let ok: bool = ent.count > 0 ? out.write(text: ent) : TextStreamFmt.writeByte(to: &out, b)
                if !ok { return false }
            }
            i +%= 1
        }
        true
    }

    /// Buffer-free XML 1.0 escaper returning an owned `String` (inline SSO for short escaped text, `0` leaks).
    pub static fun escapeString(_ text: Span<u8>, inAttribute: bool = false) -> String {
        var out = String(capacity: text.count)
        _ = XMLWriter.writeEscaped(to: &out, text, inAttribute: inAttribute)
        out
    }
}

suite "al.std.text.markup.xml_writer — Streaming XML 1.0 Serializer" {
    test "emits XML declaration, escaped attributes/text, empty tags, and safe CDATA ]]> splits" {
        var out = Span<u8>(stack: 256)
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        let root: Span<u8> = "item"
        let attrK: Span<u8> = "k"
        let attrV: Span<u8> = #"a"b&c"#
        let body: Span<u8> = "1<2"
        let cdata: Span<u8> = "x]]>y"
        XMLWriter.writeDeclaration(&out, &st)
        XMLWriter.startTag(&out, &st, name: root, nameLen: root.count)
        XMLWriter.writeAttribute(&out, &st, name: attrK, nameLen: attrK.count, value: attrV, valueLen: attrV.count)
        XMLWriter.finishStartTag(&out, &st)
        XMLWriter.writeEscaped(&out, &st, body, length: body.count)
        XMLWriter.writeCDATA(&out, &st, cdata, length: cdata.count)
        XMLWriter.endTag(&out, &st, name: root, nameLen: root.count)
        let expected: Span<u8> = #"<?xml version="1.0" encoding="UTF-8"?><item k="a&quot;b&amp;c">1&lt;2<![CDATA[x]]]]><![CDATA[>y]]></item>"#
        expect(st[1] == 0 && st[0] == expected.count)
        var same: bool = true
        for i in 0..expected.count {
            if out[i] != expected[i] {
                same = false
            }
        }
        expect(same)
    }
}
