/// HTTP Authentication primitives: RFC 7235 Bearer/Basic token extraction, RFC 4648 Base64URL codec (unpadded),
/// and RFC 7519 JWT HS256 (HMAC-SHA256) constant-time verifier (port of `AemiHTTP`'s `HTTPAuth` as `proven`, zero-heap `al`).
///
/// ```al
/// let src: Span<u8> = "hi"
/// var out = Span<u8>(stack: 8)
/// let n: usize = HTTPAuth.base64URLEncode(src, length: src.count, &out)
/// expect(n == 3 && out[0] == 'a' && out[1] == 'G' && out[2] == 'k')
/// ```
proven mod al.std.http.auth

use al.std.core.bytes
use al.std.crypto.hmac

/// Outcome codes for `HTTPAuth.verifyHS256`.
pub struct JWTVerifyStatus: Sendable {
    /// Signature valid and structure well-formed (`0`).
    pub static let ok: u32 = 0
    /// Token did not contain exactly two `.` separators (`1`).
    pub static let malformedToken: u32 = 1
    /// Signature Base64URL encoding was invalid or not 32 bytes (`2`).
    pub static let invalidSignatureEncoding: u32 = 2
    /// Constant-time HMAC-SHA256 verification failed (`3`).
    pub static let signatureMismatch: u32 = 3
}

/// Decoded JWT HS256 payload slice inside the original token buffer.
pub struct JWTVerifyResult: Sendable {
    /// Verification outcome (`JWTVerifyStatus.*`).
    pub let status: u32
    /// Start byte offset of Base64URL payload segment in token.
    pub let payloadStart: usize
    /// End byte offset (exclusive) of Base64URL payload segment in token.
    pub let payloadEnd: usize
}

/// Proven HTTP auth helpers: Bearer extraction, Base64URL encode/decode, and constant-time JWT HS256 verification.
pub struct HTTPAuth: Sendable {
    private static fun b64urlVal(_ c: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        if c >= 'A' && c <= 'Z' {
            return (c - 'A') as u32
        }
        if c >= 'a' && c <= 'z' {
            return ((c - 'a') as u32) + 26
        }
        if c >= '0' && c <= '9' {
            return ((c - '0') as u32) + 52
        }
        if c == '-' {
            return 62
        }
        if c == '_' {
            return 63
        }
        255
    }

    private static fun b64urlChar(_ idx: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        requires idx < 64
    } {
        if idx < 26 {
            return 'A' +% (idx as u8)
        }
        if idx < 52 {
            return 'a' +% ((idx - 26) as u8)
        }
        if idx < 62 {
            return '0' +% ((idx - 52) as u8)
        }
        idx == 62 ? '-' : '_'
    }

    /// Encodes `src[0..n)` into unpadded RFC 4648 §5 Base64URL in `out`; returns bytes written or `out.count + 1` on overflow.
    pub static fun base64URLEncode(_ src: Span<u8>, length n: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var i: usize = 0
        var o: usize = 0
        while i + 3 <= n invariant i <= n && o <= out.count limit n - i + 1 {
            if o + 4 > out.count {
                return out.count + 1
            }
            let v: u32 = ((src[i] as u32) << 16) | ((src[i + 1] as u32) << 8) | (src[i + 2] as u32)
            out[o] = HTTPAuth.b64urlChar((v >> 18) & 63)
            out[o + 1] = HTTPAuth.b64urlChar((v >> 12) & 63)
            out[o + 2] = HTTPAuth.b64urlChar((v >> 6) & 63)
            out[o + 3] = HTTPAuth.b64urlChar(v & 63)
            i += 3
            o += 4
        }
        let rem: usize = n - i
        if rem == 1 {
            if o + 2 > out.count {
                return out.count + 1
            }
            let v: u32 = (src[i] as u32) << 16
            out[o] = HTTPAuth.b64urlChar((v >> 18) & 63)
            out[o + 1] = HTTPAuth.b64urlChar((v >> 12) & 63)
            return o + 2
        }
        if rem == 2 {
            if o + 3 > out.count {
                return out.count + 1
            }
            let v: u32 = ((src[i] as u32) << 16) | ((src[i + 1] as u32) << 8)
            out[o] = HTTPAuth.b64urlChar((v >> 18) & 63)
            out[o + 1] = HTTPAuth.b64urlChar((v >> 12) & 63)
            out[o + 2] = HTTPAuth.b64urlChar((v >> 6) & 63)
            return o + 3
        }
        o
    }

    private static fun decodeQuad(_ src: Span<u8>, at i: usize, out: inout Span<u8>, at o: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && o <= 1_000_000_000 && i + 4 <= src.count && o + 3 <= out.count
    } {
        let a: u32 = HTTPAuth.b64urlVal(src[i])
        let b: u32 = HTTPAuth.b64urlVal(src[i + 1])
        let c: u32 = HTTPAuth.b64urlVal(src[i + 2])
        let d: u32 = HTTPAuth.b64urlVal(src[i + 3])
        if a >= 64 || b >= 64 || c >= 64 || d >= 64 {
            return false
        }
        let v: u32 = (a << 18) | (b << 12) | (c << 6) | d
        out[o] = ((v >> 16) & 0xFF) as u8
        out[o + 1] = ((v >> 8) & 0xFF) as u8
        out[o + 2] = (v & 0xFF) as u8
        true
    }

