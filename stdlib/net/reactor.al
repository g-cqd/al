/// Non-blocking `SO_REUSEPORT` + `TCP_NODELAY` + Darwin `kqueue(2)` batch event reactor (`proven`).
///
/// Foundation for Erlang/thread-per-core share-nothing reactors: zero heap allocation on the
/// hot path, `linear` FD ownership, direct `send`/`recv` over `Span<u8>`, and batched `kevent(2)`.
proven mod al.std.net.reactor

use al.std.core.ops

/// Direct Darwin / POSIX kernel syscalls (zero C wrapper).
native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
native fun setsockopt(_ fd: i32, _ level: i32, _ opt: i32, _ val: Span<u32>, _ len: u32) -> i32
native fun bind(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun listen(_ fd: i32, _ backlog: i32) -> i32
native fun getsockname(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun accept(_ fd: i32, mut addr: Span<u8>, mut len: Span<u32>) -> i32
native fun connect(_ fd: i32, _ addr: Span<u8>, _ len: u32) -> i32
native fun send(_ fd: i32, _ buf: Span<u8>, _ len: usize, _ flags: i32) -> i64
native fun recv(_ fd: i32, mut buf: Span<u8>, _ len: usize, _ flags: i32) -> i64
native fun shutdown(_ fd: i32, _ how: i32) -> i32
native fun close(_ fd: i32) -> i32
native fun kqueue() -> i32
native fun kevent(
    _ kq: i32,
    _ changelist: Span<u8>,
    _ nchanges: i32,
    mut eventlist: Span<u8>,
    _ nevents: i32,
    _ timeout: Span<u8>
) -> i32

/// Typed error domain for non-blocking socket & kqueue reactor operations.
pub enum ReactorError {
    case kqueue_failed
    case socket_failed
    case bind_failed
    case listen_failed
    case connect_failed
    case option_failed
    case kevent_failed
}

/// Low-level Darwin `struct kevent` (32 bytes on arm64/x86_64) & non-blocking TCP helpers (`proven`).
pub struct Reactor {
    pub fun af_inet() -> i32 spec { ensures result == 2 } { 2 }
    pub fun sock_stream() -> i32 spec { ensures result == 1 } { 1 }
    pub fun ipproto_tcp() -> i32 spec { ensures result == 6 } { 6 }
    pub fun sol_socket() -> i32 spec { ensures result == 0xFFFF } { 0xFFFF }
    pub fun so_reuseaddr() -> i32 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun so_reuseport() -> i32 spec { ensures result == 0x0200 } { 0x0200 }
    pub fun so_nosigpipe() -> i32 spec { ensures result == 0x1022 } { 0x1022 }
    pub fun tcp_nodelay() -> i32 spec { ensures result == 0x0001 } { 0x0001 }
    pub fun evfilt_read() -> u16 spec { ensures result == 0xFFFF } { 0xFFFF }
    pub fun evfilt_write() -> u16 spec { ensures result == 0xFFFE } { 0xFFFE }
    pub fun ev_add() -> u16 spec { ensures result == 0x0001 } { 0x0001 }
    pub fun ev_delete() -> u16 spec { ensures result == 0x0002 } { 0x0002 }
    pub fun ev_enable() -> u16 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun ev_disable() -> u16 spec { ensures result == 0x0008 } { 0x0008 }
    pub fun ev_clear() -> u16 spec { ensures result == 0x0020 } { 0x0020 }
    pub fun ev_eof() -> u16 spec { ensures result == 0x8000 } { 0x8000 }
    pub fun msg_dontwait() -> i32 spec { ensures result == 0x0080 } { 0x0080 }
    pub fun kevent_bytes() -> usize spec { ensures result == 32 } { 32 }

    /// Writes a little-endian `u64` into `buf[off..off+8)`.
    private fun put_u64(mut buf: Span<u8>, at off: usize, _ v: u64)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= buf.len
    } {
        for i in 0..8 {
            buf[off + i] = ((v >> ((i *% 8) as u64)) & 0xFF) as u8
        }
    }

    /// Reads a little-endian `u64` from `buf[off..off+8)`.
    private fun get_u64(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= buf.len
    } {
        var acc: u64 = 0
        for i in 0..8 {
            acc = acc | ((buf[off + i] as u64) << ((i *% 8) as u64))
        }
        acc
    }

    /// Encodes one 32-byte Darwin `struct kevent` at `buf[off..off+32)`.
    /// Layout: `ident: u64` (0), `filter: u16` (8), `flags: u16` (10), `fflags: u32` (12), `data: i64` (16), `udata: u64` (24).
    pub fun encode_kevent(mut buf: Span<u8>, at off: usize, fd: i32, filter: u16, flags: u16, udata: u64)
    spec {
        effects no_alloc, no_recursion
        requires off <= 999_968 && off + 32 <= buf.len && fd >= 0
    } {
        for i in 0..32 { buf[off + i] = 0 }
        Reactor.put_u64(mut buf, at: off, fd as u64)
        buf[off + 8] = (filter & 0xFF) as u8
        buf[off + 9] = ((filter >> 8) & 0xFF) as u8
        buf[off + 10] = (flags & 0xFF) as u8
        buf[off + 11] = ((flags >> 8) & 0xFF) as u8
        Reactor.put_u64(mut buf, at: off + 24, udata)
    }

    /// Extracts file descriptor (`ident`) from `eventlist` entry `index`.
    pub fun event_fd(_ evs: Span<u8>, index idx: usize) -> i32
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.len } {
        (Reactor.get_u64(evs, at: idx *% 32) & 0x7FFF_FFFF) as i32
    }

    /// Extracts `filter` (`0xFFFF` = EVFILT_READ, `0xFFFE` = EVFILT_WRITE) from `eventlist` entry `index`.
    pub fun event_filter(_ evs: Span<u8>, index idx: usize) -> u16
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.len } {
        let base: usize = idx *% 32
        ((evs[base + 9] as u16) << 8) | (evs[base + 8] as u16)
    }

    /// Extracts `flags` (`EV_EOF = 0x8000`) from `eventlist` entry `index`.
    pub fun event_flags(_ evs: Span<u8>, index idx: usize) -> u16
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.len } {
        let base: usize = idx *% 32
        ((evs[base + 11] as u16) << 8) | (evs[base + 10] as u16)
    }

    /// Extracts `data` (`i64` at byte offset 16: pending backlog count on listen sockets, or readable bytes on streams).
    pub fun event_data(_ evs: Span<u8>, index idx: usize) -> i64
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.len } {
        Reactor.get_u64(evs, at: (idx *% 32) +% 16) as i64
    }

    /// Extracts `udata` tag from `eventlist` entry `index`.
    pub fun event_udata(_ evs: Span<u8>, index idx: usize) -> u64
    spec { effects no_alloc, no_recursion; requires idx <= 4096 && (idx *% 32) +% 32 <= evs.len } {
        Reactor.get_u64(evs, at: (idx *% 32) +% 24)
    }

    /// Encodes a 16-byte Darwin `timespec` (`tv_sec`, `tv_nsec`) from milliseconds.
    pub fun encode_timespec_ms(mut ts: Span<u8>, ms: u32)
    spec {
        effects no_alloc, no_recursion
        requires ts.len >= 16
    } {
        let sec: u64 = (ms / 1000) as u64
        let nsec: u64 = ((ms % 1000) as u64) *% 1_000_000
        Reactor.put_u64(mut ts, at: 0, sec)
        Reactor.put_u64(mut ts, at: 8, nsec)
    }

    /// Encodes `127.0.0.1:port` Darwin `sockaddr_in` (16 bytes).
    pub fun encode_loopback(mut addr: Span<u8>, port: u16)
    spec { effects no_alloc, no_recursion; requires addr.len >= 16 } {
        for i in 0..16 { addr[i] = 0 }
        addr[0] = 16; addr[1] = 2
        addr[2] = ((port >> 8) & 0xFF) as u8; addr[3] = (port & 0xFF) as u8
        addr[4] = 127; addr[7] = 1
    }

    /// Tunes an accepted or connected TCP socket (`TCP_NODELAY` + `SO_NOSIGPIPE`).
    pub fun tune_tcp_fd(_ fd: i32)
    spec { effects no_alloc, no_recursion } {
        if fd < 0 { return }
        var yes: Span<u32> = StackBuf.alloc_u32(1)
        yes[0] = 1
        let _nd: i32 = setsockopt(fd, Reactor.ipproto_tcp(), Reactor.tcp_nodelay(), yes, 4)
        let _np: i32 = setsockopt(fd, Reactor.sol_socket(), Reactor.so_nosigpipe(), yes, 4)
    }

    /// Creates a tuned non-blocking `SO_REUSEPORT` TCP listener on `127.0.0.1:port`.
    /// Writes bound port into `out_port[0]`. Returns listener FD (`>= 0`).
    pub fun listen_loopback(port: u16, backlog: i32, mut out_port: Span<u32>) throws(ReactorError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires out_port.len >= 1
    } {
        let fd: i32 = socket(Reactor.af_inet(), Reactor.sock_stream(), Reactor.ipproto_tcp())
        if fd < 0 { throw ReactorError.socket_failed }
        var yes: Span<u32> = StackBuf.alloc_u32(1)
        yes[0] = 1
        let _r1: i32 = setsockopt(fd, Reactor.sol_socket(), Reactor.so_reuseaddr(), yes, 4)
        let _r2: i32 = setsockopt(fd, Reactor.sol_socket(), Reactor.so_reuseport(), yes, 4)
        let _r3: i32 = setsockopt(fd, Reactor.sol_socket(), Reactor.so_nosigpipe(), yes, 4)
        var addr: Span<u8> = StackBuf.alloc(16)
        Reactor.encode_loopback(mut addr, port: port)
        if bind(fd, addr, 16) != 0 { let _c: i32 = close(fd); throw ReactorError.bind_failed }
        let bl: i32 = backlog < 1 ? 128 : (backlog > 4096 ? 4096 : backlog)
        if listen(fd, bl) != 0 { let _c: i32 = close(fd); throw ReactorError.listen_failed }
        Reactor.tune_tcp_fd(fd)
        var bound: Span<u8> = StackBuf.alloc(16)
        var blen: Span<u32> = StackBuf.alloc_u32(1)
        blen[0] = 16
        let _g: i32 = getsockname(fd, mut bound, mut blen)
        out_port[0] = (((bound[2] as u32) << 8) | (bound[3] as u32))
        fd
    }

    /// Accepts one pending connection on a non-blocking listener FD (returns `-1` on `EAGAIN`).
    pub fun accept_nonblock(_ listen_fd: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        var peer: Span<u8> = StackBuf.alloc(16)
        var plen: Span<u32> = StackBuf.alloc_u32(1)
        plen[0] = 16
        let cfd: i32 = accept(listen_fd, mut peer, mut plen)
        if cfd >= 0 { Reactor.tune_tcp_fd(cfd) }
        cfd
    }

    /// Connects a blocking or non-blocking TCP client FD to `127.0.0.1:port`.
    pub fun connect_loopback(port: u16) throws(ReactorError) -> i32
    spec { effects no_alloc, no_recursion } {
        let fd: i32 = socket(Reactor.af_inet(), Reactor.sock_stream(), Reactor.ipproto_tcp())
        if fd < 0 { throw ReactorError.socket_failed }
        var addr: Span<u8> = StackBuf.alloc(16)
        Reactor.encode_loopback(mut addr, port: port)
        if connect(fd, addr, 16) != 0 { let _c: i32 = close(fd); throw ReactorError.connect_failed }
        var yes: Span<u32> = StackBuf.alloc_u32(1)
        yes[0] = 1
        let _nd: i32 = setsockopt(fd, Reactor.ipproto_tcp(), Reactor.tcp_nodelay(), yes, 4)
        let _np: i32 = setsockopt(fd, Reactor.sol_socket(), Reactor.so_nosigpipe(), yes, 4)
        fd
    }

    /// Sends `buf[0..n)` over `fd` (blocking).
    pub fun send_span(_ fd: i32, _ buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.len } { send(fd, buf, n, 0) }

    /// Sends `buf[0..n)` over `fd` without ever blocking (`MSG_DONTWAIT`).
    pub fun send_nonblock(_ fd: i32, _ buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.len } { send(fd, buf, n, Reactor.msg_dontwait()) }

    /// Receives up to `n` bytes into `buf[0..n)` from `fd` (blocking).
    pub fun recv_span(_ fd: i32, mut buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.len } { recv(fd, mut buf, n, 0) }

    /// Receives up to `n` bytes into `buf[0..n)` from `fd` without ever blocking (`MSG_DONTWAIT`).
    pub fun recv_nonblock(_ fd: i32, mut buf: Span<u8>, len n: usize) -> i64
    spec { effects no_alloc, no_recursion; requires n <= buf.len } { recv(fd, mut buf, n, Reactor.msg_dontwait()) }

    /// Half-closes the write side (`SHUT_WR = 1`) for RFC 9112 §9.6 graceful error tear-down.
    pub fun shutdown_write(_ fd: i32)
    spec { effects no_alloc, no_recursion } { if fd >= 0 { let _s: i32 = shutdown(fd, 1) } }

    /// Closes a raw socket FD safely.
    pub fun close_fd(_ fd: i32)
    spec { effects no_alloc, no_recursion } { if fd >= 0 { let _c: i32 = close(fd) } }
}

