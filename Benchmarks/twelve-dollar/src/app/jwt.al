/// HS256 JWT verification backed by `al.std.http.auth.HTTPAuth` and `al.std.encoding.json.json` (`proven`).
proven mod src.app.jwt

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.query
use al.std.http.auth
use al.std.time.clock
use src.app.bytes

/// Outcome of bearer-token authentication.
pub struct AuthResult {
    /// 0 = ok, 1 = missing bearer token, 2 = invalid or expired token, 3 = invalid token payload
    pub let code: u32
    pub let userId: i64
    /// Length of the username bytes written to the caller's `nameOut`.
    pub let nameLength: usize
}

/// HS256 JWT verification backed by `al.std.http.auth.HTTPAuth` and `al.std.encoding.json.json` (`JSONTape` + `JSONQuery`).
pub struct Jwt {
    private static fun fail(_ code: u32) -> AuthResult
    spec { effects no_alloc, no_recursion } {
        AuthResult(code: code, userId: 0, nameLength: 0)
    }

    private static fun verifyHeaderAlg(
        _ rx: Span<u8>, start: usize, end: usize,
        hdrBuf: inout Span<u8>, tape: inout Span<u64>, stack: inout Span<u32>, scratch: inout Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let hdrLen: usize = HTTPAuth.base64URLDecode(rx, start: start, end: end, &hdrBuf)
        if hdrLen > hdrBuf.count || hdrLen == 0 {
            return false
        }
        let hr: u64 = JSONTape.parse(hdrBuf[0..hdrLen], &tape, &stack, maxDepth: 4)
        if (hr >> 32) != JSONStatus.ok || TapeSlot.tag(tape[0]) != 5 {
            return false
        }
        let algNode: usize = JSONQuery.member(hdrBuf, tape, object: 0, b"alg", length: 3, &scratch)
        if algNode == JSONQuery.none || TapeSlot.tag(tape[algNode]) != 4 {
            return false
        }
        let algStart = TapeSlot.low(tape[algNode]) as usize
        let algLen = TapeSlot.length(tape[algNode]) as usize
        let algDec: usize = JSONString.unescape(hdrBuf, start: algStart, end: algStart +% algLen, &scratch)
        algDec <= scratch.count && Bytes.equals(scratch, at: 0, len: algDec, b"HS256")
    }

    private static fun verifyTimeClaims(_ payBuf: Span<u8>, _ tape: Span<u64>, scratch: inout Span<u8>) -> bool
    spec { effects io.clock, no_alloc, no_recursion } {
        let now: i64 = Clock.unixSeconds()
        let expNode: usize = JSONQuery.member(payBuf, tape, object: 0, b"exp", length: 3, &scratch)
        if expNode == JSONQuery.none || JSONQuery.integerStatus(payBuf, tape, index: expNode) != 0 {
            return false
        }
        if JSONQuery.integerValue(payBuf, tape, index: expNode) <= now {
            return false
        }
        let nbfNode: usize = JSONQuery.member(payBuf, tape, object: 0, b"nbf", length: 3, &scratch)
        if nbfNode != JSONQuery.none {
            if JSONQuery.integerStatus(payBuf, tape, index: nbfNode) != 0 {
                return false
            }
            if JSONQuery.integerValue(payBuf, tape, index: nbfNode) > now {
                return false
            }
        }
        true
    }

