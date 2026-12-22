/// W2 Red-TDD (Study 29 PCO-3+4): `Span<T>` `readonly`/`nocapture`/`noalias` + `effects` `willreturn`/`memory(...)`.
proven mod fixtures.verify.pco.w2_span_effects_attrs

/// Pure `no_alloc, no_recursion` read-only `Span<u8>` checksum (`memory(argmem: read)` + `willreturn`).
pub fun pcoReadOnlySum(_ buf: Span<u8>, len: usize) -> u64
spec {
    effects no_alloc, no_recursion
    requires len <= buf.count && len <= 65_536
} {
    var acc: u64 = 0
    for i in 0..len {
        acc +%= buf[i] as u64
    }
    acc
}

/// Pure `no_alloc, no_recursion` scalar arithmetic kernel (`memory(none)` + `willreturn` + `nosync`).
pub fun pcoPureScalar(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 1_000_000
    ensures result <= 2_000_007
} {
    (x *% 2) +% 7
}

suite "W2 Red-TDD — Span & Effect Attribute Synthesis" {
    test "pure Span reader and scalar kernel match exact values" {
        let data: Span<u8> = [10, 20, 30, 40]
        expect(pcoReadOnlySum(data, len: data.count) == 100)
        expect(pcoPureScalar(50) == 107)
    }
}
