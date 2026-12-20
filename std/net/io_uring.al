/// Linux `io_uring` ABI wire-layout codec, generation-tagged poll tracker, and submission/completion ring state invariants
/// (port of `AemiIOURing` / `CAemiIOURing` + `AemiHTTP`'s `IOURingPoller` as `proven`, zero-heap `al`).
///
/// Exact UAPI sizes & offsets (verified by `_Static_assert` in `CAemiIOURing.c` for Linux 5.13+ / 6.x / 7.x on aarch64 & x86_64):
/// - `struct io_uring_sqe`: 64 bytes
/// - `struct io_uring_cqe`: 16 bytes
/// - `struct io_uring_params`: 120 bytes
proven mod al.std.net.io_uring

use al.std.core.endian

/// Linux `io_uring` UAPI opcodes, setup flags, enter flags, and feature bits.
pub struct IOURingABI: Sendable {
    /// Linux syscall number `__NR_io_uring_setup` (universal across aarch64 & x86_64: `425`).
    pub static let sysSetup: u32 = 425
    /// Linux syscall number `__NR_io_uring_enter` (universal across aarch64 & x86_64: `426`).
    pub static let sysEnter: u32 = 426
    /// Byte size of one UAPI `struct io_uring_sqe` (`64`).
    pub static let sqeSize: usize = 64
    /// Byte size of one UAPI `struct io_uring_cqe` (`16`).
    pub static let cqeSize: usize = 16
    /// Byte size of UAPI `struct io_uring_params` (`120`).
    pub static let paramsSize: usize = 120
    /// `IORING_OP_NOP` (`0`): wake-up no-op without an `eventfd`.
    pub static let opNop: u8 = 0
    /// `IORING_OP_POLL_ADD` (`6`): one-shot readiness poll on a file descriptor.
    pub static let opPollAdd: u8 = 6
    /// `IORING_OP_POLL_REMOVE` (`7`): remove an armed poll request.
    pub static let opPollRemove: u8 = 7
    /// `IORING_OP_ACCEPT` (`13`): asynchronous `accept4`.
    pub static let opAccept: u8 = 13
    /// `IORING_OP_ASYNC_CANCEL` (`14`): cancel an in-flight request by `user_data`.
    pub static let opAsyncCancel: u8 = 14
    /// `IORING_OP_SEND` (`26`): asynchronous socket send.
    pub static let opSend: u8 = 26
    /// `IORING_OP_RECV` (`27`): asynchronous socket recv.
    pub static let opRecv: u8 = 27
    /// `IORING_SETUP_CQSIZE` (`1 << 3`): request an 8x completion queue.
    pub static let setupCQSize: u32 = 8
    /// `IORING_FEAT_SINGLE_MMAP` (`1 << 0`): SQ and CQ share one mmap region.
    pub static let featSingleMmap: u32 = 1
    /// `IORING_FEAT_NODROP` (`1 << 1`): kernel queues CQ overflow instead of dropping completions.
    pub static let featNoDrop: u32 = 2
    /// `IORING_ENTER_GETEVENTS` (`1 << 0`): wait for completions / flush CQ overflow.
    pub static let enterGetEvents: u32 = 1
    /// `IORING_SQ_CQ_OVERFLOW` (`1 << 1`): kernel flag indicating un-flushed CQ overflow.
    pub static let sqCQOverflow: u32 = 2
    /// Reserved `user_data` tag for wake-up NOP requests (`u64.max`).
    pub static let wakeTag: u64 = 0xFFFF_FFFF_FFFF_FFFF
    /// Reserved `user_data` tag for cancel requests (`u64.max - 1`).
    pub static let cancelTag: u64 = 0xFFFF_FFFF_FFFF_FFFE
}

/// Decoded 16-byte Linux `io_uring_cqe` completion entry.
pub struct IOURingCQE: Sendable {
    /// Caller `user_data` echoed by the kernel.
    pub let userData: u64
    /// Result (>= 0) or negated `-errno` (< 0).
    pub let result: i32
    /// Kernel CQE flags (`IORING_CQE_F_*`).
    pub let flags: u32
}

/// Proven `io_uring` SQE/CQE encoder/decoder, ring arithmetic (modulo-2^32 wrap-around safe), and generation-tagged poller state.
pub struct IOURingCodec: Sendable {
    /// Packs `(generation, fd)` into one `user_data` tag so stale completions from replaced/disarmed polls are ignored.
    pub static fun packPollTag(generation: u32, fd: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        ((generation as u64) << 32) | (fd as u64)
    }

    /// Extracts the 32-bit generation from a poll `user_data` tag.
    pub static fun tagGeneration(_ tag: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        (tag >> 32) as u32
    }

    /// Extracts the file descriptor from a poll `user_data` tag.
    pub static fun tagFD(_ tag: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        (tag & 0xFFFF_FFFF) as u32
    }

    /// Returns `true` iff `tag` is one of the internal `wakeTag`/`cancelTag` sentinels.
    pub static fun isInternalTag(_ tag: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        tag == IOURingABI.wakeTag || tag == IOURingABI.cancelTag
    }

    /// Computes wrapping distance `(tail -% head)` on a ring of size `entries` (power of 2) and checks whether the SQ has room.
    pub static fun sqHasSpace(sqHead: u32, sqTail: u32, sqEntries: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (sqTail -% sqHead) < sqEntries
    }

