/// Zero-allocation O(1) non-blocking per-connection slab with batched `kevent` changelist,
/// O(1) freelist, O(1) 50 ms `DeadlineWheel`, 87.5% hysteresis `AdmissionGate`, and `SHUT_WR` tear-down (`proven`).
///
/// ```al
/// expect(ConnectionSlab.receiveStride == 8_192 && ConnectionSlab.transmitStride == 16_384)
/// ```
proven mod al.std.http.server.conn_slab

use al.std.core.ops
use al.std.http.h1.serializer
use al.std.http.server.deadline_wheel
use al.std.http.server.server
use al.std.http.types
use al.std.net.reactor
use al.std.text.string
use al.std.text.text_stream

/// Immutable diagnostic snapshot of a `ConnectionSlab` (`Equatable`, `TextOutputStreamable`, zero heap).
pub struct SlabStats: Equatable, TextOutputStreamable, Sendable {
    pub let active: u64
    pub let capacity: u64
    pub let watermark: u64
    pub let saturated: bool
    pub let draining: bool
    pub let queuedChanges: u64

    /// `TextOutputStreamable`: writes `"ConnectionSlab(active=<a>/<c>, saturated=<bool>, draining=<bool>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"ConnectionSlab(active=")
            && TextStreamFmt.writeU64(to: &stream, self.active)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.capacity)
        okHead
            && TextStreamFmt.writeText(to: &stream, self.saturated ? b", saturated=true" : b", saturated=false")
            && TextStreamFmt.writeText(to: &stream, self.draining ? b", draining=true)" : b", draining=false)")
    }

    /// Formats connection slab occupancy into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 72)
        _ = self.write(to: &s)
        s
    }
}

/// Flat SoA per-connection state manager (`proven`, `no_alloc`, `no_recursion`).
///
/// Metadata per slot (`8` `u64` words at `base = slot * 8`):
/// `+0: fd` (`free_fd()` = free), `+1: rx_len`, `+2: tx_off`, `+3: tx_len`,
/// `+4: deadline_ns`, `+5: flags` (`bit0=close_after_write`, `bit1=write_armed`, `bit2=mid_req`, `bit3=err_close`),
/// `+6: reqs_served`, `+7: next_free_slot`.
/// `ctrl[0..12)`: `[free_head, active, cap, watermark, is_saturated, change_count, last_tick, ingress_fd,
///                  header_timeout_ns, idle_timeout_ns, max_reqs_per_conn, is_draining]`.
pub struct ConnectionSlab: Sendable {
    /// Per-connection receive buffer slice stride (`8192` bytes).
    pub static let receiveStride: usize = 8_192
    /// Per-connection transmit buffer slice stride (`16384` bytes).
    pub static let transmitStride: usize = 16_384
    /// Sentinel value marking an unoccupied connection slab slot (`0xFFFF_FFFF_FFFF_FFFF`).
    pub static let freeFileDescriptor: u64 = 0xFFFF_FFFF_FFFF_FFFF

    /// Appends one 32-byte `struct kevent` to the batched changelist (`ctrl[5]` = queued count, cap 128).
    /// Returns `true` if enqueued, `false` if the 128-entry batch is full (so callers never drop critical state transitions).
    pub static fun queueChange(changes: inout Span<u8>, control: inout Span<u64>, fileDescriptor: i32, filter: u16, flags: u16, udata: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires changes.count >= 4_096 && control.count >= 12 && fileDescriptor >= 0
    } {
        let cnt: usize = control[5] <= 128 ? (control[5] as usize) : 128
        if cnt < 128 {
            Reactor.encodeKevent(&changes, at: cnt *% 32, fileDescriptor: fileDescriptor, filter: filter, flags: flags, udata: udata)
            control[5] = (cnt +% 1) as u64
            return true
        }
        false
    }

    private static fun clearSlotMetadata(metadata: inout Span<u64>, base b: usize)
    spec {
        effects no_alloc, no_recursion
        requires b <= 131_064 && b + 7 <= metadata.count
    } {
        metadata[b] = ConnectionSlab.freeFileDescriptor
        metadata[b + 1] = 0
        metadata[b + 2] = 0
        metadata[b + 3] = 0
        metadata[b + 4] = 0
        metadata[b + 5] = 0
        metadata[b + 6] = 0
    }

