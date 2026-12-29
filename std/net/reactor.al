/// `al` Darwin `kqueue(2)` multi-connection event reactor (`KqueueReactor`) (`proven`).
///
/// ```al
/// expect(Reactor.eventAdd == 0x0001 && Reactor.eventEnable == 0x0004 && Reactor.eventClear == 0x0020)
/// ```
proven mod al.std.net.reactor

use al.std.core.endian
use al.std.core.ops
use al.std.core.protocols
use al.std.net.posix
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun kqueue() -> i32
    fun kevent(
        _ kqueueDescriptor: i32,
        _ changeList: Span<u8>,
        _ changeCount: i32,
        eventList: inout Span<u8>,
        _ eventCount: i32,
        _ timeout: Span<u8>
    ) -> i32
}

/// Typed error domain for `KqueueReactor` operations.
pub enum ReactorError: Error, Sendable {
    case kqueueFailed
    case keventFailed
    case socketFailed
    case bindFailed
    case listenFailed
    case connectFailed

    /// Numeric `Error` code (`1..6`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .kqueueFailed { 1 } case .keventFailed { 2 } case .socketFailed { 3 }
            case .bindFailed { 4 } case .listenFailed { 5 } case .connectFailed { 6 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .kqueueFailed { "kqueue failed" } case .keventFailed { "kevent failed" }
            case .socketFailed { "socket failed" } case .bindFailed { "bind failed" }
            case .listenFailed { "listen failed" } case .connectFailed { "connect failed" }
        }
    }

    /// Streams the human-readable error message directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let msg: Span<u8> = switch self {
            case .kqueueFailed { b"kqueue failed" } case .keventFailed { b"kevent failed" }
            case .socketFailed { b"socket failed" } case .bindFailed { b"bind failed" }
            case .listenFailed { b"listen failed" } case .connectFailed { b"connect failed" }
        }
        TextStreamFmt.writeText(to: &stream, msg)
    }

    /// Formats this error into an inline SSO `String` (`<= 14 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Decoded cross-platform kqueue event record (`Equatable`, `TextOutputStreamable`, `Sendable`, zero raw pointers).
pub struct ReactorEvent: Equatable, TextOutputStreamable, Sendable {
    pub let fileDescriptor: i32
    pub let filter: u16
    pub let flags: u16
    pub let data: i64
    pub let userData: u64

    /// `true` iff this event is an `EVFILT_READ` notification.
    pub var isRead: bool { self.filter == Reactor.eventFilterRead }
    /// `true` iff this event is an `EVFILT_WRITE` notification.
    pub var isWrite: bool { self.filter == Reactor.eventFilterWrite }
    /// `true` iff the peer signaled `EV_EOF`.
    pub var isEOF: bool { (self.flags & Reactor.eventEOF) != 0 }

    private static fun filterName(_ filter: u16) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if filter == Reactor.eventFilterRead { return b"READ" }
        filter == Reactor.eventFilterWrite ? b"WRITE" : b"OTHER"
    }

    /// `TextOutputStreamable`: writes `"ReactorEvent(fd=<fd>, filter=<READ|WRITE|OTHER>, flags=0x<hex>, data=<d>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"ReactorEvent(fd=")
            && TextStreamFmt.writeI64(to: &stream, self.fileDescriptor as i64)
            && TextStreamFmt.writeText(to: &stream, b", filter=")
            && TextStreamFmt.writeText(to: &stream, ReactorEvent.filterName(self.filter))
        if !okHead { return false }
        TextStreamFmt.writeText(to: &stream, b", flags=0x")
            && TextStreamFmt.writeHex(to: &stream, self.flags as u64)
            && TextStreamFmt.writeText(to: &stream, b", data=")
            && TextStreamFmt.writeI64(to: &stream, self.data)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats this event summary into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Darwin `struct kevent` (32-byte ARM64/x86_64) layout helpers & reactor socket API (`proven`).
