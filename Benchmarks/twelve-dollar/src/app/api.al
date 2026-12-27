// style:disable:file parameter_count -- zero-alloc HTTP handler passing pre-sliced scratch arenas
/// The $12-server-challenge API (SPEC.md): `/health`, `/feed`, `/posts/:id`, `POST /posts`, `POST /posts/:id/like` (`proven`).
proven mod src.app.api

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.query
use al.std.http.types
use al.std.time.clock
use src.app.bytes
use src.app.jwt
use src.app.sqlite

/// `ctx` (per worker): `[0]=db, [1]=feed, [2]=post, [3]=insertPost, [4]=postExists, [5]=insertLike, [6]=health, [7]=startUnixSec`.
/// `info`: `[0]=method, [1]=pathOffset, [2]=pathLength, [3]=version, [4]=keepAlive, [5]=bodyOffset, [6]=bodyLength, [7]=headerCount`.
/// `work` (`>= 40_960` bytes): response body builder, column temp, request-body temp, username, JWT scratch.
pub struct Api {
    private static fun putStatusLine(tx: inout Span<u8>, at pos: usize, _ status: u16) -> usize
    spec { effects no_alloc, no_recursion } {
        switch status {
            case 200 { AppBytes.put(&tx, at: pos, b" 200 OK\r\n") }
            case 201 { AppBytes.put(&tx, at: pos, b" 201 Created\r\n") }
            case 400 { AppBytes.put(&tx, at: pos, b" 400 Bad Request\r\n") }
            case 401 { AppBytes.put(&tx, at: pos, b" 401 Unauthorized\r\n") }
            case 404 { AppBytes.put(&tx, at: pos, b" 404 Not Found\r\n") }
            case 503 { AppBytes.put(&tx, at: pos, b" 503 Service Unavailable\r\n") }
            default { AppBytes.put(&tx, at: pos, b" 500 Internal Server Error\r\n") }
        }
    }

    /// Writes HTTP status line + headers (`Content-Type`, `Content-Length`, `Date`, optional `Connection: close`) at `tx[start..)`.
    private static fun writeHeaders(
        tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16, bodyLength: usize, _ date29: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = AppBytes.put(&tx, at: start, version == 1 ? b"HTTP/1.0" : b"HTTP/1.1")
        p = Api.putStatusLine(&tx, at: p, status)
        p = AppBytes.put(&tx, at: p, b"Content-Type: application/json\r\nContent-Length: ")
        p = AppBytes.putInt(&tx, at: p, bodyLength as i64)
        p = AppBytes.put(&tx, at: p, b"\r\nDate: ")
        let _dc: usize = Bytes.copy(date29, from: 0, &tx, at: p, count: 29)
        p = p +% 29
        p = AppBytes.put(&tx, at: p, b"\r\n")
        if !keepAlive {
            p = AppBytes.put(&tx, at: p, b"Connection: close\r\n")
        }
        AppBytes.put(&tx, at: p, b"\r\n")
    }

    /// Writes status line + headers + `body[0..bodyLength)` at `tx[at..)`. Returns the new cursor.
    private static fun respond(
        tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16,
        _ body: Span<u8>, bodyLength: usize, _ date29: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if start > tx.count || bodyLength > tx.count - start || tx.count - start - bodyLength < 256 {
            let tooBig: Span<u8> = b"HTTP/1.1 500 Internal Server Error\r\nContent-Type: application/json\r\nContent-Length: 35\r\nConnection: close\r\n\r\n{\"error\":\"internal server error\"}\n"
            return AppBytes.put(&tx, at: start, tooBig)
        }
        let p: usize = Api.writeHeaders(&tx, at: start, version: version, keepAlive: keepAlive, status: status, bodyLength: bodyLength, date29)
        let _bc: usize = Bytes.copy(body, from: 0, &tx, at: p, count: bodyLength)
        p +% bodyLength
    }

