/// Pure-`al` HTTP/0.9 & HTTP/1.1 client (`proven`) with live loopback integration tests.
proven mod al.std.http.client

use al.std.http.h09
use al.std.http.h1.parser
use al.std.http.h1.serializer
use al.std.http.server.server
use al.std.http.types
use al.std.net.reactor
use al.std.time.clock

/// Client response summary returned by `HttpClient.request_h1` / `HttpClient.get_h09`.
pub struct ClientResponse: Sendable {
    /// Parse or transport status code (`HTTPError.ok` on success).
    pub let status: u32
    /// Numeric HTTP response status code (e.g. `200`, `404`).
    pub let httpStatus: u16
    /// Byte offset where the response body begins in the receive buffer.
    pub let bodyOffset: usize
    /// Byte length of the response body in the receive buffer.
    pub let bodyLength: usize
}

/// Pure-`al` sans-I/O + live-socket HTTP/0.9 & HTTP/1.1 client (`proven`, zero heap).
pub struct HTTPClient: Sendable {
    /// Performs a live TCP HTTP/0.9 Simple-Request (`GET <path>\r\n`) to `127.0.0.1:port`,
    /// reading raw response bytes into `rx_buf` until EOF.
    pub static fun getHTTP09(
        port: u16,
        _ path: Span<u8>, pathLength plen: usize,
        receiveBuffer: inout Span<u8>
    ) throws(ReactorError) -> ClientResponse
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 4_096 && receiveBuffer.count >= 64
    } {
        let fileDescriptor: i32 = try Reactor.connectLoopback(port: port)
        defer {
            Reactor.closeFileDescriptor(fileDescriptor)
        }
        var transmitBuffer = Span<u8>(stack: 4_128)
        let n: usize = HTTP09.writeClientRequest(path, pathLength: plen, inout transmitBuffer)
        let _w: i64 = Reactor.sendSpan(fileDescriptor, transmitBuffer, length: n)
        let got: i64 = Reactor.receiveSpan(fileDescriptor, inout receiveBuffer, length: receiveBuffer.count)
        let bodyLength: usize = got > 0 ? (got as usize) : 0
        ClientResponse(status: HTTPError.ok, httpStatus: 200, bodyOffset: 0, bodyLength: bodyLength)
    }

    /// Performs a live TCP HTTP/1.1 request to `127.0.0.1:port` and parses the response head into `rx_buf`.
    pub static fun requestHTTP1(
        port: u16,
        method: u8,
        _ path: Span<u8>, pathLength plen: usize,
        _ host: Span<u8>, hostLength hostLength: usize,
        _ body: Span<u8>, bodyLength bodyLength: usize,
        receiveBuffer: inout Span<u8>
    ) throws(ReactorError) -> ClientResponse
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 1_024 && hostLength <= host.count && hostLength <= 255
        requires bodyLength <= body.count && bodyLength <= 2_048 && receiveBuffer.count >= 256 && receiveBuffer.count <= 990_000
    } {
        let fileDescriptor: i32 = try Reactor.connectLoopback(port: port)
        defer {
            Reactor.closeFileDescriptor(fileDescriptor)
        }
        var transmitBuffer = Span<u8>(capacity: 4_096)
        let n: usize = HTTP1Serializer.writeClientRequest(
            inout transmitBuffer, method: method, path, pathLength: plen, host, hostLength: hostLength, body, bodyLength: bodyLength
        )
        let _w: i64 = Reactor.sendSpan(fileDescriptor, transmitBuffer, length: n)
        let got: i64 = Reactor.receiveSpan(fileDescriptor, inout receiveBuffer, length: receiveBuffer.count)
        if got <= 0 {
            return ClientResponse(status: HTTPError.incomplete, httpStatus: 0, bodyOffset: 0, bodyLength: 0)
        }
        let receivedCount: usize = (got as usize) <= receiveBuffer.count ? (got as usize) : receiveBuffer.count
        var headers = Span<u64>(capacity: 64)
        let head: HTTP1ResponseHead = HTTP1Parser.parseResponse(
            receiveBuffer, length: receivedCount, limits: HTTPLimits.defaults, inout headers
        )
        if head.status != HTTPError.ok {
            return ClientResponse(status: head.status, httpStatus: head.httpStatus, bodyOffset: 0, bodyLength: 0)
        }
        var remaining: usize = 0
        if receivedCount >= head.consumed {
            remaining = receivedCount - head.consumed
        }
        ClientResponse(status: HTTPError.ok, httpStatus: head.httpStatus, bodyOffset: head.consumed, bodyLength: remaining)
    }
}

