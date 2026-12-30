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

use al.std.text.string
use al.std.text.text_stream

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
        while i < src.count limit 65_536 {
            let b: u8 = src[i]
            i +%= 1
            if b >= 0x40 && b <= 0x7E { return i }
            if b < 0x20 || b > 0x7E { return i }
        }
        src.count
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

    private static fun isE2BidiPair(b1: u8, b2: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if b1 == 0x80 { return b2 == 0x8E || b2 == 0x8F || (b2 >= 0xAA && b2 <= 0xAE) }
        b1 == 0x81 && b2 >= 0xA6 && b2 <= 0xA9
    }

    /// Returns length (`2` or `3`) of a Unicode BiDi control sequence at `src[i..]`, or `0` if none:
    /// covers `U+061C` (`ALM`: `D8 9C`), `U+200E`/`U+200F` (`LRM`/`RLM`: `E2 80 8E..8F`),
    /// `U+202A..U+202E` (`LRE`/`RLE`/`PDF`/`LRO`/`RLO`), and `U+2066..U+2069` (`LRI`/`RLI`/`FSI`/`PDI`).
    private static fun bidiSeqLen(_ src: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if i +% 1 < src.count && src[i] == 0xD8 && src[i +% 1] == 0x9C { return 2 }
        (i +% 2 < src.count && src[i] == 0xE2 && TerminalSanitizer.isE2BidiPair(b1: src[i +% 1], b2: src[i +% 2])) ? 3 : 0
    }

    private static fun isAllowedC0(_ b: u8, allowNewlineTab: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        allowNewlineTab && (b == 0x09 || b == 0x0A)
    }

    private static fun skipRawC1(_ src: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion; requires i < src.count } {
        let c1: u8 = src[i]
        if c1 == 0x9B { return TerminalSanitizer.skipCsiBody(src, from: i +% 1) }
        if c1 == 0x9D || c1 == 0x90 || c1 == 0x9E || c1 == 0x9F || c1 == 0x98 {
            return TerminalSanitizer.skipOscBody(src, from: i +% 1)
        }
        i +% 1
    }

    private static fun skipUtf8C1(_ src: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion; requires i +% 1 < src.count } {
        let c1: u8 = src[i +% 1]
        if c1 == 0x9B { return TerminalSanitizer.skipCsiBody(src, from: i +% 2) }
        if c1 == 0x9D || c1 == 0x90 || c1 == 0x9E || c1 == 0x9F || c1 == 0x98 {
            return TerminalSanitizer.skipOscBody(src, from: i +% 2)
        }
        i +% 2
    }

    private static fun isUtf8Cont(_ src: Span<u8>, at i: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        i < src.count && (src[i] & 0xC0) == 0x80
    }

    /// Returns UTF-8 sequence length (`2..4`) when `src[i..]` starts a valid multi-byte UTF-8 scalar, else `0`.
    private static fun validUtf8MultiLen(_ src: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if i >= src.count { return 0 }
        let b0: u8 = src[i]
        let need: usize = (b0 >= 0xC2 && b0 <= 0xDF) ? 2 : ((b0 >= 0xE0 && b0 <= 0xEF) ? 3 : ((b0 >= 0xF0 && b0 <= 0xF4) ? 4 : 0))
        if need == 0 || i +% need > src.count { return 0 }
        for k in 1..need {
            if !TerminalSanitizer.isUtf8Cont(src, at: i +% k) { return 0 }
        }
        need
    }

    @inline(always)
    private static fun unsafeAsciiMask16(_ v: Simd16<u8>, _ vLo: Simd16<u8>, _ vSpan: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { v.sub(vLo).min(vSpan).eqMask(vSpan) }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B scan for the first non-printable-ASCII byte
    /// (`< 0x20` incl. ESC/C0, `0x7F` DEL, or `>= 0x80` C1/UTF-8/BiDi).
    private @target(simd) static fun findUnsafeAscii64(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        var i: usize = start
        let count: usize = src.count
        let vLo = Simd16<u8>.splat(0x20)
        let vSpan = Simd16<u8>.splat(95)
        while count -% i >= 64 invariant i >= start && i <= count limit count -% i {
            let m0 = TerminalSanitizer.unsafeAsciiMask16(Simd16<u8>.load(src, at: i), vLo, vSpan)
            let m1 = TerminalSanitizer.unsafeAsciiMask16(Simd16<u8>.load(src, at: i +% 16), vLo, vSpan)
            let m2 = TerminalSanitizer.unsafeAsciiMask16(Simd16<u8>.load(src, at: i +% 32), vLo, vSpan)
            let m3 = TerminalSanitizer.unsafeAsciiMask16(Simd16<u8>.load(src, at: i +% 48), vLo, vSpan)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let hit: usize = i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit <= count ? hit : count
            }
            i +%= 64
        }
        while count -% i >= 16 invariant i >= start && i <= count limit count -% i {
            let mask: u32 = TerminalSanitizer.unsafeAsciiMask16(Simd16<u8>.load(src, at: i), vLo, vSpan).movemask()
            if mask != 0 {
                let hit: usize = i +% (Bits.trailingZeros32(mask) as usize)
                return hit <= count ? hit : count
            }
            i +%= 16
        }
        while i < count invariant i >= start && i <= count limit 16 {
            let b: u8 = src[i]
            if b < 0x20 || b >= 0x7F { return i }
            i +%= 1
        }
        count
    }

    private @target(scalar) static fun findUnsafeAscii64(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        var i: usize = start
        while i < src.count invariant i >= start && i <= src.count limit src.count -% i {
            let b: u8 = src[i]
            if b < 0x20 || b >= 0x7F { return i }
            i +%= 1
        }
        src.count
    }

    /// Single-proxy `@target(simd)` 64B/16B `Simd16<u8>` bulk copy of safe printable ASCII (`0x20..0x7E`) into `out[wp..)`.
    private @target(simd) static fun copySafeAscii64(out: inout Span<u8>, at wp: usize, _ src: Span<u8>, from i0: usize, count n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i0 <= src.count && n <= src.count -% i0 && wp <= out.count
        ensures result <= n && wp +% result <= out.count
    } {
        let cap: usize = out.count -% wp
        let maxN: usize = n < cap ? n : cap
        var k: usize = 0
        while maxN -% k >= 64 invariant k <= maxN limit maxN -% k {
            Simd16<u8>.load(src, at: i0 +% k).store(&out, at: wp +% k)
            Simd16<u8>.load(src, at: i0 +% k +% 16).store(&out, at: wp +% k +% 16)
            Simd16<u8>.load(src, at: i0 +% k +% 32).store(&out, at: wp +% k +% 32)
            Simd16<u8>.load(src, at: i0 +% k +% 48).store(&out, at: wp +% k +% 48)
            k +%= 64
        }
        while maxN -% k >= 16 invariant k <= maxN limit maxN -% k {
            Simd16<u8>.load(src, at: i0 +% k).store(&out, at: wp +% k)
            k +%= 16
        }
        while k < maxN invariant k <= maxN limit 16 {
            out[wp +% k] = src[i0 +% k]
            k +%= 1
        }
        maxN
    }

    private @target(scalar) static fun copySafeAscii64(out: inout Span<u8>, at wp: usize, _ src: Span<u8>, from i0: usize, count n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i0 <= src.count && n <= src.count -% i0 && wp <= out.count
        ensures result <= n && wp +% result <= out.count
    } {
        let cap: usize = out.count -% wp
        let maxN: usize = n < cap ? n : cap
        for k in 0..maxN { out[wp +% k] = src[i0 +% k] }
        maxN
    }

    private static fun emitBytes(out: inout Span<u8>, wp: usize, _ src: Span<u8>, from i: usize, count n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires i <= src.count && n <= src.count - i } {
        var cur: usize = wp
        for k in 0..n {
            if cur < out.count { out[cur] = src[i +% k]
                cur +%= 1 }
        }
        cur
    }

    private static fun skipControlOrBidi(_ src: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion; requires i < src.count } {
        let b: u8 = src[i]
        if b == 0x1B { return TerminalSanitizer.skipEscSeq(src, at: i) }
        if TerminalSanitizer.isUtf8C1(src, at: i) { return TerminalSanitizer.skipUtf8C1(src, at: i) }
        let bidiN: usize = TerminalSanitizer.bidiSeqLen(src, at: i)
        if bidiN > 0 { return i +% bidiN }
        (b >= 0x80 && b <= 0x9F) ? TerminalSanitizer.skipRawC1(src, at: i) : i
    }

    /// Copies `src` into `out[pos..)` stripping all ANSI/VT escapes, C0/C1 controls (both UTF-8 & raw 8-bit `0x80..0x9F`),
    /// DEL, and Unicode BiDi controls (`ALM`/`LRM`/`RLM`/overrides/isolates) using 64B SIMD safe-ASCII bulk copies.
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
            let safeEnd: usize = TerminalSanitizer.findUnsafeAscii64(src, from: i)
            if safeEnd > i {
                wp +%= TerminalSanitizer.copySafeAscii64(&out, at: wp, src, from: i, count: safeEnd -% i)
                i = safeEnd
                if i >= src.count { break }
            }
            let skipped: usize = TerminalSanitizer.skipControlOrBidi(src, at: i)
            if skipped > i { i = skipped
                continue }
            let b: u8 = src[i]
            if b >= 0xC0 {
                let uLen: usize = TerminalSanitizer.validUtf8MultiLen(src, at: i)
                if uLen > 0 { wp = TerminalSanitizer.emitBytes(&out, wp: wp, src, from: i, count: uLen)
                    i +%= uLen }
                else { i +%= 1 }
                continue
            }
            if TerminalSanitizer.isAllowedC0(b, allowNewlineTab: allowNewlineTab) {
                if wp < out.count { out[wp] = b
                    wp +%= 1 }
            }
            i +%= 1
        }
        wp
    }

    /// Streams `src` directly into any `TextOutputStream` (`TextSpanSink`, `OutputRawSpan`, `String`, `File`; zero caller scratch!)
    /// stripping all ANSI/VT escapes, C0/C1 controls (UTF-8 & raw 8-bit), DEL, and Unicode BiDi controls.
    pub static fun writeSafe(to out: inout some TextOutputStream, _ src: Span<u8>, allowNewlineTab: bool = false) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < src.count limit 1_048_576 {
            let safeEnd: usize = TerminalSanitizer.findUnsafeAscii64(src, from: i)
            if safeEnd > i {
                guard out.write(text: src[i..safeEnd]) else { return false }
                i = safeEnd
                if i >= src.count { break }
            }
            let skipped: usize = TerminalSanitizer.skipControlOrBidi(src, at: i)
            if skipped > i { i = skipped
                continue }
            let b: u8 = src[i]
            if b >= 0xC0 {
                let uLen: usize = TerminalSanitizer.validUtf8MultiLen(src, at: i)
                if uLen > 0 {
                    guard out.write(text: src[i..(i +% uLen)]) else { return false }
                    i +%= uLen
                } else { i +%= 1 }
                continue
            }
            if TerminalSanitizer.isAllowedC0(b, allowNewlineTab: allowNewlineTab) {
                guard out.write(text: src[i..(i +% 1)]) else { return false }
            }
            i +%= 1
        }
        true
    }

    /// Buffer-free sanitizer returning an owned 24B SSO `String` with all ANSI/CSI/OSC/C0/C1/DEL/BiDi escapes stripped.
    pub static fun sanitize(_ src: Span<u8>, allowNewlineTab: bool = false) -> String {
        var out = String(capacity: src.count)
        _ = TerminalSanitizer.writeSafe(to: &out, src, allowNewlineTab: allowNewlineTab)
        out
    }

    private static fun isForbiddenSingleByte(_ b: u8, allowNewlineTab: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        b == 0x1B || b == 0x7F || (b >= 0x80 && b <= 0xBF) || (b < 0x20 && !TerminalSanitizer.isAllowedC0(b, allowNewlineTab: allowNewlineTab))
    }

    /// Returns `true` iff `src` contains zero ANSI/VT escapes, disallowed C0/C1 controls (UTF-8 or raw 8-bit),
    /// DEL, or Unicode BiDi controls (`ALM`/`LRM`/`RLM`/overrides/isolates).
    pub static fun isClean(_ src: Span<u8>, allowNewlineTab: bool = false) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < src.count limit 1_048_576 {
            i = TerminalSanitizer.findUnsafeAscii64(src, from: i)
            if i >= src.count { return true }
            let b: u8 = src[i]
            if TerminalSanitizer.isForbiddenSingleByte(b, allowNewlineTab: allowNewlineTab) { return false }
            if TerminalSanitizer.isUtf8C1(src, at: i) || TerminalSanitizer.bidiSeqLen(src, at: i) > 0 { return false }
            if b >= 0xC0 {
                let uLen: usize = TerminalSanitizer.validUtf8MultiLen(src, at: i)
                if uLen == 0 { return false }
                i +%= uLen
                continue
            }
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
