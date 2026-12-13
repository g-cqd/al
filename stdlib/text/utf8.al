/// SIMD-accelerated (`Simd16<u8>`) RFC 3629 UTF-8 validator rejecting overlong encodings, UTF-16 surrogates, and out-of-range codepoints.
mod al.std.text.utf8

/// SIMD-accelerated RFC 3629 UTF-8 validator & ASCII fast-path scanner in pure `al`.
///
/// Uses 128-bit `Simd16<u8>` chunks (`(chunk & 0x80).all_zero()`) to validate 16 ASCII bytes
/// per cycle, falling back to exact RFC 3629 multi-byte rules (rejecting overlong sequences,
/// UTF-16 surrogates `U+D800..U+DFFF`, and codepoints `> U+10FFFF`).
pub struct Utf8 {
    /// Returns `true` when `b` is a valid UTF-8 continuation byte (`10xxxxxx`).
    pub fun is_continuation(_ b: u8) -> bool
    spec {
        ensures result == ((b & 0xC0) == 0x80)
    } {
        (b & 0xC0) == 0x80
    }

    /// Returns `true` when `b` is a 7-bit ASCII byte (`0xxxxxxx`).
    pub fun is_ascii_byte(_ b: u8) -> bool
    spec {
        ensures result == (b < 0x80)
    } {
        b < 0x80
    }

    private fun validate_3byte(_ b0: u8, _ b1: u8, _ b2: u8) -> bool {
        if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) { return false }
        if b0 == 0xE0 && b1 < 0xA0 { return false } // overlong
        if b0 == 0xED && b1 >= 0xA0 { return false } // UTF-16 surrogate U+D800..U+DFFF
        true
    }

    private fun validate_4byte(_ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> bool {
        if !Utf8.is_continuation(b1) || !Utf8.is_continuation(b2) || !Utf8.is_continuation(b3) { return false }
        if b0 == 0xF0 && b1 < 0x90 { return false } // overlong
        if b0 == 0xF4 && b1 >= 0x90 { return false } // > U+10FFFF
        true
    }

    private fun expected_width(_ b0: u8) -> usize {
        if b0 < 0x80 { return 1 }
        if b0 >= 0xC2 && b0 <= 0xDF { return 2 }
        if b0 >= 0xE0 && b0 <= 0xEF { return 3 }
        if b0 >= 0xF0 && b0 <= 0xF4 { return 4 }
        0
    }

    private fun sequence_len(_ bytes: Span<u8>, at i: usize) -> usize {
        let b0: u8 = bytes[i]
        let w: usize = Utf8.expected_width(b0)
        if w == 0 || i + w > bytes.count { return 0 }
        if w == 1 { return 1 }
        if w == 2 { return Utf8.is_continuation(bytes[i + 1]) ? 2 : 0 }
        if w == 3 { return Utf8.validate_3byte(b0, bytes[i + 1], bytes[i + 2]) ? 3 : 0 }
        Utf8.validate_4byte(b0, bytes[i + 1], bytes[i + 2], bytes[i + 3]) ? 4 : 0
    }

    /// Returns the largest byte offset `<= max_bytes` (and `<= bytes.count`) that lies on a
    /// UTF-8 codepoint boundary (`arcleak` `cut-then-decode` safe truncation primitive).
    ///
    /// Never splits a multi-byte sequence: walks back at most 3 continuation bytes (`10xxxxxx`),
    /// then checks whether the leading byte's sequence fits within `max_bytes`.
    pub fun prefix_at_boundary(_ bytes: Span<u8>, max_bytes: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= bytes.count && result <= max_bytes
    } {
        let cap: usize = max_bytes <= bytes.count ? max_bytes : bytes.count
        if cap == 0 || cap == bytes.count { return cap }
        if !Utf8.is_continuation(bytes[cap]) { return cap }
        var pos: usize = cap
        for _ in 0..4 invariant pos <= cap {
            if pos == 0 { return 0 }
            pos = pos - 1
            if !Utf8.is_continuation(bytes[pos]) { return pos }
        }
        0
    }

    /// Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.
    pub fun is_valid(_ bytes: Span<u8>) -> bool {
        let hi_mask: Simd16<u8> = Simd16<u8>.splat(0x80)
        var i: usize = 0
        for i < bytes.count limit bytes.count - i {
            if i + 16 <= bytes.count {
                let chunk: Simd16<u8> = Simd16<u8>.load(bytes, at: i)
                if chunk.and(hi_mask).all_zero() {
                    i += 16
                    continue
                }
            }
            let step: usize = Utf8.sequence_len(bytes, at: i)
            if step == 0 { return false }
            i += step
        }
        true
    }
}

suite "SIMD-Accelerated RFC 3629 UTF-8" {
    test "Valid ASCII (Simd16 fast-path) and multi-byte UTF-8 pass; overlong & surrogates fail" {
        var ascii: Span<u8> = StackBuf.alloc(24)
        for i in 0..24 { ascii[i] = 65 + ((i % 26) as u8) }

        // "é" (C3 A9) + "€" (E2 82 AC) + "😀" (F0 9F 98 80)
        let utf8_ok: Span<u8> = "é€😀"

        // UTF-16 surrogate U+D800 (ED A0 80) -> MUST be rejected!
        let surrogate: Span<u8> = [0xED, 0xA0, 0x80]

        // Overlong 2-byte NUL (C0 80) -> MUST be rejected!
        let overlong: Span<u8> = [0xC0, 0x80]

        let cut_ok: bool = Utf8.prefix_at_boundary(utf8_ok, max_bytes: 1) == 0
            && Utf8.prefix_at_boundary(utf8_ok, max_bytes: 2) == 2
            && Utf8.prefix_at_boundary(utf8_ok, max_bytes: 4) == 2
            && Utf8.prefix_at_boundary(utf8_ok, max_bytes: 5) == 5
            && Utf8.prefix_at_boundary(utf8_ok, max_bytes: 7) == 5
            && Utf8.prefix_at_boundary(utf8_ok, max_bytes: 9) == 9

        Utf8.is_ascii_byte(65) && !Utf8.is_ascii_byte(0xC3)
            && Utf8.is_valid(ascii) && Utf8.is_valid(utf8_ok) && !Utf8.is_valid(surrogate) && !Utf8.is_valid(overlong)
            && cut_ok
    }
}