    private static fun decodeTail(_ src: Span<u8>, at i: usize, rem: usize, out: inout Span<u8>, at o: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && rem <= 3 && i + rem <= src.count && o <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if rem == 0 {
            return o
        }
        if rem == 1 {
            return out.count + 1
        }
        let a: u32 = HTTPAuth.b64urlVal(src[i])
        let b: u32 = HTTPAuth.b64urlVal(src[i + 1])
        if a >= 64 || b >= 64 {
            return out.count + 1
        }
        if rem == 2 {
            if o >= out.count {
                return out.count + 1
            }
            out[o] = (((a << 2) | (b >> 4)) & 0xFF) as u8
            return o + 1
        }
        let c: u32 = HTTPAuth.b64urlVal(src[i + 2])
        if c >= 64 || o + 2 > out.count {
            return out.count + 1
        }
        let v: u32 = (a << 18) | (b << 12) | (c << 6)
        out[o] = ((v >> 16) & 0xFF) as u8
        out[o + 1] = ((v >> 8) & 0xFF) as u8
        o + 2
    }

    /// Decodes RFC 4648 §5 Base64URL `src[start..end)` (optional `=` padding stripped) into `out`.
    /// Returns decoded byte count, or `out.count + 1` on invalid characters / length / overflow.
    pub static fun base64URLDecode(_ src: Span<u8>, start: usize, end limit: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= src.count && src.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var e: usize = limit
        while e > start && src[e - 1] == '=' invariant e >= start && e <= limit limit e - start + 1 {
            e -= 1
        }
        var i: usize = start
        var o: usize = 0
        while i + 4 <= e invariant i >= start && i <= e && o <= out.count limit e - i + 1 {
            if o + 3 > out.count {
                return out.count + 1
            }
            if !HTTPAuth.decodeQuad(src, at: i, &out, at: o) {
                return out.count + 1
            }
            i += 4
            o += 3
        }
        let res: usize = HTTPAuth.decodeTail(src, at: i, rem: e - i, &out, at: o)
        res > out.count ? (out.count + 1) : res
    }

    /// Extracts the start offset of a `Bearer <token>` Authorization header value (case-insensitive scheme),
    /// or `limit + 1` when the scheme is missing or token is empty.
    pub static fun bearerTokenStart(_ header: Span<u8>, start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= header.count && header.count <= 1_000_000_000
        ensures result <= limit + 1
    } {
        if limit - start < 8 {
            return limit + 1
        }
        let b0: u8 = header[start] | 32
        let b1: u8 = header[start + 1] | 32
        let b2: u8 = header[start + 2] | 32
        let b3: u8 = header[start + 3] | 32
        let b4: u8 = header[start + 4] | 32
        let b5: u8 = header[start + 5] | 32
        if b0 != 'b' || b1 != 'e' || b2 != 'a' || b3 != 'r' || b4 != 'e' || b5 != 'r' || header[start + 6] != ' ' {
            return limit + 1
        }
        start + 7
    }

    /// Constant-time equality over two 32-byte digests (no early exit).
    pub static fun constantTimeEquals32(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 32 && b.count >= 32
    } {
        var diff: u8 = 0
        for i in 0..32 {
            diff = diff | (a[i] ^ b[i])
        }
        diff == 0
    }

    private static fun findDot(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && buf[p] != '.' invariant p >= start && p <= limit limit limit - p + 1 {
            p += 1
        }
        p
    }

