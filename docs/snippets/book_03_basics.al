proven mod docs.snippets.book_03_basics

// al:region http_limits
pub struct HttpLimits {
    /// Maximum header block size in bytes (64 KiB).
    pub static let maxHeaderBytes: usize = 65_536
    /// Default keep-alive timeout in milliseconds.
    pub static let keepAliveMs: u64 = 30_000
}
// al:endregion http_limits

// al:region fnv1a_step
pub fun fnv1aStep(_ hash: u64, byte: u8) -> u64 {
    (hash ^ (byte as u64)) *% 0x0000_0100_0000_01B3
}
// al:endregion fnv1a_step

// al:region sum_bytes
pub fun sumBytes(_ data: Span<u8>) -> u64 {
    var acc: u64 = 0
    for i in 0..data.count {
        acc = acc +% (data[i] as u64)
    }
    acc
}
// al:endregion sum_bytes

// al:region div_rem
pub type PixelCoord = i32

pub struct DivRem {
    pub let quotient: u64
    pub let remainder: u64
}

pub fun divRem(_ a: u64, by b: u64) -> DivRem
spec {
    requires b != 0
} {
    DivRem(quotient: a / b, remainder: a % b)
}
// al:endregion div_rem

test "basics snippets execute accurately" {
    // al:region literals
    let mask: u32 = 0x10_0000
    let flags: u8 = 0b1010_0101
    let mode: u32 = 0o755
    let budget: u64 = 1_000_000
    // al:endregion literals
    // al:region explicit_cast
    let wide: u64 = 1024
    let narrow = wide as u32
    // al:endregion explicit_cast
    expect(HttpLimits.maxHeaderBytes == 65_536)
    expect(mask == 1_048_576 && flags == 165 && mode == 493 && budget == 1_000_000)
    expect(narrow == 1024)
    expect(fnv1aStep(0xCBF2_9CE4_8422_2325, byte: 65) != 0)
    let sample: Span<u8> = b"ABC"
    expect(sumBytes(sample) == 198)
    let dr: DivRem = divRem(17, by: 5)
    expect(dr.quotient == 3 && dr.remainder == 2)
}