    /// Writes status line + headers + copies SQLite column `col` straight into `tx[p..)` (zero intermediate copy).
    private static fun respondColumn(
        tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16,
        stmt: u64, col: i32, bodyLength: usize, _ date29: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if start > tx.count || bodyLength > tx.count - start || tx.count - start - bodyLength < 256 {
            let tooBig: Span<u8> = b"HTTP/1.1 500 Internal Server Error\r\nContent-Type: application/json\r\nContent-Length: 35\r\nConnection: close\r\n\r\n{\"error\":\"internal server error\"}\n"
            return AppBytes.put(&tx, at: start, tooBig)
        }
        let p: usize = Api.writeHeaders(&tx, at: start, version: version, keepAlive: keepAlive, status: status, bodyLength: bodyLength, date29)
        let copied: usize = Sqlite.columnCopyInto(stmt, col: col, &tx, at: p)
        p +% copied
    }

    private static fun respondError(
        tx: inout Span<u8>, at start: usize, version: u64, keepAlive: bool, status: u16,
        _ message: Span<u8>, _ date29: Span<u8>, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var n: usize = AppBytes.put(&out, at: 0, b"{\"error\":\"")
        n = AppBytes.put(&out, at: n, message)
        n = AppBytes.put(&out, at: n, b"\"}")
        Api.respond(&tx, at: start, version: version, keepAlive: keepAlive, status: status, out, bodyLength: n, date29)
    }

    private static fun putText(out: inout Span<u8>, at pos: usize, _ stmt: u64, col: i32, tmp: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let n: usize = Sqlite.columnText(stmt, col: col, &tmp)
        JSONString.appendEscaped(&out, at: pos, tmp, length: n)
    }

    private static fun health(
        _ ctx: Span<u64>, version: u64, keepAlive: bool, _ date29: Span<u8>,
        tx: inout Span<u8>, at start: usize, out: inout Span<u8>
    ) -> usize
    spec { effects io.clock, no_alloc, no_recursion; requires ctx.count >= 8 } {
        let rc: i32 = Sqlite.step(ctx[6])
        Sqlite.reset(ctx[6])
        if rc != Sqlite.rowCode {
            let m: Span<u8> = b"{\"status\":\"degraded\",\"db\":\"unreachable\",\"error\":\"select 1 failed\"}"
            let n: usize = AppBytes.put(&out, at: 0, m)
            return Api.respond(&tx, at: start, version: version, keepAlive: keepAlive, status: 503, out, bodyLength: n, date29)
        }
        var up: i64 = Clock.unixSeconds() - (ctx[7] as i64)
        if up < 0 { up = 0 }
        var n: usize = AppBytes.put(&out, at: 0, b"{\"status\":\"ok\",\"db\":\"ok\",\"uptime_s\":")
        n = AppBytes.putInt(&out, at: n, up)
        n = AppBytes.put(&out, at: n, b"}")
        Api.respond(&tx, at: start, version: version, keepAlive: keepAlive, status: 200, out, bodyLength: n, date29)
    }

    private static fun feed(
        _ ctx: Span<u64>, version: u64, keepAlive: bool, _ date29: Span<u8>,
        tx: inout Span<u8>, at start: usize
    ) -> usize
    spec { effects no_alloc, no_recursion; requires ctx.count >= 8 } {
        let stmt: u64 = ctx[1]
        if Sqlite.step(stmt) == Sqlite.rowCode {
            let n: usize = Sqlite.columnBytes(stmt, col: 0)
            if n > 0 {
                let end: usize = Api.respondColumn(&tx, at: start, version: version, keepAlive: keepAlive, status: 200, stmt: stmt, col: 0, bodyLength: n, date29)
                Sqlite.reset(stmt)
                return end
            }
        }
        Sqlite.reset(stmt)
        let empty: Span<u8> = b"{\"posts\":[]}"
        Api.respond(&tx, at: start, version: version, keepAlive: keepAlive, status: 200, empty, bodyLength: empty.count, date29)
    }

