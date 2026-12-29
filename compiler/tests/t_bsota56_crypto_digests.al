/// Wave 80 (`t1045` — `BSOTA-56 W80-A`) Verification Suite:
/// Buffer-free `Digest32` & `Digest64` value-struct companions for `HMACSHA256`, `Blake2s`, `SHA512`, and `Blake2b`.
///
/// Proves chained struct-return calls (`HMACSHA256.mac(k, m).toHexString()`, `Blake2s.hash(b"abc").toHexString()`,
/// `SHA512.hash(b"abc").toHexString()`, `Blake2b.hash(b"abc").toHexString()`), official RFC 4231 / RFC 7693 /
/// FIPS 180-4 KATs, `Digest64.constantTimeEquals`, and `TextOutputStreamable` parity across 0-alloc `TextSpanSink`
/// and owned `String` — all with `0` leaks under `--sanitize=all --check-leaks`!
proven mod compiler.tests.t_bsota56_crypto_digests

use al.std.core.bytes
use al.std.crypto.blake2b
use al.std.crypto.blake2s
use al.std.crypto.hmac
use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.text.string
use al.std.text.text_stream

suite "Wave 80 t1045 (BSOTA-56 W80-A): Buffer-Free Digest32/Digest64 Crypto Companions" {
    test "HMACSHA256.mac & Blake2s.hash return Digest32 matching RFC 4231 & RFC 7693 KATs (chained .toHexString())" {
        // RFC 4231 Test Case 2 (Jefe)
        let hHex: String = HMACSHA256.mac(b"Jefe", b"what do ya want for nothing?").toHexString()
        let wantHmac: Str = "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
        expect(hHex.count == 64 && hHex.equalsString(wantHmac, count: 64))

        let dHmac1: Digest32 = HMACSHA256.mac(b"Jefe", b"what do ya want for nothing?")
        let dHmac2: Digest32 = HMACSHA256.mac(b"Jefe", b"what do ya want for nothing?")
        let dHmacDiff: Digest32 = HMACSHA256.mac(b"Jefe", b"other")
        expect(dHmac1 == dHmac2 && dHmac1.constantTimeEquals(dHmac2) && !dHmac1.constantTimeEquals(dHmacDiff))

        // RFC 7693 Appendix B BLAKE2s-256("abc")
        let b2sHex: String = Blake2s.hash(b"abc").toHexString()
        let wantB2s: Str = "508c5e8c327c14e2e1a72ba34eeb452f37458b209ed63a294d999b4c86675982"
        expect(b2sHex.count == 64 && b2sHex.equalsString(wantB2s, count: 64))

        let dB2s: Digest32 = Blake2s.hash(b"abc")
        expect(dB2s.byte(at: 0) == 0x50 && dB2s.byte(at: 1) == 0x8c && dB2s.byte(at: 31) == 0x82)

        var sinkBuf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: sinkBuf)
        expect(TextStreamFmt.writeValue(dB2s, to: &sink) && sink.count == 64)
        expect(Bytes.equals(sink.written, at: 0, len: 64, b"508c5e8c327c14e2e1a72ba34eeb452f37458b209ed63a294d999b4c86675982"))
    }

    test "SHA512.hash & Blake2b.hash return Digest64 matching FIPS 180-4 & RFC 7693 KATs + CT eq + TextOutputStreamable" {
        // FIPS 180-4 SHA-512("abc")
        let sha512Hex: String = SHA512.hash(b"abc").toHexString()
        let wantSha512: Str = "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"
        expect(sha512Hex.count == 128 && sha512Hex.equalsString(wantSha512, count: 128))

        // RFC 7693 Appendix A BLAKE2b-512("abc")
        let b2bHex: String = Blake2b.hash(b"abc").toHexString()
        let wantB2b: Str = "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923"
        expect(b2bHex.count == 128 && b2bHex.equalsString(wantB2b, count: 128))

        let dSha1: Digest64 = SHA512.hash(b"abc")
        let dSha2: Digest64 = SHA512.hash(b"abc")
        let dB2b: Digest64 = Blake2b.hash(b"abc")
        expect(dSha1 == dSha2 && dSha1.constantTimeEquals(dSha2) && !dSha1.constantTimeEquals(dB2b))
        expect(dSha1.byte(at: 0) == 0xdd && dSha1.byte(at: 31) == 0x9a && dSha1.byte(at: 32) == 0x21 && dSha1.byte(at: 63) == 0x9f)
        expect(dB2b.byte(at: 0) == 0xba && dB2b.byte(at: 63) == 0x23)

        // TextOutputStreamable parity: 0-alloc TextSpanSink vs owned String
        var sinkBuf = Span<u8>(stack: 128)
        var sink = TextSpanSink(buffer: sinkBuf)
        var sStr = String(capacity: 128)
        expect(TextStreamFmt.writeValue(dSha1, to: &sink) && TextStreamFmt.writeValue(dSha1, to: &sStr))
        expect(sink.count == 128 && sStr.count == 128 && Bytes.equals(sink.written, at: 0, len: 128, sStr.asSpan()))
    }
}
