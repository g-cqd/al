/// Pure-`al` multi-threaded HTTP/1.1 loopback server powered by `al.std.http.*` (`proven`),
/// linear [[TcpListener]]/[[TcpStream]], RFC 9110 `Clock.format_imf_fixdate`, and `async let`.
mod http_server

use al.std.concurrency.atomic
use al.std.http.server.server
use al.std.http.types
use al.std.net.tcp
use al.std.time.clock

/// Loopback HTTP/1.1 example server backed directly by the `100% proven` `al.std.http.server.server` engine.
pub struct ExampleHttpServer {
    /// Serves `expected` sequential HTTP/1.1 connections on `listener` via `HttpServer.handle_bytes`,
    /// enforcing RFC 9110/9112 parsing, `Host` validation, smuggling rejection & RFC 9110 `Date:`.
    pub fun serve_batch(_ listener: TcpListener, expected: u32) throws(NetError) -> u32 {
        var served: u32 = 0
        var rx = Span<u8>(capacity: 4_096)
        var tx = Span<u8>(capacity: 8_192)
        var close_flag = Span<u32>(capacity: 1)
        var date29 = Span<u8>(capacity: 32)
        let now_s: i64 = Clock.unix_sec()
        let safe_s: u64 = (now_s >= 0 && now_s <= 253_402_300_799) ? (now_s as u64) : 784_111_777
        let _dn: usize = Clock.format_imf_fixdate(safe_s, mut date29)
        let limits: HttpLimits = HttpLimits.defaults()

        let count: usize = expected as usize
        for _ in 0..count {
            let conn: TcpStream = try listener.accept_stream()
            let ready: bool = try conn.wait_readable()
            if ready {
                let n: i64 = try conn.recv_into(mut rx, len: 4_096)
                if n > 0 && (n as usize) <= 4_096 {
                    let wn: usize = HttpServer.handle_bytes(
                        rx, rx_len: n as usize, limits: limits, date29,
                        max_pipelined: 1, mut tx, mut close_flag
                    )
                    if wn > 0 && wn <= tx.count {
                        let _sent: i64 = try conn.send_bytes(tx, len: wn)
                        served = served +% 1
                    }
                }
            }
        }
        served
    }
}

suite "Pure-al HTTP/1.1 Server powered by al.std.http.* (Linear TCP + async let)" {
    serialized async throws test "Serves RFC 9112 /plaintext & rejects CL+TE smuggling over loopback TCP" {
        let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 64)
        let port: u16 = listener.port()

        async let server_served: u32 = {
            do {
                try ExampleHttpServer.serve_batch(listener, expected: 4)
            } catch _err {
                0
            }
        }

        var ok_responses: Atomic<u64> = Atomic<u64>.create(0)
        var rx = Span<u8>(capacity: 512)
        // 3 valid HTTP/1.1 GET /plaintext requests -> 200 OK
        for _i in 0..3 {
            let client: TcpStream = try TcpStream.connect_loopback(port: port)
            let req: Span<u8> = "GET /plaintext HTTP/1.1\r\nHost: localhost\r\n\r\n"
            let _s: i64 = try client.send_bytes(req, len: req.count)
            let ready: bool = try client.wait_readable()
            let n: i64 = ready ? (try client.recv_into(mut rx, len: 512)) : 0
            if n > 80 && rx[9] == 50 && rx[10] == 48 && rx[11] == 48 {
                let _prev: u64 = ok_responses.fetch_add(1)
            }
        }
        // 1 CL+TE smuggling attempt -> 400 Bad Request
        let bad_client: TcpStream = try TcpStream.connect_loopback(port: port)
        let smuggle: Span<u8> = "POST /echo HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n"
        let _bs: i64 = try bad_client.send_bytes(smuggle, len: smuggle.count)
        let bready: bool = try bad_client.wait_readable()
        let bn: i64 = bready ? (try bad_client.recv_into(mut rx, len: 512)) : 0
        let rejected_400: bool = bn > 40 && rx[9] == 52 && rx[10] == 48 && rx[11] == 48

        let served: u32 = await server_served
        served == 4 && ok_responses.load() == 3 && rejected_400
    }
}