    private static fun getPost(
        _ ctx: Span<u64>, id: i64, version: u64, keepAlive: bool, _ date29: Span<u8>,
        tx: inout Span<u8>, at start: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires ctx.count >= 8 } {
        let stmt: u64 = ctx[2]
        Sqlite.bindInt(stmt, index: 1, id)
        if Sqlite.step(stmt) != Sqlite.rowCode {
            Sqlite.reset(stmt)
            return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 404, b"post not found", date29, &out)
        }
        let n: usize = Sqlite.columnBytes(stmt, col: 0)
        let end: usize = Api.respondColumn(&tx, at: start, version: version, keepAlive: keepAlive, status: 200, stmt: stmt, col: 0, bodyLength: n, date29)
        Sqlite.reset(stmt)
        end
    }

    private static fun authFailure(
        _ code: u32, version: u64, keepAlive: bool, _ date29: Span<u8>,
        tx: inout Span<u8>, at start: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let m: Span<u8> = code == 1 ? b"missing bearer token" : (code == 2 ? b"invalid or expired token" : b"invalid token payload")
        Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 401, m, date29, &out)
    }

    /// Finds the `Authorization` header value; returns `(offset << 32) | length`, or `0xFFFF_FFFF_FFFF_FFFF` if absent.
    private static fun findAuthorization(_ rx: Span<u8>, _ headers: Span<u64>, count: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        for i in 0..count {
            if i >= headers.count { break }
            let e: u64 = headers[i]
            let nl = ((e >> 20) & 0xFFF) as usize
            let no = (e & 0xF_FFFF) as usize
            if AppBytes.equalsIgnoreCase(rx, off: no, len: nl, b"authorization") {
                let vo: u64 = (e >> 32) & 0xF_FFFF
                let vl: u64 = (e >> 52) & 0xFFF
                return (vo << 32) | vl
            }
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    private static fun like(
        _ ctx: Span<u64>, id: i64, userId: i64, version: u64, keepAlive: bool, _ date29: Span<u8>,
        tx: inout Span<u8>, at start: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires ctx.count >= 8 } {
        let ins: u64 = ctx[5]
        Sqlite.bindInt(ins, index: 1, userId)
        Sqlite.bindInt(ins, index: 2, id)
        let rc: i32 = Sqlite.step(ins)
        Sqlite.reset(ins)
        if rc != Sqlite.doneCode {
            return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 500, b"internal server error", date29, &out)
        }
        var already = false
        if Sqlite.changes(ctx[0]) == 0 {
            let exists: u64 = ctx[4]
            Sqlite.bindInt(exists, index: 1, id)
            let found: bool = Sqlite.step(exists) == Sqlite.rowCode
            Sqlite.reset(exists)
            if !found {
                return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 404, b"post not found", date29, &out)
            }
            already = true
        }
        var n: usize = AppBytes.put(&out, at: 0, b"{\"liked\":true,\"already_liked\":")
        n = AppBytes.put(&out, at: n, already ? b"true" : b"false")
        n = AppBytes.put(&out, at: n, b",\"post_id\":")
        n = AppBytes.putInt(&out, at: n, id)
        n = AppBytes.put(&out, at: n, b"}")
        Api.respond(&tx, at: start, version: version, keepAlive: keepAlive, status: already ? 200 : 201, out, bodyLength: n, date29)
    }

    private static fun isAsciiWs(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == 32 || b == 9 || b == 10 || b == 13
    }

    private static fun trimAndCountPostBody(_ bodyBuf: Span<u8>, rawLen: usize, bounds: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires rawLen <= bodyBuf.count && bounds.count >= 2 } {
        var s: usize = 0
        var e: usize = rawLen
        while s < e && Api.isAsciiWs(bodyBuf[s]) limit rawLen +% 1 {
            s = s +% 1
        }
        while e > s && Api.isAsciiWs(bodyBuf[e - 1]) limit rawLen +% 1 {
            e = e - 1
        }
        if e == s { return 2 }
        var chars: usize = 0
        for i in s..e {
            if (bodyBuf[i] & 0xC0) != 0x80 { chars = chars +% 1 }
        }
        if chars > 500 { return 3 }
        bounds[0] = s
        bounds[1] = e
        0
    }

    /// Parses JSON `{"body": "..."}`, trims ASCII whitespace, validates `1..=500` UTF-8 codepoints.
    /// Returns `0` = ok (`bounds[0..2]` = `[s, e]`), `1` = malformed JSON, `2` = required, `3` = too long.
    private static fun extractPostBody(
        _ rx: Span<u8>, bodyOff: usize, bodyLen: usize,
        tmp: inout Span<u8>, bodyBuf: inout Span<u8>, bounds: inout Span<usize>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires bounds.count >= 2 } {
        if bodyLen == 0 || bodyOff > rx.count || bodyLen > rx.count - bodyOff { return 1 }
        var tape = Span<u64>(stack: 64)
        var stack = Span<u32>(stack: 16)
        let bodySlice: Span<u8> = rx[bodyOff..(bodyOff +% bodyLen)]
        let pr: u64 = JSONTape.parse(bodySlice, &tape, &stack, maxDepth: 8)
        if (pr >> 32) != JSONStatus.ok { return 1 }
        let bodyNode: usize = TapeSlot.tag(tape[0]) == 5 ? JSONQuery.member(bodySlice, tape, object: 0, b"body", length: 4, &tmp) : JSONQuery.none
        if bodyNode == JSONQuery.none || TapeSlot.tag(tape[bodyNode]) != 4 { return 2 }
        let bStart = TapeSlot.low(tape[bodyNode]) as usize
        let bLen = TapeSlot.length(tape[bodyNode]) as usize
        let rawLen: usize = JSONString.unescape(bodySlice, start: bStart, end: bStart +% bLen, &bodyBuf)
        if rawLen > bodyBuf.count { return 3 }
        Api.trimAndCountPostBody(bodyBuf, rawLen: rawLen, &bounds)
    }

    private static fun createPost(
        _ rx: Span<u8>, _ info: Span<u64>, _ ctx: Span<u64>, userId: i64, nameLength: usize,
        version: u64, keepAlive: bool, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize,
        out: inout Span<u8>, tmp: inout Span<u8>, bodyBuf: inout Span<u8>, _ nameBuf: Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires info.count >= 8 && ctx.count >= 8 } {
        var bounds = Span<usize>(stack: 2)
        let rc: u32 = Api.extractPostBody(rx, bodyOff: info[5] as usize, bodyLen: info[6] as usize, &tmp, &bodyBuf, &bounds)
        if rc != 0 {
            let msg: Span<u8> = rc == 1 ? b"malformed JSON body" : (rc == 2 ? b"body is required" : b"body must be at most 500 characters")
            return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 400, msg, date29, &out)
        }
        let s: usize = bounds[0]
        let e: usize = bounds[1]
        let trimmed: Span<u8> = bodyBuf[s..e]
        let ins: u64 = ctx[3]
        Sqlite.bindInt(ins, index: 1, userId)
        Sqlite.bindText(ins, index: 2, trimmed, n: e - s)
        if Sqlite.step(ins) != Sqlite.rowCode {
            Sqlite.reset(ins)
            return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 500, b"internal server error", date29, &out)
        }
        var n: usize = AppBytes.put(&out, at: 0, b"{\"post\":{\"id\":")
        n = AppBytes.putInt(&out, at: n, Sqlite.columnInt(ins, col: 0))
        n = AppBytes.put(&out, at: n, b",\"body\":\"")
        n = JSONString.appendEscaped(&out, at: n, trimmed, length: e - s)
        n = AppBytes.put(&out, at: n, b"\",\"created_at\":\"")
        n = Api.putText(&out, at: n, ins, col: 1, &tmp)
        Sqlite.reset(ins)
        n = AppBytes.put(&out, at: n, b"\",\"author\":\"")
        n = JSONString.appendEscaped(&out, at: n, nameBuf, length: nameLength)
        n = AppBytes.put(&out, at: n, b"\",\"like_count\":0}}")
        Api.respond(&tx, at: start, version: version, keepAlive: keepAlive, status: 201, out, bodyLength: n, date29)
    }

    private static fun authenticate(
        _ rx: Span<u8>, _ headers: Span<u64>, headerCount: usize, _ secret: Span<u8>,
        jwtWork: inout Span<u8>, nameBuf: inout Span<u8>
    ) -> AuthResult
    spec { effects io.clock, no_alloc, no_recursion } {
        let loc: u64 = Api.findAuthorization(rx, headers, count: headerCount)
        if loc == 0xFFFF_FFFF_FFFF_FFFF {
            return AuthResult(code: 1, userId: 0, nameLength: 0)
        }
        Jwt.verify(rx, off: (loc >> 32) as usize, len: (loc & 0xFFFF_FFFF) as usize, secret, &jwtWork, &nameBuf)
    }

    private static fun handlePostSubroute(
        _ rx: Span<u8>, _ info: Span<u64>, _ headers: Span<u64>, _ ctx: Span<u64>, _ secret: Span<u8>,
        pathOff: usize, pathLen: usize, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize,
        out: inout Span<u8>, jwtWork: inout Span<u8>, nameBuf: inout Span<u8>
    ) -> usize
    spec { effects io.clock, no_alloc, no_recursion; requires info.count >= 8 && ctx.count >= 8 && pathOff <= rx.count && pathLen <= rx.count - pathOff && pathLen > 7 } {
        let version: u64 = info[3]
        let keepAlive: bool = info[4] != 0
        var slash: usize = pathLen
        for i in 7..pathLen {
            if rx[pathOff +% i] == 47 {
                slash = i
                break
            }
        }
        if slash == pathLen && info[0] == (HTTPMethod.get as u64) {
            let id: i64 = AppBytes.parsePositive(rx, off: pathOff +% 7, len: pathLen - 7)
            if id < 0 {
                return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 400, b"invalid post id", date29, &out)
            }
            return Api.getPost(ctx, id: id, version: version, keepAlive: keepAlive, date29, &tx, at: start, &out)
        }
        if slash < pathLen && info[0] == (HTTPMethod.post as u64) && AppBytes.equals(rx, off: pathOff +% slash, len: pathLen - slash, b"/like") {
            let ar: AuthResult = Api.authenticate(rx, headers, headerCount: info[7] as usize, secret, &jwtWork, &nameBuf)
            if ar.code != 0 {
                return Api.authFailure(ar.code, version: version, keepAlive: keepAlive, date29, &tx, at: start, &out)
            }
            let id: i64 = AppBytes.parsePositive(rx, off: pathOff +% 7, len: slash - 7)
            if id < 0 {
                return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 400, b"invalid post id", date29, &out)
            }
            return Api.like(ctx, id: id, userId: ar.userId, version: version, keepAlive: keepAlive, date29, &tx, at: start, &out)
        }
        Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 404, b"not found", date29, &out)
    }

    private static fun handlePostsRoute(
        _ rx: Span<u8>, _ info: Span<u64>, _ headers: Span<u64>, _ ctx: Span<u64>, _ secret: Span<u8>,
        pathOff: usize, pathLen: usize, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize,
        out: inout Span<u8>, tmp: inout Span<u8>, bodyBuf: inout Span<u8>, jwtWork: inout Span<u8>, nameBuf: inout Span<u8>
    ) -> usize
    spec { effects io.clock, no_alloc, no_recursion; requires info.count >= 8 && ctx.count >= 8 && pathOff <= rx.count && pathLen <= rx.count - pathOff } {
        let version: u64 = info[3]
        let keepAlive: bool = info[4] != 0
        if pathLen == 6 && info[0] == (HTTPMethod.post as u64) {
            let ar: AuthResult = Api.authenticate(rx, headers, headerCount: info[7] as usize, secret, &jwtWork, &nameBuf)
            if ar.code != 0 {
                return Api.authFailure(ar.code, version: version, keepAlive: keepAlive, date29, &tx, at: start, &out)
            }
            return Api.createPost(rx, info, ctx, userId: ar.userId, nameLength: ar.nameLength, version: version, keepAlive: keepAlive, date29, &tx, at: start, &out, &tmp, &bodyBuf, nameBuf)
        }
        if pathLen > 7 && rx[pathOff +% 6] == 47 {
            return Api.handlePostSubroute(rx, info, headers, ctx, secret, pathOff: pathOff, pathLen: pathLen, date29, &tx, at: start, &out, &jwtWork, &nameBuf)
        }
        Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 404, b"not found", date29, &out)
    }

    /// Handles one parsed request; writes the full HTTP response at `tx[at..)` and returns the new cursor.
    pub static fun handle(
        _ rx: Span<u8>, _ info: Span<u64>, _ headers: Span<u64>, _ ctx: Span<u64>, _ secret: Span<u8>,
        work: inout Span<u8>, _ date29: Span<u8>, tx: inout Span<u8>, at start: usize
    ) -> usize
    spec { effects io.clock, no_alloc, no_recursion; requires info.count >= 8 && ctx.count >= 8 && work.count >= 38_144 } {
        var out: Span<u8> = work[0..24_576]
        var tmp: Span<u8> = work[24_576..28_672]
        var bodyBuf: Span<u8> = work[28_672..36_864]
        var nameBuf: Span<u8> = work[36_864..37_120]
        var jwtWork: Span<u8> = work[37_120..38_144]
        let version: u64 = info[3]
        let keepAlive: bool = info[4] != 0
        let pathOff = info[1] as usize
        let rawPathLen = info[2] as usize
        if pathOff > rx.count || rawPathLen > rx.count - pathOff {
            return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 400, b"invalid path", date29, &out)
        }
        var pathLen: usize = rawPathLen
        for i in 0..rawPathLen {
            if rx[pathOff +% i] == 63 {
                pathLen = i
                break
            }
        }
        let isGet: bool = info[0] == (HTTPMethod.get as u64)
        if isGet && AppBytes.equals(rx, off: pathOff, len: pathLen, b"/feed") {
            return Api.feed(ctx, version: version, keepAlive: keepAlive, date29, &tx, at: start)
        }
        if isGet && AppBytes.equals(rx, off: pathOff, len: pathLen, b"/health") {
            return Api.health(ctx, version: version, keepAlive: keepAlive, date29, &tx, at: start, &out)
        }
        if !AppBytes.hasPrefix(rx, off: pathOff, len: pathLen, b"/posts") {
            return Api.respondError(&tx, at: start, version: version, keepAlive: keepAlive, status: 404, b"not found", date29, &out)
        }
        Api.handlePostsRoute(rx, info, headers, ctx, secret, pathOff: pathOff, pathLen: pathLen, date29, &tx, at: start, &out, &tmp, &bodyBuf, &jwtWork, &nameBuf)
    }
}

