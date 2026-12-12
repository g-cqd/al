mod al.std.net.epoll

/// Linux `epoll(7)` I/O multiplexing constants, event bitmask helpers & `FormalSAT`-proven bounds
/// (cross-platform Linux companion to Darwin `kqueue(2)` in `al.std.net.tcp`).
pub struct Epoll {
    pub fun epollin() -> u32       { 0x0001 }
    pub fun epollout() -> u32      { 0x0004 }
    pub fun epollerr() -> u32      { 0x0008 }
    pub fun epollhup() -> u32      { 0x0010 }
    pub fun epollrdhup() -> u32    { 0x2000 }
    pub fun epolloneshot() -> u32  { 0x40000000 }
    pub fun epollet() -> u32       { 0x80000000 }

    pub fun ctl_add() -> i32 { 1 }
    pub fun ctl_del() -> i32 { 2 }
    pub fun ctl_mod() -> i32 { 3 }
    pub fun cloexec() -> i32 { 0x80000 }

    /// Clamps `epoll_wait` batch size into safe bounds `[1, 4096]`.
    pub fun clamp_max_events(_ requested: i32) -> i32
    spec {
        ensures result >= 1 && result <= 4096
    } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }

    /// Returns `true` when `events` signals readability (`EPOLLIN`) without fatal error (`EPOLLERR`).
    pub fun is_readable(_ events: u32) -> bool
    spec {
        ensures result == ((events & 0x0001) != 0 && (events & 0x0008) == 0)
    } {
        (events & 0x0001) != 0 && (events & 0x0008) == 0
    }
}

suite "Linux epoll(7) Cross-Platform Multiplexer Primitives" {
    test "Epoll.clamp_max_events stays within [1, 4096]" for n in [0, 1, 64, 4096, 50000] {
        let clamped: i32 = Epoll.clamp_max_events(n)
        clamped >= 1 && clamped <= 4096
    }

    test "Epoll event masks distinguish EPOLLIN, EPOLLOUT, EPOLLET & EPOLLERR" {
        let read_et: u32 = Epoll.epollin() | Epoll.epollet()
        let read_err: u32 = Epoll.epollin() | Epoll.epollerr()
        Epoll.is_readable(read_et) && !Epoll.is_readable(read_err) && Epoll.ctl_add() == 1
    }
}
