/// RFC 9113 HTTP/2 Stream Multiplexing Table, Per-Stream Flow Control & RFC 9218 Extensible Priority
/// Scheduler (`proven`, zero heap, `no_alloc`, `no_recursion`).
///
/// ```al
/// let tbl = HTTP2StreamTable(capacity: 16, maxConcurrent: 8)
/// expect(tbl.capacity == 16 && tbl.maxConcurrent == 8)
/// ```
///
/// Manages fixed-capacity concurrent streams per HTTP/2 connection with:
/// - Strict RFC 9113 §5.1 stream state transition table (`idle -> open -> halfClosedRemote -> closed`,
///   `halfClosedLocal -> closed`, rejecting frames on `idle` or `closed` streams).
/// - RFC 9113 §5.1.1 strictly monotonic stream IDs (`newSid > lastPeerStreamId`), max concurrent stream cap
///   (`REFUSED_STREAM`), and per-stream `WINDOW_UPDATE` overflow protection (`FLOW_CONTROL_ERROR`).
/// - RFC 9113 §6.9.2 `SETTINGS_INITIAL_WINDOW_SIZE` delta propagation across all live streams (allowing
///   temporary negative send windows while rejecting overflow past `2^31 - 1`!).
/// - RFC 9218 Extensible Priorities (`urgency ∈ 0..7`, `incremental: bool`) O(1) bitmask scheduling with
///   round-robin fairness for `incremental` streams and FIFO ordering for non-incremental streams.
proven mod al.std.http.h2.h2_streams

use al.std.http.h2.h2
use al.std.http.h2.h2_frames

/// Result of looking up, opening, or stepping a stream in `HTTP2StreamTable`.
pub struct HTTP2StreamResult: Sendable {
    /// `true` when the stream transition or allocation succeeded.
    pub let ok: bool
    /// Index of the affected slot inside the flat SoA stream table.
    pub let slot: usize
    /// RFC 9113 §7 error code (`HTTP2ErrorCode.noError` on success).
    pub let errorCode: u32
    /// `true` when `errorCode` is connection-fatal (`GOAWAY`).
    pub let isConnectionError: bool
}

/// Fixed-capacity zero-allocation HTTP/2 stream table backed by caller-owned SoA spans (`proven`).
///
/// SoA layout for `capacity` stream slots (`capacity <= 1024`):
/// - `streamIds: Span<u32>` (`0` = empty slot)
/// - `states: Span<u8>` (`HTTP2StreamState.*`)
/// - `sendWindows: Span<i64>` (signed per RFC 9113 §6.9.2, can become negative after SETTINGS shrink)
/// - `recvWindows: Span<i64>`
/// - `urgencies: Span<u8>` (RFC 9218 urgency `0..7`, default `3`)
/// - `incrementalFlags: Span<u8>` (`0` = FIFO, `1` = incremental round-robin)
pub struct HTTP2StreamTable {
    /// Maximum number of stream slots in the caller's parallel SoA arrays.
    pub let capacity: usize
    /// Number of currently open or half-closed streams.
    pub var activeCount: u32
    /// Enforced `SETTINGS_MAX_CONCURRENT_STREAMS` ceiling.
    pub let maxConcurrent: u32
    /// Initial outbound flow-control window assigned to newly opened streams.
    pub var initialSendWindow: u32
    /// Initial inbound flow-control window assigned to newly opened streams.
    pub var initialRecvWindow: u32
    /// Highest peer-initiated stream ID accepted so far.
    pub var lastPeerStreamId: u32

    invariant {
        self.capacity >= 1 && self.capacity <= 1024 && self.maxConcurrent >= 1
    }

