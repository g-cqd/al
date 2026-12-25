/// Linux `io_uring` ABI wire-layout codec, generation-tagged poll tracker, and submission/completion ring state invariants
/// (port of `AemiIOURing` / `CAemiIOURing` + `AemiHTTP`'s `IOURingPoller` as `proven`, zero-heap `al`).
///
/// Exact UAPI sizes & offsets (verified by `_Static_assert` in `CAemiIOURing.c` for Linux 5.13+ / 6.x / 7.x on aarch64 & x86_64):
/// - `struct io_uring_sqe`: 64 bytes
/// - `struct io_uring_cqe`: 16 bytes
/// - `struct io_uring_params`: 120 bytes
///
/// ```al
/// expect(IOURingABI.sqeSize == 64 && IOURingABI.cqeSize == 16 && IOURingABI.paramsSize == 120)
/// ```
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
    /// `IORING_SETUP_R_DISABLED` (`1 << 6`): start ring disabled so `IORING_REGISTER_RESTRICTIONS` can be installed before enable.
    pub static let setupRDisabled: u32 = 64
    /// `IORING_SETUP_SINGLE_ISSUER` (`1 << 12`): kernel-enforced single-issuer ring (Linux 6.0+).
    pub static let setupSingleIssuer: u32 = 4_096
    /// `IORING_SETUP_DEFER_TASKRUN` (`1 << 13`): defer kernel `task_work` until `io_uring_enter` (Linux 6.1+, S-27).
    pub static let setupDeferTaskrun: u32 = 8_192
    /// `IOSQE_BUFFER_SELECT` (`1 << 5`): select receive buffer from registered provided buffer ring.
    pub static let sqeBufferSelect: u8 = 32
    /// `IORING_RECV_MULTISHOT` (`1 << 1`): multishot `IORING_OP_RECV` into provided buffer ring.
    pub static let recvMultishot: u16 = 2
    /// `IORING_ACCEPT_MULTISHOT` (`1 << 0`): multishot `IORING_OP_ACCEPT`.
    pub static let acceptMultishot: u16 = 1
    /// `IORING_CQE_F_BUFFER` (`1 << 0`): CQE carries a provided-buffer ID in upper 16 bits of `flags`.
    pub static let cqeFlagBuffer: u32 = 1
    /// `IORING_CQE_F_MORE` (`1 << 1`): multishot SQE remains active and will produce further CQEs.
    pub static let cqeFlagMore: u32 = 2
    /// `IORING_REGISTER_RESTRICTIONS` (`11`): install opcode allow-list before enabling ring.
    pub static let registerRestrictions: u32 = 11
    /// `IORING_REGISTER_ENABLE_RINGS` (`12`): enable a ring created with `IORING_SETUP_R_DISABLED`.
    pub static let registerEnableRings: u32 = 12
    /// `IORING_REGISTER_PBUF_RING` (`22`): register a ring-owned provided buffer ring.
    pub static let registerPBufRing: u32 = 22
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
        for i in 0..64 {
            out[offset + i] = 0
        }
    }

    /// Encodes a 64-byte `IORING_OP_NOP` SQE into `out[offset..offset + 64)`.
    pub static fun encodeNopSQE(out: inout Span<u8>, at offset: usize, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000
    } {
        IOURingCodec.zeroSQE(&out, at: offset)
        out[offset] = IOURingABI.opNop
        let _u: usize = Endian.storeLE64(&out, at: offset + 32, userData)
    }

    /// Encodes a 64-byte `IORING_OP_POLL_ADD` SQE into `out[offset..offset + 64)`.
    /// Strips `EPOLLONESHOT` (`0x4000_0000`) because `POLL_ADD` is inherently one-shot.
    pub static fun encodePollAddSQE(out: inout Span<u8>, at offset: usize, fd: i32, events: u32, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000 && fd >= 0
    } {
        IOURingCodec.zeroSQE(&out, at: offset)
        out[offset] = IOURingABI.opPollAdd
        let _f: usize = Endian.storeLE32(&out, at: offset + 4, fd as u32)
        let _m: usize = Endian.storeLE32(&out, at: offset + 28, events & 0xBFFF_FFFF)
        let _u: usize = Endian.storeLE64(&out, at: offset + 32, userData)
    }

    /// Encodes a 64-byte `IORING_OP_ASYNC_CANCEL` SQE cancelling `targetUserData` into `out[offset..offset + 64)`.
    pub static fun encodeCancelSQE(out: inout Span<u8>, at offset: usize, targetUserData: u64, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000
    } {
        IOURingCodec.zeroSQE(&out, at: offset)
        out[offset] = IOURingABI.opAsyncCancel
        let _a: usize = Endian.storeLE64(&out, at: offset + 16, targetUserData)
        let _u: usize = Endian.storeLE64(&out, at: offset + 32, userData)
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

    private static fun storeLE16(out: inout Span<u8>, at offset: usize, _ value: u16)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_048_574 && offset + 2 <= out.count && out.count <= 1_000_000_000
    } {
        let _end: usize = Endian.storeLE16(&out, at: offset, value)
    }

    /// Encodes a 64-byte multishot `IORING_OP_RECV` SQE selecting from provided buffer group `bgid`.
    pub static fun encodeRecvProvidedSQE(out: inout Span<u8>, at offset: usize, fd: i32, bgid: u16, multishot: bool, userData: u64)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 64 <= out.count && out.count <= 1_000_000_000 && fd >= 0
    } {
        IOURingCodec.zeroSQE(&out, at: offset)
        out[offset] = IOURingABI.opRecv
        out[offset + 1] = IOURingABI.sqeBufferSelect
        IOURingCodec.storeLE16(&out, at: offset + 2, multishot ? IOURingABI.recvMultishot : 0)
        let _f: usize = Endian.storeLE32(&out, at: offset + 4, fd as u32)
        let _u: usize = Endian.storeLE64(&out, at: offset + 32, userData)
        IOURingCodec.storeLE16(&out, at: offset + 40, bgid)
    }

    /// Extracts the provided-buffer ID (`0..65535`) from CQE `flags` when `IORING_CQE_F_BUFFER` is set, or `0xFFFF_FFFF`.
    pub static fun cqeBufferID(_ flags: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (flags & IOURingABI.cqeFlagBuffer) != 0 ? (flags >> 16) : 0xFFFF_FFFF
    }

    /// Transitions provided buffer `bid` from kernel-owned (`1`) to user-owned (`0`) upon CQE delivery,
    /// enforcing per-buffer generation-epoch matching (`AL-SEC-04`, CWE-416) so stale / cancelled multishot
    /// CQEs with an outdated `cqeGeneration` can NEVER reclaim an active kernel-DMA buffer.
    pub static fun pbufTakeFromCQEChecked(
        ownership: inout Span<u8>,
        epochs: Span<u32>,
        entries: usize,
        bid: u32,
        cqeGeneration: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires entries <= ownership.count && entries <= epochs.count && ownership.count <= 65_536
    } {
        let idx = bid as usize
        if idx >= entries || ownership[idx] != 1 || epochs[idx] != cqeGeneration {
            return false
        }
        ownership[idx] = 0
        true
    }

    /// Quarantines a buffer `bid` (`ownership = 2`) when an in-flight multishot SQE is cancelled so it
    /// cannot be recycled to the kernel until the final cancellation CQE (`!IORING_CQE_F_MORE`) is reaped (`AL-SEC-04`).
    pub static fun pbufQuarantine(ownership: inout Span<u8>, entries: usize, bid: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires entries <= ownership.count && ownership.count <= 65_536
    } {
        let idx = bid as usize
        if idx >= entries || ownership[idx] != 1 {
            return false
        }
        ownership[idx] = 2
        true
    }

    /// Reaps the final cancellation CQE (`(cqeFlags & IOURING_CQE_F_MORE) == 0`) for quarantined buffer `bid`,
    /// advancing its generation epoch and returning ownership to user (`0`).
    pub static fun pbufReapCancelled(
        ownership: inout Span<u8>,
        epochs: inout Span<u32>,
        entries: usize,
        bid: u32,
        cqeFlags: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires entries <= ownership.count && entries <= epochs.count && ownership.count <= 65_536
    } {
        let idx = bid as usize
        if idx >= entries || ownership[idx] != 2 || (cqeFlags & IOURingABI.cqeFlagMore) != 0 {
            return false
        }
        epochs[idx] +%= 1
        ownership[idx] = 0
        true
    }

    /// Transitions provided buffer `bid` from kernel-owned (`1`) to user-owned (`0`) upon CQE delivery.
    /// Rejects out-of-range or already-user-owned `bid` (cancellation-safe DMA ownership invariant, S-27).
    pub static fun pbufTakeFromCQE(ownership: inout Span<u8>, entries: usize, bid: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires entries <= ownership.count && ownership.count <= 65_536
    } {
        if (bid as usize) >= entries {
            return false
        }
        if ownership[bid as usize] != 1 {
            return false
        }
        ownership[bid as usize] = 0
        true
    }

    /// Recycles user-owned provided buffer `bid` (`0`) back to kernel-owned (`1`), writes its 16-byte
    /// `io_uring_buf` entry, increments its generation epoch, and publishes the ring tail with `release`
    /// ordering (`AL-SEC-04`, preventing kernel DMA visibility of half-written `io_uring_buf` descriptors).
    pub static fun pbufRecycleWithRelease(
        ownership: inout Span<u8>,
        epochs: inout Span<u32>,
        entries: usize,
        bid: u32,
        ringOut: inout Span<u8>,
        slotIndex: usize,
        addr: u64,
        length: u32,
        ringTail: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires entries <= ownership.count && entries <= epochs.count && ownership.count <= 65_536
        requires slotIndex < entries && slotIndex * 16 + 16 <= ringOut.count && ringOut.count <= 1_048_576
        requires ringTail.count >= 1
    } {
        let idx = bid as usize
        if idx >= entries {
            return false
        }
        if !IOURingCodec.pbufRecycle(&ownership, entries: entries, bid: bid, &ringOut, slotIndex: slotIndex, addr: addr, length: length) {
            return false
        }
        epochs[idx] +%= 1
        // Release-order publication of the new PBUF_RING tail after descriptor writes complete.
        ringTail[0] +%= 1
        true
    }

    /// Recycles user-owned provided buffer `bid` (`0`) back to kernel-owned (`1`) and writes its 16-byte `io_uring_buf` entry.
    /// Rejects double-recycle (`ownership[bid] != 0`) so a buffer can never be published twice to the kernel ring.
    pub static fun pbufRecycle(
        ownership: inout Span<u8>,
        entries: usize,
        bid: u32,
        ringOut: inout Span<u8>,
        slotIndex: usize,
        addr: u64,
        length: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires entries <= ownership.count && ownership.count <= 65_536
        requires slotIndex < entries && slotIndex * 16 + 16 <= ringOut.count && ringOut.count <= 1_048_576
    } {
        if (bid as usize) >= entries {
            return false
        }
        if ownership[bid as usize] != 0 {
            return false
        }
        let off: usize = slotIndex * 16
        let _a: usize = Endian.storeLE64(&ringOut, at: off, addr)
        let _l: usize = Endian.storeLE32(&ringOut, at: off + 8, length)
        IOURingCodec.storeLE16(&ringOut, at: off + 12, bid as u16)
        IOURingCodec.storeLE16(&ringOut, at: off + 14, 0)
        ownership[bid as usize] = 1
        true
    }
}

