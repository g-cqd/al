/// `al` POSIX BSD TCP sockets (`TCPListener`, `TCPStream`) with `poll(2)` readiness, typed `throws(NetError)`, and `FakeTransport`.
///
/// ```al
/// expect(FakeTransport.isFake && FakeTransport.clampBacklog(0) == 1 && FakeTransport.clampBacklog(9999) == 4096)
/// ```
proven mod al.std.net.tcp

use al.std.core.ops
use al.std.core.protocols
use al.std.io.stream
use al.std.net.posix
use al.std.text.string
use al.std.text.text_stream

@target(posix)
extern "C" {
    fun poll(pollDescriptors: inout Span<u8>, _ descriptorCount: u32, _ timeoutMilliseconds: i32) -> i32
    fun getpid() -> i32
}

/// Typed error domain for POSIX TCP socket and listener operations.
pub enum NetError: Error, Sendable {
    case socketFailed
    case bindFailed
    case listenFailed
    case connectFailed
    case kqueueFailed
    case acceptFailed
    case sendFailed
    case receiveFailed

    /// Numeric `Error` code (`1..8`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .socketFailed { 1 } case .bindFailed { 2 } case .listenFailed { 3 } case .connectFailed { 4 }
            case .kqueueFailed { 5 } case .acceptFailed { 6 } case .sendFailed { 7 } case .receiveFailed { 8 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .socketFailed { "socket failed" } case .bindFailed { "bind failed" }
            case .listenFailed { "listen failed" } case .connectFailed { "connect failed" }
            case .kqueueFailed { "kqueue failed" } case .acceptFailed { "accept failed" }
            case .sendFailed { "send failed" } case .receiveFailed { "receive failed" }
        }
    }
}

/// Protocol seam separating real OS sockets ([[TCP]]) from deterministic in-memory
/// fault-injectable network test doubles ([[FakeTransport]]).
pub protocol SocketTransport {
    static var isFake: bool { get }
    static fun clampBacklog(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 }
}

