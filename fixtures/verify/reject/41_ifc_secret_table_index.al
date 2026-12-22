/// Negative fixture: indexing a lookup table by a `secret u64` leaks secret via cache-line side channels.
proven mod fixtures.verify.reject.ifc_secret_table_index

pub fun cacheTimingLeak(k: secret u64) -> u8
spec { effects constant_time } {
    let lut: Span<u8> = [10, 20, 30, 40]
    lut[(k & 3) as usize]
}
