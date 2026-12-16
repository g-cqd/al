/// Pure-`al` multi-threaded HTTP/1.1 loopback server powered by `al.std.http.*` (`proven`),
/// linear [[TCPListener]]/[[TCPStream]], RFC 9110 `Clock.formatIMFFixdate`, and `async let`.
mod http_server

use al.std.concurrency.atomic
use al.std.http.server.server
use al.std.http.types
use al.std.net.tcp
use al.std.time.clock

/// Loopback HTTP/1.1 example server backed directly by the `100% proven` `al.std.http.server.server` engine.
pub struct ExampleHTTPServer {
    /// Serves `expected` sequential HTTP/1.1 connections on `listener` via `HTTPServer.handleBytes`,
    /// enforcing RFC 9110/9112 parsing, `Host` validation, smuggling rejection & RFC 9110 `Date:`.
    pub static fun serveBatch(_ listener: TCPListener, expected: u32) throws(NetError) -> u32 {
        var served: u32 = 0
        var receiveBuffer = Span<u8>(capacity: 4_096)
        var transmitBuffer = Span<u8>(capacity: 8_192)
        var closeFlag = Span<u32>(capacity: 1)
        var dateHeader = Span<u8>(capacity: 32)
        let nowSeconds: i64 = Clock.unixSeconds()
        let safeSeconds: u64 = (nowSeconds >= 0 && nowSeconds <= 253_402_300_799) ? (nowSeconds as u64) : 784_111_777
        let _dateLength: usize = Clock.formatIMFFixdate(safeSeconds, inout dateHeader)
        let limits: HTTPLimits = HTTPLimits.defaults

        let count: usize = expected as usize
        for _ in 0..count {
            let connection: TCPStream = try listener.acceptStream()
            let ready: bool = try connection.waitReadable()
            if ready {
                let received: i64 = try connection.receiveInto(inout receiveBuffer, length: 4_096)
                if received > 0 && (received as usize) <= 4_096 {
                    let written: usize = HTTPServer.handleBytes(
                        receiveBuffer, receiveLength: received as usize, limits: limits, dateHeader,
                        maximumPipelined: 1, inout transmitBuffer, inout closeFlag
                    )
                    if written > 0 && written <= transmitBuffer.count {
                        let _sent: i64 = try connection.sendBytes(transmitBuffer, length: written)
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
        let listener: TCPListener = try TCPListener.bindLoopback(port: 0, backlog: 64)
        let port: u16 = listener.port()

        async let serverServed: u32 = {
            do {
                try ExampleHTTPServer.serveBatch(listener, expected: 4)
            } catch _error {
                0
            }
        }

        var okResponses: Atomic<u64> = Atomic<u64>(0)
        var receiveBuffer = Span<u8>(capacity: 512)
        for _ in 0..3 {
            let client: TCPStream = try TCPStream.connectLoopback(port: port)
            let request: Span<u8> = "GET /plaintext HTTP/1.1\r\nHost: localhost\r\n\r\n"
            let _sent: i64 = try client.sendBytes(request, length: request.count)
            let ready: bool = try client.waitReadable()
            let received: i64 = ready ? (try client.receiveInto(inout receiveBuffer, length: 512)) : 0
            if received > 80 && receiveBuffer[9] == 50 && receiveBuffer[10] == 48 && receiveBuffer[11] == 48 {
                let _previous: u64 = okResponses.fetchAdd(1)
            }
        }
        let badClient: TCPStream = try TCPStream.connectLoopback(port: port)
        let smuggle: Span<u8> = "POST /echo HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n"
        let _badSent: i64 = try badClient.sendBytes(smuggle, length: smuggle.count)
        let badReady: bool = try badClient.waitReadable()
        let badReceived: i64 = badReady ? (try badClient.receiveInto(inout receiveBuffer, length: 512)) : 0
        let rejected400: bool = badReceived > 40 && receiveBuffer[9] == 52 && receiveBuffer[10] == 48 && receiveBuffer[11] == 48

        let served: u32 = await serverServed
        expect(served == 4)
        expect(okResponses.load() == 3)
        expect(rejected400)
    }
}
