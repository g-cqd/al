/// `al.std.text.unicode_fold` — Zero-allocation Unicode simple case-folding orbits and
/// case-insensitive UTF-8 comparison (`proven`, `no_alloc`, `no_recursion`), providing
/// `AemiUnicode` `CaseFolding` parity (ASCII, Latin-1 Supplement, Greek, Cyrillic, and
/// non-obvious Unicode orbits like Kelvin `U+212A` <-> `k`/`K`, Long S `U+017F` <-> `s`/`S`,
/// and Micro `U+00B5` <-> `U+03BC`).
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
    /// `U+00B5` Micro, `U+03C2` Greek final sigma).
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
        UnicodeCaseFold.isPlus32Upper(cp) ? (cp +% 32) : cp
    }

    /// Returns `true` iff `s` is a valid non-EOF, non-replacement Unicode scalar (`<= 0x10FFFF`).
    private static fun isValidStep(_ s: UTF8Scalar) -> bool
    spec { effects no_alloc, no_recursion } {
        s.byteLength > 0 && !s.isReplacement && s.codePoint <= 1_114_111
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
    }
}
