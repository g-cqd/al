/// Linux `epoll(7)` I/O multiplexing constants, event bitmask helpers, and `FormalSAT`-proven bounds.
mod al.std.net.epoll

/// Linux `epoll(7)` I/O multiplexing constants, event bitmask helpers & `FormalSAT`-proven bounds.
pub struct Epoll: Sendable {
    /// File descriptor is available for `read(2)` operations (`EPOLLIN = 0x0001`).
    pub static let epollIn: u32 = 0x0001
    /// File descriptor is available for `write(2)` operations (`EPOLLOUT = 0x0004`).
    pub static let epollOut: u32 = 0x0004
    /// Error condition occurred on the descriptor (`EPOLLERR = 0x0008`).
    pub static let epollError: u32 = 0x0008
    /// Hangup happened on the descriptor (`EPOLLHUP = 0x0010`).
    pub static let epollHangup: u32 = 0x0010
    /// Stream socket peer closed connection or shut down writing half (`EPOLLRDHUP = 0x2000`).
    pub static let epollReadHangup: u32 = 0x2000
    /// Requests one-shot notification requiring re-arming (`EPOLLONESHOT = 0x40000000`).
    pub static let epollOneShot: u32 = 0x40000000
    /// Requests edge-triggered notification (`EPOLLET = 0x80000000`).
    pub static let epollEdgeTriggered: u32 = 0x80000000

    /// Registers a descriptor with the `epoll` instance (`EPOLL_CTL_ADD = 1`).
    pub static let controlAdd: i32 = 1
    /// Removes a descriptor from the `epoll` instance (`EPOLL_CTL_DEL = 2`).
    pub static let controlDelete: i32 = 2
    /// Modifies the event mask of a registered descriptor (`EPOLL_CTL_MOD = 3`).
    pub static let controlModify: i32 = 3
    /// Sets close-on-exec flag on a newly created `epoll` descriptor (`EPOLL_CLOEXEC = 0x80000`).
    pub static let closeOnExec: i32 = 0x80000

    /// Clamps `epoll_wait` batch size into safe bounds `[1, 4096]`.
    pub static fun clampMaximumEvents(_ requested: i32) -> i32
    spec { ensures result >= 1 && result <= 4096 } {
        requested < 1 ? 1 : (requested > 4096 ? 4096 : requested)
    }

    /// Returns `true` when `events` signals readability (`EPOLLIN`) without fatal error (`EPOLLERR`).
    pub static fun isReadable(_ events: u32) -> bool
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
        let readEdgeTriggered: u32 = Epoll.epollIn | Epoll.epollEdgeTriggered
        let readError: u32 = Epoll.epollIn | Epoll.epollError
        let auxiliaryFlags: u32 = Epoll.epollOut | Epoll.epollHangup | Epoll.epollReadHangup | Epoll.epollOneShot
        Epoll.isReadable(readEdgeTriggered)
            && !Epoll.isReadable(readError)
            && auxiliaryFlags != 0
            && Epoll.controlAdd == 1
            && Epoll.controlDelete == 2
            && Epoll.controlModify == 3
            && Epoll.closeOnExec == 0x80000
    }
}
