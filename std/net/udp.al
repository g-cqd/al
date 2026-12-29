/// Linear POSIX/Darwin UDP socket (`UDPSocket`) with `SO_REUSEPORT` & `sendto`/`recvfrom` (`proven`).
///
/// ```al
/// var addr = Span<u8>(stack: 16)
/// UDP.encodeLoopback(&addr, port: 4433)
/// expect(UDP.decodePort(addr) == 4433)
/// ```
proven mod al.std.net.udp

use al.std.core.ops
use al.std.core.protocols
use al.std.net.posix
use al.std.text.string
use al.std.text.text_stream

@target(posix)
extern "C" {
    fun sendto(_ fileDescriptor: i32, _ buffer: Span<u8>, _ length: usize, _ flags: i32, _ address: Span<u8>, _ addressLength: u32) -> i64
    fun recvfrom(
        _ fileDescriptor: i32,
        buffer: inout Span<u8>,
        _ length: usize,
        _ flags: i32,
        address: inout Span<u8>,
        addressLength: inout Span<u32>
    ) -> i64
}

/// Typed error domain for UDP socket operations.
pub enum UDPError: Error, Sendable {
    case socketFailed
    case bindFailed
    case connectFailed
    case sendFailed
    case receiveFailed
    case timeout
    case optionFailed

    /// Numeric `Error` code (`1..7`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .socketFailed { 1 } case .bindFailed { 2 } case .connectFailed { 3 } case .sendFailed { 4 }
            case .receiveFailed { 5 } case .timeout { 6 } case .optionFailed { 7 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .socketFailed { "UDP socket failed" } case .bindFailed { "UDP bind failed" }
            case .connectFailed { "UDP connect failed" } case .sendFailed { "UDP send failed" }
            case .receiveFailed { "UDP receive failed" } case .timeout { "UDP timeout" }
            case .optionFailed { "UDP option failed" }
        }
    }
}

/// UDP helper facade delegating to shared `POSIXNet` (`proven`).
pub struct UDP: Sendable {
    /// Encodes a 16-byte Darwin `struct sockaddr_in` for `127.0.0.1:port`.
    pub static fun encodeLoopback(address: inout Span<u8>, port: u16)
    spec {
        effects no_alloc, no_recursion
        requires address.count >= 16
    } {
        POSIXNet.encodeLoopback(&address, port: port)
    }

    /// Decodes the host-order UDP port from a `sockaddr_in` buffer.
    pub static fun decodePort(_ address: Span<u8>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires address.count >= 4
    } {
        POSIXNet.decodePort(address)
    }
}

/// Value-type IPv4 UDP endpoint (`udp://a.b.c.d:port`) with `Equatable`, `Hashable`, `TextOutputStreamable`, & `toString()`.
pub struct UDPEndpoint: Equatable, Hashable, TextOutputStreamable, Sendable {
    pub let a: u8
    pub let b: u8
    pub let c: u8
    pub let d: u8
    pub let port: u16

    /// Constructs loopback endpoint `127.0.0.1:port`.
    pub static fun loopback(port: u16) -> UDPEndpoint spec { effects no_alloc, no_recursion } {
        UDPEndpoint(a: 127, b: 0, c: 0, d: 1, port: port)
    }

    /// `TextOutputStreamable`: writes `"udp://a.b.c.d:port"` straight into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okIp: bool = TextStreamFmt.writeText(to: &stream, b"udp://")
            && TextStreamFmt.writeU64(to: &stream, self.a as u64)
            && TextStreamFmt.writeByte(to: &stream, '.')
            && TextStreamFmt.writeU64(to: &stream, self.b as u64)
            && TextStreamFmt.writeByte(to: &stream, '.')
            && TextStreamFmt.writeU64(to: &stream, self.c as u64)
            && TextStreamFmt.writeByte(to: &stream, '.')
            && TextStreamFmt.writeU64(to: &stream, self.d as u64)
        okIp && TextStreamFmt.writeByte(to: &stream, ':') && TextStreamFmt.writeU64(to: &stream, self.port as u64)
    }

    /// Formats `"udp://a.b.c.d:port"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 28)
        _ = self.write(to: &s)
        s
    }
}

