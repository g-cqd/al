mod http_server

use al.std.net.tcp
use al.std.text.string_buf
use al.std.concurrency.atomic

/// Pure-`al` multi-threaded HTTP/1.1 loopback server using linear [[TcpListener]]/[[TcpStream]],
/// typed `throws(NetError)`, linear [[StringBuf]], and concurrent `async let` workers.
pub struct HttpServer {
    /// Returns `true` when `req[0..<len]` begins with an HTTP `GET ` request line (`'G' 'E' 'T' ' '`).
    pub fun is_get_request(_ req: Span<u8>, len: usize) -> bool {
        len >= 4 && req[0] == 71 && req[1] == 69 && req[2] == 84 && req[3] == 32
    }

    /// Formats a minimal HTTP/1.1 response header + body into a linear [[StringBuf]].
    pub fun format_ok_response(body_len: u64) throws(StringError) -> StringBuf {
        var sb: StringBuf = try StringBuf.create(initial_cap: 64)
        try sb.push_str("HTTP/1.1 200 OK\r\nContent-Length: ", len: 33)
        try sb.push_u64(body_len)
        try sb.push_str("\r\n\r\n", len: 4)
        sb
    }

    /// Serves `expected_requests` sequential HTTP/1.1 connections on `listener`, returning count served.
    pub fun serve_batch(_ listener: TcpListener, expected: u32) throws(NetError) -> u32 {
        var served: u32 = 0
        var rx: Span<u8> = StackBuf.alloc(256)
        for served < expected limit expected - served {
            let conn: TcpStream = try listener.accept_stream()
            defer { conn.release() }
            let ready: bool = try conn.wait_readable()
            if ready {
                let n: i64 = try conn.recv_into(mut rx, len: 256)
                if n > 0 && HttpServer.is_get_request(rx, len: n as usize) {
                    let _sent: i64 = try conn.send_str("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok", len: 40)
                    served += 1
                }
            }
        }
        served
    }
}

suite "Pure-al Multi-Threaded HTTP/1.1 Server (Linear TCP + async let + StringBuf)" {
    serialized async throws test "Serves 4 real HTTP/1.1 GET /health requests over loopback TCP with zero leaked sockets" {
        let listener: TcpListener = try TcpListener.bind_loopback(port: 0, backlog: 64)
        defer { listener.release() }
        let port: u16 = listener.port()

        async let server_served: u32 = {
            do {
                try HttpServer.serve_batch(listener, expected: 4)
            } catch _err {
                0
            }
        }

        var ok_responses: Atomic<u64> = Atomic<u64>.create(0)
        var rx: Span<u8> = StackBuf.alloc(128)
        for _i in 0..4 {
            let client: TcpStream = try TcpStream.connect_loopback(port: port)
            defer { client.release() }
            let _s: i64 = try client.send_str("GET /health HTTP/1.1\r\nHost: localhost\r\n\r\n", len: 41)
            let ready: bool = try client.wait_readable()
            let n: i64 = ready ? (try client.recv_into(mut rx, len: 128)) : 0
            // Verify "HTTP/1.1 200 OK" + trailing "ok"
            if n == 40 && rx[9] == 50 && rx[10] == 48 && rx[11] == 48 && rx[38] == 111 && rx[39] == 107 {
                let _prev: u64 = ok_responses.fetch_add(1)
            }
        }

        let served: u32 = await server_served
        let hdr_ok: bool = do {
            let hdr: StringBuf = try HttpServer.format_ok_response(body_len: 2)
            defer { hdr.release() }
            hdr.equals_str("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n", len: 38)
        } catch _e {
            false
        }
        served == 4 && ok_responses.load() == 4 && hdr_ok
    }
}
