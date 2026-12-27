/// VeriGate Chapter 3: Wire layout, numeric literals, wrapping hashes, and Span<u8>.
proven mod verigate.types

// al:region wire_limits
@packed(be) pub struct WireHeader {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
    pub let payloadLen: u16
}

pub struct VeriGateLimits {
    /// Maximum frame size in bytes (64 KiB).
    pub static let maxFrameBytes: usize = 65_536
    /// Default idle session timeout in milliseconds.
    pub static let keepAliveMs: u64 = 30_000
}
// al:endregion wire_limits

// al:region fnv1a_step
pub fun fnv1aStep(_ hash: u64, byte: u8) -> u64 {
    (hash ^ (byte as u64)) *% 0x0000_0100_0000_01B3
}
// al:endregion fnv1a_step

// al:region sum_bytes
pub fun sumFrameBytes(_ data: Span<u8>) -> u64 {
    var acc: u64 = 0
    for i in 0..data.count {
        acc = acc +% (data[i] as u64)
    }
    acc
}
// al:endregion sum_bytes

// al:region chunk_split
pub type StreamId = u32

pub struct ChunkSplit {
    pub let fullChunks: u64
    pub let remainderBytes: u64
}

pub fun splitChunks(_ totalBytes: u64, chunkSize: u64) -> ChunkSplit
spec {
    requires chunkSize != 0
} {
    ChunkSplit(fullChunks: totalBytes / chunkSize, remainderBytes: totalBytes % chunkSize)
}
// al:endregion chunk_split

test "VeriGate wire types and literals work cleanly" {
    // al:region literals
    let magicMask: u32 = 0x10_0000
    let wireFlags: u8 = 0b1010_0101
    let socketPerms: u32 = 0o755
    let mtuBudget: u64 = 1_000_000
    // al:endregion literals
    // al:region explicit_cast
    let wideSeq: u64 = 1024
    let shortSeq = wideSeq as u32
    // al:endregion explicit_cast
    expect(VeriGateLimits.maxFrameBytes == 65_536)
    expect(magicMask == 1_048_576 && wireFlags == 165 && socketPerms == 493 && mtuBudget == 1_000_000)
    expect(shortSeq == 1024)
    expect(fnv1aStep(0xCBF2_9CE4_8422_2325, byte: 65) != 0)
    expect(sumFrameBytes(b"VG1") == 206)
    let split: ChunkSplit = splitChunks(1500, chunkSize: 64)
    expect(split.fullChunks == 23 && split.remainderBytes == 28)
}
