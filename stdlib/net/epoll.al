mod al.std.net.epoll

/// Linux `epoll(7)` I/O multiplexing constants, event bitmask helpers & `FormalSAT`-proven bounds.
pub struct Epoll {
    pub fun epollIn() -> u32 spec { ensures result == 0x0001 } { 0x0001 }
    pub fun epollOut() -> u32 spec { ensures result == 0x0004 } { 0x0004 }
    pub fun epollError() -> u32 spec { ensures result == 0x0008 } { 0x0008 }
    pub fun epollHangup() -> u32 spec { ensures result == 0x0010 } { 0x0010 }
    pub fun epollReadHangup() -> u32 spec { ensures result == 0x2000 } { 0x2000 }
    pub fun epollOneShot() -> u32 spec { ensures result == 0x40000000 } { 0x40000000 }
    pub fun epollEdgeTriggered() -> u32 spec { ensures result == 0x80000000 } { 0x80000000 }

    pub fun controlAdd() -> i32 spec { ensures result == 1 } { 1 }
    pub fun controlDelete() -> i32 spec { ensures result == 2 } { 2 }
    pub fun controlModify() -> i32 spec { ensures result == 3 } { 3 }
    pub fun closeOnExec() -> i32 spec { ensures result == 0x80000 } { 0x80000 }

    /// Clamps `epoll_wait` batch size into safe bounds `[1, 4096]`.
    pub fun clampMaximumEvents(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }

    /// Returns `true` when `events` signals readability (`EPOLLIN`) without fatal error (`EPOLLERR`).
    pub fun isReadable(_ events: u32) -> bool
    spec { ensures result == ((events & 0x0001) != 0 && (events & 0x0008) == 0) } {
        (events & 0x0001) != 0 && (events & 0x0008) == 0
    }
}

suite "Linux epoll(7) Cross-Platform Multiplexer Primitives" {
    test "Epoll.clampMaximumEvents stays within [1, 4096]" for requested in [0, 1, 64, 4096, 50000] {
        let clamped: i32 = Epoll.clampMaximumEvents(requested as i32)
        clamped >= 1 && clamped <= 4096
    }

    test "Epoll event masks distinguish EPOLLIN, EPOLLOUT, EPOLLET & EPOLLERR" {
        let readEdgeTriggered: u32 = Epoll.epollIn() | Epoll.epollEdgeTriggered()
        let readError: u32 = Epoll.epollIn() | Epoll.epollError()
        let auxiliaryFlags: u32 = Epoll.epollOut() | Epoll.epollHangup() | Epoll.epollReadHangup() | Epoll.epollOneShot()
        Epoll.isReadable(readEdgeTriggered)
            && !Epoll.isReadable(readError)
            && auxiliaryFlags != 0
            && Epoll.controlAdd() == 1
            && Epoll.controlDelete() == 2
            && Epoll.controlModify() == 3
            && Epoll.closeOnExec() == 0x80000
    }
}