/// Linear POSIX UDP socket — automatically released via `Releasable`.
pub linear struct UDPSocket: Releasable {
    let fileDescriptor: i32
    let localPort: u16

    /// Underlying OS socket file descriptor.
    pub var rawFileDescriptor: i32 spec { ensures result == self.fileDescriptor } {
        self.fileDescriptor
    }

    /// Local UDP port bound to this socket.
    pub var port: u16 spec { ensures result == self.localPort } { self.localPort }

    /// Binds a linear UDP socket on `127.0.0.1:port` (`port == 0` picks an ephemeral port).
    pub static fun bindLoopback(port: u16, reusePort: bool) throws(UDPError) -> UDPSocket
    spec { effects io.net, no_alloc, no_recursion } {
        let descriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockDatagram, protocolNumber: POSIXNet.ipProtoUDP)
        if descriptor < 0 {
            throw .socketFailed
        }
        let _reuseAddress: i32 = POSIXNet.setOptionU32(descriptor, level: POSIXNet.solSocket, option: POSIXNet.soReuseAddress, value: 1)
        if reusePort {
            let _reusePort: i32 = POSIXNet.setOptionU32(descriptor, level: POSIXNet.solSocket, option: POSIXNet.soReusePort, value: 1)
        }
        if POSIXNet.bindLoopbackFileDescriptor(descriptor, port: port) != 0 {
            POSIXNet.closeFileDescriptor(descriptor)
            throw .bindFailed
        }
        UDPSocket(fileDescriptor: descriptor, localPort: POSIXNet.boundPort(descriptor))
    }

    private static fun rawSendTo(_ fd: i32, _ buffer: Span<u8>, _ length: usize, _ flags: i32, _ destination: Span<u8>) -> i64
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { sendto(fd, buffer, length, flags, destination, 16) } }
    }

    private static fun rawRecvFrom(_ fd: i32, buffer: inout Span<u8>, _ length: usize, peerAddress: inout Span<u8>, peerLength: inout Span<u32>) -> i64
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { recvfrom(fd, &buffer, length, 0, &peerAddress, &peerLength) } }
    }

    /// Sends a single datagram `buffer[0..length)` to `127.0.0.1:peerPort`.
    pub fun sendToLoopback(_ buffer: Span<u8>, length: usize, port peerPort: u16) throws(UDPError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if length > buffer.count {
            throw .sendFailed
        }
        var destination = Span<u8>(stack: 16)
        POSIXNet.encodeLoopback(&destination, port: peerPort)
        let sentCount: i64 = UDPSocket.rawSendTo(self.fileDescriptor, buffer, length, 0, destination)
        if sentCount < 0 {
            throw .sendFailed
        }
        sentCount
    }

    /// Sends a non-blocking datagram (`MSG_DONTWAIT`) to `127.0.0.1:peerPort`.
    pub fun sendToLoopbackNonblocking(_ buffer: Span<u8>, length: usize, port peerPort: u16) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if length > buffer.count {
            return -1
        }
        var destination = Span<u8>(stack: 16)
        POSIXNet.encodeLoopback(&destination, port: peerPort)
        UDPSocket.rawSendTo(self.fileDescriptor, buffer, length, POSIXNet.messageDontWait, destination)
    }

    /// Receives a datagram into `buffer[0..length)` and writes sender `sockaddr_in` into `peerAddress[0..16)`.
    pub fun receiveFrom(buffer: inout Span<u8>, length: usize, peerAddress: inout Span<u8>) throws(UDPError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count && peerAddress.count >= 16
    } {
        if length > buffer.count || peerAddress.count < 16 {
            throw .receiveFailed
        }
        var peerLength: Span<u32> = [16]
        let receivedCount: i64 = UDPSocket.rawRecvFrom(self.fileDescriptor, &buffer, length, &peerAddress, &peerLength)
        if receivedCount < 0 {
            throw .receiveFailed
        }
        receivedCount
    }

    /// Connects a linear UDP socket to an arbitrary remote IPv4 endpoint `(a, b, c, d):port`.
    pub static fun connectIPv4(a: u8, b: u8, c: u8, d: u8, port: u16) throws(UDPError) -> UDPSocket
    spec { effects io.net, no_alloc, no_recursion } {
        let fd: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockDatagram, protocolNumber: POSIXNet.ipProtoUDP)
        guard fd >= 0 else { throw .socketFailed }
        var dest = Span<u8>(stack: 16)
        POSIXNet.encodeIPv4(&dest, a: a, b: b, c: c, d: d, port: port)
        if POSIXNet.connectAddress(fd, dest, length: 16) != 0 {
            POSIXNet.closeFileDescriptor(fd)
            throw .connectFailed
        }
        UDPSocket(fileDescriptor: fd, localPort: POSIXNet.boundPort(fd))
    }

    /// Connects a linear UDP socket to an arbitrary remote IPv6 endpoint `(hi, lo):port`.
    pub static fun connectIPv6(hi: u64, lo: u64, port: u16) throws(UDPError) -> UDPSocket
    spec { effects io.net, no_alloc, no_recursion } {
        let fd: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet6, kind: POSIXNet.sockDatagram, protocolNumber: POSIXNet.ipProtoUDP)
        guard fd >= 0 else { throw .socketFailed }
        var dest = Span<u8>(stack: 28)
        POSIXNet.encodeIPv6(&dest, hi: hi, lo: lo, port: port)
        if POSIXNet.connectAddress(fd, dest, length: 28) != 0 {
            POSIXNet.closeFileDescriptor(fd)
            throw .connectFailed
        }
        UDPSocket(fileDescriptor: fd, localPort: POSIXNet.boundPort(fd))
    }

    /// Sends `buffer[0..length)` to the connected remote peer.
    pub fun send(_ buffer: Span<u8>, length: usize) throws(UDPError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        guard length <= buffer.count else { throw .sendFailed }
        let n: i64 = POSIXNet.sendSpan(self.fileDescriptor, buffer, length: length)
        guard n >= 0 else { throw .sendFailed }
        n
    }

    /// Receives a datagram from the connected peer with a `timeoutMs` millisecond `poll(2)` deadline.
    pub fun receive(buffer: inout Span<u8>, length: usize, timeoutMs: i32) throws(UDPError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        guard length <= buffer.count else { throw .receiveFailed }
        let ready: i32 = POSIXNet.waitReadable(self.fileDescriptor, timeoutMs: timeoutMs)
        if ready == 0 {
            throw .timeout
        }
        guard ready > 0 else { throw .receiveFailed }
        let n: i64 = POSIXNet.receiveSpan(self.fileDescriptor, &buffer, length: length)
        guard n >= 0 else { throw .receiveFailed }
        n
    }

    /// Sends a single datagram `buffer[0..length)` to an arbitrary IPv4 endpoint `(a, b, c, d):port`.
    pub fun sendToIPv4(_ buffer: Span<u8>, length: usize, a: u8, b: u8, c: u8, d: u8, port peerPort: u16) throws(UDPError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } {
        guard length <= buffer.count else { throw .sendFailed }
        var destination = Span<u8>(stack: 16)
        POSIXNet.encodeIPv4(&destination, a: a, b: b, c: c, d: d, port: peerPort)
        let sentCount: i64 = UDPSocket.rawSendTo(self.fileDescriptor, buffer, length, 0, destination)
        guard sentCount >= 0 else { throw .sendFailed }
        sentCount
    }

    /// Consumes and closes the UDP socket file descriptor.
    pub consuming fun release()
    spec { effects io.net, no_alloc, no_recursion } { POSIXNet.closeFileDescriptor(self.fileDescriptor) }

    /// Streams `"UDPSocket(fd=<fd>, port=<p>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"UDPSocket(fd=")
            && TextStreamFmt.writeI64(to: &stream, self.fileDescriptor as i64)
            && TextStreamFmt.writeText(to: &stream, b", port=")
            && TextStreamFmt.writeU64(to: &stream, self.localPort as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"UDPSocket(fd=<fd>, port=<p>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 36)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "UDPSocket loopback datagram round-trip with SO_REUSEPORT" {
    var succeeded = false
    do {
        let server: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: true)
        let client: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: false)

        let payload: Span<u8> = "QUIC"
        let sentCount: i64 = try client.sendToLoopback(payload, length: 4, port: server.port)

        var receiveBuffer = Span<u8>(stack: 16)
        var peerAddress = Span<u8>(stack: 16)
        let receivedCount: i64 = try server.receiveFrom(&receiveBuffer, length: 16, &peerAddress)
        let peerPort: u16 = UDP.decodePort(peerAddress)

        succeeded = sentCount == 4 && receivedCount == 4 && peerPort == client.port
            && receiveBuffer[0] == 81 && receiveBuffer[1] == 85 && receiveBuffer[2] == 73 && receiveBuffer[3] == 67
    } catch _ {
        succeeded = false
    }
    expect(succeeded)
}

