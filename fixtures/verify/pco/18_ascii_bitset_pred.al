/// W18 Phase-2 Red-TDD (Theorem T3 — Information-Theoretic 128-Bit ASCII Bitset Synthesis, `2.02x`):
/// Pure ASCII membership predicate spanning `< 64` and `>= 64` SHOULD lower to a 2-word
/// `(maskLo, maskHi)` bitset (`<= 3` `icmp` instructions instead of 8 chained comparisons).
proven mod fixtures.verify.pco.w18_ascii_bitset_pred

/// Tests whether `b` is a JSON whitespace or structural delimiter (spans `0x09..0x7D`).
pub fun pcoIsJsonDelim(_ b: u8) -> bool
spec { effects no_alloc, no_recursion } {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
        || b == '{' || b == '}' || b == '[' || b == ']'
        || b == ':' || b == ',' || b == '"'
}

suite "W18 Phase-2 Red-TDD — 128-Bit ASCII Bitset Predicate" {
    test "pcoIsJsonDelim classifies JSON whitespace, punctuation & non-delimiters accurately" {
        expect(pcoIsJsonDelim(' ') && pcoIsJsonDelim('\n') && pcoIsJsonDelim('{') && pcoIsJsonDelim(']'))
        expect(!pcoIsJsonDelim('A') && !pcoIsJsonDelim('0') && !pcoIsJsonDelim(200))
    }
}