    private static fun toggleIngressRead(control: inout Span<u64>, changes: inout Span<u8>, flags: u16) -> bool
    spec {
        effects no_alloc, no_recursion
        requires control.count >= 12 && changes.count >= 4_096
    } {
        if control[7] != ConnectionSlab.freeFileDescriptor {
            return ConnectionSlab.queueChange(
                &changes, &control, fileDescriptor: (control[7] & 0x7FFF_FFFF) as i32,
                filter: Reactor.eventFilterRead, flags: flags, udata: 0
            )
        }
        true
    }

    private static fun maybeReenableIngress(control: inout Span<u64>, changes: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires control.count >= 12 && changes.count >= 4_096
    } {
        if control[4] != 0 && control[11] == 0 && control[1] <= control[3] {
            if ConnectionSlab.toggleIngressRead(&control, &changes, flags: Reactor.eventEnable) {
                control[4] = 0
            }
        }
    }

    /// Initializes `slots` metadata entries, O(1) freelist, `DeadlineWheel`, and 87.5% `AdmissionGate`.
    pub static fun initialize(metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, slots: usize, ingressFileDescriptor: i32, nowNanoseconds: u64, headerTimeoutNanoseconds: u64)
    spec {
        effects no_alloc, no_recursion
        requires slots >= 1 && slots <= 16_384 && slots *% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408
    } {
        for s in 0..slots {
            let b: usize = s *% 8
            ConnectionSlab.clearSlotMetadata(&metadata, base: b)
            metadata[b + 7] = (s + 1 < slots) ? ((s + 1) as u64) : 16_384
        }
        control[0] = 0
        control[1] = 0
        control[2] = slots as u64
        control[3] = (((slots as u64) *% 7) / 8)
        control[4] = 0
        control[5] = 0
        control[6] = nowNanoseconds / 50_000_000
        control[7] = ingressFileDescriptor >= 0 ? (ingressFileDescriptor as u64) : ConnectionSlab.freeFileDescriptor
        control[8] = headerTimeoutNanoseconds
        control[9] = 60_000_000_000
        control[10] = 1_000_000
        control[11] = 0
        DeadlineWheel.initialize(&wheel, slots: slots)
    }

    /// O(1) allocates a free slot, arms Slowloris deadline, and queues `EVFILT_READ` (plus `EV_DISABLE` at 100% cap).
    pub static fun allocateSlot(metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>, slots: usize, fileDescriptor: i32, nowNanoseconds: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires slots >= 1 && slots <= 16_384 && slots *% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096 && fileDescriptor >= 0
        ensures result <= slots
    } {
        if control[11] != 0 { // draining: refuse new connections
            return slots
        }
        let head: u64 = control[0]
        if head >= (slots as u64) {
            return slots
        }
        let s = head as usize
        let b: usize = s *% 8
        control[0] = metadata[b + 7]
        metadata[b] = fileDescriptor as u64
        metadata[b + 1] = 0
        metadata[b + 2] = 0
        metadata[b + 3] = 0
        let deadline: u64 = nowNanoseconds +% control[8]
        metadata[b + 4] = deadline
        metadata[b + 5] = 4
        metadata[b + 6] = 0
        DeadlineWheel.arm(&wheel, slot: s, deadlineNanoseconds: deadline)
        let _q: bool = ConnectionSlab.queueChange(
            &changes, &control, fileDescriptor: fileDescriptor, filter: Reactor.eventFilterRead,
            flags: Reactor.eventAdd | Reactor.eventEnable, udata: (s as u64) +% 10
        )
        control[1] +%= 1
        if control[4] == 0 && control[1] >= control[2] {
            if ConnectionSlab.toggleIngressRead(&control, &changes, flags: Reactor.eventDisable) {
                control[4] = 1
            }
        }
        s
    }

