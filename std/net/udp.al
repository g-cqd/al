/// Linear POSIX/Darwin UDP socket (`UDPSocket`) with `SO_REUSEPORT` & `sendto`/`recvfrom` (`proven`).
///
/// ```al
/// var addr = Span<u8>(stack: 16)
/// UDP.encodeLoopback(&addr, port: 4433)
/// expect(UDP.decodePort(addr) == 4433)
/// ```
proven mod al.std.net.udp

use al.std.core.ops
use al.std.net.posix

native fun sendto(_ fileDescriptor: i32, _ buffer: Span<u8>, _ length: usize, _ flags: i32, _ address: Span<u8>, _ addressLength: u32) -> i64
native fun recvfrom(
    _ fileDescriptor: i32,
    buffer: inout Span<u8>,
    _ length: usize,
    _ flags: i32,
    address: inout Span<u8>,
    addressLength: inout Span<u32>
) -> i64

/// Typed error domain for UDP socket operations.
pub enum UDPError {
    case socketFailed
    case bindFailed
    case sendFailed
    case receiveFailed
    case optionFailed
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

/// Linear POSIX UDP socket — automatically released via `Releasable`.
pub linear struct UDPSocket: Releasable {
    let fileDescriptor: i32
    let localPort: u16

    /// Returns the underlying OS socket file descriptor.
    pub fun rawFileDescriptor() -> i32 spec { ensures result == self.fileDescriptor } {
        self.fileDescriptor
    }

    /// Returns the local UDP port bound to this socket.
    pub fun port() -> u16 spec { ensures result == self.localPort } { self.localPort }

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
        let sentCount: i64 = sendto(self.fileDescriptor, buffer, length, 0, destination, 16)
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
        sendto(self.fileDescriptor, buffer, length, POSIXNet.messageDontWait, destination, 16)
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
        let receivedCount: i64 = recvfrom(self.fileDescriptor, &buffer, length, 0, &peerAddress, &peerLength)
        if receivedCount < 0 {
            throw .receiveFailed
        }
        receivedCount
    }

    /// Consumes and closes the UDP socket file descriptor.
    pub consuming fun release()
    spec { effects io.net, no_alloc, no_recursion } { POSIXNet.closeFileDescriptor(self.fileDescriptor) }
}

test "UDPSocket loopback datagram round-trip with SO_REUSEPORT" {
    var succeeded = false
    do {
        let server: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: true)
        let client: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: false)

        let payload: Span<u8> = "QUIC"
        let sentCount: i64 = try client.sendToLoopback(payload, length: 4, port: server.port())

        var receiveBuffer = Span<u8>(stack: 16)
        var peerAddress = Span<u8>(stack: 16)
        let receivedCount: i64 = try server.receiveFrom(&receiveBuffer, length: 16, &peerAddress)
        let peerPort: u16 = UDP.decodePort(peerAddress)

        succeeded = sentCount == 4 && receivedCount == 4 && peerPort == client.port()
            && receiveBuffer[0] == 81 && receiveBuffer[1] == 85 && receiveBuffer[2] == 73 && receiveBuffer[3] == 67
    } catch _ {
        succeeded = false
    }
    expect(succeeded)
}