pub struct Reactor: Sendable {
    /// Darwin `EVFILT_READ` (`-1`, `0xFFFF`) read-readiness filter identifier.
    pub static let eventFilterRead: u16 = 0xFFFF
    /// Darwin `EVFILT_WRITE` (`-2`, `0xFFFE`) write-readiness filter identifier.
    pub static let eventFilterWrite: u16 = 0xFFFE
    /// `EV_ADD` (`0x0001`): registers a new event filter with the kqueue.
    pub static let eventAdd: u16 = 0x0001
    /// `EV_DELETE` (`0x0002`): removes an event filter from the kqueue.
    pub static let eventDelete: u16 = 0x0002
    /// `EV_ENABLE` (`0x0004`): permits delivery of a registered event.
    pub static let eventEnable: u16 = 0x0004
    /// `EV_DISABLE` (`0x0008`): suppresses delivery without removing the filter.
    pub static let eventDisable: u16 = 0x0008
    /// `EV_CLEAR` (`0x0020`): edge-triggered reset after delivery to userspace.
    pub static let eventClear: u16 = 0x0020
    /// `EV_EOF` (`0x8000`): peer closed or filter reached end-of-file.
    pub static let eventEOF: u16 = 0x8000
    /// Byte size of one 64-bit Darwin `struct kevent` entry (`32` bytes).
    pub static let keventByteCount: usize = 32

    private static fun writeU64(buffer: inout Span<u8>, at offset: usize, _ value: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= buffer.count && buffer.count <= 1_000_000_000
    } {
        let _end: usize = Endian.storeLE64(&buffer, at: offset, value)
    }

    private static fun readU64(_ buffer: Span<u8>, at offset: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= buffer.count && buffer.count <= 1_000_000_000
    } {
        Endian.loadLE64(buffer, at: offset)
    }

    /// Encodes one 32-byte Darwin `struct kevent` entry into `buffer[offset..offset+32)`.
    pub static fun encodeKevent(buffer: inout Span<u8>, at offset: usize, fileDescriptor: i32, filter: u16, flags: u16, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 999_900 && offset + 32 <= buffer.count && fileDescriptor >= 0
    } {
        for index in 0..32 {
            buffer[offset + index] = 0
        }
        Reactor.writeU64(&buffer, at: offset, fileDescriptor as u64)
        buffer[offset + 8] = (filter & 0xFF) as u8
        buffer[offset + 9] = ((filter >> 8) & 0xFF) as u8
        buffer[offset + 10] = (flags & 0xFF) as u8
        buffer[offset + 11] = ((flags >> 8) & 0xFF) as u8
        Reactor.writeU64(&buffer, at: offset + 24, userData)
    }

    /// Encodes a 16-byte POSIX `struct timespec` from `milliseconds`.
    pub static fun encodeTimespecMilliseconds(timespec: inout Span<u8>, milliseconds: u32)
    spec {
        effects no_alloc, no_recursion
        requires timespec.count >= 16
    } {
        Reactor.writeU64(&timespec, at: 0, (milliseconds / 1000) as u64)
        Reactor.writeU64(&timespec, at: 8, ((milliseconds % 1000) as u64) *% 1_000_000)
    }

    /// Decodes the socket file descriptor (`ident`) from `events[index]`.
    pub static fun eventFileDescriptor(_ events: Span<u8>, index: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        (Reactor.readU64(events, at: index *% 32) & 0x7FFF_FFFF) as i32
    }

    private static fun eventU16(_ events: Span<u8>, index: usize, fieldOffset: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && fieldOffset <= 30 && (index *% 32) +% fieldOffset +% 2 <= events.count
    } {
        let position: usize = (index *% 32) +% fieldOffset
        ((events[position + 1] as u16) << 8) | (events[position] as u16)
    }

    /// Decodes the `filter` field (`EVFILT_READ` / `EVFILT_WRITE`) from `events[index]`.
    pub static fun eventFilter(_ events: Span<u8>, index: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } { Reactor.eventU16(events, index: index, fieldOffset: 8) }

    /// Decodes the `flags` bitmask (`EV_EOF`, `EV_ERROR`, ...) from `events[index]`.
    pub static fun eventFlags(_ events: Span<u8>, index: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } { Reactor.eventU16(events, index: index, fieldOffset: 10) }

    /// Decodes the kernel-reported `data` count (bytes readable/writable or listen backlog) from `events[index]`.
    pub static fun eventData(_ events: Span<u8>, index: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        Reactor.readU64(events, at: (index *% 32) +% 16) as i64
    }

