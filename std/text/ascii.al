/// ASCII byte classification and case folding shared by every text and wire-format parser (JSON, HTTP, URLs, hex, base64).
proven mod al.std.text.ascii

/// Locale-independent ASCII byte predicates and conversions.
pub struct ASCII: Sendable {
    /// `0`-`9`.
    pub static fun isDigit(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c >= 48 && c <= 57)
    } {
        c >= 48 && c <= 57
    }

    /// `0`-`9`, `a`-`f`, `A`-`F`.
    pub static fun isHexDigit(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
    }

    /// Value 0...15 of a hex digit; 0 for a non-hex byte (check `isHexDigit` first).
    pub static fun hexValue(_ c: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        if c >= 48 && c <= 57 {
            return (c - 48) as u32
        }
        if c >= 65 && c <= 70 {
            return (c - 55) as u32
        }
        if c >= 97 && c <= 102 {
            return (c - 87) as u32
        }
        0
    }

    /// `A`-`Z`.
    pub static fun isUpper(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c >= 65 && c <= 90)
    } {
        c >= 65 && c <= 90
    }

    /// `a`-`z` or `A`-`Z`.
    pub static fun isAlpha(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
    }

    /// ASCII lowercase of one byte (non-letters unchanged).
    pub static fun lower(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (c >= 65 && c <= 90) ? result == c + 32 : result == c
    } {
        if c >= 65 && c <= 90 {
            return c + 32
        }
        c
    }

    /// JSON insignificant whitespace (RFC 8259 §2): space, HT, LF, CR.
    pub static fun isJSONSpace(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        c == 32 || c == 9 || c == 10 || c == 13
    }

    /// HTTP optional whitespace (RFC 9110 §5.6.3): space or HT.
    pub static fun isHTTPSpace(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c == 32 || c == 9)
    } {
        c == 32 || c == 9
    }

    /// Case-insensitive equality of `buf[at..at+len)` with the already-lowercase literal `lowerLiteral`.
    pub static fun equalsIgnoringCase(_ buf: Span<u8>, at position: usize, len count: usize, _ lowerLiteral: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && buf.count <= 1_000_000_000
    } {
        if count != lowerLiteral.count {
            return false
        }
        if position + count > buf.count {
            return false
        }
        for i in 0..count {
            if ASCII.lower(buf[position + i]) != lowerLiteral[i] {
                return false
            }
        }
        true
    }
}

test "ASCII classification, hex values and case-insensitive compare" {
    let hex: Span<u8> = "09afAF"
    var ok: bool = true
    for i in 0..hex.count {
        ok = ok && ASCII.isHexDigit(hex[i])
    }
    ok = ok && !ASCII.isHexDigit(71) && !ASCII.isHexDigit(47) && !ASCII.isHexDigit(58)
    ok = ok && ASCII.hexValue(57) == 9 && ASCII.hexValue(97) == 10 && ASCII.hexValue(70) == 15
    ok = ok && ASCII.lower(65) == 97 && ASCII.lower(91) == 91 && ASCII.lower(64) == 64
    let h: Span<u8> = "Content-LENGTH"
    ok = ok && ASCII.equalsIgnoringCase(h, at: 0, len: h.count, "content-length") && !ASCII.equalsIgnoringCase(h, at: 0, len: 7, "content-length")
    expect(ok)
    expect(ASCII.isJSONSpace(10))
    expect(!ASCII.isJSONSpace(11))
    expect(ASCII.isHTTPSpace(9))
    expect(!ASCII.isHTTPSpace(10))
    expect(ASCII.isDigit(48))
    expect(!ASCII.isDigit(47))
}
