/// Wave 81 (`t1050` — `BSOTA-56 W81-A`) Verification Suite:
/// Buffer-free `Keccak.sha3Digest256`/`sha3Digest512` & `HKDFSHA256.extract`/`deriveKey32` `Digest32`/`Digest64` companions.
///
/// Proves official NIST FIPS 202 KATs (`SHA3-256("abc")`, `SHA3-512("abc")`, `SHA3-256("")`) and RFC 5869 Test Case 1
/// (`HKDFSHA256.extract`, `HKDFSHA256.deriveKey32`, empty-salt RFC 5869 §2.2), chained `.toHexString()`,
/// `constantTimeEquals`, and `TextOutputStreamable` parity across `TextSpanSink` and `String` (`0` leaks)!
proven mod compiler.tests.t_bsota56_sha3_hkdf_digests

use al.std.core.bytes
use al.std.crypto.hkdf
use al.std.crypto.keccak
use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.text.string
use al.std.text.text_stream

suite "Wave 81 t1050 (BSOTA-56 W81-A): Buffer-Free SHA3-256/512 & HKDF-SHA256 Digests" {
    test "Keccak.sha3Digest256 & sha3Digest512 match official NIST FIPS 202 KATs (chained .toHexString() + TextSpanSink)" {
        let s256Hex: String = Keccak.sha3Digest256(b"abc").toHexString()
        let want256: Str = "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532"
        expect(s256Hex.count == 64 && s256Hex.equalsString(want256, count: 64))

        let s256Empty: String = Keccak.sha3Digest256(b"").toHexString()
        let wantEmpty: Str = "a7ffc6f8bf1ed76651c14756a061d662f580ff4de43b49fa82d80a4b80f8434a"
        expect(s256Empty.count == 64 && s256Empty.equalsString(wantEmpty, count: 64))

        var s512Hex: String = Keccak.sha3Digest512(b"abc").toHexString()
        let want512: Str = "b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0"
        expect(s512Hex.count == 128 && s512Hex.equalsString(want512, count: 128))

        let d256: Digest32 = Keccak.sha3Digest256(b"abc")
        let d512: Digest64 = Keccak.sha3Digest512(b"abc")
        expect(d256.byte(at: 0) == 0x3a && d256.byte(at: 31) == 0x32)
        expect(d512.byte(at: 0) == 0xb7 && d512.byte(at: 63) == 0xf0)

        var buf = Span<u8>(stack: 128)
        var sink = TextSpanSink(buffer: buf)
        expect(TextStreamFmt.writeValue(d512, to: &sink) && sink.count == 128)
        expect(Bytes.equals(sink.written, at: 0, len: 128, s512Hex.asSpan()))
    }

    test "HKDFSHA256.extract & deriveKey32 match official RFC 5869 Test Case 1 & empty-salt RFC 5869 §2.2" {
        var ikm = Span<u8>(stack: 22)
        for i in 0..22 { ikm[i] = 0x0b }
        var salt = Span<u8>(stack: 13)
        for i in 0..13 { salt[i] = i as u8 }
        var info = Span<u8>(stack: 10)
        for i in 0..10 { info[i] = (0xf0 +% i) as u8 }

        // RFC 5869 Appendix A.1 PRK & first 32 bytes of OKM (chained .toHexString())
        let prkHex: String = HKDFSHA256.extract(salt, ikm: ikm).toHexString()
        let wantPrk: Str = "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5"
        expect(prkHex.count == 64 && prkHex.equalsString(wantPrk, count: 64))

        let keyHex: String = HKDFSHA256.deriveKey32(salt, ikm: ikm, info: info).toHexString()
        let wantKey: Str = "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf"
        expect(keyHex.count == 64 && keyHex.equalsString(wantKey, count: 64))

        let k1: Digest32 = HKDFSHA256.deriveKey32(salt, ikm: ikm, info: info)
        let k2: Digest32 = HKDFSHA256.deriveKey32(salt, ikm: ikm, info: info)
        let kEmptySalt: Digest32 = HKDFSHA256.deriveKey32(b"", ikm: ikm, info: info)
        let zeroSalt = Span<u8>(stack: 32)
        let kZeroSalt: Digest32 = HKDFSHA256.deriveKey32(zeroSalt, ikm: ikm, info: info)
        expect(k1 == k2 && k1.constantTimeEquals(k2) && !k1.constantTimeEquals(kEmptySalt))
        // RFC 5869 §2.2: empty salt is cryptographically identical to 32 zero bytes
        expect(kEmptySalt.constantTimeEquals(kZeroSalt))
    }
}