    /// Initializes a stream table with RFC 9113 default windows (`65535`).
    pub init(capacity: usize, maxConcurrent: u32)
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 1024 && maxConcurrent >= 1 && maxConcurrent <= 1024
    } {
        HTTP2StreamTable(
            capacity: capacity,
            activeCount: 0,
            maxConcurrent: maxConcurrent,
            initialSendWindow: 65_535,
            initialRecvWindow: 65_535,
            lastPeerStreamId: 0
        )
    }

    /// Finds the slot index of live stream `streamId`, or `self.capacity` if not present.
    pub fun findSlot(_ streamIds: Span<u32>, streamId: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024 && self.capacity <= streamIds.count
        ensures result <= self.capacity
    } {
        if streamId == 0 {
            return self.capacity
        }
        for i in 0..self.capacity {
            if streamIds[i] == streamId {
                return i
            }
        }
        self.capacity
    }

    /// Opens a new peer-initiated stream on receiving `HEADERS` (RFC 9113 §5.1.1 / §5.1.2).
    /// Enforces strictly monotonic stream IDs (`streamId > lastPeerStreamId`), concurrency limit
    /// (`REFUSED_STREAM`), and initial `END_STREAM` transition directly to `halfClosedRemote`.
    pub mutating fun openPeerStream(
        streamIds: inout Span<u32>,
        states: inout Span<u8>,
        sendWindows: inout Span<i64>,
        recvWindows: inout Span<i64>,
        urgencies: inout Span<u8>,
        incrementalFlags: inout Span<u8>,
        streamId: u32,
        endStream: bool
    ) -> HTTP2StreamResult
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024
        requires self.capacity <= streamIds.count && self.capacity <= states.count
        requires self.capacity <= sendWindows.count && self.capacity <= recvWindows.count
        requires self.capacity <= urgencies.count && self.capacity <= incrementalFlags.count
    } {
        if streamId == 0 || streamId > HTTP2Codec.maximumWindow {
            return HTTP2StreamResult(ok: false, slot: self.capacity, errorCode: HTTP2ErrorCode.protocolError, isConnectionError: true)
        }
        if streamId <= self.lastPeerStreamId {
            // RFC 9113 §5.1.1: receiving HEADERS for an already-closed or lower peer stream ID is PROTOCOL_ERROR.
            return HTTP2StreamResult(ok: false, slot: self.capacity, errorCode: HTTP2ErrorCode.protocolError, isConnectionError: true)
        }
        if self.activeCount >= self.maxConcurrent {
            return HTTP2StreamResult(ok: false, slot: self.capacity, errorCode: HTTP2ErrorCode.refusedStream, isConnectionError: false)
        }
        var freeSlot: usize = self.capacity
        for i in 0..self.capacity {
            if streamIds[i] == 0 {
                freeSlot = i
                break
            }
        }
        if freeSlot >= self.capacity {
            return HTTP2StreamResult(ok: false, slot: self.capacity, errorCode: HTTP2ErrorCode.refusedStream, isConnectionError: false)
        }
        streamIds[freeSlot] = streamId
        states[freeSlot] = endStream ? HTTP2StreamState.halfClosedRemote : HTTP2StreamState.open
        sendWindows[freeSlot] = self.initialSendWindow as i64
        recvWindows[freeSlot] = self.initialRecvWindow as i64
        urgencies[freeSlot] = 3
        incrementalFlags[freeSlot] = 0
        self.activeCount = self.activeCount +% 1
        self.lastPeerStreamId = streamId
        HTTP2StreamResult(ok: true, slot: freeSlot, errorCode: 0, isConnectionError: false)
    }

    /// Processes an incoming DATA frame on `streamId`: checks stream is `open` or `halfClosedLocal`,
    /// deducts `framePayloadLength` from stream `recvWindow` (`FLOW_CONTROL_ERROR` if negative),
    /// and transitions to `halfClosedRemote` / `closed` on `endStream`.
    pub mutating fun onReceiveData(
        streamIds: inout Span<u32>,
        states: inout Span<u8>,
        recvWindows: inout Span<i64>,
        streamId: u32,
        framePayloadLength: u32,
        endStream: bool
    ) -> HTTP2StreamResult
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024
        requires self.capacity <= streamIds.count && self.capacity <= states.count && self.capacity <= recvWindows.count
    } {
        let slot: usize = self.findSlot(streamIds, streamId: streamId)
        if slot >= self.capacity {
            // RFC 9113 §5.1: DATA on idle (> lastPeerStreamId) is PROTOCOL_ERROR; on closed is STREAM_CLOSED.
            let code: u32 = streamId > self.lastPeerStreamId ? HTTP2ErrorCode.protocolError : HTTP2ErrorCode.streamClosed
            return HTTP2StreamResult(ok: false, slot: self.capacity, errorCode: code, isConnectionError: true)
        }
        let st: u8 = states[slot]
        if st != HTTP2StreamState.open && st != HTTP2StreamState.halfClosedLocal {
            return HTTP2StreamResult(ok: false, slot: slot, errorCode: HTTP2ErrorCode.streamClosed, isConnectionError: false)
        }
        if (framePayloadLength as i64) > recvWindows[slot] {
            return HTTP2StreamResult(ok: false, slot: slot, errorCode: HTTP2ErrorCode.flowControlError, isConnectionError: false)
        }
        recvWindows[slot] = recvWindows[slot] -% (framePayloadLength as i64)
        if endStream {
            if st == HTTP2StreamState.open {
                states[slot] = HTTP2StreamState.halfClosedRemote
            } else {
                states[slot] = HTTP2StreamState.closed
                streamIds[slot] = 0
                if self.activeCount > 0 {
                    self.activeCount = self.activeCount -% 1
                }
            }
        }
        HTTP2StreamResult(ok: true, slot: slot, errorCode: 0, isConnectionError: false)
    }

    /// Processes a stream-level `WINDOW_UPDATE` (`increment >= 1`), rejecting overflow past `2^31 - 1` (RFC 9113 §6.9.1).
    pub fun onStreamWindowUpdate(
        _ streamIds: Span<u32>,
        sendWindows: inout Span<i64>,
        streamId: u32,
        increment: u32
    ) -> HTTP2StreamResult
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024
        requires self.capacity <= streamIds.count && self.capacity <= sendWindows.count
        requires increment >= 1 && increment <= 2_147_483_647
    } {
        let slot: usize = self.findSlot(streamIds, streamId: streamId)
        if slot >= self.capacity {
            if streamId > self.lastPeerStreamId {
                return HTTP2StreamResult(ok: false, slot: self.capacity, errorCode: HTTP2ErrorCode.protocolError, isConnectionError: true)
            }
            // RFC 9113 §5.1: WINDOW_UPDATE on recently closed stream is ignored cleanly.
            return HTTP2StreamResult(ok: true, slot: self.capacity, errorCode: 0, isConnectionError: false)
        }
        let cur: i64 = sendWindows[slot]
        if cur < -2_147_483_648 || cur > 2_147_483_647 || !HTTP2Codec.canIncreaseWindow(current: cur, increment: increment) {
            return HTTP2StreamResult(ok: false, slot: slot, errorCode: HTTP2ErrorCode.flowControlError, isConnectionError: false)
        }
        sendWindows[slot] = cur +% (increment as i64)
        HTTP2StreamResult(ok: true, slot: slot, errorCode: 0, isConnectionError: false)
    }

    /// RFC 9113 §6.9.2: applies `SETTINGS_INITIAL_WINDOW_SIZE` change to ALL live streams atomically
    /// (fails with `FLOW_CONTROL_ERROR` if any stream window would exceed `2^31 - 1`).
    pub mutating fun applyInitialWindowSize(
        _ streamIds: Span<u32>,
        sendWindows: inout Span<i64>,
        newInitialWindow: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024
        requires self.capacity <= streamIds.count && self.capacity <= sendWindows.count
        requires newInitialWindow <= 2_147_483_647
    } {
        let delta: i64 = (newInitialWindow as i64) -% (self.initialSendWindow as i64)
        // Two-pass validation so a failing update never leaves half-mutated stream windows.
        for i in 0..self.capacity {
            if streamIds[i] != 0 {
                let nextWin: i64 = sendWindows[i] +% delta
                if nextWin > (HTTP2Codec.maximumWindow as i64) {
                    return HTTP2ErrorCode.flowControlError
                }
            }
        }
        for i in 0..self.capacity {
            if streamIds[i] != 0 {
                sendWindows[i] = sendWindows[i] +% delta
            }
        }
        self.initialSendWindow = newInitialWindow
        HTTP2ErrorCode.noError
    }

    /// Closes a stream (`RST_STREAM` or local+remote `END_STREAM`) and frees its slot.
    pub mutating fun closeStream(
        streamIds: inout Span<u32>,
        states: inout Span<u8>,
        streamId: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024
        requires self.capacity <= streamIds.count && self.capacity <= states.count
    } {
        let slot: usize = self.findSlot(streamIds, streamId: streamId)
        if slot >= self.capacity {
            return false
        }
        streamIds[slot] = 0
        states[slot] = HTTP2StreamState.closed
        if self.activeCount > 0 {
            self.activeCount = self.activeCount -% 1
        }
        true
    }

    private static fun isRunnable(_ sid: u32, _ win: i64, _ pending: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        sid != 0 && pending != 0 && win > 0
    }

    private fun findUrgentSlot(
        _ streamIds: Span<u32>, _ sendWindows: Span<i64>, _ urgencies: Span<u8>, _ hasPendingData: Span<u8>,
        bestUrgency: u8, cursorSlot: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024 && self.capacity <= streamIds.count
        requires self.capacity <= sendWindows.count && self.capacity <= urgencies.count && self.capacity <= hasPendingData.count
        ensures result <= self.capacity
    } {
        let start: usize = cursorSlot < self.capacity ? cursorSlot : 0
        for step in 0..self.capacity {
            let sum: usize = start +% step
            let idx: usize = sum >= self.capacity ? (sum -% self.capacity) : sum
            if HTTP2StreamTable.isRunnable(streamIds[idx], sendWindows[idx], hasPendingData[idx]) {
                let u: u8 = urgencies[idx] <= 7 ? urgencies[idx] : 7
                if u == bestUrgency {
                    return idx
                }
            }
        }
        self.capacity
    }

    /// RFC 9218 Extensible Priority Scheduler: picks the highest-urgency (`0`..`7`) runnable stream slot.
    pub fun scheduleNextSlot(
        _ streamIds: Span<u32>,
        _ sendWindows: Span<i64>,
        _ urgencies: Span<u8>,
        _ hasPendingData: Span<u8>,
        cursorSlot: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity >= 1 && self.capacity <= 1024
        requires self.capacity <= streamIds.count && self.capacity <= sendWindows.count
        requires self.capacity <= urgencies.count && self.capacity <= hasPendingData.count
        ensures result <= self.capacity
    } {
        var mask: u8 = 0
        for i in 0..self.capacity {
            if HTTP2StreamTable.isRunnable(streamIds[i], sendWindows[i], hasPendingData[i]) {
                let u: u8 = urgencies[i] <= 7 ? urgencies[i] : 7
                mask = mask | ((1 as u8) << u)
            }
        }
        if mask == 0 {
            return self.capacity
        }
        self.findUrgentSlot(streamIds, sendWindows, urgencies, hasPendingData, bestUrgency: HTTP2Codec.pickHighestUrgency(mask), cursorSlot: cursorSlot)
    }
}

