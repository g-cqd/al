draft mod src.app.api

use al.std.core.bytes
use al.std.core.tape
use al.std.http.auth
use al.std.http.types
use al.std.encoding.json.json
use al.std.encoding.json.query
use al.std.time.clock
use src.app.bytes
use src.app.jwt
use src.app.sqlite

/// The $12-server-challenge API (SPEC.md): /health, /feed, /posts/:id, POST /posts, POST /posts/:id/like.
///
/// `ctx` (per worker thread): `[0]=db, [1]=feed, [2]=post, [3]=insertPost, [4]=postExists, [5]=insertLike, [6]=health, [7]=startUnixSec`.
/// `info`: `[0]=method, [1]=pathOffset, [2]=pathLength, [3]=version, [4]=keepAlive, [5]=bodyOffset, [6]=bodyLength, [7]=headerCount`.
/// `work` (>= 40_960 bytes): response body builder, column temp, request-body temp, username, JWT scratch.
pub struct Api {
    private static fun putStatusLine(tx: inout Span<u8>, at pos: usize, _ status: u16) -> usize {
        let s200: Span<u8> = " 200 OK\r\n"
        let s201: Span<u8> = " 201 Created\r\n"
        let s400: Span<u8> = " 400 Bad Request\r\n"
        let s401: Span<u8> = " 401 Unauthorized\r\n"
        let s404: Span<u8> = " 404 Not Found\r\n"
        let s503: Span<u8> = " 503 Service Unavailable\r\n"
        let s500: Span<u8> = " 500 Internal Server Error\r\n"
        if status == 200 { return AppBytes.put(inout tx, at: pos, s200) }
        if status == 201 { return AppBytes.put(inout tx, at: pos, s201) }
        if status == 400 { return AppBytes.put(inout tx, at: pos, s400) }
        if status == 401 { return AppBytes.put(inout tx, at: pos, s401) }
        if status == 404 { return AppBytes.put(inout tx, at: pos, s404) }
        if status == 503 { return AppBytes.put(inout tx, at: pos, s503) }
        AppBytes.put(inout tx, at: pos, s500)
    }

    /// Writes status line + headers + `body[0..bodyLength)` at `tx[at..)`. Returns the new cursor.
    private static fun respond(tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16, _ body: Span<u8>, bodyLength: usize, _ date29: Span<u8>) -> usize {
        if start + bodyLength + 256 > tx.count {
            let tooBig: Span<u8> = "HTTP/1.1 500 Internal Server Error\r\nContent-Type: application/json\r\nContent-Length: 35\r\nConnection: close\r\n\r\n{\"error\":\"internal server error\"}\n"
            return AppBytes.put(inout tx, at: start, tooBig)
        }
        var p: usize = start
        let v10: Span<u8> = "HTTP/1.0"
        let v11: Span<u8> = "HTTP/1.1"
        if version == 1 { p = AppBytes.put(inout tx, at: p, v10) } else { p = AppBytes.put(inout tx, at: p, v11) }
        p = Api.putStatusLine(inout tx, at: p, status)
        let ct: Span<u8> = "Content-Type: application/json\r\nContent-Length: "
        p = AppBytes.put(inout tx, at: p, ct)
        p = AppBytes.putInt(inout tx, at: p, bodyLength as i64)
        let dh: Span<u8> = "\r\nDate: "
        p = AppBytes.put(inout tx, at: p, dh)
        let _dc: usize = Bytes.copy(date29, from: 0, inout tx, at: p, count: 29)
        p = p + 29
        let crlf: Span<u8> = "\r\n"
        p = AppBytes.put(inout tx, at: p, crlf)
        if !keepAlive {
            let cc: Span<u8> = "Connection: close\r\n"
            p = AppBytes.put(inout tx, at: p, cc)
        }
        p = AppBytes.put(inout tx, at: p, crlf)
        let _bc: usize = Bytes.copy(body, from: 0, inout tx, at: p, count: bodyLength)
        p + bodyLength
    }

    private static fun respondError(tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16, _ message: Span<u8>, _ date29: Span<u8>, out: inout Span<u8>) -> usize {
        var n: usize = 0
        let a: Span<u8> = "{\"error\":\""
        let b: Span<u8> = "\"}"
        n = AppBytes.put(inout out, at: n, a)
        n = AppBytes.put(inout out, at: n, message)
        n = AppBytes.put(inout out, at: n, b)
        Api.respond(inout tx, at: start, version: version, keepAlive: keepAlive, status: status, out, bodyLength: n, date29)
    }