    /// O(1) closes `slot` (with `SHUT_WR` on protocol errors), disarms wheel, returns slot to freelist,
    /// and re-enables ingress at the 87.5% hysteresis watermark (only clearing saturation when `EV_ENABLE` is actually queued).
    pub static fun closeSlot(metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>, slot: usize)
    spec {
        effects no_alloc, no_recursion, io.net
        requires slot < 16_384 && (slot *% 8) +% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096
    } {
        let b: usize = slot *% 8
        let fileDescriptorBits: u64 = metadata[b]
        if fileDescriptorBits == ConnectionSlab.freeFileDescriptor {
            return
        }
        let fileDescriptor = (fileDescriptorBits & 0x7FFF_FFFF) as i32
        if (metadata[b + 5] & 8) != 0 {
            Reactor.shutdownWrite(fileDescriptor)
        }
        Reactor.closeFileDescriptor(fileDescriptor)
        DeadlineWheel.disarm(&wheel, slot: slot)
        ConnectionSlab.clearSlotMetadata(&metadata, base: b)
        metadata[b + 7] = control[0]
        control[0] = slot as u64
        if control[1] > 0 {
            control[1] -%= 1
        }
        ConnectionSlab.maybeReenableIngress(&control, &changes)
    }

    private static fun compactReceiveBuffer(receiveArena: inout Span<u8>, receiveBase: usize, receiveLength: usize, consumed: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires receiveBase <= 134_217_728 && consumed <= receiveLength && receiveLength <= 8_192 && receiveBase + receiveLength <= receiveArena.count
        ensures result == receiveLength - consumed && result <= 8_192
    } {
        let remaining: usize = receiveLength - consumed
        if consumed == 0 || remaining == 0 {
            return remaining
        }
        for i in 0..remaining {
            receiveArena[receiveBase + i] = receiveArena[receiveBase + consumed + i]
        }
        remaining
    }

    private static fun clampUsize(_ v: u64, capacity: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= capacity
    } {
        v <= (capacity as u64) ? (v as usize) : capacity
    }

    private static fun updateWriteInterest(
        metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>,
        slot: usize, b: usize, fileDescriptor: i32
    )
    spec {
        effects no_alloc, no_recursion, io.net
        requires slot < 16_384 && b == slot *% 8 && (slot *% 8) +% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096 && fileDescriptor >= 0
    } {
        if metadata[b + 2] >= metadata[b + 3] {
            metadata[b + 2] = 0
            metadata[b + 3] = 0
            if (metadata[b + 5] & 2) != 0 {
                if ConnectionSlab.queueChange(&changes, &control, fileDescriptor: fileDescriptor, filter: Reactor.eventFilterWrite, flags: Reactor.eventDelete, udata: 0) {
                    metadata[b + 5] &= 0xFFFF_FFFF_FFFF_FFFD
                }
            }
            if (metadata[b + 5] & 1) != 0 {
                ConnectionSlab.closeSlot(&metadata, &control, &wheel, &changes, slot: slot)
            }
        } else if (metadata[b + 5] & 2) == 0 {
            if ConnectionSlab.queueChange(
                &changes, &control, fileDescriptor: fileDescriptor, filter: Reactor.eventFilterWrite,
                flags: Reactor.eventAdd | Reactor.eventEnable, udata: (slot as u64) +% 10
            ) {
                metadata[b + 5] |= 2
            }
        }
    }

    /// Non-blocking TX flush (`MSG_DONTWAIT`); closes immediately on fatal `EPIPE`/`ECONNRESET`!
    pub static fun flushTransmit(metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>, transmitArena: inout Span<u8>, slot: usize)
    spec {
        effects no_alloc, no_recursion, io.net
        requires slot < 16_384 && (slot *% 8) +% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096 && (slot *% 16_384) +% 16_384 <= transmitArena.count
    } {
        let b: usize = slot *% 8
        let fileDescriptorBits: u64 = metadata[b]
        if fileDescriptorBits == ConnectionSlab.freeFileDescriptor {
            return
        }
        let fileDescriptor = (fileDescriptorBits & 0x7FFF_FFFF) as i32
        let transmitOffset: usize = ConnectionSlab.clampUsize(metadata[b + 2], capacity: 16_384)
        let transmitLength: usize = ConnectionSlab.clampUsize(metadata[b + 3], capacity: 16_384)
        if transmitOffset < transmitLength {
            let base: usize = slot *% 16_384
            let remaining: usize = transmitLength - transmitOffset
            let transmitSlice: Span<u8> = transmitArena[(base + transmitOffset)..(base + transmitLength)]
            let sent: i64 = Reactor.sendNonblocking(fileDescriptor, transmitSlice, length: remaining)
            if sent > 0 {
                let nextOffset: usize = transmitOffset +% (sent as usize)
                metadata[b + 2] = nextOffset <= transmitLength ? (nextOffset as u64) : (transmitLength as u64)
            } else if sent < 0 && (metadata[b + 5] & 2) != 0 {
                ConnectionSlab.closeSlot(&metadata, &control, &wheel, &changes, slot: slot)
                return
            }
        }
        ConnectionSlab.updateWriteInterest(&metadata, &control, &wheel, &changes, slot: slot, b: b, fileDescriptor: fileDescriptor)
    }

