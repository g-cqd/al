draft mod src.app.jwt

use al.std.core.bytes
use al.std.core.tape
use al.std.http.auth
use al.std.encoding.json.json
use al.std.encoding.json.query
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
    private static fun fail(_ code: u32) -> AuthResult {
        AuthResult(code: code, userId: 0, nameLength: 0)
    }

    /// Verifies `Authorization` value `rx[off..off+len)` using `secret`, writing the `username` claim into `nameOut`.
    /// `work` (>= 1024 bytes) holds decoded header/payload JSON and scratch.
    pub static fun verify(_ rx: Span<u8>, off: usize, len: usize, _ secret: Span<u8>, work: inout Span<u8>, nameOut: inout Span<u8>) -> AuthResult {
        let end: usize = off + len
        if end > rx.count || work.count < 1024 { return Jwt.fail(2) }
        // SPEC: "Bearer " (exact prefix)
        if len < 8 || !AppBytes.hasPrefix(rx, off: off, len: len, "Bearer ") { return Jwt.fail(1) }
        let tokStart: usize = off + 7
        let vr: JWTVerifyResult = HTTPAuth.verifyHS256(rx, start: tokStart, end: end, secret: secret)
        if vr.status != JWTVerifyStatus.ok { return Jwt.fail(2) }

        var hdrBuf: Span<u8> = work[0..256]
        var payBuf: Span<u8> = work[256..768]
        var scratch: Span<u8> = work[768..1024]
        let hdrEnd: usize = vr.payloadStart - 1
        let hdrLen: usize = HTTPAuth.base64URLDecode(rx, start: tokStart, end: hdrEnd, inout hdrBuf)
        if hdrLen > hdrBuf.count || hdrLen == 0 { return Jwt.fail(2) }

        var tape = Span<u64>(capacity: 64)
        var stack = Span<u32>(capacity: 16)
        let hr: u64 = JSONTape.parse(hdrBuf, length: hdrLen, inout tape, inout stack, maxDepth: 4)
        if (hr >> 32) != JSONStatus.ok || TapeSlot.tag(tape[0]) != 5 { return Jwt.fail(2) }
        let algNode: usize = JSONQuery.member(hdrBuf, tape, object: 0, "alg", length: 3, inout scratch)
        if algNode == JSONQuery.none || TapeSlot.tag(tape[algNode]) != 4 { return Jwt.fail(2) }
        let algStart: usize = TapeSlot.low(tape[algNode]) as usize
        let algLen: usize = TapeSlot.length(tape[algNode]) as usize
        let algDec: usize = JSONString.unescape(hdrBuf, start: algStart, end: algStart + algLen, inout scratch)
        if algDec > scratch.count || !Bytes.equals(scratch, at: 0, len: algDec, "HS256") { return Jwt.fail(2) }

        let payLen: usize = HTTPAuth.base64URLDecode(rx, start: vr.payloadStart, end: vr.payloadEnd, inout payBuf)
        if payLen > payBuf.count || payLen == 0 { return Jwt.fail(2) }
        let pr: u64 = JSONTape.parse(payBuf, length: payLen, inout tape, inout stack, maxDepth: 4)
        if (pr >> 32) != JSONStatus.ok || TapeSlot.tag(tape[0]) != 5 { return Jwt.fail(2) }

        let now: i64 = Clock.unixSeconds()
        let expNode: usize = JSONQuery.member(payBuf, tape, object: 0, "exp", length: 3, inout scratch)
        if expNode == JSONQuery.none || JSONQuery.integerStatus(payBuf, tape, index: expNode) != 0 { return Jwt.fail(2) }
        if JSONQuery.integerValue(payBuf, tape, index: expNode) <= now { return Jwt.fail(2) }
        let nbfNode: usize = JSONQuery.member(payBuf, tape, object: 0, "nbf", length: 3, inout scratch)
        if nbfNode != JSONQuery.none {
            if JSONQuery.integerStatus(payBuf, tape, index: nbfNode) != 0 { return Jwt.fail(2) }
            if JSONQuery.integerValue(payBuf, tape, index: nbfNode) > now { return Jwt.fail(2) }
        }

        let subNode: usize = JSONQuery.member(payBuf, tape, object: 0, "sub", length: 3, inout scratch)
        if subNode == JSONQuery.none || TapeSlot.tag(tape[subNode]) != 4 { return Jwt.fail(3) }
        let subStart: usize = TapeSlot.low(tape[subNode]) as usize
        let subLen: usize = TapeSlot.length(tape[subNode]) as usize
        let subDec: usize = JSONString.unescape(payBuf, start: subStart, end: subStart + subLen, inout scratch)
        if subDec > scratch.count { return Jwt.fail(3) }
        let uid: i64 = AppBytes.parsePositive(scratch, off: 0, len: subDec)
        if uid <= 0 { return Jwt.fail(3) }

        let userNode: usize = JSONQuery.member(payBuf, tape, object: 0, "username", length: 8, inout scratch)
        if userNode == JSONQuery.none || TapeSlot.tag(tape[userNode]) != 4 { return Jwt.fail(3) }
        let uStart: usize = TapeSlot.low(tape[userNode]) as usize
        let uLen: usize = TapeSlot.length(tape[userNode]) as usize
        let nameLen: usize = JSONString.unescape(payBuf, start: uStart, end: uStart + uLen, inout nameOut)
        if nameLen > nameOut.count { return Jwt.fail(3) }
        AuthResult(code: 0, userId: uid, nameLength: nameLen)
    }
}
