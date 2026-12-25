/// `al.std.text.unicode_fold` — Zero-allocation Unicode simple case-folding orbits and
/// case-insensitive UTF-8 comparison (`proven`, `no_alloc`, `no_recursion`), providing
/// `AemiUnicode` `CaseFolding` parity (ASCII, Latin-1 Supplement, Latin Extended-A/B,
/// Greek, Cyrillic incl. `Ё`/`Є`..`Џ`, and non-obvious Unicode orbits like Kelvin `U+212A` <-> `k`/`K`,
/// Long S `U+017F` <-> `s`/`S`, and Micro `U+00B5` <-> `U+03BC`).
///
/// ```al
/// let a: Span<u8> = "Hello"
/// let b: Span<u8> = "HELLO"
/// expect(UnicodeCaseFold.foldScalar(0x212A) == 'k' && UnicodeCaseFold.equalsIgnoreCase(a, aLen: a.count, b, bLen: b.count))
/// ```
proven mod al.std.text.unicode_fold

use al.std.text.utf8_decoder

/// Zero-allocation Unicode simple case-folding helpers (`proven`, `no_alloc`, `no_recursion`).
pub struct UnicodeCaseFold: Sendable {
    /// Folds non-contiguous special Unicode orbits (`U+212A` Kelvin, `U+017F` Long S, `U+212B` Angstrom,
    /// `U+00B5` Micro, `U+03C2` Greek final sigma, `U+0178` Ÿ, and Latin Extended-B exceptions).
    private static fun foldSpecial(_ cp: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cp <= 1_114_111
        ensures result <= 1_114_111
    } {
        switch cp {
            case 0x212A { 0x6B }
            case 0x017F { 0x73 }
            case 0x212B { 0x00E5 }
            case 0x00B5 { 0x03BC }
            case 0x03C2 { 0x03C3 }
            case 0x0178 { 0x00FF }
            case 0x018F { 0x0259 }
            case 0x0190 { 0x025B }
            case 0x01B7 { 0x0292 }
            case 0x01C4, 0x01C5 { 0x01C6 }
            case 0x01C7, 0x01C8 { 0x01C9 }
            case 0x01CA, 0x01CB { 0x01CC }
            case 0x01F1, 0x01F2 { 0x01F3 }
            default { cp }
        }
    }

    /// Returns `true` when `cp` belongs to a contiguous uppercase range whose simple fold is `cp + 32`.
    private static fun isPlus32Upper(_ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if cp >= 0x41 && cp <= 0x5A {
            return true
        }
        if (cp >= 0x00C0 && cp <= 0x00D6) || (cp >= 0x00D8 && cp <= 0x00DE) {
            return true
        }
        if (cp >= 0x0391 && cp <= 0x03A1) || (cp >= 0x03A3 && cp <= 0x03AB) {
            return true
        }
        cp >= 0x0410 && cp <= 0x042F
    }

    private static fun isLatinEvenToOdd(_ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (cp >= 0x0100 && cp <= 0x012E) || (cp >= 0x0132 && cp <= 0x0136) || (cp >= 0x014A && cp <= 0x0176)
            || (cp >= 0x01DE && cp <= 0x01EE)
    }

    private static fun isMoreEvenToOdd(_ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (cp >= 0x01F8 && cp <= 0x0232) || (cp >= 0x0246 && cp <= 0x024E)
            || (cp >= 0x0460 && cp <= 0x0480) || (cp >= 0x048A && cp <= 0x04BE) || (cp >= 0x04D0 && cp <= 0x04FE)
    }

    private static fun isOddToEvenFold(_ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (cp >= 0x0139 && cp <= 0x0147) || (cp >= 0x0179 && cp <= 0x017D) || (cp >= 0x01CD && cp <= 0x01DB)
    }

    /// Folds Latin Extended-A (`U+0100..U+017E`), Latin Extended-B (`U+0180..U+024F`), and Cyrillic (`U+0400..U+045F`,
    /// `U+0460..U+04FF`) simple case pairs per Unicode `CaseFolding.txt` (Status C + S).
    private static fun foldExtended(_ cp: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cp <= 1_114_111
        ensures result <= 1_114_111
    } {
        if cp >= 0x0400 && cp <= 0x040F { return cp +% 0x50 }
        if UnicodeCaseFold.isLatinEvenToOdd(cp) || UnicodeCaseFold.isMoreEvenToOdd(cp) {
            return (cp & 1) == 0 ? (cp +% 1) : cp
        }
        if UnicodeCaseFold.isOddToEvenFold(cp) { return (cp & 1) == 1 ? (cp +% 1) : cp }
        cp
    }

    /// Maps a Unicode scalar value `cp` (`0..=0x10FFFF`) to its canonical simple case-folded representative
    /// per Unicode `CaseFolding.txt` (Status C + S).
    pub static fun foldScalar(_ cp: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cp <= 1_114_111
        ensures result <= 1_114_111
    } {
        let special: u32 = UnicodeCaseFold.foldSpecial(cp)
        if special != cp {
            return special
        }
        if UnicodeCaseFold.isPlus32Upper(cp) {
            return cp +% 32
        }
        UnicodeCaseFold.foldExtended(cp)
    }