    private static fun extractIdentity(
        _ payBuf: Span<u8>, _ tape: Span<u64>, scratch: inout Span<u8>, nameOut: inout Span<u8>
    ) -> AuthResult
    spec { effects no_alloc, no_recursion } {
        let subNode: usize = JSONQuery.member(payBuf, tape, object: 0, b"sub", length: 3, &scratch)
        if subNode == JSONQuery.none || TapeSlot.tag(tape[subNode]) != 4 {
            return Jwt.fail(3)
        }
        let subStart = TapeSlot.low(tape[subNode]) as usize
        let subLen = TapeSlot.length(tape[subNode]) as usize
        let subDec: usize = JSONString.unescape(payBuf, start: subStart, end: subStart +% subLen, &scratch)
        if subDec > scratch.count {
            return Jwt.fail(3)
        }
        let uid: i64 = AppBytes.parsePositive(scratch, off: 0, len: subDec)
        if uid <= 0 {
            return Jwt.fail(3)
        }
        let userNode: usize = JSONQuery.member(payBuf, tape, object: 0, b"username", length: 8, &scratch)
        if userNode == JSONQuery.none || TapeSlot.tag(tape[userNode]) != 4 {
            return Jwt.fail(3)
        }
        let uStart = TapeSlot.low(tape[userNode]) as usize
        let uLen = TapeSlot.length(tape[userNode]) as usize
        let nameLen: usize = JSONString.unescape(payBuf, start: uStart, end: uStart +% uLen, &nameOut)
        if nameLen > nameOut.count {
            return Jwt.fail(3)
        }
        AuthResult(code: 0, userId: uid, nameLength: nameLen)
    }

    private static fun verifyDecodedParts(
        _ rx: Span<u8>, tokStart: usize, vr: JWTVerifyResult,
        work: inout Span<u8>, nameOut: inout Span<u8>
    ) -> AuthResult
    spec { effects io.clock, no_alloc, no_recursion; requires work.count >= 1024 } {
        var hdrBuf: Span<u8> = work[0..256]
        var payBuf: Span<u8> = work[256..768]
        var scratch: Span<u8> = work[768..1024]
        var tape = Span<u64>(stack: 64)
        var stack = Span<u32>(stack: 16)
        if !Jwt.verifyHeaderAlg(rx, start: tokStart, end: vr.payloadStart - 1, &hdrBuf, &tape, &stack, &scratch) {
            return Jwt.fail(2)
        }
        let payLen: usize = HTTPAuth.base64URLDecode(rx, start: vr.payloadStart, end: vr.payloadEnd, &payBuf)
        if payLen > payBuf.count || payLen == 0 {
            return Jwt.fail(2)
        }
        let pr: u64 = JSONTape.parse(payBuf[0..payLen], &tape, &stack, maxDepth: 4)
        if (pr >> 32) != JSONStatus.ok || TapeSlot.tag(tape[0]) != 5 {
            return Jwt.fail(2)
        }
        if !Jwt.verifyTimeClaims(payBuf, tape, &scratch) {
            return Jwt.fail(2)
        }
        Jwt.extractIdentity(payBuf, tape, &scratch, &nameOut)
    }

    /// Verifies `Authorization` value `rx[off..off+len)` using `secret`, writing the `username` claim into `nameOut`.
    /// `work` (`>= 1024` bytes) holds decoded header/payload JSON and scratch; strictly zero-heap (`no_alloc`).
    pub static fun verify(_ rx: Span<u8>, off: usize, len: usize, _ secret: Span<u8>, work: inout Span<u8>, nameOut: inout Span<u8>) -> AuthResult
    spec { effects io.clock, no_alloc, no_recursion } {
        if off > rx.count || len > rx.count - off || work.count < 1024 {
            return Jwt.fail(2)
        }
        if len < 8 || !AppBytes.hasPrefix(rx, off: off, len: len, b"Bearer ") {
            return Jwt.fail(1)
        }
        let tokStart: usize = off +% 7
        let vr: JWTVerifyResult = HTTPAuth.verifyHS256(rx, start: tokStart, end: off +% len, secret: secret)
        if vr.status != JWTVerifyStatus.ok {
            return Jwt.fail(2)
        }
        Jwt.verifyDecodedParts(rx, tokStart: tokStart, vr: vr, &work, &nameOut)
    }
}

test "Jwt rejects missing bearer prefix and malformed tokens zero-alloc" {
    var work = Span<u8>(stack: 1024)
    var nameOut = Span<u8>(stack: 64)
    let r1: AuthResult = Jwt.verify(b"Basic abc", off: 0, len: 9, b"secret", &work, &nameOut)
    let r2: AuthResult = Jwt.verify(b"Bearer not.a.jwt", off: 0, len: 16, b"secret", &work, &nameOut)
    expect(r1.code == 1 && r2.code == 2)
}
