/// ASCII byte classification and case folding shared by every text and wire-format parser (JSON, HTTP, URLs, hex, base64).
///
/// ```al
/// expect(ASCII.isDigit('7') && ASCII.hexValue('f') == 15 && ASCII.lower('A') == 'a')
/// ```
proven mod al.std.text.ascii

/// Locale-independent ASCII byte predicates and conversions.
pub struct ASCII: Sendable {
    /// `'0'`-`'9'`.
    pub static fun isDigit(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c >= 48 && c <= 57)
    } {
        c >= '0' && c <= '9'
    }

    /// `'0'`-`'9'`, `'a'`-`'f'`, `'A'`-`'F'`.
    pub static fun isHexDigit(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f')
    }

    /// Value 0...15 of a hex digit; 0 for a non-hex byte (check `isHexDigit` first).
    pub static fun hexValue(_ c: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        if c >= '0' && c <= '9' {
            return (c - '0') as u32
        }
        if c >= 'A' && c <= 'F' {
            return ((c - 'A') as u32) + 10
        }
        if c >= 'a' && c <= 'f' {
            return ((c - 'a') as u32) + 10
        }
        0
    }

    /// `'A'`-`'Z'`.
    pub static fun isUpper(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c >= 65 && c <= 90)
    } {
        c >= 'A' && c <= 'Z'
    }

    /// `'a'`-`'z'` or `'A'`-`'Z'`.
    pub static fun isAlpha(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
    }

    /// ASCII lowercase of one byte (non-letters unchanged).
    pub static fun lower(_ c: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures (c >= 65 && c <= 90) ? result == c + 32 : result == c
    } {
        if c >= 'A' && c <= 'Z' {
            return c + 32
        }
        c
    }

    /// JSON insignificant whitespace (RFC 8259 §2): space, HT, LF, CR.
    pub static fun isJSONSpace(_ c: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        c == ' ' || c == '\t' || c == '\n' || c == '\r'
    }

    /// HTTP optional whitespace (RFC 9110 §5.6.3): space or HT.
    pub static fun isHTTPSpace(_ c: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (c == 32 || c == 9)
    } {
        c == ' ' || c == '\t'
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
    var ok = true
    for i in 0..hex.count {
        ok = ok && ASCII.isHexDigit(hex[i])
    }
    ok = ok && !ASCII.isHexDigit('G') && !ASCII.isHexDigit('/') && !ASCII.isHexDigit(':')
    ok = ok && ASCII.hexValue('9') == 9 && ASCII.hexValue('a') == 10 && ASCII.hexValue('F') == 15
    ok = ok && ASCII.lower('A') == 'a' && ASCII.lower('[') == '[' && ASCII.lower('@') == '@'
    let h: Span<u8> = "Content-LENGTH"
    ok = ok && ASCII.equalsIgnoringCase(h, at: 0, len: h.count, "content-length") && !ASCII.equalsIgnoringCase(h, at: 0, len: 7, "content-length")
    expect(ok)
    expect(ASCII.isJSONSpace('\n'))
    expect(!ASCII.isJSONSpace(11))
    expect(ASCII.isHTTPSpace('\t'))
    expect(!ASCII.isHTTPSpace('\n'))
    expect(ASCII.isDigit('0'))
    expect(!ASCII.isDigit('/'))
}
