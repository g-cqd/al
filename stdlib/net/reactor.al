/// Pure-`al` Darwin `kqueue(2)` multi-connection event reactor (`KqueueReactor`) (`proven`).
///
/// Shares POSIX socket primitives via `al.std.net.posix` (`PosixNet`) and adds Darwin `kqueue(2)`
/// / `kevent(2)` batched changelist polling (`poll_batch`), `EVFILT_READ`/`EVFILT_WRITE`, and
/// `SO_REUSEPORT` multi-worker listeners.
proven mod al.std.net.reactor

use al.std.core.ops
use al.std.net.posix

native fun kqueue() -> i32
native fun kevent(
    _ kq: i32,
    _ changelist: Span<u8>,
    _ nchanges: i32,
    mut eventlist: Span<u8>,
    _ nevents: i32,
    _ timeout: Span<u8>
) -> i32

/// Typed error domain for `KqueueReactor` operations.
pub enum ReactorError {
    case kqueue_failed
    case kevent_failed
    case socket_failed
    case bind_failed
    case listen_failed
    case connect_failed
}

/// Darwin `struct kevent` (32-byte ARM64/x86_64) layout helpers & reactor socket API (`proven`).
pub struct Reactor {
    pub fun evfilt_read() -> u16 spec { ensures result == 0xFFFF } { 0xFFFF }
    pub fun evfilt_write() -> u16 spec { ensures result == 0xFFFE } { 0xFFFE }
    pub fun ev_add() -> u16 spec { ensures result == 0x0001 } { 0x0001 }
    pub fun ev_delete() -> u16 spec { ensures result == 0x0002 } { 0x0002 }
    pub fun ev_enable() -> u16 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun ev_disable() -> u16 spec { ensures result == 0x0008 } { 0x0008 }
    pub fun ev_clear() -> u16 spec { ensures result == 0x0020 } { 0x0020 }
    pub fun ev_eof() -> u16 spec { ensures result == 0x8000 } { 0x8000 }
    pub fun kevent_bytes() -> usize spec { ensures result == 32 } { 32 }

    private fun put_u64(mut buf: Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off + 8 <= buf.count } {
        for i in 0..8 { buf[off + i] = ((v >> ((i as u64) * 8)) & 0xFF) as u8 }
    }

