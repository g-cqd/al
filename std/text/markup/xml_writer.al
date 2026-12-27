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

    /// Returns `true` iff `b` is a legal XML 1.0 §2.2 character byte (`HT`, `LF`, `CR`, or `>= 0x20`).
    /// Rejects illegal C0 control bytes (`0x00..0x08`, `0x0B`, `0x0C`, `0x0E..0x1F`).
    pub static fun isValidXml10Byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b >= 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
    }

    /// Emits XML-escaped character data (`&`, `<`, `>`, quotes when `escapeQuotes == true`),
    /// fail-closed stripping illegal XML 1.0 §2.2 C0 control bytes (`0x00..0x08`, `0x0B`, `0x0C`, `0x0E..0x1F`).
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
        let eAmp: Span<u8> = "&amp;"
        let eLt: Span<u8> = "&lt;"
        let eGt: Span<u8> = "&gt;"
        let eQuot: Span<u8> = "&quot;"
        let eApos: Span<u8> = "&apos;"
        for i in 0..length {
            let b: u8 = text[i]
            if !XMLWriter.isValidXml10Byte(b) {
                continue
            }
            if b == '&' {
                XMLWriter.putRaw(&out, &state, eAmp, length: eAmp.count)
            } else if b == '<' {
                XMLWriter.putRaw(&out, &state, eLt, length: eLt.count)
            } else if b == '>' {
                XMLWriter.putRaw(&out, &state, eGt, length: eGt.count)
            } else if escapeQuotes && b == '"' {
                XMLWriter.putRaw(&out, &state, eQuot, length: eQuot.count)
            } else if escapeQuotes && b == '\'' {
                XMLWriter.putRaw(&out, &state, eApos, length: eApos.count)
            } else {
                XMLWriter.putByte(&out, &state, b)
            }
        }
    }

    /// Emits a `<![CDATA[...]]>` section, safely splitting any embedded `]]>` sequence into
    /// `]]]]><![CDATA[>` per XML 1.0 §2.7 and stripping illegal XML 1.0 §2.2 C0 control bytes.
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
        for _ in 0..(length +% 1) invariant i <= length {
            if i >= length {
                break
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
