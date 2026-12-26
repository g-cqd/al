/// Shared flat-tape primitives, XML 1.0 §2.2 character validation, and entity decoding
/// (`al.std.text.markup.tape`) — ported and improved from `AemiHTML` / `AemiXML` (`TapeRange`,
/// `XMLReader+Lexing`, `validateXML10Source`) into zero-object flat-tape `al`!
///
/// ```al
/// let slot: u64 = MarkupTapeSlot.packRange(tag: MarkupTag.text(), offset: 4, length: 12, inScratch: false)
/// expect(MarkupTapeSlot.tag(slot) == MarkupTag.text() && MarkupTapeSlot.low(slot) == 4 && MarkupTapeSlot.rangeLength(slot) == 12)
/// ```
proven mod al.std.text.markup.tape

use al.std.core.protocols
use al.std.text.scan

/// Markup token tag constants packed into the upper bits of a 64-bit `MarkupTapeSlot`.
pub struct MarkupTag: Sendable {
    /// Start element tag (`aux = attrCount | (selfClosing << 12)`, `low = nextTokenSlot`).
    pub static fun startElement() -> u8 { 1 }
    /// End element tag (`low = nextTokenSlot`, followed by `name` slot).
    pub static fun endElement() -> u8 { 2 }
    /// Character data run (`aux = (length << 1) | inScratch`, `low = byteOffset`).
    pub static fun text() -> u8 { 3 }
    /// CDATA section text (`aux = (length << 1) | inScratch`, `low = byteOffset`).
    pub static fun cdata() -> u8 { 4 }
    /// XML/HTML comment (`aux = (length << 1) | inScratch`, `low = byteOffset`).
    pub static fun comment() -> u8 { 5 }
    /// XML declaration or processing instruction (`low = nextTokenSlot`, followed by target + data).
    pub static fun processingInstruction() -> u8 { 6 }
    /// Element or attribute name slice (`aux = (length << 1) | inScratch`, `low = byteOffset`).
    pub static fun name() -> u8 { 7 }
    /// Decoded attribute value slice (`aux = (length << 1) | inScratch`, `low = byteOffset`).
    pub static fun value() -> u8 { 8 }
}

/// Well-formedness and security error codes matching `AemiXML.XMLError.Reason`.
pub enum MarkupError: Error, Sendable {
    case expected(u32)
    case unterminated(u32)
    case mismatchedEndTag(u32)
    case unclosedElement(u32)
    case duplicateAttribute(u32)
    case undefinedEntity(u32)
    case unsupportedEncoding(u32)
    case textOutsideRoot(u32)
    case secondRoot(u32)
    case noRoot(u32)
    case misplacedDeclaration(u32)
    case doctypeNotAllowed(u32)
    case tooDeep(u32)
    case tooManyAttributes(u32)
    case illegalCharacter(u32)
    case capacityExceeded(u32)

    /// Numeric `Error` code (`1..16`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .expected(_) { 1 } case .unterminated(_) { 2 } case .mismatchedEndTag(_) { 3 } case .unclosedElement(_) { 4 }
            case .duplicateAttribute(_) { 5 } case .undefinedEntity(_) { 6 } case .unsupportedEncoding(_) { 7 } case .textOutsideRoot(_) { 8 }
            case .secondRoot(_) { 9 } case .noRoot(_) { 10 } case .misplacedDeclaration(_) { 11 } case .doctypeNotAllowed(_) { 12 }
            case .tooDeep(_) { 13 } case .tooManyAttributes(_) { 14 } case .illegalCharacter(_) { 15 } case .capacityExceeded(_) { 16 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .expected(_) { "unexpected markup token" } case .unterminated(_) { "unterminated markup construct" }
            case .mismatchedEndTag(_) { "mismatched end tag" } case .unclosedElement(_) { "unclosed markup element" }
            case .duplicateAttribute(_) { "duplicate markup attribute" } case .undefinedEntity(_) { "undefined entity reference" }
            case .unsupportedEncoding(_) { "unsupported markup encoding" } case .textOutsideRoot(_) { "text outside root element" }
            case .secondRoot(_) { "multiple root elements" } case .noRoot(_) { "missing root element" }
            case .misplacedDeclaration(_) { "misplaced XML declaration" } case .doctypeNotAllowed(_) { "DOCTYPE not allowed" }
            case .tooDeep(_) { "markup nesting too deep" } case .tooManyAttributes(_) { "too many attributes" }
            case .illegalCharacter(_) { "illegal markup character" } case .capacityExceeded(_) { "markup tape capacity exceeded" }
        }
    }
}