/// Linear POSIX TCP connection stream — automatically released on every exit path via `Releasable`.
pub linear struct TCPStream: Releasable, Sendable, ByteReader, ByteWriter {
    let fileDescriptor: i32
    let peerPort: u16

    /// Underlying OS socket file descriptor.
    pub var rawFileDescriptor: i32 spec { ensures result == self.fileDescriptor } {
        self.fileDescriptor
    }

    /// Remote peer TCP port associated with this stream.
    pub var port: u16 spec { ensures result == self.peerPort } { self.peerPort }

    /// Connects a new linear [[TCPStream]] to `127.0.0.1:port`.
    pub static fun connectLoopback(port: u16) throws(NetError) -> TCPStream
    spec { effects io.net } {
        let descriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockStream, protocolNumber: POSIXNet.ipProtoTCP)
        if descriptor < 0 {
            throw .socketFailed
        }
        if POSIXNet.connectLoopbackFileDescriptor(descriptor, port: port) != 0 {
            POSIXNet.closeFileDescriptor(descriptor)
            throw .connectFailed
        }
        TCPStream(fileDescriptor: descriptor, peerPort: port)
    }

    /// Waits via portable POSIX `poll(2)` for incoming data on this stream (1-second timeout).
    pub fun waitReadable() throws(NetError) -> bool
    spec { effects io.net } {
        try TCP.waitReadableFileDescriptor(self.fileDescriptor)
    }

    /// Sends `length` bytes from `data` over this TCP stream (strictly bounds-checked against `data.count`).
    pub fun sendString(_ data: Span<u8>, length: usize) throws(NetError) -> i64
    spec { effects io.net, no_alloc, no_recursion } {
        if length > data.count {
            throw .sendFailed
        }
        let written: i64 = POSIXNet.sendSpan(self.fileDescriptor, data, length: length)
        if written != (length as i64) {
            throw .sendFailed
        }
        written
    }

    /// Sends `length` bytes from a byte `Span<u8>` over this TCP stream.
    pub fun sendBytes(_ data: Span<u8>, length: usize) throws(NetError) -> i64
    spec { effects io.net, no_alloc, no_recursion } {
        if length > data.count {
            throw .sendFailed
        }
        let written: i64 = POSIXNet.sendSpan(self.fileDescriptor, data, length: length)
        if written != (length as i64) {
            throw .sendFailed
        }
        written
    }

    /// Receives up to `length` bytes into `buffer`.
    pub fun receiveInto(buffer: inout Span<u8>, length: usize) throws(NetError) -> i64
    spec { effects io.net, no_alloc, no_recursion } {
        if length > buffer.count {
            throw .receiveFailed
        }
        let received: i64 = POSIXNet.receiveSpan(self.fileDescriptor, &buffer, length: length)
        if received < 0 {
            throw .receiveFailed
        }
        received
    }

    /// `ByteReader` conformance: receives up to `dst.count` bytes into `dst` (`0` on EOF/error, `wasm32`-safe).
    pub mutating fun read(into dst: inout Span<u8>) -> usize
    spec { effects io.net, no_alloc, no_recursion } {
        if dst.count == 0 { return 0 }
        let got: i64 = POSIXNet.receiveSpan(self.fileDescriptor, &dst, length: dst.count)
        got > 0 ? (got as usize) : 0
    }

    /// `ByteWriter` conformance: sends up to `src.count` bytes over this TCP stream (`0` on error, `wasm32`-safe).
    pub mutating fun write(_ src: Span<u8>) -> usize
    spec { effects io.net, no_alloc, no_recursion } {
        if src.count == 0 { return 0 }
        let sent: i64 = POSIXNet.sendSpan(self.fileDescriptor, src, length: src.count)
        sent > 0 ? (sent as usize) : 0
    }

    /// Consumes this linear [[TCPStream]] and closes the underlying POSIX socket file descriptor.
    pub consuming fun release()
    spec { effects io.net } { POSIXNet.closeFileDescriptor(self.fileDescriptor) }

    /// Streams `"TCPStream(fd=<fd>, peerPort=<p>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"TCPStream(fd=")
            && TextStreamFmt.writeI64(to: &stream, self.fileDescriptor as i64)
            && TextStreamFmt.writeText(to: &stream, b", peerPort=")
            && TextStreamFmt.writeU64(to: &stream, self.peerPort as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"TCPStream(fd=<fd>, peerPort=<p>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
    }
}

/// Linear POSIX TCP listening socket bound to a local IPv4 address and port.
pub linear struct TCPListener: Releasable, Sendable {
    let fileDescriptor: i32
    let localPort: u16

    /// Underlying listening OS socket file descriptor.
    pub var rawFileDescriptor: i32 spec { ensures result == self.fileDescriptor } {
        self.fileDescriptor
    }

    /// Returns the local TCP port bound to this listener.
    pub fun port() -> u16 spec { ensures result == self.localPort } { self.localPort }

    /// Binds and listens on `127.0.0.1:port` (`port == 0` assigns an ephemeral OS port).
    pub static fun bindLoopback(port: u16, backlog: i32) throws(NetError) -> TCPListener
    spec { effects io.net } {
        let descriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockStream, protocolNumber: POSIXNet.ipProtoTCP)
        if descriptor < 0 {
            throw .socketFailed
        }
        let _reuseAddress: i32 = POSIXNet.setOptionU32(descriptor, level: POSIXNet.solSocket, option: POSIXNet.soReuseAddress, value: 1)
        if POSIXNet.bindLoopbackFileDescriptor(descriptor, port: port) != 0 {
            POSIXNet.closeFileDescriptor(descriptor)
            throw .bindFailed
        }
        if POSIXNet.listenFileDescriptor(descriptor, backlog: TCP.clampBacklog(backlog)) != 0 {
            POSIXNet.closeFileDescriptor(descriptor)
            throw .listenFailed
        }
        TCPListener(fileDescriptor: descriptor, localPort: POSIXNet.boundPort(descriptor))
    }

    /// Waits for an incoming connection and accepts a linear [[TCPStream]].
    pub fun acceptStream() throws(NetError) -> TCPStream
    spec { effects io.net } {
        let ready: bool = try TCP.waitReadableFileDescriptor(self.fileDescriptor)
        if !ready {
            throw .acceptFailed
        }
        var peerAddress = Span<u8>(capacity: 16)
        let serverFileDescriptor: i32 = POSIXNet.acceptPeer(self.fileDescriptor, &peerAddress)
        if serverFileDescriptor < 0 {
            throw .acceptFailed
        }
        TCPStream(fileDescriptor: serverFileDescriptor, peerPort: POSIXNet.decodePort(peerAddress))
    }

    /// Consumes this linear [[TCPListener]] and closes the listening file descriptor.
    pub consuming fun release()
    spec { effects io.net } { POSIXNet.closeFileDescriptor(self.fileDescriptor) }

    /// Streams `"TCPListener(fd=<fd>, port=<p>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"TCPListener(fd=")
            && TextStreamFmt.writeI64(to: &stream, self.fileDescriptor as i64)
            && TextStreamFmt.writeText(to: &stream, b", port=")
            && TextStreamFmt.writeU64(to: &stream, self.localPort as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"TCPListener(fd=<fd>, port=<p>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
    }
}

