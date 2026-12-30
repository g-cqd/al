/// Wave 114 (`t1218` — `W114-D`) Verification Suite: Buffer-Free `Blake3.hashDigest` / `keyedHashDigest`
/// (`Digest32`) & Single-Proxy `AlAccel.lut64` (`Simd16<u8>.tbl4` hardware 64-byte LUT).
///
/// Proves BSOTA-56 & BSOTA-58 ergonomics with `0` heap leaks and cross-target ARM64/x86_64/WASM32 parity:
/// 1. 1-line chained `Blake3.hashDigest(b"").toHexString()` and `Blake3.hashDigest(b"abc").toHexString()`
///    match official BLAKE3-256 test vectors;
/// 2. `Blake3.keyedHashDigest(key: msg)` matches `Blake3.keyedHash` across empty, single-block, and
///    multi-chunk (`4096 B`) payloads, with `Digest32.constantTimeEquals` and `TextOutputStreamable` parity;
/// 3. `AlAccel.lut64` maps all 64 LUT entries across `t0..t3` and zeroes all out-of-range indices (`>= 64`).
proven mod compiler.tests.t_w114_blake3_digest_and_accel_lut

use al.std.core.protocols
use al.std.crypto.blake3
use al.std.crypto.sha256
use al.std.intrinsics.accel
use al.std.text.string
use al.std.text.text_stream

/// Exported 64-byte hardware LUT proxy kernel (`AlAccel.lut64` -> ARM64 `tbl.16b` / x86 `4x vpshufb` / WASM `4x swizzle`).
pub fun kernelAccelLut64(_ table: Span<u8>, _ idx: Simd16<u8>) -> Simd16<u8>
spec { effects no_alloc, no_recursion; requires table.count >= 64 } {
    let t0: Simd16<u8> = Simd16<u8>.load(table, 0)
    let t1: Simd16<u8> = Simd16<u8>.load(table, 16)
    let t2: Simd16<u8> = Simd16<u8>.load(table, 32)
    let t3: Simd16<u8> = Simd16<u8>.load(table, 48)
    AlAccel.lut64(t0, t1, t2, t3, idx)
}

/// Exported buffer-free BLAKE3-256 kernel (`Digest32`, `constant_time`, `no_alloc`).
pub fun kernelBlake3Digest(_ msg: Span<u8>) -> Digest32
spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 } {
    Blake3.hashDigest(msg)
}