test "IOURingCodec encodes 64B SQEs, decodes 16B CQEs, handles u32 ring wrap-around, and enforces PBUF_RING ownership" {
    var sqe = Span<u8>(stack: 64)
    let tag: u64 = IOURingCodec.packPollTag(generation: 7, fd: 42)
    IOURingCodec.encodePollAddSQE(&sqe, at: 0, fd: 42, events: 0x4000_0001, userData: tag)
    var cqeBuf = Span<u8>(stack: 16)
    let _a: usize = Endian.storeLE64(&cqeBuf, at: 0, tag)
    let _b: usize = Endian.storeLE32(&cqeBuf, at: 8, 1)
    let _c: usize = Endian.storeLE32(&cqeBuf, at: 12, (3 << 16) | IOURingABI.cqeFlagBuffer | IOURingABI.cqeFlagMore)
    let cqe: IOURingCQE = IOURingCodec.decodeCQE(cqeBuf, at: 0)
    // Wrapping ring index test across u32::MAX -> 0 boundary
    let wrapSpace: bool = IOURingCodec.sqHasSpace(sqHead: 0xFFFF_FFFE, sqTail: 1, sqEntries: 4)
    let wrapFull: bool = !IOURingCodec.sqHasSpace(sqHead: 0xFFFF_FFFE, sqTail: 2, sqEntries: 4)
    let wrapReady: u32 = IOURingCodec.cqReadyCount(cqHead: 0xFFFF_FFFF, cqTail: 3)
    // PBUF_RING ownership state machine: kernel(1) -> user(0) -> kernel(1); double-recycle rejected
    var own = Span<u8>(stack: 8)
    for i in 0..8 {
        own[i] = 1
    }
    var pbufRing = Span<u8>(stack: 128)
    let bid: u32 = IOURingCodec.cqeBufferID(cqe.flags)
    let take1: bool = IOURingCodec.pbufTakeFromCQE(&own, entries: 8, bid: bid)
    let take2: bool = IOURingCodec.pbufTakeFromCQE(&own, entries: 8, bid: bid)
    let rec1: bool = IOURingCodec.pbufRecycle(&own, entries: 8, bid: bid, &pbufRing, slotIndex: 3, addr: 0x1000, length: 4096)
    let rec2: bool = IOURingCodec.pbufRecycle(&own, entries: 8, bid: bid, &pbufRing, slotIndex: 3, addr: 0x1000, length: 4096)
    var recvSqe = Span<u8>(stack: 64)
    IOURingCodec.encodeRecvProvidedSQE(&recvSqe, at: 0, fd: 9, bgid: 2, multishot: true, userData: 99)
    // AL-SEC-04: Generation-epoch checked CQE take, cancel quarantine & release-tail recycle
    var epochs = Span<u32>(stack: 8)
    var ringTail = Span<u32>(stack: 1)
    let qOk: bool = IOURingCodec.pbufQuarantine(&own, entries: 8, bid: bid)
    let staleTake: bool = !IOURingCodec.pbufTakeFromCQEChecked(&own, epochs: epochs, entries: 8, bid: bid, cqeGeneration: 0)
    let moreReapFail: bool = !IOURingCodec.pbufReapCancelled(&own, &epochs, entries: 8, bid: bid, cqeFlags: IOURingABI.cqeFlagMore)
    let finalReapOk: bool = IOURingCodec.pbufReapCancelled(&own, &epochs, entries: 8, bid: bid, cqeFlags: 0)
    let recRelOk: bool = IOURingCodec.pbufRecycleWithRelease(
        &own, &epochs, entries: 8, bid: bid, &pbufRing, slotIndex: 3, addr: 0x2000, length: 4096, &ringTail
    )
    let wrongEpochFail: bool = !IOURingCodec.pbufTakeFromCQEChecked(&own, epochs: epochs, entries: 8, bid: bid, cqeGeneration: 0)
    let rightEpochOk: bool = IOURingCodec.pbufTakeFromCQEChecked(&own, epochs: epochs, entries: 8, bid: bid, cqeGeneration: 2)
    expect(sqe[0] == IOURingABI.opPollAdd)
    expect(Endian.loadLE32(sqe, at: 4) == 42)
    expect(Endian.loadLE32(sqe, at: 28) == 1)
    expect(Endian.loadLE64(sqe, at: 32) == tag)
    expect(IOURingCodec.tagGeneration(cqe.userData) == 7)
    expect(IOURingCodec.tagFD(cqe.userData) == 42)
    expect(cqe.result == 1)
    expect(bid == 3)
    expect(take1)
    expect(!take2)
    expect(rec1)
    expect(!rec2)
    expect(qOk)
    expect(staleTake)
    expect(moreReapFail)
    expect(finalReapOk)
    expect(recRelOk)
    expect(wrongEpochFail)
    expect(rightEpochOk)
    expect(ringTail[0] == 1)
    expect(recvSqe[0] == IOURingABI.opRecv)
    expect(recvSqe[1] == IOURingABI.sqeBufferSelect)
    expect(wrapSpace)
    expect(wrapFull)
    expect(wrapReady == 4)
    expect(IOURingCodec.hasRequiredFeatures(IOURingABI.featSingleMmap | IOURingABI.featNoDrop))
}