    private static fun finishReceiveStep(metadata: inout Span<u64>, _ control: Span<u64>, wheel: inout Span<u32>, slot: usize, newReceiveLength: usize, newTransmitLength: usize, served: u64, closeBits: u64, nowNanoseconds: u64)
    spec {
        effects no_alloc, no_recursion
        requires slot < 16_384 && (slot *% 8) +% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408
    } {
        let b: usize = slot *% 8
        metadata[b + 1] = newReceiveLength as u64
        metadata[b + 3] = newTransmitLength as u64
        metadata[b + 6] +%= served
        if closeBits != 0 || control[11] != 0 || metadata[b + 6] >= control[10] {
            metadata[b + 5] = metadata[b + 5] | 1 | closeBits
        }
        let deadline: u64 = newReceiveLength > 0 ? (nowNanoseconds +% control[8]) : (nowNanoseconds +% control[9])
        metadata[b + 4] = deadline
        metadata[b + 5] = newReceiveLength > 0 ? (metadata[b + 5] | 4) : (metadata[b + 5] & 0xFFFF_FFFF_FFFF_FFFB)
        DeadlineWheel.arm(&wheel, slot: slot, deadlineNanoseconds: deadline)
    }

    private static fun receiveIntoSlot(receiveArena: inout Span<u8>, slot: usize, fileDescriptor: i32, receiveLength: usize, eventEOF: bool) -> usize
    spec {
        effects no_alloc, no_recursion, io.net
        requires slot < 16_384 && receiveLength <= 8_192 && (slot *% 8_192) +% 8_192 <= receiveArena.count
        ensures result <= 8_192 || result == 9_000 || result == 9_001
    } {
        if receiveLength >= 8_192 {
            return receiveLength
        }
        let receiveBase: usize = slot *% 8_192
        let capacity: usize = 8_192 - receiveLength
        var destinationReceiveSlice: Span<u8> = receiveArena[(receiveBase + receiveLength)..(receiveBase + 8_192)]
        let got: i64 = Reactor.receiveNonblocking(fileDescriptor, &destinationReceiveSlice, length: capacity)
        if got == 0 {
            return 9_000
        }
        if got < 0 {
            return eventEOF ? 9_000 : 9_001
        }
        receiveLength + ConnectionSlab.clampUsize(got as u64, capacity: capacity)
    }