/// 64-bit packed tape slot encoder/decoder (ported from `AemiHTML.TapeRange` / `AemiKernel.MarkupTapeSlot`)
/// with FormalSAT bit-isolation proof contracts.
///
/// Layout: `[63..60] tag (4 bits) | [59..32] aux (28 bits) | [31..0] low (32 bits)`.
/// For range-shaped slots: `aux = (byteLength << 1) | inScratch`, `low = byteOffset`.
pub struct MarkupTapeSlot: Sendable {
    /// Packs `tag` (`0..15`), `aux` (`28` bits), and `low` (`32` bits) into one `u64`.
    pub static fun pack(tag: u8, aux: u32, low: u32) -> u64
    spec {
        ensures ((result >> 60) & 0xF) == ((tag as u64) & 0xF)
        ensures ((result >> 32) & 0x0FFF_FFFF) == ((aux as u64) & 0x0FFF_FFFF)
        ensures (result & 0xFFFF_FFFF) == (low as u64)
    } {
        (((tag as u64) & 0xF) << 60) | (((aux as u64) & 0x0FFF_FFFF) << 32) | (low as u64)
    }

    /// Packs a source or scratch byte-range slot (`length <= 134_217_727`).
    pub static fun packRange(tag: u8, offset: u32, length: u32, inScratch: bool) -> u64
    spec {
        ensures ((result >> 60) & 0xF) == ((tag as u64) & 0xF)
        ensures (result & 0xFFFF_FFFF) == (offset as u64)
        ensures (((result >> 32) & 0x0FFF_FFFF) >> 1) <= 0x07FF_FFFF
    } {
        let clamped: u32 = length <= 0x07FF_FFFF ? length : 0x07FF_FFFF
        MarkupTapeSlot.pack(tag: tag, aux: (clamped << 1) | (inScratch ? 1 : 0), low: offset)
    }

    /// Extracts the 4-bit `MarkupTag`.
    pub static fun tag(_ slot: u64) -> u8
    spec { ensures result <= 15 } { ((slot >> 60) & 0xF) as u8 }
    /// Extracts the 28-bit `aux` payload.
    pub static fun aux(_ slot: u64) -> u32
    spec { ensures result <= 0x0FFF_FFFF } { ((slot >> 32) & 0x0FFF_FFFF) as u32 }
    /// Extracts the 32-bit `low` payload (byte offset or next token slot index).
    pub static fun low(_ slot: u64) -> u32 { (slot & 0xFFFF_FFFF) as u32 }
    /// Extracts byte length from a range-shaped slot.
    pub static fun rangeLength(_ slot: u64) -> u32
    spec { ensures result <= 0x07FF_FFFF } { MarkupTapeSlot.aux(slot) >> 1 }
    /// Returns `true` when a range-shaped slot points into `scratch` rather than raw `source`.
    pub static fun inScratch(_ slot: u64) -> bool { (MarkupTapeSlot.aux(slot) & 1) != 0 }
}

/// XML 1.0 (5th ed.) §2.2 character validation, UTF-8 decoding, and entity reference expansion.
pub struct MarkupCodec: Sendable {
    /// Returns `true` for XML 1.0 / HTML ASCII white space (`SP`, `HT`, `LF`, `CR`).
    pub static fun isSpace(_ b: u8) -> bool
    spec { ensures result == (b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D) } {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
    }

