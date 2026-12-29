/// Wave 79 (`t1040` — `BSOTA-56 W79-A`) Verification Suite:
/// 1. Buffer-free `Base64.encodeString`/`decodeBytes` (RFC 4648 std + URL-safe + multi-chunk >256B + error rejection, `0` leaks);
/// 2. Buffer-free `Hex.encodeString`/`decodeBytes` (RFC 4648 KATs + case-insensitive decode + odd-length/bad-char error, `0` leaks);
/// 3. `SSECodec.writeEvent` over `TextOutputStream` (`TextSpanSink` 0-alloc & `String` byte-for-byte parity, multi-line `data:`
///    with `\n`/`\r\n`/`\r`, `retry:`, and CR/LF/NUL injection defense);
/// 4. `HTTPAuth` constant-time HS256 JWT verification, zero-copy `extractBearer`, RFC 4648 §3.5 pad-bit rejection, & `constantTimeEquals32`.
proven mod compiler.tests.t_bsota56_encoding_http_ergonomics

use al.std.collections.array
use al.std.core.bytes
use al.std.crypto.hmac
use al.std.encoding.base64
use al.std.http.auth
use al.std.http.sse
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 79 t1040 (BSOTA-56 W79-A): Buffer-Free Base64/Hex, TextOutputStream SSE & Hardened HTTPAuth" {
    throws test "Base64.encodeString & decodeBytes pass RFC 4648 KATs, URL-safe, >256B multi-chunk & fail cleanly on errors" {
        // RFC 4648 §10 test vectors (all <= 12 input bytes -> inline SSO String, 0 heap allocs!)
        let e0: String = Base64.encodeString(b"")
        let e1: String = Base64.encodeString(b"f")
        let e2: String = Base64.encodeString(b"fo")
        let e3: String = Base64.encodeString(b"foo")
        let e4: String = Base64.encodeString(b"foob")
        let e5: String = Base64.encodeString(b"fooba")
        let e6: String = Base64.encodeString(b"foobar")
        expect(e0.count == 0 && e1.equalsString("Zg==", count: 4) && e1.capacity == 16)
        expect(e2.equalsString("Zm8=", count: 4) && e3.equalsString("Zm9v", count: 4))
        expect(e4.equalsString("Zm9vYg==", count: 8) && e5.equalsString("Zm9vYmE=", count: 8) && e6.equalsString("Zm9vYmFy", count: 8))

        // URL-safe alphabet (-/_) round-trip
        let urlRaw: Span<u8> = [0xFB, 0xEF, 0xFF, 0x3E, 0x3F]
        var urlEnc: String = Base64.encodeString(urlRaw, url: true)
        let urlDec: Array<u8> = try Base64.decodeBytes(urlEnc.asSpan(), url: true)
        expect(urlEnc.equalsString("--__Pj8=", count: 8) && urlDec.count == 5 && urlDec[0] == 0xFB && urlDec[4] == 0x3F)

        // Multi-chunk (> 256B) SIMD round-trip (400 bytes spans multiple 192B/256B chunks!)
        var big = Span<u8>(stack: 400)
        for i in 0..400 { big[i] = ((i *% 73) +% 19) as u8 }
        var bigEnc: String = Base64.encodeString(big)
        let bigDec: Array<u8> = try Base64.decodeBytes(bigEnc.asSpan())
        expect(bigEnc.count == Base64.encodedLength(400) && bigDec.count == 400)
        var matchAll = true
        for i in 0..400 { if bigDec[i] != big[i] { matchAll = false } }
        expect(matchAll)

        // Malformed inputs fail cleanly with 0 leaks (bad length, bad char, non-canonical pad bits)
        let badLen: bool = do { let _a: Array<u8> = try Base64.decodeBytes(b"abc")
            false } catch err { err == EncodingError.badLength }
        let badChr: bool = do { let _a: Array<u8> = try Base64.decodeBytes(b"Zm!v")
            false } catch err { err == EncodingError.badCharacter }
        let badPad: bool = do { let _a: Array<u8> = try Base64.decodeBytes(b"Zh==")
            false } catch err { err == EncodingError.badCharacter }
        expect(badLen && badChr && badPad)
    }

    throws test "Hex.encodeString & decodeBytes pass RFC 4648 KATs, >256B multi-chunk & reject odd/invalid input" {
        let h0: String = Hex.encodeString(b"")
        let h1: String = Hex.encodeString(b"foobar")
        expect(h0.count == 0 && h1.equalsString("666f6f626172", count: 12) && h1.capacity == 16)

        // Case-insensitive hex decode
        let dMix: Array<u8> = try Hex.decodeBytes(b"666F6f626172")
        expect(dMix.count == 6 && dMix[0] == 'f' && dMix[5] == 'r')

        // Multi-chunk (> 256B) round-trip
        var raw = Span<u8>(stack: 300)
        for i in 0..300 { raw[i] = ((i *% 41) ^ 0x5A) as u8 }
        var enc: String = Hex.encodeString(raw)
        let dec: Array<u8> = try Hex.decodeBytes(enc.asSpan())
        expect(enc.count == 600 && dec.count == 300 && dec[0] == raw[0] && dec[299] == raw[299])

        let oddRej: bool = do { let _a: Array<u8> = try Hex.decodeBytes(b"abc")
            false } catch err { err == EncodingError.badLength }
        let chrRej: bool = do { let _a: Array<u8> = try Hex.decodeBytes(b"abzz")
            false } catch err { err == EncodingError.badCharacter }
        expect(oddRej && chrRej)
    }

    test "SSECodec.writeEvent matches identically across TextSpanSink (0-alloc) & String with multiline data, retry & injection defense" {
        var buf = Span<u8>(stack: 256)
        var sink = TextSpanSink(buffer: buf)
        var sStr = String(capacity: 128)
        let data: Span<u8> = b"alpha\r\nbeta\ngamma\rdelta"
        expect(SSECodec.writeEvent(to: &sink, event: b"tick", id: b"99", data: data, retryMs: 2500))
        expect(SSECodec.writeEvent(to: &sStr, event: b"tick", id: b"99", data: data, retryMs: 2500))
        let want: Span<u8> = b"event: tick\nid: 99\nretry: 2500\ndata: alpha\ndata: beta\ndata: gamma\ndata: delta\n\n"
        expect(sink.count == want.count && sStr.count == want.count)
        expect(Bytes.equals(sink.written, at: 0, len: sink.count, want) && Bytes.equals(sStr.asSpan(), at: 0, len: sStr.count, want))

        // Injection attempts in event or id MUST fail closed without emitting bytes!
        var bad1 = TextSpanSink(buffer: buf)
        var bad2 = TextSpanSink(buffer: buf)
        expect(!SSECodec.writeEvent(to: &bad1, event: b"ok\ndata: evil", id: b"1", data: b"x", retryMs: 0) && bad1.count == 0)
        expect(!SSECodec.writeEvent(to: &bad2, event: b"ok", id: b"1\r\nevent: pwn", data: b"x", retryMs: 0) && bad2.count == 0)
    }

    test "HTTPAuth constant-time HS256 JWT verification, zero-copy extractBearer & RFC 4648 pad-bit rejection" {
        var okBearer = false
        if let tok: Substring = HTTPAuth.extractBearer(b"BeArEr header.payload.sig") {
            okBearer = tok == "header.payload.sig"
        }
        expect(okBearer && HTTPAuth.extractBearer(b"Basic Zm9v") == nil && HTTPAuth.extractBearer(b"Bearer ") == nil)

        // Non-canonical pad bits in Base64URL tail (RFC 4648 §3.5): "Zh" has non-zero low 4 bits -> rejected!
        var decBuf = Span<u8>(stack: 8)
        expect(HTTPAuth.base64URLDecode(b"Zg", start: 0, end: 2, &decBuf) == 1 && decBuf[0] == 'f')
        expect(HTTPAuth.base64URLDecode(b"Zh", start: 0, end: 2, &decBuf) > decBuf.count)

        // End-to-end HS256 JWT sign & verify
        let signing: Span<u8> = b"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ3NzkifQ"
        let secret: Span<u8> = b"wave79-jwt-secret"
        var mac = Span<u8>(stack: 32)
        HMACSHA256.mac(secret, signing, &mac)
        var sigB64 = Span<u8>(stack: 64)
        let sigLen: usize = HTTPAuth.base64URLEncode(mac, length: 32, &sigB64)
        var jwt = Span<u8>(stack: 128)
        _ = Bytes.copy(signing, from: 0, &jwt, at: 0, count: signing.count)
        jwt[signing.count] = '.'
        _ = Bytes.copy(sigB64, from: 0, &jwt, at: signing.count +% 1, count: sigLen)
        let totalLen: usize = signing.count +% 1 +% sigLen

        let resOk: JWTVerifyResult = HTTPAuth.verifyHS256(jwt, start: 0, end: totalLen, secret: secret)
        expect(resOk.status == JWTVerifyStatus.ok && Bytes.equals(jwt, at: resOk.payloadStart, len: resOk.payloadEnd -% resOk.payloadStart, b"eyJzdWIiOiJ3NzkifQ"))
        let resWrongKey: JWTVerifyResult = HTTPAuth.verifyHS256(jwt, start: 0, end: totalLen, secret: b"wrong-secret")
        expect(resWrongKey.status == JWTVerifyStatus.signatureMismatch)

        var macCopy = Span<u8>(stack: 32)
        _ = Bytes.copy(mac, from: 0, &macCopy, at: 0, count: 32)
        expect(HTTPAuth.constantTimeEquals32(mac, macCopy))
        macCopy[31] = macCopy[31] ^ 1
        expect(!HTTPAuth.constantTimeEquals32(mac, macCopy))
    }
}