    /// Decodes the opaque `udata` token attached when registering `events[index]`.
    pub static fun eventUserData(_ events: Span<u8>, index: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        Reactor.readU64(events, at: (index *% 32) +% 24)
    }

    /// Decodes one 32-byte `struct kevent` entry into a `TextOutputStreamable` `ReactorEvent` (`no_alloc`).
    pub static fun decodeEvent(_ events: Span<u8>, index: usize) -> ReactorEvent
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        ReactorEvent(
            fileDescriptor: Reactor.eventFileDescriptor(events, index: index),
            filter: Reactor.eventFilter(events, index: index),
            flags: Reactor.eventFlags(events, index: index),
            data: Reactor.eventData(events, index: index),
            userData: Reactor.eventUserData(events, index: index)
        )
    }

    /// Applies `TCP_NODELAY` and `SO_NOSIGPIPE` to `fileDescriptor`.
    pub static fun tuneTCPFileDescriptor(_ fileDescriptor: i32)
    spec { effects io.net, no_alloc, no_recursion } { POSIXNet.tuneTCPFileDescriptor(fileDescriptor) }

    /// Creates a `SO_REUSEADDR | SO_REUSEPORT | SO_NOSIGPIPE` TCP listener on `127.0.0.1:port`.
    pub static fun listenLoopback(port: u16, backlog: i32, boundPortOutput: inout Span<u32>) throws(ReactorError) -> i32
    spec {
        effects io.net, no_alloc, no_recursion
        requires boundPortOutput.count >= 1
    } {
        let fileDescriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockStream, protocolNumber: POSIXNet.ipProtoTCP)
        if fileDescriptor < 0 {
            throw .socketFailed
        }
        let _reuseAddress: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket, option: POSIXNet.soReuseAddress, value: 1)
        let _reusePort: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket, option: POSIXNet.soReusePort, value: 1)
        let _noSIGPIPE: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket, option: POSIXNet.soNoSIGPIPE, value: 1)
        if POSIXNet.bindLoopbackFileDescriptor(fileDescriptor, port: port) != 0 {
            POSIXNet.closeFileDescriptor(fileDescriptor)
            throw .bindFailed
        }
        if POSIXNet.listenFileDescriptor(fileDescriptor, backlog: backlog) != 0 {
            POSIXNet.closeFileDescriptor(fileDescriptor)
            throw .listenFailed
        }
        boundPortOutput[0] = POSIXNet.boundPort(fileDescriptor) as u32
        fileDescriptor
    }

    /// Accepts one queued peer on `listenFileDescriptor` and applies `TCP_NODELAY` + `SO_NOSIGPIPE`.
    pub static fun acceptNonblocking(_ listenFileDescriptor: i32) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        var peerAddress = Span<u8>(stack: 16)
        let clientFileDescriptor: i32 = POSIXNet.acceptPeer(listenFileDescriptor, &peerAddress)
        if clientFileDescriptor >= 0 {
            POSIXNet.tuneTCPFileDescriptor(clientFileDescriptor)
        }
        clientFileDescriptor
    }

    /// Opens a TCP client socket connected to `127.0.0.1:port` with `TCP_NODELAY` + `SO_NOSIGPIPE`.
    pub static fun connectLoopback(port: u16) throws(ReactorError) -> i32
    spec { effects io.net, no_alloc, no_recursion } {
        let fileDescriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockStream, protocolNumber: POSIXNet.ipProtoTCP)
        if fileDescriptor < 0 {
            throw .socketFailed
        }
        if POSIXNet.connectLoopbackFileDescriptor(fileDescriptor, port: port) != 0 {
            POSIXNet.closeFileDescriptor(fileDescriptor)
            throw .connectFailed
        }
        POSIXNet.tuneTCPFileDescriptor(fileDescriptor)
        fileDescriptor
    }

    /// Sends `buffer[0..length)` over `fileDescriptor` (blocking).
    pub static fun sendSpan(_ fileDescriptor: i32, _ buffer: Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } { POSIXNet.sendSpan(fileDescriptor, buffer, length: length) }

    /// Sends `buffer[0..length)` over `fileDescriptor` without blocking (`MSG_DONTWAIT`).
    pub static fun sendNonblocking(_ fileDescriptor: i32, _ buffer: Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } { POSIXNet.sendNonblocking(fileDescriptor, buffer, length: length) }

    /// Receives up to `length` bytes into `buffer[0..length)` from `fileDescriptor` (blocking).
    pub static fun receiveSpan(_ fileDescriptor: i32, buffer: inout Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } { POSIXNet.receiveSpan(fileDescriptor, &buffer, length: length) }

    /// Receives up to `length` bytes into `buffer[0..length)` from `fileDescriptor` without blocking (`MSG_DONTWAIT`).
    pub static fun receiveNonblocking(_ fileDescriptor: i32, buffer: inout Span<u8>, length: usize) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= buffer.count
    } { POSIXNet.receiveNonblocking(fileDescriptor, &buffer, length: length) }

    /// Half-closes the write half (`SHUT_WR`) of `fileDescriptor`.
    pub static fun shutdownWrite(_ fileDescriptor: i32)
    spec { effects io.net, no_alloc, no_recursion } { POSIXNet.shutdownWrite(fileDescriptor) }

    /// Closes a POSIX socket file descriptor.
    pub static fun closeFileDescriptor(_ fileDescriptor: i32)
    spec { effects io.net, no_alloc, no_recursion } { POSIXNet.closeFileDescriptor(fileDescriptor) }
}