test "Api returns 404 JSON on unknown route and 401 JSON on unauthenticated POST /posts zero-alloc" {
    var ctx = Span<u64>(stack: 9)
    var hdrs = Span<u64>(stack: 8)
    var info = Span<u64>(stack: 8)
    var work = Span<u8>.allocate(count: 40_960)
    defer { work.deallocate() }
    var tx = Span<u8>(stack: 1024)
    let date29: Span<u8> = b"Sun, 06 Nov 1994 08:49:37 GMT"
    let rx: Span<u8> = b"GET /nope HTTP/1.1\r\n\r\n"
    info[0] = HTTPMethod.get as u64
    info[1] = 4
    info[2] = 5
    info[3] = 2
    info[4] = 1
    let n1: usize = Api.handle(rx, info, hdrs, ctx, b"secret", &work, date29, &tx, at: 0)
    expect(n1 > 80 && AppBytes.hasPrefix(tx, off: 0, len: n1, b"HTTP/1.1 404 Not Found\r\n"))

    let rx2: Span<u8> = b"POST /posts HTTP/1.1\r\n\r\n"
    info[0] = HTTPMethod.post as u64
    info[1] = 5
    info[2] = 6
    let n2: usize = Api.handle(rx2, info, hdrs, ctx, b"secret", &work, date29, &tx, at: 0)
    expect(n2 > 80 && AppBytes.hasPrefix(tx, off: 0, len: n2, b"HTTP/1.1 401 Unauthorized\r\n"))
}
