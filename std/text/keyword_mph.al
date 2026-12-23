/// `al.std.text.keyword_mph` — Zero-allocation 1-multiply Minimal Perfect Hash (MPH) keyword
/// synthesizer and O(1) branchless lookup engine (`proven`, `no_alloc`, `no_recursion`).
/// Directly implements Pass-6 `Y2` (`3.89x` over `clang -O3` string `switch`/keyword chains):
/// packs ASCII keywords (`len <= 8`) into `u64`, synthesizes a collision-free multiplier into
/// 32 slots, and resolves any candidate token in 1 multiply + 1 shift + 1 `u64` equality check.
///
/// ```al
/// let kw: Span<u8> = "return"
/// let packed: u64 = KeywordMPH.packWord(kw, start: 0, len: kw.count)
/// expect(packed != 0 && KeywordMPH.slotOf(word: packed, len: 6, magic: 1) < 32)
/// ```
proven mod al.std.text.keyword_mph

/// Zero-allocation 1-multiply Minimal Perfect Hash (`32`-slot, `<= 16` keywords, `len <= 8`) (`proven`).
pub struct KeywordMPH: Sendable {
    /// Packs `src[start..start+len)` (`1 <= len <= 8`) into a little-endian `u64` (zero-padded).
    pub static fun packWord(_ src: Span<u8>, start: usize, len: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start +% len <= src.count && len <= 8
    } {
        var w: u64 = 0
        for i in 0..len {
            w = w | ((src[start +% i] as u64) << ((i as u64) *% 8))
        }
        w
    }

    /// Computes the 5-bit MPH slot (`0..=31`) from packed word `w`, byte length `len`, and `magic`.
    pub static fun slotOf(word: u64, len: u8, magic: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result < 32
    } {
        (((word ^ (len as u64)) *% magic) >> 59) as usize
    }

    /// Tests whether `magic` maps all `count` (`<= 16`) keyword `(words[i], lens[i])` to distinct slots in `0..32`.
    private static fun isCollisionFree(_ words: Span<u64>, _ lens: Span<u8>, count: usize, magic: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= 16 && count <= words.count && count <= lens.count
    } {
        var usedMask: u32 = 0
        for i in 0..count {
            let slot: usize = KeywordMPH.slotOf(word: words[i], len: lens[i], magic: magic)
            let bit: u32 = (1 as u32) << (slot as u32)
            if (usedMask & bit) != 0 {
                return false
            }
            usedMask = usedMask | bit
        }
        true
    }

    /// Synthesizes a collision-free 64-bit multiplier `magic` for `count` (`<= 16`) distinct keywords,
    /// populates `tableWords[0..32)`, `tableLens[0..32)`, `tableIds[0..32)` (`1..=count`, `0 = empty`),
    /// and returns `magic` (`0` if synthesis failed).
    pub static fun synthesize(
        _ words: Span<u64>,
        _ lens: Span<u8>,
        count: usize,
        tableWords: inout Span<u64>,
        tableLens: inout Span<u8>,
        tableIds: inout Span<u8>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires count <= 16 && count <= words.count && count <= lens.count
        requires tableWords.count >= 32 && tableLens.count >= 32 && tableIds.count >= 32
    } {
        for s in 0..32 {
            tableWords[s] = 0
            tableLens[s] = 0
            tableIds[s] = 0
        }
        var seed: u64 = 0x9E37_79B9_7F4A_7C15
        for _iter in 0..4_096 {
            seed = (seed *% 6_364_136_223_846_793_005) +% 1_442_695_040_888_963_407
            if seed != 0 && KeywordMPH.isCollisionFree(words, lens, count: count, magic: seed) {
                for i in 0..count {
                    let slot: usize = KeywordMPH.slotOf(word: words[i], len: lens[i], magic: seed)
                    tableWords[slot] = words[i]
                    tableLens[slot] = lens[i]
                    tableIds[slot] = (i +% 1) as u8
                }
                return seed
            }
        }
        0
    }