/// Linear Darwin `kqueue(2)` event reactor (automatically released via `Releasable`).
pub linear struct KqueueReactor: Releasable {
    let kqueueDescriptor: i32

    /// Underlying OS `kqueue(2)` file descriptor.
    pub var rawFileDescriptor: i32 spec { ensures result == self.kqueueDescriptor } {
        self.kqueueDescriptor
    }

    /// Creates a new OS `kqueue(2)` descriptor, throwing [[ReactorError.kqueueFailed]] on failure.
    pub init() throws(ReactorError)
    spec { effects io.net, no_alloc, no_recursion } {
        switch Target.os {
            case .macOS, .iOS {
                let descriptor: i32 = kqueue()
                if descriptor < 0 { throw .kqueueFailed }
                KqueueReactor(kqueueDescriptor: descriptor)
            }
            default { throw .kqueueFailed }
        }
    }

    private fun applyFilter(fileDescriptor: i32, filter: u16, flags: u16, userData: u64) throws(ReactorError)
    spec {
        effects io.net, no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        switch Target.os {
            case .macOS, .iOS {
                var change = Span<u8>(stack: 32)
                var empty = Span<u8>(stack: 32)
                var timespec = Span<u8>(stack: 16)
                Reactor.encodeKevent(&change, at: 0, fileDescriptor: fileDescriptor, filter: filter, flags: flags, userData: userData)
                Reactor.encodeTimespecMilliseconds(&timespec, milliseconds: 0)
                if kevent(self.kqueueDescriptor, change, 1, &empty, 0, timespec) < 0 {
                    throw .keventFailed
                }
            }
            default { throw .keventFailed }
        }
    }

    /// Registers `EVFILT_READ` interest for `fileDescriptor` tagged with `userData`.
    pub fun registerRead(fileDescriptor: i32, userData: u64) throws(ReactorError)
    spec {
        effects io.net, no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        try self.applyFilter(fileDescriptor: fileDescriptor, filter: Reactor.eventFilterRead, flags: Reactor.eventAdd | Reactor.eventEnable, userData: userData)
    }

    /// Registers `EVFILT_WRITE` interest for `fileDescriptor` tagged with `userData`.
    pub fun registerWrite(fileDescriptor: i32, userData: u64) throws(ReactorError)
    spec {
        effects io.net, no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        try self.applyFilter(fileDescriptor: fileDescriptor, filter: Reactor.eventFilterWrite, flags: Reactor.eventAdd | Reactor.eventEnable, userData: userData)
    }

    /// Removes `EVFILT_WRITE` interest for `fileDescriptor`.
    pub fun unregisterWrite(fileDescriptor: i32) throws(ReactorError)
    spec {
        effects io.net, no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        try self.applyFilter(fileDescriptor: fileDescriptor, filter: Reactor.eventFilterWrite, flags: Reactor.eventDelete, userData: 0)
    }

    /// Submits `changeCount` queued filter updates AND waits up to `timeoutMilliseconds` for `maximumEvents` in ONE syscall.
    pub fun pollBatch(_ changes: Span<u8>, changeCount: i32, events: inout Span<u8>, maximumEvents: i32, timeoutMilliseconds: u32) throws(ReactorError) -> i32
    spec {
        effects io.net, no_alloc, no_recursion
    } {
        switch Target.os {
            case .macOS, .iOS {
                let chOk: bool = changeCount >= 0 && changeCount <= 512 && ((changeCount as usize) *% 32) <= changes.count
                let evOk: bool = maximumEvents >= 1 && maximumEvents <= 512 && ((maximumEvents as usize) *% 32) <= events.count
                if !chOk || !evOk { throw .keventFailed }
                var timespec = Span<u8>(stack: 16)
                Reactor.encodeTimespecMilliseconds(&timespec, milliseconds: timeoutMilliseconds)
                let readyCount: i32 = kevent(self.kqueueDescriptor, changes, changeCount, &events, maximumEvents, timespec)
                if readyCount < 0 { throw .keventFailed }
                readyCount
            }
            default { throw .keventFailed }
        }
    }

    /// Polls up to `maximumEvents` ready kevents with no pending filter changes.
    pub fun poll(events: inout Span<u8>, maximumEvents: i32, timeoutMilliseconds: u32) throws(ReactorError) -> i32
    spec {
        effects io.net, no_alloc, no_recursion
        requires maximumEvents >= 1 && maximumEvents <= 512 && ((maximumEvents as usize) *% 32) <= events.count
    } {
        var emptyChanges = Span<u8>(stack: 32)
        try self.pollBatch(emptyChanges, changeCount: 0, &events, maximumEvents: maximumEvents, timeoutMilliseconds: timeoutMilliseconds)
    }

    /// Consumes and closes the underlying `kqueue(2)` file descriptor.
    pub consuming fun release()
    spec { effects io.net, no_alloc, no_recursion } { POSIXNet.closeFileDescriptor(self.kqueueDescriptor) }
}