    private static fun putText(out: inout Span<u8>, at pos: usize, _ stmt: u64, col: i32, tmp: inout Span<u8>) -> usize {
        let n: usize = Sqlite.columnText(stmt, col: col, inout tmp)
        JSONString.appendEscaped(inout out, at: pos, tmp, length: n)
    }

    /// `{"id":N,"body":"…","created_at":"…","author":"…","like_count":N}` from the current row of a post SELECT.
    private static fun putPost(out: inout Span<u8>, at start: usize, _ stmt: u64, tmp: inout Span<u8>) -> usize {
        var p: usize = start
        let k1: Span<u8> = "{\"id\":"
        let k2: Span<u8> = ",\"body\":\""
        let k3: Span<u8> = "\",\"created_at\":\""
        let k4: Span<u8> = "\",\"author\":\""
        let k5: Span<u8> = "\",\"like_count\":"
        let k6: Span<u8> = "}"
        p = AppBytes.put(inout out, at: p, k1)
        p = AppBytes.putInt(inout out, at: p, Sqlite.columnInt(stmt, col: 0))
        p = AppBytes.put(inout out, at: p, k2)
        p = Api.putText(inout out, at: p, stmt, col: 1, inout tmp)
        p = AppBytes.put(inout out, at: p, k3)
        p = Api.putText(inout out, at: p, stmt, col: 2, inout tmp)
        p = AppBytes.put(inout out, at: p, k4)
        p = Api.putText(inout out, at: p, stmt, col: 3, inout tmp)
        p = AppBytes.put(inout out, at: p, k5)
        p = AppBytes.putInt(inout out, at: p, Sqlite.columnInt(stmt, col: 4))
        AppBytes.put(inout out, at: p, k6)
    }

    private static fun health(_ ctx: Span<u64>, version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize, out: inout Span<u8>) -> usize {
        let rc: i32 = Sqlite.step(ctx[6])
        Sqlite.reset(ctx[6])
        if rc != Sqlite.rowCode {
            let m: Span<u8> = "{\"status\":\"degraded\",\"db\":\"unreachable\",\"error\":\"select 1 failed\"}"
            let n: usize = AppBytes.put(inout out, at: 0, m)
            return Api.respond(inout tx, at: start, version: version, keepAlive: keepAlive, status: 503, out, bodyLength: n, date29)
        }
        var up: i64 = Clock.unixSeconds() - (ctx[7] as i64)
        if up < 0 { up = 0 }
        let a: Span<u8> = "{\"status\":\"ok\",\"db\":\"ok\",\"uptime_s\":"
        let b: Span<u8> = "}"
        var n: usize = AppBytes.put(inout out, at: 0, a)
        n = AppBytes.putInt(inout out, at: n, up)
        n = AppBytes.put(inout out, at: n, b)
        Api.respond(inout tx, at: start, version: version, keepAlive: keepAlive, status: 200, out, bodyLength: n, date29)
    }

    /// Writes status line + headers + copies SQLite column `col` straight into `tx[p..)` (zero intermediate buffer copy).
    private static fun respondColumn(tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16, stmt: u64, col: i32, bodyLength: usize, _ date29: Span<u8>) -> usize {
        if start + bodyLength + 256 > tx.count {
            let tooBig: Span<u8> = "HTTP/1.1 500 Internal Server Error\r\nContent-Type: application/json\r\nContent-Length: 35\r\nConnection: close\r\n\r\n{\"error\":\"internal server error\"}\n"
            return AppBytes.put(inout tx, at: start, tooBig)
        }
        var p: usize = start
        let v10: Span<u8> = "HTTP/1.0"
        let v11: Span<u8> = "HTTP/1.1"
        if version == 1 { p = AppBytes.put(inout tx, at: p, v10) } else { p = AppBytes.put(inout tx, at: p, v11) }
        p = Api.putStatusLine(inout tx, at: p, status)
        let ct: Span<u8> = "Content-Type: application/json\r\nContent-Length: "
        p = AppBytes.put(inout tx, at: p, ct)
        p = AppBytes.putInt(inout tx, at: p, bodyLength as i64)
        let dh: Span<u8> = "\r\nDate: "
        p = AppBytes.put(inout tx, at: p, dh)
        let _dc: usize = Bytes.copy(date29, from: 0, inout tx, at: p, count: 29)
        p = p + 29
        let crlf: Span<u8> = "\r\n"
        p = AppBytes.put(inout tx, at: p, crlf)
        if !keepAlive {
            let cc: Span<u8> = "Connection: close\r\n"
            p = AppBytes.put(inout tx, at: p, cc)
        }
        p = AppBytes.put(inout tx, at: p, crlf)
        let copied: usize = Sqlite.columnCopyInto(stmt, col: col, inout tx, at: p)
        p + copied
    }