test "W114-D: Blake3.hashDigest chained toHexString, keyedHashDigest, constantTimeEquals & TextOutputStreamable" {
    let emptyHex: String = Blake3.hashDigest(b"").toHexString()
    expect(emptyHex.utf8 == b"af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")

    let abcHex: String = Blake3.hashDigest(b"abc").toHexString()
    expect(abcHex.utf8 == b"6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")

    // Parity with Blake3.hash(Span) -> Digest32 and TextSpanSink zero-alloc streaming
    let dEmpty: Digest32 = kernelBlake3Digest(b"")
    let dAbc: Digest32 = Blake3.hashDigest(b"abc")
    expect(dEmpty.constantTimeEquals(Blake3.hash(b"")))
    expect(dAbc.constantTimeEquals(Blake3.hash(b"abc")))
    expect(!dEmpty.constantTimeEquals(dAbc))

    var sinkBuf = Span<u8>(stack: 64)
    var sink = TextSpanSink(buffer: sinkBuf)
    expect(dAbc.write(to: &sink))
    expect(sink.written == abcHex.utf8)

    // Keyed BLAKE3-256 buffer-free Digest32 across len = 0, 64, and 4096 (official key)
    let key: Span<u8> = b"whats the Elvish word for friend"
    var buf = Span<u8>.allocate(count: 4096)
    defer { buf.deallocate() }
    for i in 0..4096 { buf[i] = (i % 251) as u8 }

    var rawOut = Span<u8>(stack: 32)
    let kd0: Digest32 = Blake3.keyedHashDigest(key: key, buf[0..0])
    Blake3.keyedHash(key, buf[0..0], &rawOut)
    expect(kd0.constantTimeEquals(Digest32.fromBytes(rawOut)))
    expect(kd0.byte(at: 0) == 0x92 && kd0.byte(at: 1) == 0xb2 && kd0.byte(at: 30) == 0x0d && kd0.byte(at: 31) == 0x26)
    expect(!kd0.constantTimeEquals(dEmpty))

    let kd64: Digest32 = Blake3.keyedHashDigest(key: key, buf[0..64])
    Blake3.keyedHash(key, buf[0..64], &rawOut)
    expect(kd64.constantTimeEquals(Digest32.fromBytes(rawOut)))
    expect(kd64.byte(at: 0) == 0xba && kd64.byte(at: 1) == 0x8c && kd64.byte(at: 30) == 0xb7 && kd64.byte(at: 31) == 0xe6)

    let kd4096: Digest32 = Blake3.keyedHashDigest(key: key, buf[0..4096])
    Blake3.keyedHash(key, buf[0..4096], &rawOut)
    expect(kd4096.constantTimeEquals(Digest32.fromBytes(rawOut)))
    expect(kd4096.byte(at: 0) == 0xbe && kd4096.byte(at: 1) == 0xfc && kd4096.byte(at: 30) == 0xbf && kd4096.byte(at: 31) == 0xc0)

    var kSinkBuf = Span<u8>(stack: 64)
    var kSink = TextSpanSink(buffer: kSinkBuf)
    expect(kd0.write(to: &kSink))
    let kd0Hex: String = kd0.toHexString()
    expect(kSink.written == kd0Hex.utf8)
}

test "W114-D: AlAccel.lut64 maps all 64 LUT entries across t0..t3 and zeroes OOB indices >= 64" {
    let b64: Span<u8> = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    expect(b64.count == 64)

    // Mixed probe across all 4 table registers + OOB boundary (64, 255)
    let probeIdx: Simd16<u8> = Simd16<u8>.make(0, 15, 16, 25, 26, 31, 32, 47, 48, 51, 52, 61, 62, 63, 64, 255)
    let probeOut: Simd16<u8> = kernelAccelLut64(b64, probeIdx)
    expect(probeOut[0] == 'A' && probeOut[1] == 'P' && probeOut[2] == 'Q' && probeOut[3] == 'Z')
    expect(probeOut[4] == 'a' && probeOut[5] == 'f' && probeOut[6] == 'g' && probeOut[7] == 'v')
    expect(probeOut[8] == 'w' && probeOut[9] == 'z' && probeOut[10] == '0' && probeOut[11] == '9')
    expect(probeOut[12] == '+' && probeOut[13] == '/' && probeOut[14] == 0 && probeOut[15] == 0)

    // Exhaustive sweep of all 64 valid entries (4 chunks x 16 lanes)
    var idxBuf = Span<u8>(stack: 16)
    var outBuf = Span<u8>(stack: 16)
    for chunk in 0..4 {
        let base = (chunk *% 16) as u8
        for lane in 0..16 { idxBuf[lane] = base +% (lane as u8) }
        let res: Simd16<u8> = kernelAccelLut64(b64, Simd16<u8>.load(idxBuf, 0))
        res.store(outBuf, 0)
        for lane in 0..16 {
            expect(outBuf[lane] == b64[(base as usize) +% lane])
        }
    }

    // Exhaustive OOB sweep across 64..255 (12 chunks x 16 lanes = 192 values) must all zero
    for chunk in 4..16 {
        let base = (chunk *% 16) as u8
        for lane in 0..16 { idxBuf[lane] = base +% (lane as u8) }
        let oob: Simd16<u8> = kernelAccelLut64(b64, Simd16<u8>.load(idxBuf, 0))
        expect(oob.allZero())
    }
}
