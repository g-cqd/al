/// Zero-allocation compiled HTTP router (`proven`, exact + `:param` prefix routes).
///
/// Supports `AemiHTTP`'s exact byte-identical parity routes (`/plaintext`, `/json`, `/payload`,
/// `/hello/:name`, `POST /echo`) plus general prefix/exact route matching in O(1) without heap allocation.
///
/// ```al
/// let path: Span<u8> = "/plaintext"
/// let m: RouteMatch = Router.matchParity(path, method: HTTPMethod.get, pathOffset: 0, pathLength: path.count)
/// expect(m.routeIdentifier == Router.plaintext)
/// ```
proven mod al.std.http.server.router

use al.std.http.types
use al.std.text.string
use al.std.text.text_stream

/// Matched route IDs and extracted `:param` byte slice offsets (`TextOutputStreamable`, `Sendable`).
pub struct RouteMatch: TextOutputStreamable, Sendable {
    /// Matched route ID (see [[Router]] constants; `Router.notFound` on miss).
    pub let routeIdentifier: u32
    /// Start byte offset of a captured path parameter inside the target slice.
    pub let parameterOffset: usize
    /// Byte length of the captured path parameter (`0` if none).
    pub let parameterLength: usize

    /// Zero-copy borrowed captured parameter bytes within `buffer` (empty if no param or out of bounds).
    pub fun paramSpan(_ buffer: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        (self.parameterLength > 0 && self.parameterOffset <= buffer.count && self.parameterLength <= buffer.count -% self.parameterOffset)
            ? buffer[self.parameterOffset..(self.parameterOffset +% self.parameterLength)]
            : b""
    }

    private static fun routeName(_ id: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch id {
            case 1 { b"/plaintext" }
            case 2 { b"/json" }
            case 3 { b"/payload" }
            case 4 { b"/hello/:name" }
            case 5 { b"/echo" }
            default { b"notFound" }
        }
    }

    /// `TextOutputStreamable`: formats `"RouteMatch(<route>)"` or `"RouteMatch(<route>, param=<off>+<len>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.parameterLength == 0 {
            return out.write(text: b"RouteMatch(") && out.write(text: RouteMatch.routeName(self.routeIdentifier)) && out.write(text: b")")
        }
        var ob = Span<u8>(stack: 24)
        var lb = Span<u8>(stack: 24)
        let on: usize = TextFormatBuf.formatU64(self.parameterOffset as u64, into: &ob)
        let ln: usize = TextFormatBuf.formatU64(self.parameterLength as u64, into: &lb)
        out.write(text: b"RouteMatch(") && out.write(text: RouteMatch.routeName(self.routeIdentifier))
            && out.write(text: b", param=") && out.write(text: ob[0..on])
            && out.write(text: b"+") && out.write(text: lb[0..ln]) && out.write(text: b")")
    }

    /// Formats this route match into an owned `String` (inline SSO for short routes).
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-allocation route matcher (`proven`, `no_alloc`, `no_recursion`).
pub struct Router: Sendable {
    /// Route ID indicating no matching route (`404 Not Found`).
    pub static let notFound: u32 = 0
    /// Route ID for `GET /plaintext`.
    pub static let plaintext: u32 = 1
    /// Route ID for `GET /json`.
    pub static let json: u32 = 2
    /// Route ID for `GET /payload`.
    pub static let payload: u32 = 3
    /// Route ID for `GET /hello/:name`.
    pub static let helloParameter: u32 = 4
    /// Route ID for `POST /echo`.
    pub static let echoPost: u32 = 5

    /// Exact byte match of `buf[off..off+n)` against packed little-endian ASCII word (`n <= 8`).
    private static fun equalsWord(_ buffer: Span<u8>, offset: usize, length n: usize, _ word: u64, wordLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count && wordLength <= 8
    } {
        if n != wordLength {
            return false
        }
        var w: u64 = 0
        for i in 0..n {
            w = w | ((buffer[offset + i] as u64) << ((i *% 8) as u64))
        }
        w == word
    }