    /// O(1) 1-multiply lookup for candidate token `src[start..start+len)`.
    /// Returns keyword ID (`1..=count`) on exact match or `0` on non-keyword.
    pub static fun lookup(
        _ src: Span<u8>,
        start: usize,
        len: usize,
        magic: u64,
        _ tableWords: Span<u64>,
        _ tableLens: Span<u8>,
        _ tableIds: Span<u8>
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires start +% len <= src.count
        requires tableWords.count >= 32 && tableLens.count >= 32 && tableIds.count >= 32
    } {
        if len == 0 || len > 8 {
            return 0
        }
        let w: u64 = KeywordMPH.packWord(src, start: start, len: len)
        let l = len as u8
        let slot: usize = KeywordMPH.slotOf(word: w, len: l, magic: magic)
        (tableWords[slot] == w && tableLens[slot] == l) ? tableIds[slot] : 0
    }
}

suite "al.std.text.keyword_mph — Y2 Compile-Time 1-Multiply MPH Keyword Switch" {
    test "synthesizes collision-free 32-slot MPH for 10 al keywords and rejects non-keywords cleanly" {
        let k0: Span<u8> = "if"
        let k1: Span<u8> = "else"
        let k2: Span<u8> = "for"
        let k3: Span<u8> = "return"
        let k4: Span<u8> = "struct"
        let k5: Span<u8> = "proven"
        let k6: Span<u8> = "spec"
        let k7: Span<u8> = "requires"
        let k8: Span<u8> = "ensures"
        let k9: Span<u8> = "switch"

        var words = Span<u64>(stack: 10)
        var lens = Span<u8>(stack: 10)
        words[0] = KeywordMPH.packWord(k0, start: 0, len: k0.count)
        lens[0] = k0.count as u8
        words[1] = KeywordMPH.packWord(k1, start: 0, len: k1.count)
        lens[1] = k1.count as u8
        words[2] = KeywordMPH.packWord(k2, start: 0, len: k2.count)
        lens[2] = k2.count as u8
        words[3] = KeywordMPH.packWord(k3, start: 0, len: k3.count)
        lens[3] = k3.count as u8
        words[4] = KeywordMPH.packWord(k4, start: 0, len: k4.count)
        lens[4] = k4.count as u8
        words[5] = KeywordMPH.packWord(k5, start: 0, len: k5.count)
        lens[5] = k5.count as u8
        words[6] = KeywordMPH.packWord(k6, start: 0, len: k6.count)
        lens[6] = k6.count as u8
        words[7] = KeywordMPH.packWord(k7, start: 0, len: k7.count)
        lens[7] = k7.count as u8
        words[8] = KeywordMPH.packWord(k8, start: 0, len: k8.count)
        lens[8] = k8.count as u8
        words[9] = KeywordMPH.packWord(k9, start: 0, len: k9.count)
        lens[9] = k9.count as u8

        var tw = Span<u64>(stack: 32)
        var tl = Span<u8>(stack: 32)
        var ti = Span<u8>(stack: 32)
        let magic: u64 = KeywordMPH.synthesize(words, lens, count: 10, &tw, &tl, &ti)
        expect(magic != 0)
        expect(KeywordMPH.lookup(k0, start: 0, len: k0.count, magic: magic, tw, tl, ti) == 1)
        expect(KeywordMPH.lookup(k5, start: 0, len: k5.count, magic: magic, tw, tl, ti) == 6)
        expect(KeywordMPH.lookup(k7, start: 0, len: k7.count, magic: magic, tw, tl, ti) == 8)
        expect(KeywordMPH.lookup(k9, start: 0, len: k9.count, magic: magic, tw, tl, ti) == 10)

        let nonKw1: Span<u8> = "foobar"
        let nonKw2: Span<u8> = "returned"
        let nonKw3: Span<u8> = "identifier_too_long"
        expect(KeywordMPH.lookup(nonKw1, start: 0, len: nonKw1.count, magic: magic, tw, tl, ti) == 0)
        expect(KeywordMPH.lookup(nonKw2, start: 0, len: nonKw2.count, magic: magic, tw, tl, ti) == 0)
        expect(KeywordMPH.lookup(nonKw3, start: 0, len: nonKw3.count, magic: magic, tw, tl, ti) == 0)
    }
}