test "UDPSocket connectIPv4, send, and receive with timeout round-trip over loopback" {
    var ok = false
    do {
        let server: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: false)
        let client: UDPSocket = try UDPSocket.connectIPv4(a: 127, b: 0, c: 0, d: 1, port: server.port)
        let sent: i64 = try client.send(b"WG01", length: 4)
        var rx = Span<u8>(stack: 16)
        var peer = Span<u8>(stack: 16)
        let got: i64 = try server.receiveFrom(&rx, length: 16, &peer)
        let _echo: i64 = try server.sendToIPv4(rx[0..4], length: 4, a: 127, b: 0, c: 0, d: 1, port: UDP.decodePort(peer))
        var reply = Span<u8>(stack: 16)
        let rLen: i64 = try client.receive(&reply, length: 16, timeoutMs: 500)
        ok = sent == 4 && got == 4 && rLen == 4
            && reply[0] == 'W' && reply[1] == 'G' && reply[2] == '0' && reply[3] == '1'
    } catch _ {
        ok = false
    }
    expect(ok)
}

test "UDPSocket receive throws .timeout when no datagram arrives" {
    var timedOut = false
    do {
        let sock: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: false)
        var buf = Span<u8>(stack: 16)
        let _n: i64 = try sock.receive(&buf, length: 16, timeoutMs: 10)
    } catch e {
        timedOut = e == UDPError.timeout
    }
    expect(timedOut)
}
