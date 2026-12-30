/// Wave 115 (`t1223` — `W115-D`) Verification Suite: `al.std.intrinsics` Umbrella Module &
/// Streaming Hardware `Crc32cHasher` (`Equatable`, `Hashable`, `TextOutputStreamable`, `Sendable`).
///
/// Proves BSOTA-56 & BSOTA-58 streaming checksum ergonomics with `0` heap leaks and ARM64/x86_64/WASM32 parity:
/// 1. `use al.std.intrinsics` umbrella re-exports `AlAccel`, `CpuCaps`, `Crc32c`, and `Crc32cHasher`;
/// 2. `Crc32cHasher` streaming arbitrary chunk splits (`1B`, `7B`, `16B`, `63B`, `64B`, `129B`, `1024B`)
///    matches 1-shot `Crc32c.compute` bit-for-bit across `0..4097` bytes (both default and seeded);
/// 3. RFC 3720 `"123456789"` -> `toHexString() == "e3069283"` (`isInlineSSO == true`, `capacity == 16`, `0` heap allocs),
///    plus `TextSpanSink` (`0`-alloc) == `String` formatting parity and `Equatable` / `Hashable` consistency.
proven mod compiler.tests.t_w115_intrinsics_mod_and_checksums

use al.std.core.protocols
use al.std.intrinsics
use al.std.text.string
use al.std.text.text_stream

/// Exported streaming CRC32C kernel exercising chunked `Crc32cHasher` updates across cross-target builds.
pub fun kernelStreamCrc32c(_ data: Span<u8>, chunkSize: usize, seed: u32) -> u32
spec { effects no_alloc, no_recursion; requires chunkSize >= 1 && data.count <= 1_048_576 } {
    var h = Crc32cHasher(seed: seed)
    var off: usize = 0
    while off < data.count limit 1_048_576 {
        let rem: usize = data.count -% off
        let take: usize = rem < chunkSize ? rem : chunkSize
        h.update(data[off..(off +% take)])
        off +%= take
    }
    h.value
}

test "W115-D: Crc32cHasher RFC 3720 inline-SSO hex, TextSpanSink parity, Equatable & umbrella exports" {
    let caps: CpuCaps = CpuCaps.detect()
    expect(AlAccel.detectedCluster() == caps.bestCluster())

    var h1 = Crc32cHasher()
    h1.update(b"")
    expect(h1.value == 0 && h1.bytesProcessed == 0)
    h1.update(b"123")
    h1.update(b"4567")
    h1.update(b"89")
    expect(h1.value == 0xE306_9283 && h1.bytesProcessed == 9)

    let hex: String = h1.toHexString()
    expect(hex.isInlineSSO && hex.capacity == 16 && hex.count == 8)
    expect(hex.utf8 == b"e3069283")

    // Zero-alloc TextSpanSink == owned String parity
    var sinkBuf = Span<u8>(stack: 16)
    var sink = TextSpanSink(buffer: sinkBuf)
    expect(h1.write(to: &sink))
    expect(sink.written == hex.utf8)

    // Equatable & leading-zero 8-char formatting check
    var h2 = Crc32cHasher()
    h2.update(b"123456789")
    expect(h1 == h2)

    let zeroHasher = Crc32cHasher(seed: 0x000A_00F1)
    let zHex: String = zeroHasher.toHexString()
    expect(zHex.isInlineSSO && zHex.utf8 == b"000a00f1")
    var zSinkBuf = Span<u8>(stack: 16)
    var zSink = TextSpanSink(buffer: zSinkBuf)
    expect(zeroHasher.write(to: &zSink))
    expect(zSink.written == zHex.utf8)
    expect(h1 != zeroHasher)
}

test "W115-D: Crc32cHasher arbitrary chunk splits match 1-shot Crc32c.compute across 0..4097 bytes" {
    var payload = Span<u8>.allocate(count: 4097)
    defer { payload.deallocate() }
    for i in 0..4097 { payload[i] = ((i *% 131 +% 29) & 0xFF) as u8 }

    let lengths: Span<usize> = [0, 1, 7, 16, 63, 64, 65, 129, 513, 1024, 4097]
    let chunkSizes: Span<usize> = [1, 7, 16, 63, 64, 129, 1024]

    for li in 0..lengths.count {
        let len: usize = lengths[li]
        let slice: Span<u8> = payload[0..len]
        let expected0: u32 = Crc32c.compute(slice)
        let expectedSeeded: u32 = Crc32c.compute(slice, seed: 0xCAFE_BABE)
        expect(expected0 == Crc32c.computeScalar(slice, seed: 0))
        expect(expectedSeeded == Crc32c.computeScalar(slice, seed: 0xCAFE_BABE))

        for ci in 0..chunkSizes.count {
            let cs: usize = chunkSizes[ci]
            expect(kernelStreamCrc32c(slice, chunkSize: cs, seed: 0) == expected0)
            expect(kernelStreamCrc32c(slice, chunkSize: cs, seed: 0xCAFE_BABE) == expectedSeeded)
        }
    }

    // Irregular mixed-stride streaming (1B + 7B + 16B + 63B + 64B + 129B + 1024B + remainder)
    var mixed = Crc32cHasher()
    var pos: usize = 0
    for ci in 0..chunkSizes.count {
        let cs: usize = chunkSizes[ci]
        mixed.update(payload[pos..(pos +% cs)])
        pos +%= cs
    }
    mixed.update(payload[pos..4097])
    expect(mixed.bytesProcessed == 4097 && mixed.value == Crc32c.compute(payload))
    expect(mixed.toHexString().isInlineSSO)
}