/// Live POSIX BSD TCP transport constants and helpers delegating to `POSIXNet`.
pub struct TCP: SocketTransport, Sendable {
    /// `false` because [[TCP]] uses real OS sockets.
    pub static var isFake: bool spec { ensures result == false } { false }
    /// IPv4 address family (`AF_INET = 2`).
    pub static let afInet: i32 = POSIXNet.afInet
    /// IPv6 address family (`AF_INET6 = 30`).
    pub static let afInet6: i32 = POSIXNet.afInet6
    /// Stream socket kind (`SOCK_STREAM = 1`).
    pub static let sockStream: i32 = POSIXNet.sockStream
    /// Datagram socket kind (`SOCK_DGRAM = 2`).
    pub static let sockDatagram: i32 = POSIXNet.sockDatagram
    /// Socket-level `setsockopt` namespace (`SOL_SOCKET = 0xFFFF`).
    pub static let solSocket: i32 = POSIXNet.solSocket
    /// Allow local address reuse (`SO_REUSEADDR = 0x0004`).
    pub static let soReuseAddress: i32 = POSIXNet.soReuseAddress
    /// TCP transport protocol number (`IPPROTO_TCP = 6`).
    pub static let ipProtoTCP: i32 = POSIXNet.ipProtoTCP
    /// Disable Nagle's algorithm (`TCP_NODELAY = 0x01`).
    pub static let tcpNoDelay: i32 = POSIXNet.tcpNoDelay

    private static fun rawPoll(_ pollDescriptor: inout Span<u8>, timeoutMs: i32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { poll(&pollDescriptor, 1, timeoutMs) } }
    }

    private static fun currentProcessId() -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { getpid() } }
    }

    /// Waits for `fileDescriptor` to become readable via portable POSIX `poll(2)` (1-second timeout).
    pub static fun waitReadableFileDescriptor(_ fileDescriptor: i32) throws(NetError) -> bool
    spec { effects io.net } {
        var pollDescriptor = Span<u8>(capacity: 8)
        for index in 0..8 {
            pollDescriptor[index] = 0
        }
        let descriptorBits = fileDescriptor as u32
        pollDescriptor[0] = (descriptorBits & 0xFF) as u8
        pollDescriptor[1] = ((descriptorBits >> 8) & 0xFF) as u8
        pollDescriptor[2] = ((descriptorBits >> 16) & 0xFF) as u8
        pollDescriptor[3] = ((descriptorBits >> 24) & 0xFF) as u8
        pollDescriptor[4] = 1
        let ready: i32 = TCP.rawPoll(&pollDescriptor, timeoutMs: 1000)
        if ready < 0 {
            throw .kqueueFailed
        }
        let revents: u32 = (pollDescriptor[6] as u32) | ((pollDescriptor[7] as u32) << 8)
        if (revents & 0x28) != 0 {
            throw .kqueueFailed
        }
        ready > 0 && (revents & 0x11) != 0
    }

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.
    pub static fun clampBacklog(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }
}

/// Deterministic zero-port [[SocketTransport]] fake with typed [[NetError]] fault injection.
pub struct FakeTransport: SocketTransport, TextOutputStreamable {
    var connectCount: u32
    var bytesSent: usize
    var failNextSend: bool