    /// Prefix match of `buf[off..off+n)` against a packed 7-byte prefix (`word_len <= 8`).
    private static fun hasPrefix(_ buffer: Span<u8>, offset: usize, length n: usize, _ word: u64, plen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count && plen <= 8
    } {
        if n < plen {
            return false
        }
        var w: u64 = 0
        for i in 0..plen {
            w = w | ((buffer[offset + i] as u64) << ((i *% 8) as u64))
        }
        w == word
    }

    private static fun isPlaintext(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
    } {
        n == 10 && Router.hasPrefix(buffer, offset: offset, length: n, 0x65746E69616C702F, plen: 8)
            && buffer[offset + 8] == 120 && buffer[offset + 9] == 116
    }

    private static fun matchGetRoute(_ buffer: Span<u8>, offset: usize, length n: usize) -> RouteMatch
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
        ensures result.routeIdentifier <= 4
    } {
        if Router.equalsWord(buffer, offset: offset, length: n, 0x6E6F736A2F, wordLength: 5) {
            return RouteMatch(routeIdentifier: Router.json, parameterOffset: 0, parameterLength: 0)
        }
        if Router.equalsWord(buffer, offset: offset, length: n, 0x64616F6C7961702F, wordLength: 8) {
            return RouteMatch(routeIdentifier: Router.payload, parameterOffset: 0, parameterLength: 0)
        }
        if Router.isPlaintext(buffer, offset: offset, length: n) {
            return RouteMatch(routeIdentifier: Router.plaintext, parameterOffset: 0, parameterLength: 0)
        }
        if n > 7 && Router.hasPrefix(buffer, offset: offset, length: n, 0x2F6F6C6C65682F, plen: 7) {
            return RouteMatch(routeIdentifier: Router.helloParameter, parameterOffset: offset + 7, parameterLength: n - 7)
        }
        RouteMatch(routeIdentifier: Router.notFound, parameterOffset: 0, parameterLength: 0)
    }

    /// Matches `(method, path)` against the compiled parity route table in O(1) without allocation.
    pub static fun matchParity(_ buffer: Span<u8>, method: u8, pathOffset offset: usize, pathLength n: usize) -> RouteMatch
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 65_536 && offset + n <= buffer.count
    } {
        if method == HTTPMethod.post && Router.equalsWord(buffer, offset: offset, length: n, 0x6F6863652F, wordLength: 5) {
            return RouteMatch(routeIdentifier: Router.echoPost, parameterOffset: 0, parameterLength: 0)
        }
        if method != HTTPMethod.get && method != HTTPMethod.head {
            return RouteMatch(routeIdentifier: Router.notFound, parameterOffset: 0, parameterLength: 0)
        }
        Router.matchGetRoute(buffer, offset: offset, length: n)
    }
}

test "Router matches /plaintext, /json, /payload, /hello/:name and POST /echo in O(1)" {
    var b = Span<u8>(stack: 64)
    // "/plaintext" at 0.10
    b[0]=47
    b[1]=112
    b[2]=108
    b[3]=97
    b[4]=105
    b[5]=110
    b[6]=116
    b[7]=101
    b[8]=120
    b[9]=116
    // "/hello/al" at 16.25
    b[16]=47
    b[17]=104
    b[18]=101
    b[19]=108
    b[20]=108
    b[21]=111
    b[22]=47
    b[23]=97
    b[24]=108
    // "/echo" at 32.37
    b[32]=47
    b[33]=101
    b[34]=99
    b[35]=104
    b[36]=111

    let r1: RouteMatch = Router.matchParity(b, method: HTTPMethod.get, pathOffset: 0, pathLength: 10)
    let r2: RouteMatch = Router.matchParity(b, method: HTTPMethod.get, pathOffset: 16, pathLength: 9)
    let r3: RouteMatch = Router.matchParity(b, method: HTTPMethod.post, pathOffset: 32, pathLength: 5)
    let r4: RouteMatch = Router.matchParity(b, method: HTTPMethod.get, pathOffset: 32, pathLength: 5)

    expect(r1.routeIdentifier == Router.plaintext)
    expect(r2.routeIdentifier == Router.helloParameter)
    expect(r2.parameterOffset == 23)
    expect(r2.parameterLength == 2)
    expect(r3.routeIdentifier == Router.echoPost)
    expect(r4.routeIdentifier == Router.notFound)
}