    /// Returns `true` for a legal XML/HTML name start byte (ASCII letter, `_`, `:`, or non-ASCII UTF-8).
    pub static fun isNameStart(_ b: u8) -> bool
    spec { ensures !result || b >= 58 } {
        let low: u8 = b | 0x20
        (low >= 'a' && low <= 'z') || b == '_' || b == ':' || b >= 0x80
    }

    /// Returns `true` for a legal XML/HTML name continuation byte.
    pub static fun isNameByte(_ b: u8) -> bool
    spec { ensures !result || b >= 45 } {
        MarkupCodec.isNameStart(b) || (b >= '0' && b <= '9') || b == '-' || b == '.'
    }

    private static fun utf8Seq3(_ ptr: u64, pos: u64, len: u64, b0: u8) -> u64
    spec { effects unsafe } {
        if pos +% 2 >= len {
            return 0
        }
        let p: *u8 = ptr
        let b1: u8 = p[pos +% 1]
        let b2: u8 = p[pos +% 2]
        if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
            return 0
        }
        if (b0 == 0xE0 && b1 < 0xA0) || (b0 == 0xED && b1 >= 0xA0) {
            return 0
        }
        (b0 == 0xEF && b1 == 0xBF && b2 >= 0xBE) ? 0 : 3
    }

    private static fun utf8Seq4(_ ptr: u64, pos: u64, len: u64, b0: u8) -> u64
    spec { effects unsafe } {
        if pos +% 3 >= len {
            return 0
        }
        let p: *u8 = ptr
        let b1: u8 = p[pos +% 1]
        let b2: u8 = p[pos +% 2]
        let b3: u8 = p[pos +% 3]
        if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
            return 0
        }
        ((b0 == 0xF0 && b1 < 0x90) || (b0 == 0xF4 && b1 >= 0x90)) ? 0 : 4
    }

    private static fun utf8SeqLen(_ ptr: u64, pos: u64, len: u64) -> u64
    spec { effects unsafe } {
        let p: *u8 = ptr
        let b0: u8 = p[pos]
        if b0 < 0x80 {
            return 1
        }
        if b0 >= 0xC2 && b0 <= 0xDF {
            return (pos +% 1 < len && (p[pos +% 1] & 0xC0) == 0x80) ? 2 : 0
        }
        if b0 >= 0xE0 && b0 <= 0xEF {
            return MarkupCodec.utf8Seq3(ptr, pos: pos, len: len, b0: b0)
        }
        if b0 >= 0xF0 && b0 <= 0xF4 {
            return MarkupCodec.utf8Seq4(ptr, pos: pos, len: len, b0: b0)
        }
        0
    }

    /// Validates an entire raw source buffer for UTF-8 and XML 1.0 §2.2 `Char` legality using
    /// hardware 16-byte `Simd16<u8>` fast-path (`ByteScan.findControlOrNonASCII`), rejecting C0 controls,
    /// overlong UTF-8, surrogates, `U+FFFE`, and `U+FFFF`. Never silently skips un-scanned tails.
    pub static fun validateXML10(_ ptr: u64, start: u64, len: u64) throws(MarkupError)
    spec { effects unsafe } {
        let p: *u8 = ptr
        var j: u64 = start
        while j < len limit 16_777_216 {
            let next: u64 = ByteScan.findControlOrNonASCII(ptr, from: j, to: len)
            if next >= len {
                return
            }
            let b: u8 = p[next]
            if b < 0x80 {
                if b < 0x20 && b != 0x09 && b != 0x0A && b != 0x0D {
                    throw .illegalCharacter(next as u32)
                }
                j = next +% 1
            } else {
                let seq: u64 = MarkupCodec.utf8SeqLen(ptr, pos: next, len: len)
                if seq == 0 {
                    throw .illegalCharacter(next as u32)
                }
                j = next +% seq
            }
        }
        if j < len {
            throw .capacityExceeded(j as u32)
        }
    }

    /// Checks whether raw slice `ptr[start..end]` equals static string `lit` (case-sensitive).
    pub static fun eqBytes(_ ptr: u64, start: u64, end: u64, _ lit: Str) -> bool
    spec { effects unsafe } {
        let p: *u8 = ptr
        let l = lit as *u8
        let len: u64 = end -% start
        for i in 0..64 {
            let b: u8 = l[i]
            if b == 0 {
                return (i as u64) == len
            }
            if (i as u64) >= len || p[start +% (i as u64)] != b {
                return false
            }
        }
        false
    }

    /// Checks whether raw slice `ptr[start..end]` equals lowercase ASCII `lit` case-insensitively.
    pub static fun eqLowerASCII(_ ptr: u64, start: u64, end: u64, _ lit: Str) -> bool
    spec { effects unsafe } {
        let p: *u8 = ptr
        let l = lit as *u8
        let len: u64 = end -% start
        for i in 0..64 {
            let b: u8 = l[i]
            if b == 0 {
                return (i as u64) == len
            }
            if (i as u64) >= len {
                return false
            }
            let r: u8 = p[start +% (i as u64)]
            let low: u8 = (r >= 'A' && r <= 'Z') ? (r + 32) : r
            if low != b {
                return false
            }
        }
        false
    }

    private static fun digitVal(_ b: u8, hex: bool) -> u32 {
        if b >= '0' && b <= '9' {
            return (b - '0') as u32
        }
        if !hex {
            return 99
        }
        if b >= 'A' && b <= 'F' {
            return ((b - 'A') as u32) + 10
        }
        if b >= 'a' && b <= 'f' {
            return ((b - 'a') as u32) + 10
        }
        99
    }

    private static fun isAllowedXMLChar(_ cp: u32) -> bool
    spec {
        ensures !result || (cp != 0 && cp <= 0x10_FFFF && cp != 0xFFFE && cp != 0xFFFF)
        ensures !result || (cp < 0xD800 || cp > 0xDFFF)
    } {
        cp == 0x09 || cp == 0x0A || cp == 0x0D || (cp >= 0x20 && cp <= 0xD7FF)
            || (cp >= 0xE000 && cp <= 0xFFFD) || (cp >= 0x1_0000 && cp <= 0x10_FFFF)
    }

    private static fun skipZeros(_ ptr: u64, from start: u64, end: u64) -> u64
    spec { effects unsafe } {
        let p: *u8 = ptr
        var pos: u64 = start
        while pos < end limit 64 {
            if p[pos] != '0' {
                break
            }
            pos +%= 1
        }
        pos
    }

    private static fun parseCharRefCode(_ ptr: u64, start: u64, end: u64, strict: bool) -> u32
    spec { effects unsafe } {
        if start >= end {
            return 0
        }
        let p: *u8 = ptr
        let b0: u8 = p[start]
        let hex: bool = strict ? (b0 == 'x') : (b0 == 'x' || b0 == 'X')
        var pos: u64 = MarkupCodec.skipZeros(ptr, from: hex ? (start +% 1) : start, end: end)
        if pos >= end || (end -% pos) > 8 {
            return 0
        }
        let base: u32 = hex ? 16 : 10
        var acc: u32 = 0
        while pos < end limit 8 {
            let d: u32 = MarkupCodec.digitVal(p[pos], hex: hex)
            if d >= base {
                return 0
            }
            acc = acc *% base +% d
            if acc > 0x10_FFFF {
                return 0
            }
            pos +%= 1
        }
        MarkupCodec.isAllowedXMLChar(acc) ? acc : 0
    }

    private static fun emitUTF8(_ dst: u64, pos: inout u64, cap: u64, cp: u32) -> bool
    spec { effects unsafe } {
        var out: *u8 = dst
        if cp < 0x80 {
            if pos >= cap {
                return false
            }
            out[pos] = cp as u8
            pos +%= 1
            return true
        }
        if cp < 0x800 {
            if pos +% 2 > cap {
                return false
            }
            out[pos] = (0xC0 | (cp >> 6)) as u8
            out[pos +% 1] = (0x80 | (cp & 0x3F)) as u8
            pos +%= 2
            return true
        }
        if cp < 0x1_0000 {
            if pos +% 3 > cap {
                return false
            }
            out[pos] = (0xE0 | (cp >> 12)) as u8
            out[pos +% 1] = (0x80 | ((cp >> 6) & 0x3F)) as u8
            out[pos +% 2] = (0x80 | (cp & 0x3F)) as u8
            pos +%= 3
            return true
        }
        if pos +% 4 > cap {
            return false
        }
        out[pos] = (0xF0 | (cp >> 18)) as u8
        out[pos +% 1] = (0x80 | ((cp >> 12) & 0x3F)) as u8
        out[pos +% 2] = (0x80 | ((cp >> 6) & 0x3F)) as u8
        out[pos +% 3] = (0x80 | (cp & 0x3F)) as u8
        pos +%= 4
        true
    }

    /// Expands one XML entity (`lt`, `gt`, `amp`, `apos`, `quot`, `&#...;`, `&#x...;`) into `dst[pos..]`.
    pub static fun expandEntity(
        _ src: u64, start: u64, end: u64, dst: u64, pos: inout u64, cap: u64, strict: bool
    ) throws(MarkupError)
    spec { effects unsafe } {
        var cp: u32 = 0
        if MarkupCodec.eqBytes(src, start: start, end: end, "lt") {
            cp = '<' as u32
        } else if MarkupCodec.eqBytes(src, start: start, end: end, "gt") {
            cp = '>' as u32
        } else if MarkupCodec.eqBytes(src, start: start, end: end, "amp") {
            cp = '&' as u32
        } else if MarkupCodec.eqBytes(src, start: start, end: end, "apos") {
            cp = '\'' as u32
        } else if MarkupCodec.eqBytes(src, start: start, end: end, "quot") {
            cp = '"' as u32
        } else if start < end && (src as *u8)[start] == '#' {
            cp = MarkupCodec.parseCharRefCode(src, start: start +% 1, end: end, strict: strict)
        }
        if cp == 0 {
            if strict {
                throw .undefinedEntity(start as u32)
            }
            cp = 0xFFFD
        }
        if !MarkupCodec.emitUTF8(dst, &pos, cap: cap, cp: cp) {
            throw .capacityExceeded(start as u32)
        }
    }
}

