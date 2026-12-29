/// Wave 84 (`t1067` / `BSOTA-56 W84-C`): Buffer-Free `TurboShake128`/`TurboShake256`,
/// `TAI64N` `TextOutputStreamable`, and `SipHash24` Slice Ergonomics (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_turboshake_tai64n_siphash

use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.crypto.siphash
use al.std.crypto.tai64n
use al.std.crypto.turboshake
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W84-C — TurboShake128/256 Digest32/64, TAI64N TextOutputStream & SipHash24" {
    test "RFC 9861 TurboShake128.hash32 & TurboShake256.hash64 chain toHexString() with 0 leaks" {
        // RFC 9861 TurboSHAKE128("", D=0x1F, 32)
        let h128: String = TurboShake128.hash32(b"").toHexString()
        expect(h128.utf8 == b"1e415f1c5983aff2169217277d17bb538cd945a397ddec541f1ce41af2c1b74c")
        h128.release()

        // RFC 9861 TurboSHAKE128(0xFF 0xFF 0xFF, D=0x01, 32)
        let ff3: Span<u8> = [0xFF, 0xFF, 0xFF]
        let h128ff: String = TurboShake128.hash32(ff3, domain: 0x01).toHexString()
        expect(h128ff.utf8 == b"bf323f940494e88ee1c540fe660be8a0c93f43d15ec006998462fa994eed5dab")
        h128ff.release()

        // RFC 9861 TurboSHAKE256("", D=0x1F, 64) & (0xFF*3, D=0x01, 64)
        let h256: String = TurboShake256.hash64(b"").toHexString()
        let want256: Span<u8> = b"367a329dafea871c7802ec67f905ae13c57695dc2c6663c61035f59a18f8e7db11edc0e12e91ea60eb6b32df06dd7f002fbafabb6e13ec1cc20d995547600db0"
        expect(h256.utf8 == want256)
        h256.release()

        let d256ff: Digest64 = TurboSHAKE256.hash64(ff3, domain: 0x01)
        let d256ffB: Digest64 = TurboShake256.hash64(ff3, domain: 0x01)
        expect(d256ff.constantTimeEquals(d256ffB) && d256ff.byte(at: 0) == 0xD2 && d256ff.byte(at: 63) == 0x24)
    }

    test "TAI64N TextOutputStreamable streams identically to TextSpanSink (0-alloc) & String + toHexString" {
        let ts: Tai64n = TAI64N.fromUnix(seconds: 1_766_500_000, nanos: 250_000_000)
        var raw12 = Span<u8>(stack: 12)
        TAI64N.encode(unixSeconds: 1_766_500_000, nanos: 250_000_000, &raw12)
        let decoded: Tai64n = Tai64n.fromBytes(raw12)
        expect(ts == decoded)

        var sb1 = Span<u8>(stack: 32)
        var sink1 = TextSpanSink(buffer: sb1)
        expect(ts.writeHex(to: &sink1) && sink1.count == 24)

        var sb2 = Span<u8>(stack: 32)
        var sink2 = TextSpanSink(buffer: sb2)
        expect(TAI64N.writeHex(to: &sink2, unixSeconds: 1_766_500_000, nanos: 250_000_000) && sink2.written == sink1.written)

        var strOut = String(capacity: 32)
        expect(TAI64N.writeHex(to: &strOut, unixSeconds: 1_766_500_000, nanos: 250_000_000) && strOut.utf8 == sink1.written)
        strOut.release()

        let hexStr: String = TAI64N.toHexString(unixSeconds: 1_766_500_000, nanos: 250_000_000)
        expect(hexStr.utf8 == sink1.written)
        hexStr.release()

        let epochHex: String = TAI64N.toHexString(unixSeconds: 0, nanos: 0)
        expect(epochHex.utf8 == b"400000000000000a00000000")
        epochHex.release()
    }

    test "SipHash24 slice keyBytes API matches Aumasson-Bernstein reference KATs and fails closed on short keys" {
        let key16: Span<u8> = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        let msg15: Span<u8> = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]
        expect(SipHash24.hash(keyBytes: key16, data: b"") == 0x726F_DB47_DD0E_0E31)
        expect(SipHash24.hash(keyBytes: key16, data: msg15) == 0xA129_CA61_49BE_45E5)
        expect((SipHash24.hashChecked(keyBytes: key16, data: msg15) ?? 0) == 0xA129_CA61_49BE_45E5)
        expect(SipHash24.hashWords(k0: 0x0706_0504_0302_0100, k1: 0x0F0E_0D0C_0B0A_0908, msg15) == 0xA129_CA61_49BE_45E5)
        expect((SipHash.hash13KeyBytes(keyBytes: key16, data: msg15) ?? 0) == 0xD320_D86D_2A51_9956)

        // Short key (< 16 bytes) fails closed cleanly
        let shortKey: Span<u8> = [0, 1, 2, 3, 4, 5, 6, 7]
        expect(SipHash24.hash(keyBytes: shortKey, data: msg15) == 0)
        expect(SipHash24.hashChecked(keyBytes: shortKey, data: msg15) == nil)
        expect(SipHash.hash13KeyBytes(keyBytes: shortKey, data: msg15) == nil)
    }
}