    /// Verifies an RFC 7519 HS256 JWT `token[start..end)` (signing input <= 448 bytes) against `secret`
    /// in constant time using `std.crypto.hmac.HMACSHA256.verify` (zeroizes key material).
    /// On success (`status == JWTVerifyStatus.ok`), returns the Base64URL payload slice `[payloadStart..payloadEnd)`.
    pub static fun verifyHS256(_ token: Span<u8>, start: usize, end limit: usize, secret: Span<u8>) -> JWTVerifyResult
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= token.count && token.count <= 65_536 && secret.count <= 65_536
    } {
        let dot1: usize = HTTPAuth.findDot(token, from: start, end: limit)
        if dot1 >= limit {
            return JWTVerifyResult(status: JWTVerifyStatus.malformedToken, payloadStart: 0, payloadEnd: 0)
        }
        let dot2: usize = HTTPAuth.findDot(token, from: dot1 + 1, end: limit)
        if dot2 >= limit || dot2 == dot1 + 1 || dot2 + 1 >= limit {
            return JWTVerifyResult(status: JWTVerifyStatus.malformedToken, payloadStart: 0, payloadEnd: 0)
        }
        if HTTPAuth.findDot(token, from: dot2 + 1, end: limit) != limit {
            return JWTVerifyResult(status: JWTVerifyStatus.malformedToken, payloadStart: 0, payloadEnd: 0)
        }
        let signingLen: usize = dot2 - start
        if signingLen > 448 {
            return JWTVerifyResult(status: JWTVerifyStatus.malformedToken, payloadStart: 0, payloadEnd: 0)
        }
        var sigBytes = Span<u8>(stack: 64)
        let sigLen: usize = HTTPAuth.base64URLDecode(token, start: dot2 + 1, end: limit, &sigBytes)
        if sigLen != 32 {
            return JWTVerifyResult(status: JWTVerifyStatus.invalidSignatureEncoding, payloadStart: 0, payloadEnd: 0)
        }
        var sig32 = Span<u8>(stack: 32)
        for i in 0..32 {
            sig32[i] = sigBytes[i]
        }
        let signingInput: Span<u8> = token[start..dot2]
        if !HMACSHA256.verify(secret, keyLength: secret.count, signingInput, messageLength: signingLen, expectedTag: sig32) {
            return JWTVerifyResult(status: JWTVerifyStatus.signatureMismatch, payloadStart: 0, payloadEnd: 0)
        }
        JWTVerifyResult(status: JWTVerifyStatus.ok, payloadStart: dot1 + 1, payloadEnd: dot2)
    }
}

test "HTTPAuth extracts Bearer token, round-trips Base64URL, and verifies HS256 JWT in constant time" {
    let hdr: Span<u8> = "bearer abc.def.ghi"
    let ts: usize = HTTPAuth.bearerTokenStart(hdr, start: 0, end: hdr.count)
    let raw: Span<u8> = #"{"sub":42}"#
    var b64 = Span<u8>(stack: 32)
    let encLen: usize = HTTPAuth.base64URLEncode(raw, length: raw.count, &b64)
    var dec = Span<u8>(stack: 32)
    let decLen: usize = HTTPAuth.base64URLDecode(b64, start: 0, end: encLen, &dec)
    // Sign a real HS256 JWT: "eyJhbGciOiJIUzI1NiJ9.<b64>.<sig>"
    let prefix: Span<u8> = "eyJhbGciOiJIUzI1NiJ9."
    var tok = Span<u8>(stack: 128)
    let _c1: usize = Bytes.copy(prefix, from: 0, &tok, at: 0, count: prefix.count)
    let _c2: usize = Bytes.copy(b64, from: 0, &tok, at: prefix.count, count: encLen)
    let signingLen: usize = prefix.count + encLen
    let secret: Span<u8> = "twelve-dollar-secret"
    var mac = Span<u8>(stack: 32)
    HMACSHA256.mac(secret, keyLength: secret.count, tok[0..signingLen], messageLength: signingLen, &mac)
    tok[signingLen] = '.'
    var sigEnc = Span<u8>(stack: 64)
    let sigEncLen: usize = HTTPAuth.base64URLEncode(mac, length: 32, &sigEnc)
    let _c3: usize = Bytes.copy(sigEnc, from: 0, &tok, at: signingLen + 1, count: sigEncLen)
    let totalLen: usize = signingLen + 1 + sigEncLen
    let okRes: JWTVerifyResult = HTTPAuth.verifyHS256(tok, start: 0, end: totalLen, secret: secret)
    tok[totalLen - 1] = tok[totalLen - 1] == 'A' ? 'B' : 'A'
    let badRes: JWTVerifyResult = HTTPAuth.verifyHS256(tok, start: 0, end: totalLen, secret: secret)
    expect(ts == 7)
    expect(decLen == raw.count)
    expect(Bytes.equals(dec, at: 0, len: decLen, raw))
    expect(okRes.status == JWTVerifyStatus.ok)
    expect(okRes.payloadStart == prefix.count)
    expect(okRes.payloadEnd == signingLen)
    expect(badRes.status == JWTVerifyStatus.signatureMismatch)
}

test "HTTPAuth rejects non-Bearer schemes, malformed JWT segment counts & invalid signature encoding" {
    let basicHdr: Span<u8> = "Basic dXNlcjpwYXNz"
    expect(HTTPAuth.bearerTokenStart(basicHdr, start: 0, end: basicHdr.count) > basicHdr.count)

    let secret: Span<u8> = "test-secret"
    let twoPart: Span<u8> = "abc.def"
    let fourPart: Span<u8> = "a.b.c.d"
    let shortSig: Span<u8> = "eyJhbGciOiJIUzI1NiJ9.e30.AAAA"
    expect(HTTPAuth.verifyHS256(twoPart, start: 0, end: twoPart.count, secret: secret).status == JWTVerifyStatus.malformedToken)
    expect(HTTPAuth.verifyHS256(fourPart, start: 0, end: fourPart.count, secret: secret).status == JWTVerifyStatus.malformedToken)
    expect(HTTPAuth.verifyHS256(shortSig, start: 0, end: shortSig.count, secret: secret).status == JWTVerifyStatus.invalidSignatureEncoding)
}