    /// `true` because [[FakeTransport]] is an in-memory test double.
    pub static var isFake: bool spec { ensures result == true } { true }

    /// Clamps a listen backlog to safe POSIX bounds `[1, 4096]`.
    pub static fun clampBacklog(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 } { TCP.clampBacklog(requested) }

    /// Creates a fresh zero-counter [[FakeTransport]] with fault injection disabled.
    pub init()
    spec {
        ensures result.connectCount == 0
        ensures result.bytesSent == 0
        ensures result.failNextSend == false
    } {
        FakeTransport(connectCount: 0, bytesSent: 0, failNextSend: false)
    }

    /// Increments and returns the simulated connection count.
    pub mutating fun recordConnect() -> u32
    spec {
        requires self.connectCount < 0xFFFFFFFF
        ensures result == self.connectCount && result >= 1
    } {
        self.connectCount += 1
        self.connectCount
    }

    /// Records `byteLength` transmitted bytes, or throws [[NetError.sendFailed]] once when `failNextSend` is set.
    pub mutating fun recordSend(byteLength: usize) throws(NetError)
    spec { requires self.bytesSent <= 1_000_000_000 && byteLength <= 1_000_000_000 } {
        if self.failNextSend {
            self.failNextSend = false
            throw .sendFailed
        }
        self.bytesSent += byteLength
    }

    /// `TextOutputStreamable`: writes `"FakeTransport(connects=<c>, bytesSent=<b>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"FakeTransport(connects=")
            && TextStreamFmt.writeU64(to: &stream, self.connectCount as u64)
            && TextStreamFmt.writeText(to: &stream, b", bytesSent=")
            && TextStreamFmt.writeU64(to: &stream, self.bytesSent as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"FakeTransport(connects=<c>, bytesSent=<b>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

suite "SocketTransport Protocol (Linear TCPListener/TCPStream + throws(NetError))" {
    test "TCP.clampBacklog enforces valid POSIX bounds" for requested in [0, 1, 128, 4096, 99999] {
        let clamped: i32 = TCP.clampBacklog(requested as i32)
        expect(clamped >= 1)
        expect(clamped <= 4096)
    }

    throws test "FakeTransport tracks connections, bytes sent, and throws deterministic NetError.sendFailed" {
        var transport = FakeTransport()
        let firstConnect: u32 = transport.recordConnect()
        try transport.recordSend(128)
        transport.failNextSend = true
        let caughtSendError: bool = do {
            try transport.recordSend(64)
            false
        } catch error {
            switch error {
                case .sendFailed { true }
                default { false }
            }
        }
        try transport.recordSend(64)
        expect(FakeTransport.isFake)
        expect(!TCP.isFake)
        expect(TCP.afInet6 == 30 || TCP.afInet6 == 10)
        expect(TCP.sockDatagram == 2)
        expect(TCP.tcpNoDelay == 1)
        expect(firstConnect == 1)
        expect(caughtSendError)
        expect(transport.bytesSent == 192)
    }

    serialized throws test "Linear TCPListener & TCPStream run full loopback accept/send/recv via throws(NetError)" {
        let processIdentifier: i32 = TCP.currentProcessId()
        let listener: TCPListener = try TCPListener.bindLoopback(port: 0, backlog: 128)
        let client: TCPStream = try TCPStream.connectLoopback(port: listener.port())
        let server: TCPStream = try listener.acceptStream()

        let sentCount: i64 = try client.sendString("al-tcp-ok!", length: 10)
        let ready: bool = try server.waitReadable()
        var receiveBuffer = Span<u8>(stack: 32)
        let receivedCount: i64 = try server.receiveInto(&receiveBuffer, length: 10)

        expect(processIdentifier > 0)
        expect(listener.rawFileDescriptor >= 0)
        expect(client.rawFileDescriptor >= 0)
        expect(listener.port() > 0)
        expect(sentCount == 10)
        expect(ready)
        expect(receivedCount == 10)
        expect(receiveBuffer[0] == 97)
        expect(receiveBuffer[1] == 108)
        expect(receiveBuffer[9] == 33)
    }
}
