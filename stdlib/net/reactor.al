/// Pure-`al` Darwin `kqueue(2)` multi-connection event reactor (`KqueueReactor`) (`proven`).
proven mod al.std.net.reactor

use al.std.core.ops
use al.std.net.posix

native fun kqueue() -> i32
native fun kevent(
    _ kqueueDescriptor: i32,
    _ changeList: Span<u8>,
    _ changeCount: i32,
    mut eventList: Span<u8>,
    _ eventCount: i32,
    _ timeout: Span<u8>
) -> i32

/// Typed error domain for `KqueueReactor` operations.
pub enum ReactorError {
    case kqueueFailed
    case keventFailed
    case socketFailed
    case bindFailed
    case listenFailed
    case connectFailed
}

/// Darwin `struct kevent` (32-byte ARM64/x86_64) layout helpers & reactor socket API (`proven`).
pub struct Reactor {
    pub fun eventFilterRead() -> u16 spec { ensures result == 0xFFFF } { 0xFFFF }
    pub fun eventFilterWrite() -> u16 spec { ensures result == 0xFFFE } { 0xFFFE }
    pub fun eventAdd() -> u16 spec { ensures result == 0x0001 } { 0x0001 }
    pub fun eventDelete() -> u16 spec { ensures result == 0x0002 } { 0x0002 }
    pub fun eventEnable() -> u16 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun eventDisable() -> u16 spec { ensures result == 0x0008 } { 0x0008 }
    pub fun eventClear() -> u16 spec { ensures result == 0x0020 } { 0x0020 }
    pub fun eventEOF() -> u16 spec { ensures result == 0x8000 } { 0x8000 }
    pub fun keventByteCount() -> usize spec { ensures result == 32 } { 32 }

    private fun writeU64(mut buffer: Span<u8>, at offset: usize, _ value: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= buffer.count
    } {
        for index in 0..8 { buffer[offset + index] = ((value >> ((index as u64) * 8)) & 0xFF) as u8 }
    }

    private fun readU64(_ buffer: Span<u8>, at offset: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= buffer.count
    } {
        var accumulator: u64 = 0
        for index in 0..8 { accumulator = accumulator | ((buffer[offset + index] as u64) << ((index as u64) * 8)) }
        accumulator
    }

    /// Encodes one 32-byte Darwin `struct kevent` entry into `buffer[offset..offset+32)`.
    pub fun encodeKevent(mut buffer: Span<u8>, at offset: usize, fileDescriptor: i32, filter: u16, flags: u16, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 999_900 && offset + 32 <= buffer.count && fileDescriptor >= 0
    } {
        for index in 0..32 { buffer[offset + index] = 0 }
        Reactor.writeU64(mut buffer, at: offset, fileDescriptor as u64)
        buffer[offset + 8] = (filter & 0xFF) as u8
        buffer[offset + 9] = ((filter >> 8) & 0xFF) as u8
        buffer[offset + 10] = (flags & 0xFF) as u8
        buffer[offset + 11] = ((flags >> 8) & 0xFF) as u8
        Reactor.writeU64(mut buffer, at: offset + 24, userData)
    }

    /// Encodes a 16-byte POSIX `struct timespec` from `milliseconds`.
    pub fun encodeTimespecMilliseconds(mut timespec: Span<u8>, milliseconds: u32)
    spec {
        effects no_alloc, no_recursion
        requires timespec.count >= 16
    } {
        Reactor.writeU64(mut timespec, at: 0, (milliseconds / 1000) as u64)
        Reactor.writeU64(mut timespec, at: 8, ((milliseconds % 1000) as u64) *% 1_000_000)
    }

    pub fun eventFileDescriptor(_ events: Span<u8>, index: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        (Reactor.readU64(events, at: index *% 32) & 0x7FFF_FFFF) as i32
    }

    private fun eventU16(_ events: Span<u8>, index: usize, fieldOffset: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && fieldOffset <= 30 && (index *% 32) +% fieldOffset +% 2 <= events.count
    } {
        let position: usize = (index *% 32) +% fieldOffset
        ((events[position + 1] as u16) << 8) | (events[position] as u16)
    }

    pub fun eventFilter(_ events: Span<u8>, index: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        Reactor.eventU16(events, index: index, fieldOffset: 8)
    }

    pub fun eventFlags(_ events: Span<u8>, index: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        Reactor.eventU16(events, index: index, fieldOffset: 10)
    }

    pub fun eventData(_ events: Span<u8>, index: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        Reactor.readU64(events, at: (index *% 32) +% 16) as i64
    }

    pub fun eventUserData(_ events: Span<u8>, index: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires index <= 4096 && (index *% 32) +% 32 <= events.count
    } {
        Reactor.readU64(events, at: (index *% 32) +% 24)
    }

    pub fun tuneTCPFileDescriptor(_ fileDescriptor: i32)
    spec { effects no_alloc, no_recursion } { POSIXNet.tuneTCPFileDescriptor(fileDescriptor) }