suite "MarkupTapeSlot Bit-Packing & MarkupCodec XML Entities" {
    test "MarkupTapeSlot round-trips tag, offset, length, and scratch flag; expandEntity decodes named & numeric refs" {
        let slot: u64 = MarkupTapeSlot.packRange(tag: MarkupTag.text(), offset: 123, length: 45, inScratch: true)
        expect(MarkupTapeSlot.tag(slot) == MarkupTag.text())
        expect(MarkupTapeSlot.low(slot) == 123)
        expect(MarkupTapeSlot.rangeLength(slot) == 45)
        expect(MarkupTapeSlot.inScratch(slot))

        var out = Span<u8>(stack: 16)
        let dst: u64 = out.rawPtr
        var pos: u64 = 0
        let amp: Str = "amp"
        let hexRef: Str = "#x41"
        var ok: bool = true
        do {
            unsafe { try MarkupCodec.expandEntity(amp as u64, start: 0, end: 3, dst: dst, &pos, cap: 16, strict: true) }
            unsafe { try MarkupCodec.expandEntity(hexRef as u64, start: 0, end: 4, dst: dst, &pos, cap: 16, strict: true) }
        } catch _ {
            ok = false
        }
        expect(ok && pos == 2 && out[0] == '&' && out[1] == 'A')
    }
}