    private static fun feed(_ ctx: Span<u64>, version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize, out: inout Span<u8>, tmp: inout Span<u8>) -> usize {
        let stmt: u64 = ctx[1]
        if Sqlite.step(stmt) == Sqlite.rowCode {
            let n: usize = Sqlite.columnBytes(stmt, col: 0)
            if n > 0 {
                let end: usize = Api.respondColumn(inout tx, at: start, version: version, keepAlive: keepAlive, status: 200, stmt: stmt, col: 0, bodyLength: n, date29)
                Sqlite.reset(stmt)
                return end
            }
        }
        Sqlite.reset(stmt)
        let empty: Span<u8> = "{\"posts\":[]}"
        Api.respond(inout tx, at: start, version: version, keepAlive: keepAlive, status: 200, empty, bodyLength: empty.count, date29)
    }

    private static fun getPost(_ ctx: Span<u64>, id: i64, version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize, out: inout Span<u8>, tmp: inout Span<u8>) -> usize {
        let stmt: u64 = ctx[2]
        Sqlite.bindInt(stmt, index: 1, id)
        if Sqlite.step(stmt) != Sqlite.rowCode {
            Sqlite.reset(stmt)
            let m: Span<u8> = "post not found"
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 404, m, date29, inout out)
        }
        let n: usize = Sqlite.columnBytes(stmt, col: 0)
        let end: usize = Api.respondColumn(inout tx, at: start, version: version, keepAlive: keepAlive, status: 200, stmt: stmt, col: 0, bodyLength: n, date29)
        Sqlite.reset(stmt)
        end
    }

    private static fun authFailure(_ code: u32, version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize, out: inout Span<u8>) -> usize {
        let m1: Span<u8> = "missing bearer token"
        let m2: Span<u8> = "invalid or expired token"
        let m3: Span<u8> = "invalid token payload"
        let m: Span<u8> = code == 1 ? m1 : (code == 2 ? m2 : m3)
        Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 401, m, date29, inout out)
    }

    /// Finds the `Authorization` header value; returns `(offset << 32) | length`, or `0xFFFF_FFFF_FFFF_FFFF` if absent.
    private static fun findAuthorization(_ rx: Span<u8>, _ headers: Span<u64>, count: usize) -> u64 {
        let name: Span<u8> = "authorization"
        for i in 0..count {
            if i >= headers.count { break }
            let e: u64 = headers[i]
            let nl: usize = ((e >> 20) & 0xFFF) as usize
            let no: usize = (e & 0xF_FFFF) as usize
            if AppBytes.equalsIgnoreCase(rx, off: no, len: nl, name) {
                let vo: u64 = (e >> 32) & 0xF_FFFF
                let vl: u64 = (e >> 52) & 0xFFF
                return (vo << 32) | vl
            }
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    private static fun like(_ ctx: Span<u64>, id: i64, userId: i64, version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize, out: inout Span<u8>) -> usize {
        let ins: u64 = ctx[5]
        Sqlite.bindInt(ins, index: 1, userId)
        Sqlite.bindInt(ins, index: 2, id)
        let rc: i32 = Sqlite.step(ins)
        Sqlite.reset(ins)
        if rc != Sqlite.doneCode {
            let m: Span<u8> = "internal server error"
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 500, m, date29, inout out)
        }
        var already: bool = false
        if Sqlite.changes(ctx[0]) == 0 {
            let exists: u64 = ctx[4]
            Sqlite.bindInt(exists, index: 1, id)
            let found: bool = Sqlite.step(exists) == Sqlite.rowCode
            Sqlite.reset(exists)
            if !found {
                let m: Span<u8> = "post not found"
                return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 404, m, date29, inout out)
            }
            already = true
        }
        let a: Span<u8> = "{\"liked\":true,\"already_liked\":"
        let t: Span<u8> = "true"
        let f: Span<u8> = "false"
        let c: Span<u8> = ",\"post_id\":"
        let d: Span<u8> = "}"
        var n: usize = AppBytes.put(inout out, at: 0, a)
        n = AppBytes.put(inout out, at: n, already ? t : f)
        n = AppBytes.put(inout out, at: n, c)
        n = AppBytes.putInt(inout out, at: n, id)
        n = AppBytes.put(inout out, at: n, d)
        Api.respond(inout tx, at: start, version: version, keepAlive: keepAlive, status: already ? 200 : 201, out, bodyLength: n, date29)
    }

    private static fun createPost(_ rx: Span<u8>, _ info: Span<u64>, _ ctx: Span<u64>, userId: i64, nameLength: usize, version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize, out: inout Span<u8>, tmp: inout Span<u8>, bodyBuf: inout Span<u8>, _ nameBuf: Span<u8>) -> usize {
        let bodyOff: usize = info[5] as usize
        let bodyLen: usize = info[6] as usize
        var tape = Span<u64>(capacity: 64)
        var stack = Span<u32>(capacity: 16)
        let pr: u64 = bodyLen > 0 ? JSONTape.parse(rx[bodyOff..(bodyOff + bodyLen)], length: bodyLen, inout tape, inout stack, maxDepth: 8) : ((JSONStatus.invalid as u64) << 32)
        if (pr >> 32) != JSONStatus.ok {
            let m: Span<u8> = "malformed JSON body"
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, m, date29, inout out)
        }
        let bodySlice: Span<u8> = rx[bodyOff..(bodyOff + bodyLen)]
        let bodyNode: usize = TapeSlot.tag(tape[0]) == 5 ? JSONQuery.member(bodySlice, tape, object: 0, "body", length: 4, inout tmp) : JSONQuery.none
        let required: Span<u8> = "body is required"
        if bodyNode == JSONQuery.none || TapeSlot.tag(tape[bodyNode]) != 4 {
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, required, date29, inout out)
        }
        let bStart: usize = TapeSlot.low(tape[bodyNode]) as usize
        let bLen: usize = TapeSlot.length(tape[bodyNode]) as usize
        let rawLen: usize = JSONString.unescape(bodySlice, start: bStart, end: bStart + bLen, inout bodyBuf)
        if rawLen > bodyBuf.count {
            let m: Span<u8> = "body must be at most 500 characters"
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, m, date29, inout out)
        }
        // trim ASCII whitespace
        var s: usize = 0
        var e: usize = rawLen
        for s < e && (bodyBuf[s] == 32 || bodyBuf[s] == 9 || bodyBuf[s] == 10 || bodyBuf[s] == 13) limit e - s { s = s + 1 }
        for e > s && (bodyBuf[e - 1] == 32 || bodyBuf[e - 1] == 9 || bodyBuf[e - 1] == 10 || bodyBuf[e - 1] == 13) limit e - s { e = e - 1 }
        if e == s {
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, required, date29, inout out)
        }
        var chars: usize = 0
        for i in s..e {
            if (bodyBuf[i] & 0xC0) != 0x80 { chars = chars + 1 }
        }
        if chars > 500 {
            let m: Span<u8> = "body must be at most 500 characters"
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, m, date29, inout out)
        }
        let trimmed: Span<u8> = bodyBuf[s..e]
        let ins: u64 = ctx[3]
        Sqlite.bindInt(ins, index: 1, userId)
        Sqlite.bindText(ins, index: 2, trimmed, n: e - s)
        if Sqlite.step(ins) != Sqlite.rowCode {
            Sqlite.reset(ins)
            let m: Span<u8> = "internal server error"
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 500, m, date29, inout out)
        }
        let a: Span<u8> = "{\"post\":{\"id\":"
        let b: Span<u8> = ",\"body\":\""
        let c: Span<u8> = "\",\"created_at\":\""
        let d: Span<u8> = "\",\"author\":\""
        let f: Span<u8> = "\",\"like_count\":0}}"
        var n: usize = AppBytes.put(inout out, at: 0, a)
        n = AppBytes.putInt(inout out, at: n, Sqlite.columnInt(ins, col: 0))
        n = AppBytes.put(inout out, at: n, b)
        n = JSONString.appendEscaped(inout out, at: n, trimmed, length: e - s)
        n = AppBytes.put(inout out, at: n, c)
        n = Api.putText(inout out, at: n, ins, col: 1, inout tmp)
        Sqlite.reset(ins)
        n = AppBytes.put(inout out, at: n, d)
        n = JSONString.appendEscaped(inout out, at: n, nameBuf, length: nameLength)
        n = AppBytes.put(inout out, at: n, f)
        Api.respond(inout tx, at: start, version: version, keepAlive: keepAlive, status: 201, out, bodyLength: n, date29)
    }

    /// Handles one parsed request; writes the full HTTP response at `tx[at..)` and returns the new cursor.
    pub static fun handle(_ rx: Span<u8>, _ info: Span<u64>, _ headers: Span<u64>, _ ctx: Span<u64>, _ secret: Span<u8>, work: inout Span<u8>, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize) -> usize {
        var out: Span<u8> = work[0..24_576]
        var tmp: Span<u8> = work[24_576..28_672]
        var bodyBuf: Span<u8> = work[28_672..36_864]
        var nameBuf: Span<u8> = work[36_864..37_120]
        var jwtWork: Span<u8> = work[37_120..38_144]
        let method: u64 = info[0]
        let version: u64 = info[3]
        let keepAlive: bool = info[4] != 0
        // path without query
        let pathOff: usize = info[1] as usize
        var pathLen: usize = info[2] as usize
        for i in 0..pathLen {
            if rx[pathOff + i] == 63 {
                pathLen = i
                break
            }
        }
        let isGet: bool = method == (HTTPMethod.get as u64)
        let isPost: bool = method == (HTTPMethod.post as u64)
        let notFound: Span<u8> = "not found"
        let badId: Span<u8> = "invalid post id"
        if isGet && AppBytes.equals(rx, off: pathOff, len: pathLen, "/feed") {
            return Api.feed(ctx, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out, inout tmp)
        }
        if isGet && AppBytes.equals(rx, off: pathOff, len: pathLen, "/health") {
            return Api.health(ctx, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out)
        }
        let prefix: Span<u8> = "/posts"
        if !AppBytes.hasPrefix(rx, off: pathOff, len: pathLen, prefix) {
            return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 404, notFound, date29, inout out)
        }
        if pathLen == 6 && isPost {
            // POST /posts — auth first
            let loc: u64 = Api.findAuthorization(rx, headers, count: info[7] as usize)
            var code: u32 = 1
            var userId: i64 = 0
            var nameLength: usize = 0
            if loc != 0xFFFF_FFFF_FFFF_FFFF {
                let r: AuthResult = Jwt.verify(rx, off: (loc >> 32) as usize, len: (loc & 0xFFFF_FFFF) as usize, secret, inout jwtWork, inout nameBuf)
                code = r.code
                userId = r.userId
                nameLength = r.nameLength
            }
            if code != 0 {
                return Api.authFailure(code, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out)
            }
            return Api.createPost(rx, info, ctx, userId: userId, nameLength: nameLength, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out, inout tmp, inout bodyBuf, nameBuf)
        }
        if pathLen > 7 && rx[pathOff + 6] == 47 {
            // /posts/<id> or /posts/<id>/like
            var slash: usize = pathLen
            for i in 7..pathLen {
                if rx[pathOff + i] == 47 {
                    slash = i
                    break
                }
            }
            if slash == pathLen && isGet {
                let id: i64 = AppBytes.parsePositive(rx, off: pathOff + 7, len: pathLen - 7)
                if id < 0 {
                    return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, badId, date29, inout out)
                }
                return Api.getPost(ctx, id: id, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out, inout tmp)
            }
            if slash < pathLen && isPost && AppBytes.equals(rx, off: pathOff + slash, len: pathLen - slash, "/like") {
                let loc: u64 = Api.findAuthorization(rx, headers, count: info[7] as usize)
                var code: u32 = 1
                var userId: i64 = 0
                if loc != 0xFFFF_FFFF_FFFF_FFFF {
                    let r: AuthResult = Jwt.verify(rx, off: (loc >> 32) as usize, len: (loc & 0xFFFF_FFFF) as usize, secret, inout jwtWork, inout nameBuf)
                    code = r.code
                    userId = r.userId
                }
                if code != 0 {
                    return Api.authFailure(code, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out)
                }
                let id: i64 = AppBytes.parsePositive(rx, off: pathOff + 7, len: slash - 7)
                if id < 0 {
                    return Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 400, badId, date29, inout out)
                }
                return Api.like(ctx, id: id, userId: userId, version: version, keepAlive: keepAlive, date29, inout tx, at: start, inout out)
            }
        }
        Api.respondError(inout tx, at: start, version: version, keepAlive: keepAlive, status: 404, notFound, date29, inout out)
    }
}