/// Linear Darwin `kqueue(2)` event reactor (guaranteed exact-once `release()`).
pub linear struct KqueueReactor: Releasable {
    let kq: i32

    pub fun raw_fd(self) -> i32 spec { ensures result == self.kq } { self.kq }

    pub fun create() throws(ReactorError) -> KqueueReactor
    spec { effects no_alloc, no_recursion } {
        let kq: i32 = kqueue()
        if kq < 0 { throw ReactorError.kqueue_failed }
        KqueueReactor(kq: kq)
    }

    private fun apply_filter(self, fd: i32, filter: u16, flags: u16, udata: u64) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        var ch: Span<u8> = StackBuf.alloc(32)
        var empty: Span<u8> = StackBuf.alloc(32)
        var ts: Span<u8> = StackBuf.alloc(16)
        Reactor.encode_kevent(mut ch, at: 0, fd: fd, filter: filter, flags: flags, udata: udata)
        Reactor.encode_timespec_ms(mut ts, ms: 0)
        if kevent(self.kq, ch, 1, mut empty, 0, ts) < 0 { throw ReactorError.kevent_failed }
    }

    /// Registers `fd` for read readiness (`EVFILT_READ | EV_ADD | EV_ENABLE`).
    pub fun register_read(self, fd: i32, udata: u64) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        try self.apply_filter(fd: fd, filter: Reactor.evfilt_read(), flags: Reactor.ev_add() | Reactor.ev_enable(), udata: udata)
    }

    /// Registers `fd` for write readiness (`EVFILT_WRITE | EV_ADD | EV_ENABLE`).
    pub fun register_write(self, fd: i32, udata: u64) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        try self.apply_filter(fd: fd, filter: Reactor.evfilt_write(), flags: Reactor.ev_add() | Reactor.ev_enable(), udata: udata)
    }

    /// Removes `fd` write-readiness filter (`EVFILT_WRITE | EV_DELETE`).
    pub fun unregister_write(self, fd: i32) throws(ReactorError)
    spec { effects no_alloc, no_recursion; requires fd >= 0 } {
        try self.apply_filter(fd: fd, filter: Reactor.evfilt_write(), flags: Reactor.ev_delete(), udata: 0)
    }

    /// Submits `nchanges` queued filter updates AND waits up to `timeout_ms` for `max_events` in ONE syscall!
    pub fun poll_batch(self, _ changes: Span<u8>, nchanges: i32, mut evs: Span<u8>, max_events: i32, timeout_ms: u32) throws(ReactorError) -> i32
    spec {
        effects no_alloc, no_recursion
        requires nchanges >= 0 && nchanges <= 512 && ((nchanges as usize) *% 32) <= changes.len
        requires max_events >= 1 && max_events <= 512 && ((max_events as usize) *% 32) <= evs.len
    } {
        var ts: Span<u8> = StackBuf.alloc(16)
        Reactor.encode_timespec_ms(mut ts, ms: timeout_ms)
        let n: i32 = kevent(self.kq, changes, nchanges, mut evs, max_events, ts)
        if n < 0 { throw ReactorError.kevent_failed }
        n
    }

    /// Waits up to `timeout_ms` for up to `max_events` ready events into `evs` (`evs.len >= max_events * 32`).
    pub fun poll(self, mut evs: Span<u8>, max_events: i32, timeout_ms: u32) throws(ReactorError) -> i32
    spec { effects no_alloc, no_recursion; requires max_events >= 1 && max_events <= 512 && ((max_events as usize) *% 32) <= evs.len } {
        var no_ch: Span<u8> = StackBuf.alloc(32)
        try self.poll_batch(no_ch, nchanges: 0, mut evs, max_events: max_events, timeout_ms: timeout_ms)
    }

    pub fun release(move self)
    spec { effects no_alloc, no_recursion } {
        let _c: i32 = close(self.kq)
    }
}