    /// Creates a `SO_REUSEADDR | SO_REUSEPORT | SO_NOSIGPIPE` TCP listener on `127.0.0.1:port`.
    pub fun listenLoopback(port: u16, backlog: i32, mut boundPortOutput: Span<u32>) throws(ReactorError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires boundPortOutput.count >= 1
    } {
        let fileDescriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet(), kind: POSIXNet.sockStream(), protocolNumber: POSIXNet.ipProtoTCP())
        if fileDescriptor < 0 { throw .socketFailed }
        let _reuseAddress: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket(), option: POSIXNet.soReuseAddress(), value: 1)
        let _reusePort: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket(), option: POSIXNet.soReusePort(), value: 1)
        let _noSIGPIPE: i32 = POSIXNet.setOptionU32(fileDescriptor, level: POSIXNet.solSocket(), option: POSIXNet.soNoSIGPIPE(), value: 1)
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
    pub fun acceptNonblocking(_ listenFileDescriptor: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        var peerAddress = Span<u8>(capacity: 16)
        let clientFileDescriptor: i32 = POSIXNet.acceptPeer(listenFileDescriptor, mut peerAddress)
        if clientFileDescriptor >= 0 { POSIXNet.tuneTCPFileDescriptor(clientFileDescriptor) }
        clientFileDescriptor
    }

    /// Opens a TCP client socket connected to `127.0.0.1:port` with `TCP_NODELAY` + `SO_NOSIGPIPE`.
    pub fun connectLoopback(port: u16) throws(ReactorError) -> i32
    spec { effects no_alloc, no_recursion } {
        let fileDescriptor: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet(), kind: POSIXNet.sockStream(), protocolNumber: POSIXNet.ipProtoTCP())
        if fileDescriptor < 0 { throw .socketFailed }
        if POSIXNet.connectLoopbackFileDescriptor(fileDescriptor, port: port) != 0 {
            POSIXNet.closeFileDescriptor(fileDescriptor)
            throw .connectFailed
        }
        POSIXNet.tuneTCPFileDescriptor(fileDescriptor)
        fileDescriptor
    }

    pub fun sendSpan(_ fileDescriptor: i32, _ buffer: Span<u8>, length: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= buffer.count
    } {
        POSIXNet.sendSpan(fileDescriptor, buffer, length: length)
    }

    pub fun sendNonblocking(_ fileDescriptor: i32, _ buffer: Span<u8>, length: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= buffer.count
    } {
        POSIXNet.sendNonblocking(fileDescriptor, buffer, length: length)
    }

    pub fun receiveSpan(_ fileDescriptor: i32, mut buffer: Span<u8>, length: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= buffer.count
    } {
        POSIXNet.receiveSpan(fileDescriptor, mut buffer, length: length)
    }

    pub fun receiveNonblocking(_ fileDescriptor: i32, mut buffer: Span<u8>, length: usize) -> i64
    spec {
        effects no_alloc, no_recursion
        requires length <= buffer.count
    } {
        POSIXNet.receiveNonblocking(fileDescriptor, mut buffer, length: length)
    }

    pub fun shutdownWrite(_ fileDescriptor: i32)
    spec { effects no_alloc, no_recursion } { POSIXNet.shutdownWrite(fileDescriptor) }

    pub fun closeFileDescriptor(_ fileDescriptor: i32)
    spec { effects no_alloc, no_recursion } { POSIXNet.closeFileDescriptor(fileDescriptor) }
}