    /// Handles `EVFILT_READ` on `slot` (non-blocking RX -> zero-copy `process_conn_rx` -> batched TX flush).
    pub static fun onReadable(
        metadata: inout Span<u64>,
        control: inout Span<u64>,
        wheel: inout Span<u32>,
        changes: inout Span<u8>,
        receiveArena: inout Span<u8>,
        transmitArena: inout Span<u8>,
        slot: usize,
        limits: HTTPLimits,
        _ dateHeader: Span<u8>,
        nowNanoseconds: u64,
        eventEOF: bool
    ) -> u64
    spec {
        effects no_alloc, no_recursion, io.net
        requires slot < 16_384 && (slot *% 8) +% 8 <= metadata.count && control.count >= 12 && dateHeader.count >= 29
        requires wheel.count >= 49_408 && changes.count >= 4_096
        requires (slot *% 8_192) +% 8_192 <= receiveArena.count && (slot *% 16_384) +% 16_384 <= transmitArena.count
    } {
        let b: usize = slot *% 8
        let fileDescriptorBits: u64 = metadata[b]
        if fileDescriptorBits == ConnectionSlab.freeFileDescriptor {
            return 0
        }
        let fileDescriptor = (fileDescriptorBits & 0x7FFF_FFFF) as i32
        let receiveLength: usize = ConnectionSlab.receiveIntoSlot(&receiveArena, slot: slot, fileDescriptor: fileDescriptor, receiveLength: ConnectionSlab.clampUsize(metadata[b + 1], capacity: 8_192), eventEOF: eventEOF)
        if receiveLength == 9_000 {
            ConnectionSlab.closeSlot(&metadata, &control, &wheel, &changes, slot: slot)
            return 0
        }
        if receiveLength > 8_192 {
            return 0
        }
        let receiveBase: usize = slot *% 8_192
        let transmitBase: usize = slot *% 16_384
        let slotReceiveBuffer: Span<u8> = receiveArena[receiveBase..(receiveBase + 8_192)]
        var slotTransmitBuffer: Span<u8> = transmitArena[transmitBase..(transmitBase + 16_384)]
        var resultBox = Span<u64>(stack: 4)
        HTTPServer.processConnectionReceive(
            slotReceiveBuffer, receiveLength: receiveLength, limits: limits, dateHeader,
            maximumPipelined: 16, &slotTransmitBuffer, transmitStart: ConnectionSlab.clampUsize(metadata[b + 3], capacity: 16_384), &resultBox
        )
        let remainingReceiveLength: usize = ConnectionSlab.compactReceiveBuffer(&receiveArena, receiveBase: receiveBase, receiveLength: receiveLength, consumed: ConnectionSlab.clampUsize(resultBox[0], capacity: receiveLength))
        var newTransmit: usize = ConnectionSlab.clampUsize(resultBox[1], capacity: 16_384)
        var closeBits: u64 = resultBox[3] != 0 ? 9 : 0
        if remainingReceiveLength == 8_192 && resultBox[2] == 0 && newTransmit + 256 <= 16_384 {
            newTransmit = HTTP1Serializer.writeErrorAt(&slotTransmitBuffer, at: newTransmit, errorCode: HTTPError.headersTooLarge, dateHeader)
            closeBits = 9
        }
        ConnectionSlab.finishReceiveStep(&metadata, control, &wheel, slot: slot, newReceiveLength: remainingReceiveLength, newTransmitLength: newTransmit, served: resultBox[2], closeBits: closeBits, nowNanoseconds: nowNanoseconds)
        ConnectionSlab.flushTransmit(&metadata, &control, &wheel, &changes, &transmitArena, slot: slot)
        if eventEOF && metadata[b + 2] >= metadata[b + 3] {
            ConnectionSlab.closeSlot(&metadata, &control, &wheel, &changes, slot: slot)
        }
        resultBox[2]
    }

    /// O(expired in elapsed 50 ms buckets) `DeadlineWheel` advance — evicts Slowloris with `408` + `SHUT_WR`!
    pub static fun advanceWheel(metadata: inout Span<u64>, control: inout Span<u64>, wheel: inout Span<u32>, changes: inout Span<u8>, slots: usize, _ dateHeader: Span<u8>, nowNanoseconds: u64) -> u32
    spec {
        effects no_alloc, no_recursion, io.net
        requires slots >= 1 && slots <= 16_384 && slots *% 8 <= metadata.count && control.count >= 12 && wheel.count >= 49_408 && changes.count >= 4_096 && dateHeader.count >= 29
    } {
        let currentTick: u64 = nowNanoseconds / 50_000_000
        let lastTick: u64 = control[6]
        if currentTick <= lastTick {
            return 0
        }
        let diff: u64 = currentTick -% lastTick
        let steps: usize = diff <= 256 ? (diff as usize) : 256
        control[6] = currentTick
        var closed: u32 = 0
        var timeoutResponse = Span<u8>(stack: 256)
        var responseLength: usize = 0
        for stepIndex in 1..(steps + 1) {
            let bucket = ((lastTick +% (stepIndex as u64)) & 255) as usize
            var currentSlot: u32 = wheel[bucket]
            for _ in 0..16_384 {
                if currentSlot >= (slots as u32) {
                    break
                }
                let s = currentSlot as usize
                let next: u32 = wheel[256 +% (s *% 3) +% 1]
                let b: usize = s *% 8
                let fileDescriptorBits: u64 = metadata[b]
                if fileDescriptorBits != ConnectionSlab.freeFileDescriptor && nowNanoseconds >= metadata[b + 4] {
                    if (metadata[b + 5] & 4) != 0 {
                        if responseLength == 0 {
                            responseLength = HTTP1Serializer.writeErrorAt(&timeoutResponse, at: 0, errorCode: HTTPError.requestTimeout, dateHeader)
                        }
                        let fileDescriptor = (fileDescriptorBits & 0x7FFF_FFFF) as i32
                        if responseLength <= timeoutResponse.count {
                            let _w: i64 = Reactor.sendNonblocking(fileDescriptor, timeoutResponse, length: responseLength)
                        }
                        metadata[b + 5] |= 8
                    }
                    ConnectionSlab.closeSlot(&metadata, &control, &wheel, &changes, slot: s)
                    closed +%= 1
                }
                currentSlot = next
            }
        }
        ConnectionSlab.maybeReenableIngress(&control, &changes)
        closed
    }