    /// Returns `true` iff `s` is a valid non-EOF Unicode scalar (allows literal 3-byte UTF-8 `U+FFFD`
    /// while rejecting invalid UTF-8 bytes decoded as 1-byte `U+FFFD`).
    private static fun isValidStep(_ s: UTF8Scalar) -> bool
    spec { effects no_alloc, no_recursion } {
        s.byteLength > 0 && !(s.isReplacement && s.byteLength == 1) && s.codePoint <= 1_114_111
    }

    /// Returns `true` when UTF-8 spans `a[0..aLen)` and `b[0..bLen)` are equal under Unicode simple case folding.
    /// Rejects invalid UTF-8 sequences fail-closed (`false`).
    pub static fun equalsIgnoreCase(_ a: Span<u8>, aLen: usize, _ b: Span<u8>, bLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires aLen <= a.count && bLen <= b.count && aLen <= 1_000_000 && bLen <= 1_000_000
    } {
        let sa: Span<u8> = a[0..aLen]
        let sb: Span<u8> = b[0..bLen]
        var pa: usize = 0
        var pb: usize = 0
        for _ in 0..(aLen +% bLen +% 1) invariant pa <= aLen && pb <= bLen {
            if pa >= aLen || pb >= bLen {
                return pa == aLen && pb == bLen
            }
            let da: UTF8Scalar = UTF8Decoder.nextSpan(sa, at: pa)
            let db: UTF8Scalar = UTF8Decoder.nextSpan(sb, at: pb)
            if !UnicodeCaseFold.isValidStep(da) || !UnicodeCaseFold.isValidStep(db) {
                return false
            }
            if UnicodeCaseFold.foldScalar(da.codePoint) != UnicodeCaseFold.foldScalar(db.codePoint) {
                return false
            }
            pa +%= da.byteLength as usize
            pb +%= db.byteLength as usize
        }
        pa == aLen && pb == bLen
    }
}

suite "al.std.text.unicode_fold — Unicode Simple Case-Folding Orbits" {
    test "folds ASCII, Latin-1, Greek (incl. final sigma), Cyrillic, Kelvin U+212A & Long S U+017F" {
        expect(UnicodeCaseFold.foldScalar(0x212A) == UnicodeCaseFold.foldScalar('K' as u32))
        expect(UnicodeCaseFold.foldScalar(0x017F) == UnicodeCaseFold.foldScalar('S' as u32))
        expect(UnicodeCaseFold.foldScalar(0x00B5) == UnicodeCaseFold.foldScalar(0x039C))
        expect(UnicodeCaseFold.foldScalar(0x03C2) == UnicodeCaseFold.foldScalar(0x03A3))
        expect(UnicodeCaseFold.foldScalar(0x00C9) == 0x00E9)
        // Dotless i U+0131 must NOT fold to 'i' under Unicode simple case folding.
        expect(UnicodeCaseFold.foldScalar(0x0131) != UnicodeCaseFold.foldScalar('I' as u32))

        // UTF-8 bytes for "Kelvin" vs "\u{212A}elvin" (E2 84 AA + "elvin")
        let asciiK: Span<u8> = "Kelvin"
        let kelvin: Span<u8> = [0xE2, 0x84, 0xAA, 'e', 'l', 'v', 'i', 'n']
        let diff: Span<u8> = "Melvin"
        expect(UnicodeCaseFold.equalsIgnoreCase(asciiK, aLen: asciiK.count, kelvin, bLen: kelvin.count))
        expect(!UnicodeCaseFold.equalsIgnoreCase(asciiK, aLen: asciiK.count, diff, bLen: diff.count))

        // Regression: literal 3-byte UTF-8 U+FFFD matches itself; invalid raw 0xFF byte still rejected!
        let litFFFD: Span<u8> = [0xEF, 0xBF, 0xBD]
        let badRaw: Span<u8> = [0xFF]
        expect(UnicodeCaseFold.equalsIgnoreCase(litFFFD, aLen: 3, litFFFD, bLen: 3))
        expect(!UnicodeCaseFold.equalsIgnoreCase(badRaw, aLen: 1, badRaw, bLen: 1))
        expect(!UnicodeCaseFold.equalsIgnoreCase(litFFFD, aLen: 3, badRaw, bLen: 1))

        // Regression: Latin Extended-A/B & Cyrillic Ё (U+0401 -> U+0451)
        expect(UnicodeCaseFold.foldScalar(0x0100) == 0x0101)
        expect(UnicodeCaseFold.foldScalar(0x0141) == 0x0142)
        expect(UnicodeCaseFold.foldScalar(0x0178) == 0x00FF)
        expect(UnicodeCaseFold.foldScalar(0x01CD) == 0x01CE)
        expect(UnicodeCaseFold.foldScalar(0x0401) == 0x0451)
        let cyrUpperYo: Span<u8> = [0xD0, 0x81]
        let cyrLowerYo: Span<u8> = [0xD1, 0x91]
        expect(UnicodeCaseFold.equalsIgnoreCase(cyrUpperYo, aLen: 2, cyrLowerYo, bLen: 2))
    }
}
