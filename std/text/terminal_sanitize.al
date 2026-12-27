/// Zero-allocation, `proven` terminal escape-sequence and BiDi spoofing sanitizer (`al.std.text.terminal_sanitize`).
///
/// Defends CLI tables, charts, and logs against ANSI/VT terminal escape injection (Leadbeater 2023):
/// - Strips complete `CSI` (`ESC [ ...`), `OSC` (`ESC ] ... BEL/ST`, incl. **`OSC 52`** clipboard hijack),
///   `DCS`/`APC`/`PM`/`SOS` sequences, and bare 2-byte `ESC <x>` escapes.
/// - Strips all C0 controls (`0x00..0x1F`, optionally preserving `\t` and `\n`) and `DEL` (`0x7F`).
/// - Strips UTF-8-encoded C1 controls (`U+0080..U+009F` -> `0xC2 0x80..0x9F`, incl. 8-bit `CSI` `U+009B` & `OSC` `U+009D`).
/// - Strips Unicode BiDi override and isolate spoofing codepoints (`U+202A..U+202E`, `U+2066..U+2069`).
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// let raw: Span<u8> = [0x6F, 0x6B, 0x1B, 0x5D, 0x35, 0x32, 0x07, 0x21]
/// let n: usize = TerminalSanitizer.writeSafe(&out, at: 0, raw)
/// expect(n == 3 && out[0] == 'o' && out[1] == 'k' && out[2] == '!')
/// ```
proven mod al.std.text.terminal_sanitize

/// Fail-closed, `no_alloc` sanitizer for untrusted labels written to terminals (`stdout`/`stderr`).
pub struct TerminalSanitizer: Sendable {
    private static fun skipOscBody(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = start
        while i < src.count limit 65_536 {
            let b: u8 = src[i]
            if b == 0x07 { return i +% 1 }
            if b == 0x1B && i +% 1 < src.count && src[i +% 1] == '\\' { return i +% 2 }
            if b == 0xC2 && i +% 1 < src.count && src[i +% 1] == 0x9C { return i +% 2 }
            i +%= 1
        }
        src.count
    }

    private static fun skipCsiBody(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = start
        while i < src.count limit 256 {
            let b: u8 = src[i]
            i +%= 1
            if b >= 0x40 && b <= 0x7E { return i }
            if b < 0x20 || b > 0x7E { return i }
        }
        i
    }

    private static fun skipEscSeq(_ src: Span<u8>, at idx: usize) -> usize
    spec { effects no_alloc, no_recursion; requires idx < src.count } {
        if idx +% 1 >= src.count { return src.count }
        let nx: u8 = src[idx +% 1]
        if nx == '[' { return TerminalSanitizer.skipCsiBody(src, from: idx +% 2) }
        if nx == ']' || nx == 'P' || nx == '_' || nx == '^' || nx == 'X' {
            return TerminalSanitizer.skipOscBody(src, from: idx +% 2)
        }
        idx +% 2
    }

    private static fun isUtf8C1(_ src: Span<u8>, at i: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        i +% 1 < src.count && src[i] == 0xC2 && src[i +% 1] >= 0x80 && src[i +% 1] <= 0x9F
    }

    private static fun isUtf8Bidi(_ src: Span<u8>, at i: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if i +% 2 >= src.count || src[i] != 0xE2 { return false }
        let b1: u8 = src[i +% 1]
        let b2: u8 = src[i +% 2]
        (b1 == 0x80 && b2 >= 0xAA && b2 <= 0xAE) || (b1 == 0x81 && b2 >= 0xA6 && b2 <= 0xA9)
    }

    private static fun isAllowedC0(_ b: u8, allowNewlineTab: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        allowNewlineTab && (b == 0x09 || b == 0x0A)
    }

    private static fun skipUtf8C1(_ src: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion; requires i +% 1 < src.count } {
        let c1: u8 = src[i +% 1]
        if c1 == 0x9B { return TerminalSanitizer.skipCsiBody(src, from: i +% 2) }
        if c1 == 0x9D || c1 == 0x90 || c1 == 0x9E || c1 == 0x9F {
            return TerminalSanitizer.skipOscBody(src, from: i +% 2)
        }
        i +% 2
    }

