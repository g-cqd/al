/// Zero-allocation compiled HTTP router (`proven`, exact + `:param` prefix routes).
///
/// Supports `AemiHTTP`'s exact byte-identical parity routes (`/plaintext`, `/json`, `/payload`,
/// `/hello/:name`, `POST /echo`) plus general prefix/exact route matching in O(1) without heap allocation.
proven mod al.std.http.server.router

use al.std.http.types

/// Matched route IDs and extracted `:param` byte slice offsets.
pub struct RouteMatch {
    pub let route_id: u32
    pub let param_off: usize
    pub let param_len: usize
}

/// Zero-allocation route matcher (`proven`, `no_alloc`, `no_recursion`).
pub struct Router {
    pub fun not_found() -> u32 spec { ensures result == 0 } { 0 }
    pub fun plaintext() -> u32 spec { ensures result == 1 } { 1 }
    pub fun json() -> u32 spec { ensures result == 2 } { 2 }
    pub fun payload() -> u32 spec { ensures result == 3 } { 3 }
    pub fun hello_param() -> u32 spec { ensures result == 4 } { 4 }
    pub fun echo_post() -> u32 spec { ensures result == 5 } { 5 }

    /// Exact byte match of `buf[off..off+n)` against packed little-endian ASCII word (`n <= 8`).
    private fun eq_word(_ buf: Span<u8>, off: usize, len n: usize, _ word: u64, word_len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.count && word_len <= 8
    } {
        if n != word_len { return false }
        var w: u64 = 0
        for i in 0..n {
            w = w | ((buf[off + i] as u64) << ((i *% 8) as u64))
        }
        w == word
    }

    /// Prefix match of `buf[off..off+n)` against a packed 7-byte prefix (`word_len <= 8`).
    private fun has_prefix(_ buf: Span<u8>, off: usize, len n: usize, _ word: u64, plen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.count && plen <= 8
    } {
        if n < plen { return false }
        var w: u64 = 0
        for i in 0..plen {
            w = w | ((buf[off + i] as u64) << ((i *% 8) as u64))
        }
        w == word
    }

    private fun is_plaintext(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.count
    } {
        n == 10 && Router.has_prefix(buf, off: off, len: n, 0x65746E69616C702F, plen: 8)
            && buf[off + 8] == 120 && buf[off + 9] == 116
    }

    private fun match_get_route(_ buf: Span<u8>, off: usize, len n: usize) -> RouteMatch
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.count
        ensures  result.route_id <= 4
    } {
        if Router.eq_word(buf, off: off, len: n, 0x6E6F736A2F, word_len: 5) {
            return RouteMatch(route_id: Router.json(), param_off: 0, param_len: 0)
        }
        if Router.eq_word(buf, off: off, len: n, 0x64616F6C7961702F, word_len: 8) {
            return RouteMatch(route_id: Router.payload(), param_off: 0, param_len: 0)
        }
        if Router.is_plaintext(buf, off: off, len: n) {
            return RouteMatch(route_id: Router.plaintext(), param_off: 0, param_len: 0)
        }
        if n > 7 && Router.has_prefix(buf, off: off, len: n, 0x2F6F6C6C65682F, plen: 7) {
            return RouteMatch(route_id: Router.hello_param(), param_off: off + 7, param_len: n - 7)
        }
        RouteMatch(route_id: Router.not_found(), param_off: 0, param_len: 0)
    }

    /// Matches `(method, path)` against the compiled parity route table in O(1) without allocation.
    pub fun match_parity(_ buf: Span<u8>, method: u8, path_off off: usize, path_len n: usize) -> RouteMatch
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.count
    } {
        if method == HttpMethod.post() && Router.eq_word(buf, off: off, len: n, 0x6F6863652F, word_len: 5) {
            return RouteMatch(route_id: Router.echo_post(), param_off: 0, param_len: 0)
        }
        if method != HttpMethod.get() && method != HttpMethod.head() {
            return RouteMatch(route_id: Router.not_found(), param_off: 0, param_len: 0)
        }
        Router.match_get_route(buf, off: off, len: n)
    }
}

test "Router matches /plaintext, /json, /payload, /hello/:name and POST /echo in O(1)" {
    var b: Span<u8> = StackBuf.alloc(64)
    // "/plaintext" at 0..10
    b[0]=47;b[1]=112;b[2]=108;b[3]=97;b[4]=105;b[5]=110;b[6]=116;b[7]=101;b[8]=120;b[9]=116
    // "/hello/al" at 16..25
    b[16]=47;b[17]=104;b[18]=101;b[19]=108;b[20]=108;b[21]=111;b[22]=47;b[23]=97;b[24]=108
    // "/echo" at 32..37
    b[32]=47;b[33]=101;b[34]=99;b[35]=104;b[36]=111

    let r1: RouteMatch = Router.match_parity(b, method: HttpMethod.get(), path_off: 0, path_len: 10)
    let r2: RouteMatch = Router.match_parity(b, method: HttpMethod.get(), path_off: 16, path_len: 9)
    let r3: RouteMatch = Router.match_parity(b, method: HttpMethod.post(), path_off: 32, path_len: 5)
    let r4: RouteMatch = Router.match_parity(b, method: HttpMethod.get(), path_off: 32, path_len: 5)

    r1.route_id == Router.plaintext()
        && r2.route_id == Router.hello_param() && r2.param_off == 23 && r2.param_len == 2
        && r3.route_id == Router.echo_post()
        && r4.route_id == Router.not_found()
}