@target(macos)
test "KqueueReactor accepts and echoes loopback TCP via raw Span<u8> syscalls" {
    var succeeded = false
    do {
        let reactor: KqueueReactor = try KqueueReactor()
        var boundPort = Span<u32>(stack: 1)
        let listenFileDescriptor: i32 = try Reactor.listenLoopback(port: 0, backlog: 64, &boundPort)
        defer {
            Reactor.closeFileDescriptor(listenFileDescriptor)
        }
        if listenFileDescriptor >= 0 {
            try reactor.registerRead(fileDescriptor: listenFileDescriptor, userData: 100)
            let clientFileDescriptor: i32 = try Reactor.connectLoopback(port: boundPort[0] as u16)
            defer {
                Reactor.closeFileDescriptor(clientFileDescriptor)
            }
            var events = Span<u8>(stack: 256)
            let acceptReady: i32 = try reactor.poll(&events, maximumEvents: 8, timeoutMilliseconds: 500)
            let serverFileDescriptor: i32 = Reactor.acceptNonblocking(listenFileDescriptor)
            defer {
                Reactor.closeFileDescriptor(serverFileDescriptor)
            }
            if acceptReady >= 1 && Reactor.eventUserData(events, index: 0) == 100 && serverFileDescriptor >= 0 {
                try reactor.registerRead(fileDescriptor: serverFileDescriptor, userData: 200)
                let payload: Span<u8> = "PING"
                let sentCount: i64 = Reactor.sendSpan(clientFileDescriptor, payload, length: 4)
                let readReady: i32 = try reactor.poll(&events, maximumEvents: 8, timeoutMilliseconds: 500)
                var receiveBuffer = Span<u8>(stack: 16)
                let receivedCount: i64 = Reactor.receiveSpan(serverFileDescriptor, &receiveBuffer, length: 16)
                succeeded = sentCount == 4 && readReady >= 1 && Reactor.eventUserData(events, index: 0) == 200
                    && receivedCount == 4 && receiveBuffer[0] == 80 && receiveBuffer[3] == 71
            }
        }
    } catch _ {
        succeeded = false
    }
    expect(succeeded)
}