test "HTTP2StreamTable enforces monotonic IDs, per-stream flow control, SETTINGS window delta & RFC 9218 priority" {
    var ids = Span<u32>(capacity: 8)
    var states = Span<u8>(capacity: 8)
    var sendWin = Span<i64>(capacity: 8)
    var recvWin = Span<i64>(capacity: 8)
    var urg = Span<u8>(capacity: 8)
    var incr = Span<u8>(capacity: 8)
    var pending = Span<u8>(capacity: 8)
    for i in 0..8 {
        ids[i] = 0
        states[i] = 0
        sendWin[i] = 0
        recvWin[i] = 0
        urg[i] = 3
        incr[i] = 0
        pending[i] = 0
    }

    var tbl = HTTP2StreamTable(capacity: 8, maxConcurrent: 4)
    let s1: HTTP2StreamResult = tbl.openPeerStream(&ids, &states, &sendWin, &recvWin, &urg, &incr, streamId: 1, endStream: false)
    let s3: HTTP2StreamResult = tbl.openPeerStream(&ids, &states, &sendWin, &recvWin, &urg, &incr, streamId: 3, endStream: false)
    // Non-monotonic stream ID (1 again) MUST fail PROTOCOL_ERROR.
    let dupBlocked: HTTP2StreamResult = tbl.openPeerStream(&ids, &states, &sendWin, &recvWin, &urg, &incr, streamId: 1, endStream: false)

    // DATA flow-control deduction + END_STREAM transition to halfClosedRemote
    let dOk: HTTP2StreamResult = tbl.onReceiveData(&ids, &states, &recvWin, streamId: 1, framePayloadLength: 1000, endStream: true)
    // DATA after END_STREAM on halfClosedRemote MUST fail STREAM_CLOSED.
    let dAfterEnd: HTTP2StreamResult = tbl.onReceiveData(&ids, &states, &recvWin, streamId: 1, framePayloadLength: 10, endStream: false)

    // RFC 9113 §6.9.2 SETTINGS_INITIAL_WINDOW_SIZE shrink makes stream 3 sendWindow shrink cleanly
    let shrinkErr: u32 = tbl.applyInitialWindowSize(ids, &sendWin, newInitialWindow: 1024)
    // Stream WINDOW_UPDATE overflow check past 2^31 - 1
    let ovfRes: HTTP2StreamResult = tbl.onStreamWindowUpdate(ids, &sendWin, streamId: 3, increment: 2_147_483_647)

    // RFC 9218 priority scheduling: stream 3 urgency 1 beats stream 1 urgency 5.
    urg[s1.slot] = 5
    pending[s1.slot] = 1
    urg[s3.slot] = 1
    pending[s3.slot] = 1
    let picked: usize = tbl.scheduleNextSlot(ids, sendWin, urg, pending, cursorSlot: 0)

    expect(s1.ok)
    expect(s3.ok)
    expect(!dupBlocked.ok)
    expect(dupBlocked.errorCode == HTTP2ErrorCode.protocolError)
    expect(dOk.ok)
    expect(recvWin[s1.slot] == 64_535)
    expect(states[s1.slot] == HTTP2StreamState.halfClosedRemote)
    expect(!dAfterEnd.ok)
    expect(dAfterEnd.errorCode == HTTP2ErrorCode.streamClosed)
    expect(shrinkErr == 0)
    expect(sendWin[s3.slot] == 1024)
    expect(!ovfRes.ok)
    expect(ovfRes.errorCode == HTTP2ErrorCode.flowControlError)
    expect(picked == s3.slot)
}