    /// Copies `src` into `out[pos..)` stripping all ANSI/VT escapes, C0/C1 controls, DEL, and BiDi overrides.
    /// Returns the new write cursor in `out` (clamped safely to `out.count`).
    pub static fun writeSafe(
        out: inout Span<u8>,
        at pos: usize,
        _ src: Span<u8>,
        allowNewlineTab: bool = false
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var wp: usize = pos < out.count ? pos : out.count
        var i: usize = 0
        while i < src.count limit 1_048_576 {
            let b: u8 = src[i]
            if b == 0x1B { i = TerminalSanitizer.skipEscSeq(src, at: i)
                continue }
            if TerminalSanitizer.isUtf8C1(src, at: i) { i = TerminalSanitizer.skipUtf8C1(src, at: i)
                continue }
            if TerminalSanitizer.isUtf8Bidi(src, at: i) { i +%= 3
                continue }
            if (b < 0x20 && !TerminalSanitizer.isAllowedC0(b, allowNewlineTab: allowNewlineTab)) || b == 0x7F {
                i +%= 1
                continue
            }
            if wp < out.count { out[wp] = b
                wp +%= 1 }
            i +%= 1
        }
        wp
    }

    /// Returns `true` iff `src` contains zero ANSI/VT escapes, disallowed C0/C1 controls, DEL, or BiDi overrides.
    pub static fun isClean(_ src: Span<u8>, allowNewlineTab: bool = false) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < src.count limit 1_048_576 {
            let b: u8 = src[i]
            if b == 0x1B || b == 0x7F { return false }
            if b < 0x20 && !TerminalSanitizer.isAllowedC0(b, allowNewlineTab: allowNewlineTab) { return false }
            if TerminalSanitizer.isUtf8C1(src, at: i) || TerminalSanitizer.isUtf8Bidi(src, at: i) { return false }
            i +%= 1
        }
        true
    }
}

suite "al.std.text.terminal_sanitize — ANSI / OSC 52 / C1 / BiDi Defense" {
    test "strips CSI, OSC 52 clipboard hijack, UTF-8 C1, C0/DEL, and RLO BiDi overrides" {
        var out = Span<u8>(stack: 128)
        // Build "safe" + ESC "]52;c;cHduZWQ=" BEL "_ok"
        var osc52 = Span<u8>(stack: 24)
        let p0: Span<u8> = b"safe"
        let p1: Span<u8> = b"]52;c;cHduZWQ="
        let p2: Span<u8> = b"_ok"
        for k in 0..4 { osc52[k] = p0[k] }
        osc52[4] = 0x1B
        for k in 0..14 { osc52[5 +% k] = p1[k] }
        osc52[19] = 0x07
        for k in 0..3 { osc52[20 +% k] = p2[k] }
        let n1: usize = TerminalSanitizer.writeSafe(&out, at: 0, osc52[0..23])
        expect(n1 == 7 && out[0] == 's' && out[3] == 'e' && out[4] == '_' && out[6] == 'k')
        expect(TerminalSanitizer.isClean(out[0..n1]))

        // Build "hi" + ESC "[31m" + "red" + ESC "[2J" + "!"
        let csi: Span<u8> = [0x68, 0x69, 0x1B, 0x5B, 0x33, 0x31, 0x6D, 0x72, 0x65, 0x64, 0x1B, 0x5B, 0x32, 0x4A, 0x21]
        let n2: usize = TerminalSanitizer.writeSafe(&out, at: 0, csi)
        expect(n2 == 6 && out[0] == 'h' && out[2] == 'r' && out[5] == '!')

        // UTF-8 C1 CSI (U+009B = 0xC2 0x9B) and BiDi RLO (U+202E = 0xE2 0x80 0xAE)
        let hostile: Span<u8> = [0x41, 0xC2, 0x9B, 0x32, 0x4A, 0xE2, 0x80, 0xAE, 0x00, 0x7F, 0x42]
        let n3: usize = TerminalSanitizer.writeSafe(&out, at: 0, hostile)
        expect(n3 == 2 && out[0] == 'A' && out[1] == 'B')
        expect(!TerminalSanitizer.isClean(hostile))
        expect(TerminalSanitizer.isClean(out[0..n3]))
    }
}