/// Linear Darwin `kqueue(2)` event reactor (automatically released via `Releasable`).
pub linear struct KqueueReactor: Releasable {
    let kqueueDescriptor: i32

    pub fun rawFileDescriptor(self) -> i32 spec { ensures result == self.kqueueDescriptor } { self.kqueueDescriptor }

    pub fun create() throws(ReactorError) -> KqueueReactor
    spec { effects no_alloc, no_recursion } {
        let descriptor: i32 = kqueue()
        if descriptor < 0 { throw .kqueueFailed }
        KqueueReactor(kqueueDescriptor: descriptor)
    }

    private fun applyFilter(self, fileDescriptor: i32, filter: u16, flags: u16, userData: u64) throws(ReactorError)
    spec {
        effects no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        var change = Span<u8>(capacity: 32)
        var empty = Span<u8>(capacity: 32)
        var timespec = Span<u8>(capacity: 16)
        Reactor.encodeKevent(mut change, at: 0, fileDescriptor: fileDescriptor, filter: filter, flags: flags, userData: userData)
        Reactor.encodeTimespecMilliseconds(mut timespec, milliseconds: 0)
        if kevent(self.kqueueDescriptor, change, 1, mut empty, 0, timespec) < 0 { throw .keventFailed }
    }

    pub fun registerRead(self, fileDescriptor: i32, userData: u64) throws(ReactorError)
    spec {
        effects no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        try self.applyFilter(fileDescriptor: fileDescriptor, filter: Reactor.eventFilterRead(), flags: Reactor.eventAdd() | Reactor.eventEnable(), userData: userData)
    }

    pub fun registerWrite(self, fileDescriptor: i32, userData: u64) throws(ReactorError)
    spec {
        effects no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        try self.applyFilter(fileDescriptor: fileDescriptor, filter: Reactor.eventFilterWrite(), flags: Reactor.eventAdd() | Reactor.eventEnable(), userData: userData)
    }

    pub fun unregisterWrite(self, fileDescriptor: i32) throws(ReactorError)
    spec {
        effects no_alloc, no_recursion
        requires fileDescriptor >= 0
    } {
        try self.applyFilter(fileDescriptor: fileDescriptor, filter: Reactor.eventFilterWrite(), flags: Reactor.eventDelete(), userData: 0)
    }

    /// Submits `changeCount` queued filter updates AND waits up to `timeoutMilliseconds` for `maximumEvents` in ONE syscall!
    pub fun pollBatch(self, _ changes: Span<u8>, changeCount: i32, mut events: Span<u8>, maximumEvents: i32, timeoutMilliseconds: u32) throws(ReactorError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires changeCount >= 0 && changeCount <= 512 && ((changeCount as usize) *% 32) <= changes.count
        requires maximumEvents >= 1 && maximumEvents <= 512 && ((maximumEvents as usize) *% 32) <= events.count
    } {
        let chOk: bool = changeCount >= 0 && changeCount <= 512 && ((changeCount as usize) *% 32) <= changes.count
        let evOk: bool = maximumEvents >= 1 && maximumEvents <= 512 && ((maximumEvents as usize) *% 32) <= events.count
        if !chOk || !evOk { throw .keventFailed }
        var timespec = Span<u8>(capacity: 16)
        Reactor.encodeTimespecMilliseconds(mut timespec, milliseconds: timeoutMilliseconds)
        let readyCount: i32 = kevent(self.kqueueDescriptor, changes, changeCount, mut events, maximumEvents, timespec)
        if readyCount < 0 { throw .keventFailed }
        readyCount
    }

    pub fun poll(self, mut events: Span<u8>, maximumEvents: i32, timeoutMilliseconds: u32) throws(ReactorError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires maximumEvents >= 1 && maximumEvents <= 512 && ((maximumEvents as usize) *% 32) <= events.count
    } {
        var emptyChanges = Span<u8>(capacity: 32)
        try self.pollBatch(emptyChanges, changeCount: 0, mut events, maximumEvents: maximumEvents, timeoutMilliseconds: timeoutMilliseconds)
    }

    pub fun release(move self)
    spec { effects no_alloc, no_recursion } { POSIXNet.closeFileDescriptor(self.kqueueDescriptor) }
}

test "KqueueReactor accepts and echoes loopback TCP via raw Span<u8> syscalls" {
    var succeeded: bool = false
    do {
        let reactor: KqueueReactor = try KqueueReactor.create()
        var boundPort = Span<u32>(capacity: 1)
        let listenFileDescriptor: i32 = try Reactor.listenLoopback(port: 0, backlog: 64, mut boundPort)
        defer { Reactor.closeFileDescriptor(listenFileDescriptor) }
        if listenFileDescriptor >= 0 {
            try reactor.registerRead(fileDescriptor: listenFileDescriptor, userData: 100)
            let clientFileDescriptor: i32 = try Reactor.connectLoopback(port: boundPort[0] as u16)
            defer { Reactor.closeFileDescriptor(clientFileDescriptor) }
            var events = Span<u8>(capacity: 256)
            let acceptReady: i32 = try reactor.poll(mut events, maximumEvents: 8, timeoutMilliseconds: 500)
            let serverFileDescriptor: i32 = Reactor.acceptNonblocking(listenFileDescriptor)
            defer { Reactor.closeFileDescriptor(serverFileDescriptor) }
            if acceptReady >= 1 && Reactor.eventUserData(events, index: 0) == 100 && serverFileDescriptor >= 0 {
                try reactor.registerRead(fileDescriptor: serverFileDescriptor, userData: 200)
                let payload: Span<u8> = "PING"
                let sentCount: i64 = Reactor.sendSpan(clientFileDescriptor, payload, length: 4)
                let readReady: i32 = try reactor.poll(mut events, maximumEvents: 8, timeoutMilliseconds: 500)
                var receiveBuffer = Span<u8>(capacity: 16)
                let receivedCount: i64 = Reactor.receiveSpan(serverFileDescriptor, mut receiveBuffer, length: 16)
                succeeded = sentCount == 4 && readReady >= 1 && Reactor.eventUserData(events, index: 0) == 200
                    && receivedCount == 4 && receiveBuffer[0] == 80 && receiveBuffer[3] == 71
            }
        }
    } catch _ {
        succeeded = false
    }
    succeeded
}