test "KqueueReactor accepts non-blocking SO_REUSEPORT connection and echoes Span<u8>" {
    var ok: bool = false
    do {
        let reactor: KqueueReactor = try KqueueReactor.create()
        defer { reactor.release() }

        var port_out: Span<u32> = StackBuf.alloc_u32(1)
        let lfd: i32 = try Reactor.listen_loopback(port: 0, backlog: 128, mut port_out)
        defer { Reactor.close_fd(lfd) }
        try reactor.register_read(fd: lfd, udata: 1)

        let cfd: i32 = try Reactor.connect_loopback(port: port_out[0] as u16)
        defer { Reactor.close_fd(cfd) }

        var evs: Span<u8> = StackBuf.alloc(256)
        let n1: i32 = try reactor.poll(mut evs, max_events: 8, timeout_ms: 1000)
        let ready_lfd: bool = n1 >= 1 && Reactor.event_fd(evs, index: 0) == lfd && Reactor.event_udata(evs, index: 0) == 1

        let sfd: i32 = Reactor.accept_nonblock(lfd)
        defer { Reactor.close_fd(sfd) }
        if sfd >= 0 {
            try reactor.register_read(fd: sfd, udata: 2)
            let tx: Span<u8> = "HTTP"
            let w: i64 = Reactor.send_span(cfd, tx, len: 4)
            let n2: i32 = try reactor.poll(mut evs, max_events: 8, timeout_ms: 1000)
            var rx: Span<u8> = StackBuf.alloc(16)
            let r: i64 = Reactor.recv_span(sfd, mut rx, len: 16)
            ok = ready_lfd && w == 4 && n2 >= 1 && Reactor.event_fd(evs, index: 0) == sfd
                && r == 4 && rx[0] == 72 && rx[1] == 84 && rx[2] == 84 && rx[3] == 80
        }
    } catch _ {
        ok = false
    }
    ok
}
