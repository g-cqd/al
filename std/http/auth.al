/// HTTP Authentication primitives: RFC 7235 Bearer/Basic token extraction, RFC 4648 §5 Base64URL codec (unpadded),
/// and RFC 7519 JWT HS256 (HMAC-SHA256) constant-time verifier (`proven`, zero-heap, zero-copy `Substring` extraction).
///
/// ```al
/// let src: Span<u8> = "hi"
/// var out = Span<u8>(stack: 8)
/// let n: usize = HTTPAuth.base64URLEncode(src, length: src.count, &out)
/// expect(n == 3 && out[0] == 'a' && out[1] == 'G' && out[2] == 'k')
/// ```
proven mod al.std.http.auth

use al.std.core.bytes
use al.std.crypto.constant_time
use al.std.crypto.hmac
use al.std.encoding.base64
use al.std.text.substring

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
            if o + 4 > out.count { return out.count + 1 }
            let v: u32 = ((src[i] as u32) << 16) | ((src[i + 1] as u32) << 8) | (src[i + 2] as u32)
            out[o] = Base64.symbol((v >> 18) & 63, url: true)
            out[o + 1] = Base64.symbol((v >> 12) & 63, url: true)
            out[o + 2] = Base64.symbol((v >> 6) & 63, url: true)
            out[o + 3] = Base64.symbol(v & 63, url: true)
            i += 3
            o += 4
        }
        let rem: usize = n - i
        if rem == 1 {
            if o + 2 > out.count { return out.count + 1 }
            let v: u32 = (src[i] as u32) << 16
            out[o] = Base64.symbol((v >> 18) & 63, url: true)
            out[o + 1] = Base64.symbol((v >> 12) & 63, url: true)
            return o + 2
        }
        if rem == 2 {
            if o + 3 > out.count { return out.count + 1 }
            let v: u32 = ((src[i] as u32) << 16) | ((src[i + 1] as u32) << 8)
            out[o] = Base64.symbol((v >> 18) & 63, url: true)
            out[o + 1] = Base64.symbol((v >> 12) & 63, url: true)
            out[o + 2] = Base64.symbol((v >> 6) & 63, url: true)
            return o + 3
        }
        o
    }

    private static fun decodeQuad(_ src: Span<u8>, at i: usize, out: inout Span<u8>, at o: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && o <= 1_000_000_000 && i + 4 <= src.count && o + 3 <= out.count
    } {
        let a: u32 = Base64.value(src[i], url: true)
        let b: u32 = Base64.value(src[i + 1], url: true)
        let c: u32 = Base64.value(src[i + 2], url: true)
        let d: u32 = Base64.value(src[i + 3], url: true)
        if a >= 64 || b >= 64 || c >= 64 || d >= 64 { return false }
        let v: u32 = (a << 18) | (b << 12) | (c << 6) | d
        out[o] = ((v >> 16) & 0xFF) as u8
        out[o + 1] = ((v >> 8) & 0xFF) as u8
        out[o + 2] = (v & 0xFF) as u8
        true
    }

    /// Decodes trailing 2- or 3-char Base64URL block with RFC 4648 §3.5 canonical zero pad-bits check.
    private static fun decodeTail(_ src: Span<u8>, at i: usize, rem: usize, out: inout Span<u8>, at o: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i <= 1_000_000_000 && rem <= 3 && i + rem <= src.count && o <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if rem == 0 { return o }
        if rem == 1 { return out.count + 1 }
        let a: u32 = Base64.value(src[i], url: true)
        let b: u32 = Base64.value(src[i + 1], url: true)
        if a >= 64 || b >= 64 { return out.count + 1 }
        if rem == 2 {
            if o >= out.count || (b & 0x0F) != 0 { return out.count + 1 }
            out[o] = (((a << 2) | (b >> 4)) & 0xFF) as u8
            return o + 1
        }
        let c: u32 = Base64.value(src[i + 2], url: true)
        if c >= 64 || (c & 0x03) != 0 || o + 2 > out.count { return out.count + 1 }
        let v: u32 = (a << 18) | (b << 12) | (c << 6)
        out[o] = ((v >> 16) & 0xFF) as u8
        out[o + 1] = ((v >> 8) & 0xFF) as u8
        o + 2
    }

    /// Decodes RFC 4648 §5 Base64URL `src[start..end)` (optional `=` padding stripped) into `out`.
    /// Returns decoded byte count, or `out.count + 1` on invalid characters / non-canonical pad bits / overflow.
    pub static fun base64URLDecode(_ src: Span<u8>, start: usize, end limit: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= src.count && src.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var e: usize = limit
        while e > start && src[e - 1] == '=' invariant e >= start && e <= limit limit e - start + 1 { e -= 1 }
        var i: usize = start
        var o: usize = 0
        while i + 4 <= e invariant i >= start && i <= e && o <= out.count limit e - i + 1 {
            if o + 3 > out.count || !HTTPAuth.decodeQuad(src, at: i, &out, at: o) { return out.count + 1 }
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
        if limit - start < 8 || header[start + 6] != ' ' { return limit + 1 }
        let scheme: Span<u8> = b"bearer"
        for i in 0..6 {
            if (header[start + i] | 32) != scheme[i] { return limit + 1 }
        }
        start + 7
    }

    /// Zero-copy `Bearer <token>` extractor returning the borrowed token `Substring`, or `nil` if absent/empty.
    pub static fun extractBearer(_ header: Span<u8>) -> Substring?
    spec { effects no_alloc, no_recursion; requires header.count <= 1_000_000_000 } {
        let tokStart: usize = HTTPAuth.bearerTokenStart(header, start: 0, end: header.count)
        tokStart <= header.count ? Substring.fromRange(header, from: tokStart, to: header.count) : nil
    }

    /// Constant-time equality over two 32-byte digests backed by `ConstantTime.equalBytes` (compiler barrier, zero early exit).
    pub static fun constantTimeEquals32(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 32 && b.count >= 32
    } {
        ConstantTime.equalBytes(a[0..32], b[0..32])
    }

    private static fun findDot(_ buf: Span<u8>, from start: usize, end limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= limit
    } {
        var p: usize = start
        while p < limit && buf[p] != '.' invariant p >= start && p <= limit limit limit - p + 1 { p += 1 }
        p
    }

    private static fun failJWT(_ status: u32) -> JWTVerifyResult spec { effects no_alloc, no_recursion } {
        JWTVerifyResult(status: status, payloadStart: 0, payloadEnd: 0)
    }

    /// Verifies an RFC 7519 HS256 JWT `token[start..end)` (signing input <= 448 bytes) against `secret`
    /// in constant time using `std.crypto.hmac.HMACSHA256.verify` (zeroizes key & signature buffers).
    /// On success (`status == JWTVerifyStatus.ok`), returns the Base64URL payload slice `[payloadStart..payloadEnd)`.
    pub static fun verifyHS256(_ token: Span<u8>, start: usize, end limit: usize, secret: Span<u8>) -> JWTVerifyResult
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= token.count && token.count <= 65_536 && secret.count <= 65_536
    } {
        let dot1: usize = HTTPAuth.findDot(token, from: start, end: limit)
        if dot1 >= limit { return HTTPAuth.failJWT(JWTVerifyStatus.malformedToken) }
        let dot2: usize = HTTPAuth.findDot(token, from: dot1 + 1, end: limit)
        if dot2 >= limit || dot2 == dot1 + 1 || dot2 + 1 >= limit || HTTPAuth.findDot(token, from: dot2 + 1, end: limit) != limit {
            return HTTPAuth.failJWT(JWTVerifyStatus.malformedToken)
        }
        let signingLen: usize = dot2 - start
        if signingLen > 448 { return HTTPAuth.failJWT(JWTVerifyStatus.malformedToken) }
        var sigBytes = Span<u8>(stack: 64)
        let sigLen: usize = HTTPAuth.base64URLDecode(token, start: dot2 + 1, end: limit, &sigBytes)
        if sigLen != 32 {
            ConstantTime.wipe(&sigBytes)
            return HTTPAuth.failJWT(JWTVerifyStatus.invalidSignatureEncoding)
        }
        let signingInput: Span<u8> = token[start..dot2]
        let verified: bool = HMACSHA256.verify(secret, signingInput[0..signingLen], expectedTag: sigBytes[0..32])
        ConstantTime.wipe(&sigBytes)
        verified ? JWTVerifyResult(status: JWTVerifyStatus.ok, payloadStart: dot1 + 1, payloadEnd: dot2) : HTTPAuth.failJWT(JWTVerifyStatus.signatureMismatch)
    }
}