    private fun get_u64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off + 8 <= buf.count } {
        var acc: u64 = 0
        for i in 0..8 { acc = acc | ((buf[off + i] as u64) << ((i as u64) * 8)) }
        acc
    }

    /// Encodes one 32-byte Darwin `struct kevent` entry into `buf[off..off+32)`.
    pub fun encode_kevent(mut buf: Span<u8>, at off: usize, fd: i32, filter: u16, flags: u16, udata: u64)
    spec { effects no_alloc, no_recursion; requires off <= 999_900 && off + 32 <= buf.count && fd >= 0 } {
        for i in 0..32 { buf[off + i] = 0 }
        Reactor.put_u64(mut buf, at: off, fd as u64)
        buf[off + 8] = (filter & 0xFF) as u8
        buf[off + 9] = ((filter >> 8) & 0xFF) as u8
        buf[off + 10] = (flags & 0xFF) as u8
        buf[off + 11] = ((flags >> 8) & 0xFF) as u8
        Reactor.put_u64(mut buf, at: off + 24, udata)
    }

    /// Encodes a 16-byte POSIX `struct timespec` from `ms` milliseconds.
    pub fun encode_timespec_ms(mut ts: Span<u8>, ms: u32)
    spec { effects no_alloc, no_recursion; requires ts.count >= 16 } {
        Reactor.put_u64(mut ts, at: 0, (ms / 1000) as u64)
        Reactor.put_u64(mut ts, at: 8, ((ms % 1000) as u64) *% 1_000_000)
    }

    pub fun event_fd(_ evs: Span<u8>, index idx: usize) -> i32
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.count } {
        (Reactor.get_u64(evs, at: idx *% 32) & 0x7FFF_FFFF) as i32
    }

    private fun event_u16(_ evs: Span<u8>, index idx: usize, field_off: usize) -> u16
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && field_off <= 30 && (idx *% 32) +% field_off +% 2 <= evs.count } {
        let p: usize = (idx *% 32) +% field_off
        ((evs[p + 1] as u16) << 8) | (evs[p] as u16)
    }

    pub fun event_filter(_ evs: Span<u8>, index idx: usize) -> u16
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.count } {
        Reactor.event_u16(evs, index: idx, field_off: 8)
    }

    pub fun event_flags(_ evs: Span<u8>, index idx: usize) -> u16
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.count } {
        Reactor.event_u16(evs, index: idx, field_off: 10)
    }

    pub fun event_data(_ evs: Span<u8>, index idx: usize) -> i64
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.count } {
        Reactor.get_u64(evs, at: (idx *% 32) +% 16) as i64
    }

    pub fun event_udata(_ evs: Span<u8>, index idx: usize) -> u64
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.count } {
        Reactor.get_u64(evs, at: (idx *% 32) +% 24)
    }

    pub fun tune_tcp_fd(_ fd: i32)
    spec { effects no_alloc, no_recursion } { PosixNet.tune_tcp_fd(fd) }

    /// Creates a `SO_REUSEADDR | SO_REUSEPORT | SO_NOSIGPIPE` TCP listener on `127.0.0.1:port`.
    pub fun listen_loopback(port: u16, backlog: i32, mut out_port: Span<u32>) throws(ReactorError) -> i32
    spec { effects no_alloc, no_recursion; requires out_port.count >= 1 } {
        let fd: i32 = PosixNet.open_socket(domain: PosixNet.af_inet(), kind: PosixNet.sock_stream(), proto: PosixNet.ipproto_tcp())
        if fd < 0 { throw .socket_failed }
        let _r1: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_reuseaddr(), val: 1)
        let _r2: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_reuseport(), val: 1)
        let _r3: i32 = PosixNet.set_opt_u32(fd, level: PosixNet.sol_socket(), opt: PosixNet.so_nosigpipe(), val: 1)
        if PosixNet.bind_loopback_fd(fd, port: port) != 0 {
            PosixNet.close_fd(fd); throw .bind_failed
        }
        if PosixNet.listen_fd(fd, backlog: backlog) != 0 {
            PosixNet.close_fd(fd); throw .listen_failed
        }
        out_port[0] = PosixNet.bound_port(fd) as u32
        fd
    }

    /// Accepts one queued peer on `lfd` and applies `TCP_NODELAY` + `SO_NOSIGPIPE`.
    pub fun accept_nonblock(_ lfd: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        var peer: Span<u8> = StackBuf.alloc(16)
        let cfd: i32 = PosixNet.accept_peer(lfd, mut peer)
        if cfd >= 0 { PosixNet.tune_tcp_fd(cfd) }
        cfd
    }

    /// Opens a TCP client socket connected to `127.0.0.1:port` with `TCP_NODELAY` + `SO_NOSIGPIPE`.
    pub fun connect_loopback(port: u16) throws(ReactorError) -> i32
    spec { effects no_alloc, no_recursion } {
        let fd: i32 = PosixNet.open_socket(domain: PosixNet.af_inet(), kind: PosixNet.sock_stream(), proto: PosixNet.ipproto_tcp())
        if fd < 0 { throw .socket_failed }
        if PosixNet.connect_loopback_fd(fd, port: port) != 0 {
            PosixNet.close_fd(fd); throw .connect_failed
        }
        PosixNet.tune_tcp_fd(fd)
        fd
    }

    pub fun send_span(_ fd: i32, _ buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { PosixNet.send_span(fd, buf, len: n) }

    pub fun send_nonblock(_ fd: i32, _ buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { PosixNet.send_nonblock(fd, buf, len: n) }

    pub fun recv_span(_ fd: i32, mut buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { PosixNet.recv_span(fd, mut buf, len: n) }

    pub fun recv_nonblock(_ fd: i32, mut buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.count } { PosixNet.recv_nonblock(fd, mut buf, len: n) }

    pub fun shutdown_write(_ fd: i32)
    spec { effects no_alloc, no_recursion } { PosixNet.shutdown_write(fd) }

    pub fun close_fd(_ fd: i32)
    spec { effects no_alloc, no_recursion } { PosixNet.close_fd(fd) }
}

/// Linear Darwin `kqueue(2)` event reactor (guaranteed exact-once `release()`).
pub linear struct KqueueReactor: Releasable {
    let kq: i32

    pub fun raw_fd(self) -> i32 spec { ensures result == self.kq } { self.kq }

    pub fun create() throws(ReactorError) -> KqueueReactor
    spec { effects no_alloc, no_recursion } {
        let kq: i32 = kqueue()
        if kq < 0 { throw .kqueue_failed }
        KqueueReactor(kq: kq)
    }

    private fun apply_filter(self, fd: i32, filter: u16, flags: u16, udata: u64) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        var ch: Span<u8> = StackBuf.alloc(32)
        var empty: Span<u8> = StackBuf.alloc(32)
        var ts: Span<u8> = StackBuf.alloc(16)
        Reactor.encode_kevent(mut ch, at: 0, fd: fd, filter: filter, flags: flags, udata: udata)
        Reactor.encode_timespec_ms(mut ts, ms: 0)
        if kevent(self.kq, ch, 1, mut empty, 0, ts) < 0 { throw .kevent_failed }
    }

    pub fun register_read(self, fd: i32, udata: u64) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        try self.apply_filter(fd: fd, filter: Reactor.evfilt_read(), flags: Reactor.ev_add() | Reactor.ev_enable(), udata: udata)
    }

    pub fun register_write(self, fd: i32, udata: u64) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        try self.apply_filter(fd: fd, filter: Reactor.evfilt_write(), flags: Reactor.ev_add() | Reactor.ev_enable(), udata: udata)
    }

    pub fun unregister_write(self, fd: i32) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        try self.apply_filter(fd: fd, filter: Reactor.evfilt_write(), flags: Reactor.ev_delete(), udata: 0)
    }

    /// Submits `nchanges` queued filter updates AND waits up to `timeout_ms` for `max_events` in ONE syscall!
    pub fun poll_batch(self, _ changes: Span<u8>, nchanges: i32, mut evs: Span<u8>, max_events: i32, timeout_ms: u32) throws(ReactorError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires nchanges >= 0 && nchanges <= 512 && ((nchanges as usize) *% 32) <= changes.count
        requires max_events >= 1 && max_events <= 512 && ((max_events as usize) *% 32) <= evs.count
    } {
        var ts: Span<u8> = StackBuf.alloc(16)
        Reactor.encode_timespec_ms(mut ts, ms: timeout_ms)
        let n: i32 = kevent(self.kq, changes, nchanges, mut evs, max_events, ts)
        if n < 0 { throw .kevent_failed }
        n
    }

    pub fun poll(self, mut evs: Span<u8>, max_events: i32, timeout_ms: u32) throws(ReactorError) -> i32
    spec { effects no_alloc, no_recursion; requires max_events >= 1 && max_events <= 512 && ((max_events as usize) *% 32) <= evs.count } {
        var no_ch: Span<u8> = StackBuf.alloc(32)
        try self.poll_batch(no_ch, nchanges: 0, mut evs, max_events: max_events, timeout_ms: timeout_ms)
    }

    pub fun release(move self)
    spec { effects no_alloc, no_recursion } { PosixNet.close_fd(self.kq) }
}