    /// Captures a `SlabStats` diagnostic snapshot from `control[0..12)` (`no_alloc`).
    pub static fun snapshot(_ control: Span<u64>) -> SlabStats
    spec { effects no_alloc, no_recursion; requires control.count >= 12 } {
        SlabStats(
            active: control[1],
            capacity: control[2],
            watermark: control[3],
            saturated: control[4] != 0,
            draining: control[11] != 0,
            queuedChanges: control[5]
        )
    }

    /// Streams `"ConnectionSlab(active=<a>/<c>, saturated=<bool>, draining=<bool>)"` into `stream` (`no_alloc`).
    pub static fun writeSummary(to stream: inout some TextOutputStream, _ control: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires control.count >= 12 } {
        let st: SlabStats = ConnectionSlab.snapshot(control)
        st.write(to: &stream)
    }
}

test "ConnectionSlab O(1) freelist, 50ms DeadlineWheel Slowloris 408 & 87.5% hysteresis gate work zero-alloc" {
    var metadata = Span<u64>(stack: 32)
    var control = Span<u64>(stack: 12)
    var wheel = Span<u32>(capacity: 49_408)
    var changes = Span<u8>(capacity: 4_096)
    ConnectionSlab.initialize(&metadata, &control, &wheel, slots: 4, ingressFileDescriptor: 99, nowNanoseconds: 1_000_000_000, headerTimeoutNanoseconds: 200_000_000)
    let s0: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: 4, fileDescriptor: 999, nowNanoseconds: 1_000_000_000)
    let s1: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: 4, fileDescriptor: 998, nowNanoseconds: 1_000_000_000)
    metadata[12] = 3_000_000_000 // slot 1 deadline extended to 3.0s
    DeadlineWheel.arm(&wheel, slot: 1, deadlineNanoseconds: 3_000_000_000)
    let dateHeader: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    let swept: u32 = ConnectionSlab.advanceWheel(&metadata, &control, &wheel, &changes, slots: 4, dateHeader, nowNanoseconds: 1_300_000_000)
    let ok: bool = s0 == 0 && s1 == 1 && swept == 1 && metadata[0] == ConnectionSlab.freeFileDescriptor && metadata[8] == 998 && control[1] == 1 && control[5] == 2
    metadata[8] = ConnectionSlab.freeFileDescriptor
    expect(ok)
}

test "ConnectionSlab enforces capacity ceiling on exhaustion & recycles closed slots O(1)" {
    var metadata = Span<u64>(stack: 16)
    var control = Span<u64>(stack: 12)
    var wheel = Span<u32>(capacity: 49_408)
    var changes = Span<u8>(capacity: 4_096)
    ConnectionSlab.initialize(&metadata, &control, &wheel, slots: 2, ingressFileDescriptor: 77, nowNanoseconds: 1_000_000_000, headerTimeoutNanoseconds: 500_000_000)
    let a: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: 2, fileDescriptor: 10, nowNanoseconds: 1_000_000_000)
    let b: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: 2, fileDescriptor: 11, nowNanoseconds: 1_000_000_000)
    let full: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: 2, fileDescriptor: 12, nowNanoseconds: 1_000_000_000)
    expect(a == 0 && b == 1 && full == 2 && control[1] == 2)
    ConnectionSlab.closeSlot(&metadata, &control, &wheel, &changes, slot: 0)
    let reused: usize = ConnectionSlab.allocateSlot(&metadata, &control, &wheel, &changes, slots: 2, fileDescriptor: 13, nowNanoseconds: 1_000_000_000)
    expect(reused == 0 && control[1] == 2)
    metadata[0] = ConnectionSlab.freeFileDescriptor
    metadata[8] = ConnectionSlab.freeFileDescriptor
}