test "HTTPAuth extracts Bearer token, round-trips Base64URL, and verifies HS256 JWT in constant time" {
    let hdr: Span<u8> = "bearer abc.def.ghi"
    let ts: usize = HTTPAuth.bearerTokenStart(hdr, start: 0, end: hdr.count)
    var bearerOk = false
    if let tokSub: Substring = HTTPAuth.extractBearer(hdr) { bearerOk = tokSub == "abc.def.ghi" }
    let raw: Span<u8> = #"{"sub":42}"#
    var b64 = Span<u8>(stack: 32)
    let encLen: usize = HTTPAuth.base64URLEncode(raw, length: raw.count, &b64)
    var dec = Span<u8>(stack: 32)
    let decLen: usize = HTTPAuth.base64URLDecode(b64, start: 0, end: encLen, &dec)
    let prefix: Span<u8> = "eyJhbGciOiJIUzI1NiJ9."
    var tok = Span<u8>(stack: 128)
    let _c1: usize = Bytes.copy(prefix, from: 0, &tok, at: 0, count: prefix.count)
    let _c2: usize = Bytes.copy(b64, from: 0, &tok, at: prefix.count, count: encLen)
    let signingLen: usize = prefix.count + encLen
    let secret: Span<u8> = "twelve-dollar-secret"
    var mac = Span<u8>(stack: 32)
    HMACSHA256.mac(secret, tok[0..signingLen], &mac)
    tok[signingLen] = '.'
    var sigEnc = Span<u8>(stack: 64)
    let sigEncLen: usize = HTTPAuth.base64URLEncode(mac, length: 32, &sigEnc)
    let _c3: usize = Bytes.copy(sigEnc, from: 0, &tok, at: signingLen + 1, count: sigEncLen)
    let totalLen: usize = signingLen + 1 + sigEncLen
    let okRes: JWTVerifyResult = HTTPAuth.verifyHS256(tok, start: 0, end: totalLen, secret: secret)
    tok[totalLen - 1] = tok[totalLen - 1] == 'A' ? 'B' : 'A'
    let badRes: JWTVerifyResult = HTTPAuth.verifyHS256(tok, start: 0, end: totalLen, secret: secret)
    expect(ts == 7 && bearerOk && decLen == raw.count && Bytes.equals(dec, at: 0, len: decLen, raw))
    expect(okRes.status == JWTVerifyStatus.ok && okRes.payloadStart == prefix.count && okRes.payloadEnd == signingLen)
    expect(badRes.status == JWTVerifyStatus.signatureMismatch)
}

test "HTTPAuth rejects non-Bearer schemes, malformed JWT segment counts & invalid signature encoding" {
    let basicHdr: Span<u8> = "Basic dXNlcjpwYXNz"
    expect(HTTPAuth.bearerTokenStart(basicHdr, start: 0, end: basicHdr.count) > basicHdr.count && HTTPAuth.extractBearer(basicHdr) == nil)

    let secret: Span<u8> = "test-secret"
    let twoPart: Span<u8> = "abc.def"
    let fourPart: Span<u8> = "a.b.c.d"
    let shortSig: Span<u8> = "eyJhbGciOiJIUzI1NiJ9.e30.AAAA"
    expect(HTTPAuth.verifyHS256(twoPart, start: 0, end: twoPart.count, secret: secret).status == JWTVerifyStatus.malformedToken)
    expect(HTTPAuth.verifyHS256(fourPart, start: 0, end: fourPart.count, secret: secret).status == JWTVerifyStatus.malformedToken)
    expect(HTTPAuth.verifyHS256(shortSig, start: 0, end: shortSig.count, secret: secret).status == JWTVerifyStatus.invalidSignatureEncoding)
}