test "KqueueReactor accepts and echoes loopback TCP via raw Span<u8> syscalls" {
    var ok: bool = false
    do {
        let kq: KqueueReactor = try KqueueReactor.create()
        var port_out = Span<u32>(capacity: 1)
        let lfd: i32 = try Reactor.listen_loopback(port: 0, backlog: 64, mut port_out)
        defer { Reactor.close_fd(lfd) }
        if lfd >= 0 {
            try kq.register_read(fd: lfd, udata: 100)
            let cfd: i32 = try Reactor.connect_loopback(port: port_out[0] as u16)
            defer { Reactor.close_fd(cfd) }
            var evs = Span<u8>(capacity: 256)
            let n1: i32 = try kq.poll(mut evs, max_events: 8, timeout_ms: 500)
            let sfd: i32 = Reactor.accept_nonblock(lfd)
            defer { Reactor.close_fd(sfd) }
            if n1 >= 1 && Reactor.event_udata(evs, index: 0) == 100 && sfd >= 0 {
                try kq.register_read(fd: sfd, udata: 200)
                let tx: Span<u8> = "PING"
                let sw: i64 = Reactor.send_span(cfd, tx, len: 4)
                let n2: i32 = try kq.poll(mut evs, max_events: 8, timeout_ms: 500)
                var rx = Span<u8>(capacity: 16)
                let sr: i64 = Reactor.recv_span(sfd, mut rx, len: 16)
                ok = sw == 4 && n2 >= 1 && Reactor.event_udata(evs, index: 0) == 200 && sr == 4 && rx[0] == 80 && rx[3] == 71
            }
        }
    } catch _ {
        ok = false
    }
    ok
}