test "Live HTTP/0.9 and HTTP/1.1 client <-> KqueueReactor server round-trip over loopback TCP" {
    var ok: bool = false
    do {
        let reactor: KqueueReactor = try KqueueReactor()
        defer {
            reactor.release()
        }
        var boundPortOutput = Span<u32>(capacity: 1)
        let listenFileDescriptor: i32 = try Reactor.listenLoopback(port: 0, backlog: 64, inout boundPortOutput)
        defer {
            Reactor.closeFileDescriptor(listenFileDescriptor)
        }
        try reactor.registerRead(fileDescriptor: listenFileDescriptor, udata: 1)
        let port: u16 = boundPortOutput[0] as u16

        var dateHeader = Span<u8>(capacity: 32)
        let _dn: usize = Clock.formatIMFFixdate(784_111_777, inout dateHeader)

        // 1. Live HTTP/1.1 GET /plaintext round-trip!
        let cfd1: i32 = try Reactor.connectLoopback(port: port)
        defer {
            Reactor.closeFileDescriptor(cfd1)
        }
        var path = Span<u8>(capacity: 16)
        let plen: usize = HTTP1Serializer.writeWord(inout path, at: 0, 0x65746E69616C702F, length: 8)
        let plen2: usize = HTTP1Serializer.writeWord(inout path, at: plen, 0x7478, length: 2)
        var host = Span<u8>(capacity: 16)
        let hostLength: usize = HTTP1Serializer.writeWord(inout host, at: 0, 0x74736F686C61636F, length: 8) // "ocalhost"
        var empty = Span<u8>(capacity: 4)
        var requestTransmitBuffer = Span<u8>(capacity: 512)
        let requestLength: usize = HTTP1Serializer.writeClientRequest(
            inout requestTransmitBuffer, method: HTTPMethod.get, path, pathLength: plen2, host, hostLength: hostLength, empty, bodyLength: 0
        )
        let _s1: i64 = Reactor.sendSpan(cfd1, requestTransmitBuffer, length: requestLength)

        // Server accepts & serves via KqueueReactor + HttpServer.handle_bytes
        var events = Span<u8>(capacity: 128)
        let _en1: i32 = try reactor.poll(inout events, maximumEvents: 4, timeoutMilliseconds: 1000)
        let sfd1: i32 = Reactor.acceptNonblocking(listenFileDescriptor)
        defer {
            Reactor.closeFileDescriptor(sfd1)
        }
        var serverReceiveBuffer = Span<u8>(capacity: 4_096)
        var serverTransmitBuffer = Span<u8>(capacity: 8_192)
        var closeFlag = Span<u32>(capacity: 1)
        let r1: i64 = Reactor.receiveSpan(sfd1, inout serverReceiveBuffer, length: 4_096)
        let receivedByteCount: usize = r1 > 0 && (r1 as usize) <= 4_096 ? (r1 as usize) : 0
        let transmitCount: usize = HTTPServer.handleBytes(
            serverReceiveBuffer, receiveLength: receivedByteCount, limits: HTTPLimits.withHTTP09Enabled,
            dateHeader, maximumPipelined: 16, inout serverTransmitBuffer, inout closeFlag
        )
        let _w1: i64 = Reactor.sendSpan(sfd1, serverTransmitBuffer, length: transmitCount)

        // Client reads and parses HTTP/1.1 response!
        var clientReceiveBuffer = Span<u8>(capacity: 4_096)
        let cg1: i64 = Reactor.receiveSpan(cfd1, inout clientReceiveBuffer, length: 4_096)
        let clientReadCount: usize = cg1 > 0 && (cg1 as usize) <= 4_096 ? (cg1 as usize) : 0
        var chdrs = Span<u64>(capacity: 32)
        let response: HTTP1ResponseHead = HTTP1Parser.parseResponse(
            clientReceiveBuffer, length: clientReadCount, limits: HTTPLimits.defaults, inout chdrs
        )
        ok = response.status == HTTPError.ok && response.httpStatus == 200 && response.contentLength == 13
            && response.consumed + 13 <= clientReadCount && clientReceiveBuffer[response.consumed] == 72 && clientReceiveBuffer[response.consumed + 12] == 33
    } catch _ {
        ok = false
    }
    ok
}

serialized async test "HTTPClient.getHTTP09 and HTTPClient.requestHTTP1 execute live over loopback TCP via async let" {
    var ok: bool = false
    do {
        var boundPort = Span<u32>(capacity: 1)
        let listenFD: i32 = try Reactor.listenLoopback(port: 0, backlog: 16, inout boundPort)
        defer {
            Reactor.closeFileDescriptor(listenFD)
        }
        let port: u16 = boundPort[0] as u16
        let dateHeader: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"

        async let servedBoth: bool = {
            var rx = Span<u8>(capacity: 4_096)
            var tx = Span<u8>(capacity: 8_192)
            var closeFlag = Span<u32>(capacity: 1)
            var count: u32 = 0
            for _ in 0..2 {
                let sfd: i32 = Reactor.acceptNonblocking(listenFD)
                if sfd >= 0 {
                    let got: i64 = Reactor.receiveSpan(sfd, inout rx, length: 4_096)
                    let gotU: usize = got > 0 && (got as usize) <= 4_096 ? (got as usize) : 0
                    let wn: usize = HTTPServer.handleBytes(
                        rx, receiveLength: gotU, limits: HTTPLimits.withHTTP09Enabled,
                        dateHeader, maximumPipelined: 1, inout tx, inout closeFlag
                    )
                    if wn > 0 && wn <= tx.count {
                        let _w: i64 = Reactor.sendSpan(sfd, tx, length: wn)
                        count = count +% 1
                    }
                    Reactor.closeFileDescriptor(sfd)
                }
            }
            count == 2
        }

        let path: Span<u8> = "/plaintext"
        let host: Span<u8> = "localhost"
        let empty: Span<u8> = ""
        var rx09 = Span<u8>(capacity: 256)
        let r09: ClientResponse = try HTTPClient.getHTTP09(port: port, path, pathLength: 10, inout rx09)

        var rx11 = Span<u8>(capacity: 512)
        let r11: ClientResponse = try HTTPClient.requestHTTP1(
            port: port, method: HTTPMethod.get, path, pathLength: 10,
            host, hostLength: 9, empty, bodyLength: 0, inout rx11
        )
        let serverDone: bool = await servedBoth
        ok = serverDone
            && r09.status == HTTPError.ok && r09.httpStatus == 200 && r09.bodyLength == 13 && rx09[0] == 72 && rx09[12] == 33
            && r11.status == HTTPError.ok && r11.httpStatus == 200 && r11.bodyLength == 13
            && r11.bodyOffset + 13 <= rx11.count && rx11[r11.bodyOffset] == 72 && rx11[r11.bodyOffset + 12] == 33
    } catch _ {
        ok = false
    }
    ok
}