    /// Returns the number of ready CQEs `(cqTail -% cqHead)` under wrapping 32-bit ring indices.
    pub static fun cqReadyCount(cqHead: u32, cqTail: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        cqTail -% cqHead
    }

    /// Computes the requested CQ size (`8 * sqEntries`, clamped to `u32.max`, matching `CAemiIOURing.c`).
    pub static fun preferredCQEntries(sqEntries: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        sqEntries > 536_870_911 ? 0xFFFF_FFFF : (sqEntries * 8)
    }

    /// Returns `true` iff the kernel feature mask satisfies `SINGLE_MMAP | NODROP`.
    pub static fun hasRequiredFeatures(_ features: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (features & IOURingABI.featSingleMmap) != 0 && (features & IOURingABI.featNoDrop) != 0
    }

    private static fun zeroSQE(out: inout Span<u8>, at offset: usize)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count
    } {
        for i in 0..64 { out[offset + i] = 0 }
    }

    /// Encodes a 64-byte `IORING_OP_NOP` SQE into `out[offset..offset + 64)`.
    pub static fun encodeNopSQE(out: inout Span<u8>, at offset: usize, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000
    } {
        IOURingCodec.zeroSQE(inout out, at: offset)
        out[offset] = IOURingABI.opNop
        let _u: usize = Endian.storeLE64(inout out, at: offset + 32, userData)
    }

    /// Encodes a 64-byte `IORING_OP_POLL_ADD` SQE into `out[offset..offset + 64)`.
    /// Strips `EPOLLONESHOT` (`0x4000_0000`) because `POLL_ADD` is inherently one-shot.
    pub static fun encodePollAddSQE(out: inout Span<u8>, at offset: usize, fd: i32, events: u32, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000 && fd >= 0
    } {
        IOURingCodec.zeroSQE(inout out, at: offset)
        out[offset] = IOURingABI.opPollAdd
        let _f: usize = Endian.storeLE32(inout out, at: offset + 4, fd as u32)
        let _m: usize = Endian.storeLE32(inout out, at: offset + 28, events & 0xBFFF_FFFF)
        let _u: usize = Endian.storeLE64(inout out, at: offset + 32, userData)
    }

    /// Encodes a 64-byte `IORING_OP_ASYNC_CANCEL` SQE cancelling `targetUserData` into `out[offset..offset + 64)`.
    pub static fun encodeCancelSQE(out: inout Span<u8>, at offset: usize, targetUserData: u64, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000
    } {
        IOURingCodec.zeroSQE(inout out, at: offset)
        out[offset] = IOURingABI.opAsyncCancel
        let _a: usize = Endian.storeLE64(inout out, at: offset + 16, targetUserData)
        let _u: usize = Endian.storeLE64(inout out, at: offset + 32, userData)
    }

    /// Decodes a 16-byte `struct io_uring_cqe` at `buf[offset..offset + 16)`.
    pub static fun decodeCQE(_ buf: Span<u8>, at offset: usize) -> IOURingCQE
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 16 <= buf.count && buf.count <= 1_000_000_000
    } {
        let ud: u64 = Endian.loadLE64(buf, at: offset)
        let rawRes: u32 = Endian.loadLE32(buf, at: offset + 8)
        let flags: u32 = Endian.loadLE32(buf, at: offset + 12)
        IOURingCQE(userData: ud, result: rawRes as i32, flags: flags)
    }
}

test "IOURingCodec encodes 64B SQEs, decodes 16B CQEs, handles u32 ring wrap-around, and isolates poll generations" {
    var sqe = Span<u8>(capacity: 64)
    let tag: u64 = IOURingCodec.packPollTag(generation: 7, fd: 42)
    IOURingCodec.encodePollAddSQE(inout sqe, at: 0, fd: 42, events: 0x4000_0001, userData: tag)
    var cqeBuf = Span<u8>(capacity: 16)
    let _a: usize = Endian.storeLE64(inout cqeBuf, at: 0, tag)
    let _b: usize = Endian.storeLE32(inout cqeBuf, at: 8, 1)
    let _c: usize = Endian.storeLE32(inout cqeBuf, at: 12, 0)
    let cqe: IOURingCQE = IOURingCodec.decodeCQE(cqeBuf, at: 0)
    // Wrapping ring index test across u32::MAX -> 0 boundary
    let wrapSpace: bool = IOURingCodec.sqHasSpace(sqHead: 0xFFFF_FFFE, sqTail: 1, sqEntries: 4)
    let wrapFull: bool = !IOURingCodec.sqHasSpace(sqHead: 0xFFFF_FFFE, sqTail: 2, sqEntries: 4)
    let wrapReady: u32 = IOURingCodec.cqReadyCount(cqHead: 0xFFFF_FFFF, cqTail: 3)
    sqe[0] == IOURingABI.opPollAdd
        && Endian.loadLE32(sqe, at: 4) == 42
        && Endian.loadLE32(sqe, at: 28) == 1
        && Endian.loadLE64(sqe, at: 32) == tag
        && IOURingCodec.tagGeneration(cqe.userData) == 7
        && IOURingCodec.tagFD(cqe.userData) == 42
        && cqe.result == 1
        && wrapSpace && wrapFull && wrapReady == 4
        && IOURingCodec.hasRequiredFeatures(IOURingABI.featSingleMmap | IOURingABI.featNoDrop)
}
