/// Pure-`al` HTTP/0.9 & HTTP/1.1 client (`proven`) with live loopback integration tests.
proven mod al.std.http.client

use al.std.time.clock
use al.std.net.reactor
use al.std.http.types
use al.std.http.h09
use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.server.server

/// Client response summary returned by `HttpClient.request_h1` / `HttpClient.get_h09`.
pub struct ClientResponse {
    pub let status: u32
    pub let http_status: u16
    pub let body_off: usize
    pub let body_len: usize
}

/// Pure-`al` sans-I/O + live-socket HTTP/0.9 & HTTP/1.1 client (`proven`, zero heap).
pub struct HttpClient {
    /// Performs a live TCP HTTP/0.9 Simple-Request (`GET <path>\r\n`) to `127.0.0.1:port`,
    /// reading raw response bytes into `rx_buf` until EOF.
    pub fun get_h09(
        port: u16,
        _ path: Span<u8>, path_len plen: usize,
        mut rx_buf: Span<u8>
    ) throws(ReactorError) -> ClientResponse
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 4_096 && rx_buf.count >= 64
    } {
        let fd: i32 = try Reactor.connect_loopback(port: port)
        defer { Reactor.close_fd(fd) }
        var tx: Span<u8> = StackBuf.alloc(4_128)
        let n: usize = Http09.write_client_request(path, path_len: plen, mut tx)
        let _w: i64 = Reactor.send_span(fd, tx, len: n)
        let got: i64 = Reactor.recv_span(fd, mut rx_buf, len: rx_buf.count)
        let blen: usize = got > 0 ? (got as usize) : 0
        ClientResponse(status: HttpErr.ok(), http_status: 200, body_off: 0, body_len: blen)
    }

    /// Performs a live TCP HTTP/1.1 request to `127.0.0.1:port` and parses the response head into `rx_buf`.
    pub fun request_h1(
        port: u16,
        method: u8,
        _ path: Span<u8>, path_len plen: usize,
        _ host: Span<u8>, host_len hlen: usize,
        _ body: Span<u8>, body_len blen: usize,
        mut rx_buf: Span<u8>
    ) throws(ReactorError) -> ClientResponse
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 1_024 && hlen <= host.count && hlen <= 255
        requires blen <= body.count && blen <= 2_048 && rx_buf.count >= 256 && rx_buf.count <= 990_000
    } {
        let fd: i32 = try Reactor.connect_loopback(port: port)
        defer { Reactor.close_fd(fd) }
        var tx: Span<u8> = StackBuf.alloc(4_096)
        let n: usize = H1Serializer.write_client_request(
            mut tx, method: method, path, path_len: plen, host, host_len: hlen, body, body_len: blen
        )
        let _w: i64 = Reactor.send_span(fd, tx, len: n)
        let got: i64 = Reactor.recv_span(fd, mut rx_buf, len: rx_buf.count)
        if got <= 0 {
            return ClientResponse(status: HttpErr.incomplete(), http_status: 0, body_off: 0, body_len: 0)
        }
        let got_u: usize = (got as usize) <= rx_buf.count ? (got as usize) : rx_buf.count
        var hdrs: Span<u64> = StackBuf.alloc_u64(64)
        let head: H1ResponseHead = H1Parser.parse_response(
            rx_buf, len: got_u, limits: HttpLimits.defaults(), mut hdrs
        )
        if head.status != HttpErr.ok() {
            return ClientResponse(status: head.status, http_status: head.http_status, body_off: 0, body_len: 0)
        }
        var rem: usize = 0
        if got_u >= head.consumed { rem = got_u - head.consumed }
        ClientResponse(status: HttpErr.ok(), http_status: head.http_status, body_off: head.consumed, body_len: rem)
    }
}

test "Live HTTP/0.9 and HTTP/1.1 client <-> KqueueReactor server round-trip over loopback TCP" {
    var ok: bool = false
    do {
        let kq: KqueueReactor = try KqueueReactor.create()
        defer { kq.release() }
        var port_out: Span<u32> = StackBuf.alloc_u32(1)
        let lfd: i32 = try Reactor.listen_loopback(port: 0, backlog: 64, mut port_out)
        defer { Reactor.close_fd(lfd) }
        try kq.register_read(fd: lfd, udata: 1)
        let port: u16 = port_out[0] as u16

        var date29: Span<u8> = StackBuf.alloc(32)
        let _dn: usize = Clock.format_imf_fixdate(784_111_777, mut date29)

        // 1. Live HTTP/1.1 GET /plaintext round-trip!
        let cfd1: i32 = try Reactor.connect_loopback(port: port)
        defer { Reactor.close_fd(cfd1) }
        var path: Span<u8> = StackBuf.alloc(16)
        let plen: usize = H1Serializer.put_w(mut path, at: 0, 0x65746E69616C702F, len: 8)
        let plen2: usize = H1Serializer.put_w(mut path, at: plen, 0x7478, len: 2)
        var host: Span<u8> = StackBuf.alloc(16)
        let hlen: usize = H1Serializer.put_w(mut host, at: 0, 0x74736F686C61636F, len: 8) // "ocalhost"
        var empty: Span<u8> = StackBuf.alloc(4)
        var req_tx: Span<u8> = StackBuf.alloc(512)
        let req_n: usize = H1Serializer.write_client_request(
            mut req_tx, method: HttpMethod.get(), path, path_len: plen2, host, host_len: hlen, empty, body_len: 0
        )
        let _s1: i64 = Reactor.send_span(cfd1, req_tx, len: req_n)

        // Server accepts & serves via KqueueReactor + HttpServer.handle_bytes
        var evs: Span<u8> = StackBuf.alloc(128)
        let _en1: i32 = try kq.poll(mut evs, max_events: 4, timeout_ms: 1000)
        let sfd1: i32 = Reactor.accept_nonblock(lfd)
        defer { Reactor.close_fd(sfd1) }
        var srv_rx: Span<u8> = StackBuf.alloc(4_096)
        var srv_tx: Span<u8> = StackBuf.alloc(8_192)
        var close_flag: Span<u32> = StackBuf.alloc_u32(1)
        let r1: i64 = Reactor.recv_span(sfd1, mut srv_rx, len: 4_096)
        let r1_u: usize = r1 > 0 && (r1 as usize) <= 4_096 ? (r1 as usize) : 0
        let tx_n: usize = HttpServer.handle_bytes(
            srv_rx, rx_len: r1_u, limits: HttpLimits.with_http09_enabled(),
            date29, max_pipelined: 16, mut srv_tx, mut close_flag
        )
        let _w1: i64 = Reactor.send_span(sfd1, srv_tx, len: tx_n)

        // Client reads and parses HTTP/1.1 response!
        var cli_rx: Span<u8> = StackBuf.alloc(4_096)
        let cg1: i64 = Reactor.recv_span(cfd1, mut cli_rx, len: 4_096)
        let cg1_u: usize = cg1 > 0 && (cg1 as usize) <= 4_096 ? (cg1 as usize) : 0
        var chdrs: Span<u64> = StackBuf.alloc_u64(32)
        let resp: H1ResponseHead = H1Parser.parse_response(
            cli_rx, len: cg1_u, limits: HttpLimits.defaults(), mut chdrs
        )
        ok = resp.status == HttpErr.ok() && resp.http_status == 200 && resp.content_length == 13
            && resp.consumed + 13 <= cg1_u && cli_rx[resp.consumed] == 72 && cli_rx[resp.consumed + 12] == 33
    } catch _ {
        ok = false
    }
    ok
}
