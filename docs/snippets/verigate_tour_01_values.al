/// VeriGate Tour 1: Values, Expressions, Radix Literals, Raw Strings, Checked vs Wrapping Arithmetic & Span<T>.
// al:region tour1_values
proven mod verigate.tour.values

/// Computes a checked total frame allocation size from header and chunk count.
pub fun computeFrameBytes(_ chunks: u32) -> u32
spec {
    requires chunks <= 1024
    ensures  result <= 16_384
} {
    let headerBytes: u32 = 16
    var count: u32 = chunks
    count += 0
    headerBytes * count
}

/// Explicit wrapping FNV-1a mix (`+%` / `*%`) for streaming packet digests.
pub fun digestBytes(_ data: Span<u8>) -> u64 {
    var h: u64 = 0xCBF2_9CE4_8422_2325
    for i in 0..data.count {
        h = (h ^ (data[i] as u64)) *% 0x0000_0100_0000_01B3
    }
    h
}

test "Tour 1: radix literals, raw strings, checked vs wrapping math & Span<u8>" {
    let mtuMask: u32 = 0x10_0000
    let wireFlags: u8 = 0b1010_0101
    let socketMode: u32 = 0o755
    let rawJson: Span<u8> = #"{"gate":"verigate","ok":true}"#

    expect(mtuMask == 1_048_576 && wireFlags == 165 && socketMode == 493)
    expect(rawJson.count == 29 && rawJson[0] == '{' && rawJson[28] == '}')
    expect(computeFrameBytes(4) == 64)
    expect(digestBytes(b"VG1") != 0)
}
// al:endregion tour1_values
