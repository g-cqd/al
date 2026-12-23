/// RFC 9113 HTTP/2 Connection Frame Validator, SETTINGS Negotiation, CONTINUATION Lock
/// & CVE-2023-44487 Rapid-Reset Defense (`proven`, zero heap).
///
/// ```al
/// let conn = HTTP2Connection(isServer: true, maxConcurrentStreams: 100, maxResetsAllowed: 50)
/// expect(conn.isServer && conn.maxConcurrentStreams == 100)
/// ```
proven mod al.std.http.h2.h2_connection

use al.std.http.h2.h2
use al.std.http.h2.h2_frames

/// Outcome of validating one incoming HTTP/2 frame.
pub struct HTTP2FrameCheck: Sendable {
    /// `true` when the frame passed all RFC 9113 validation checks.
    pub let ok: bool
    /// RFC 9113 §7 error code (`HTTP2ErrorCode.noError` on success).
    pub let errorCode: u32
    /// `true` when `errorCode` requires a connection-level `GOAWAY` rather than stream `RST_STREAM`.
    pub let isConnectionError: bool
    /// Byte offset of unpadded frame payload data inside the frame buffer.
    pub let payloadStart: usize
    /// Byte length of unpadded frame payload data.
    pub let payloadLength: usize
}

/// Negotiated HTTP/2 peer/local connection parameters & frame state machine (`proven`).
pub struct HTTP2Connection {
    /// `true` for server role (accepts odd client streams), `false` for client role.
    pub var isServer: bool
    /// Negotiated HPACK dynamic table size (`SETTINGS_HEADER_TABLE_SIZE`).
    pub var headerTableSize: u32
    /// Whether server push is permitted (`SETTINGS_ENABLE_PUSH`).
    pub var enablePush: bool
    /// Maximum concurrent open streams (`SETTINGS_MAX_CONCURRENT_STREAMS`).
    pub var maxConcurrentStreams: u32
    /// Peer initial stream window size (`SETTINGS_INITIAL_WINDOW_SIZE`).
    pub var initialWindowSize: u32
    /// Maximum accepted frame payload size (`SETTINGS_MAX_FRAME_SIZE`).
    pub var maxFrameSize: u32
    /// Advisory maximum header list size (`SETTINGS_MAX_HEADER_LIST_SIZE`).
    pub var maxHeaderListSize: u32
    /// Remaining connection-level outbound flow-control window in bytes.
    pub var connSendWindow: i64
    /// Remaining connection-level inbound flow-control window in bytes.
    pub var connRecvWindow: i64
    /// Highest peer-initiated stream ID processed on this connection.
    pub var lastPeerStreamId: u32
    /// Number of currently active streams.
    pub var activeStreamCount: u32
    /// Stream ID currently expecting a `CONTINUATION` frame (`0` if none).
    pub var expectingContinuationStream: u32
    /// Consecutive `CONTINUATION` frames received in the current header block (CVE-2024-27316 / `HIGH-06` flood guard).
    pub var continuationCount: u32
    /// Cumulative `RST_STREAM` frames observed (Rapid Reset CVE-2023-44487 guard).
    pub var resetCount: u32
    /// Maximum permitted `RST_STREAM` frames before emitting `ENHANCE_YOUR_CALM`.
    pub let maxResetsAllowed: u32
    /// Whether this endpoint has transmitted a `GOAWAY` frame.
    pub var goawaySent: bool
    /// Whether a peer `GOAWAY` frame has been received.
    pub var goawayReceived: bool

    invariant {
        self.maxResetsAllowed >= 1 && self.maxResetsAllowed <= 10_000
    }

    private static fun fail(_ code: u32, conn: bool) -> HTTP2FrameCheck spec { effects no_alloc, no_recursion } {
        HTTP2FrameCheck(ok: false, errorCode: code, isConnectionError: conn, payloadStart: 0, payloadLength: 0)
    }

    private static fun pass(start: usize, length: usize) -> HTTP2FrameCheck spec { effects no_alloc, no_recursion } {
        HTTP2FrameCheck(ok: true, errorCode: 0, isConnectionError: false, payloadStart: start, payloadLength: length)
    }

    /// Creates a fresh RFC 9113 connection with spec default settings (`65535` window, `16384` frame size).
    pub init(isServer: bool, maxConcurrentStreams: u32, maxResetsAllowed: u32)
    spec {
        effects no_alloc, no_recursion
        requires maxConcurrentStreams >= 1 && maxConcurrentStreams <= 4096 && maxResetsAllowed >= 1 && maxResetsAllowed <= 10_000
    } {
        HTTP2Connection(
            isServer: isServer, headerTableSize: 4096, enablePush: false, maxConcurrentStreams: maxConcurrentStreams,
            initialWindowSize: 65_535, maxFrameSize: 16_384, maxHeaderListSize: 16_384,
            connSendWindow: 65_535, connRecvWindow: 65_535, lastPeerStreamId: 0, activeStreamCount: 0,
            expectingContinuationStream: 0, continuationCount: 0, resetCount: 0, maxResetsAllowed: maxResetsAllowed,
            goawaySent: false, goawayReceived: false
        )
    }

    private mutating fun applyLowSetting(sid: u16, val: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if sid == HTTP2SettingID.headerTableSize {
            self.headerTableSize = val <= 1_048_576 ? val : 1_048_576
            return HTTP2ErrorCode.noError
        }
        if sid == HTTP2SettingID.enablePush {
            if val > 1 || (!self.isServer && val == 1) {
                return HTTP2ErrorCode.protocolError
            }
            self.enablePush = val == 1
            return HTTP2ErrorCode.noError
        }
        if sid == HTTP2SettingID.maxConcurrentStreams {
            self.maxConcurrentStreams = val
        }
        HTTP2ErrorCode.noError
    }

    private mutating fun applyOneSetting(sid: u16, val: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if sid <= 3 {
            return self.applyLowSetting(sid: sid, val: val)
        }
        if sid == HTTP2SettingID.initialWindowSize {
            if val > HTTP2Codec.maximumWindow {
                return HTTP2ErrorCode.flowControlError
            }
            self.initialWindowSize = val
            return HTTP2ErrorCode.noError
        }
        if sid == HTTP2SettingID.maxFrameSize {
            if val < 16_384 || val > 16_777_215 {
                return HTTP2ErrorCode.protocolError
            }
            self.maxFrameSize = val
            return HTTP2ErrorCode.noError
        }
        if sid == HTTP2SettingID.maxHeaderListSize {
            self.maxHeaderListSize = val
        }
        HTTP2ErrorCode.noError
    }

    /// Applies an incoming peer SETTINGS frame payload (`length % 6 == 0`).
    pub mutating fun applyPeerSettings(_ payload: Span<u8>, at offset: usize, length: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_010 && length <= 65_536 && offset + length <= payload.count
    } {
        if (length % 6) != 0 {
            return HTTP2ErrorCode.frameSizeError
        }
        let entryCount: usize = length / 6
        for i in 0..entryCount {
            let p: usize = offset +% (i * 6)
            let sid: u16 = ((payload[p] as u16) << 8) | (payload[p + 1] as u16)
            let hi: u32 = ((payload[p + 2] as u32) << 24) | ((payload[p + 3] as u32) << 16)
            let lo: u32 = ((payload[p + 4] as u32) << 8) | (payload[p + 5] as u32)
            let err: u32 = self.applyOneSetting(sid: sid, val: hi | lo)
            if err != 0 {
                return err
            }
        }
        HTTP2ErrorCode.noError
    }

    private mutating fun validateControlFrame(_ buffer: Span<u8>, _ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires rawStart <= 1_000_010 && payLen <= 65_536 && rawStart + payLen <= buffer.count
    } {
        if hdr.streamIdentifier != 0 {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        if hdr.frameType == HTTP2FrameType.settings {
            if (hdr.flags & HTTP2Flags.ack) != 0 {
                return payLen == 0 ? HTTP2Connection.pass(start: rawStart, length: 0) : HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
            }
            let err: u32 = self.applyPeerSettings(buffer, at: rawStart, length: payLen)
            return err == 0 ? HTTP2Connection.pass(start: rawStart, length: payLen) : HTTP2Connection.fail(err, conn: true)
        }
        if hdr.frameType == HTTP2FrameType.ping {
            return payLen == 8 ? HTTP2Connection.pass(start: rawStart, length: 8) : HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
        }
        if payLen < 8 {
            return HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
        }
        self.goawayReceived = true
        HTTP2Connection.pass(start: rawStart, length: payLen)
    }

    private mutating fun validateWindowUpdate(_ buffer: Span<u8>, _ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires rawStart <= 1_000_010 && payLen <= 65_536 && rawStart + payLen <= buffer.count
    } {
        if payLen != 4 {
            return HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
        }
        let inc: u32 = HTTP2FrameEncoder.readBe31(buffer, at: rawStart)
        if inc == 0 {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: hdr.streamIdentifier == 0)
        }
        if hdr.streamIdentifier == 0 {
            let winOk: bool = self.connSendWindow >= -2_147_483_648 && self.connSendWindow <= 2_147_483_647
                && HTTP2Codec.canIncreaseWindow(current: self.connSendWindow, increment: inc)
            if !winOk {
                return HTTP2Connection.fail(HTTP2ErrorCode.flowControlError, conn: true)
            }
            self.connSendWindow = self.connSendWindow +% (inc as i64)
        }
        HTTP2Connection.pass(start: rawStart, length: 4)
    }

    private mutating fun validateDataFrame(_ buffer: Span<u8>, _ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires rawStart <= 1_000_010 && payLen <= 65_536 && rawStart + payLen <= buffer.count
    } {
        var dataStart: usize = rawStart
        var dataLen: usize = payLen
        if (hdr.flags & HTTP2Flags.padded) != 0 {
            if payLen < 1 {
                return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
            }
            let padLen = buffer[rawStart] as usize
            if padLen >= payLen {
                return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
            }
            dataStart = rawStart +% 1
            dataLen = (payLen -% 1) -% padLen
        }
        if (payLen as i64) > self.connRecvWindow {
            return HTTP2Connection.fail(HTTP2ErrorCode.flowControlError, conn: true)
        }
        self.connRecvWindow = self.connRecvWindow -% (payLen as i64)
        HTTP2Connection.pass(start: dataStart, length: dataLen)
    }

    private mutating fun validateHeadersFrame(_ buffer: Span<u8>, _ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires rawStart <= 1_000_010 && payLen <= 65_536 && rawStart + payLen <= buffer.count
    } {
        // RFC 9113 §5.1.1: servers only accept odd client-initiated stream IDs on incoming HEADERS;
        // clients receive response HEADERS on their own odd streams (and pushed responses on even streams).
        if self.isServer && (hdr.streamIdentifier & 1) == 0 {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        var fragStart: usize = rawStart
        var fragLen: usize = payLen
        var padLen: usize = 0
        if (hdr.flags & HTTP2Flags.padded) != 0 {
            if fragLen < 1 {
                return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
            }
            padLen = buffer[fragStart] as usize
            fragStart = fragStart +% 1
            fragLen = fragLen -% 1
        }
        if (hdr.flags & HTTP2Flags.priority) != 0 {
            if fragLen < 5 {
                return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
            }
            if HTTP2FrameEncoder.readBe31(buffer, at: fragStart) == hdr.streamIdentifier {
                return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: false)
            }
            fragStart = fragStart +% 5
            fragLen = fragLen -% 5
        }
        if padLen > fragLen {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        if (hdr.flags & HTTP2Flags.endHeaders) == 0 {
            self.expectingContinuationStream = hdr.streamIdentifier
            self.continuationCount = 0
        }
        if hdr.streamIdentifier > self.lastPeerStreamId {
            self.lastPeerStreamId = hdr.streamIdentifier
        }
        HTTP2Connection.pass(start: fragStart, length: fragLen -% padLen)
    }

    private mutating fun validatePushPromise(_ buffer: Span<u8>, _ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires rawStart <= 1_000_010 && payLen <= 65_536 && rawStart + payLen <= buffer.count
    } {
        // RFC 9113 §8.4: clients MUST NOT send PUSH_PROMISE to servers, and servers MUST NOT send it if ENABLE_PUSH == 0.
        if self.isServer || !self.enablePush {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        var fragStart: usize = rawStart
        var fragLen: usize = payLen
        var padLen: usize = 0
        if (hdr.flags & HTTP2Flags.padded) != 0 {
            if fragLen < 1 {
                return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
            }
            padLen = buffer[fragStart] as usize
            fragStart = fragStart +% 1
            fragLen = fragLen -% 1
        }
        if fragLen < 4 || padLen > fragLen -% 4 {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        let promisedId: u32 = HTTP2FrameEncoder.readBe31(buffer, at: fragStart)
        if promisedId == 0 || (promisedId & 1) != 0 {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        if (hdr.flags & HTTP2Flags.endHeaders) == 0 {
            self.expectingContinuationStream = hdr.streamIdentifier
            self.continuationCount = 0
        }
        HTTP2Connection.pass(start: fragStart +% 4, length: (fragLen -% 4) -% padLen)
    }

    private mutating fun validateStreamFrame(_ buffer: Span<u8>, _ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires rawStart <= 1_000_010 && payLen <= 65_536 && rawStart + payLen <= buffer.count
    } {
        if hdr.streamIdentifier == 0 {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        if hdr.frameType == HTTP2FrameType.resetStream {
            if payLen != 4 {
                return HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
            }
            self.resetCount = self.resetCount +% 1
            return self.resetCount > self.maxResetsAllowed
            ? HTTP2Connection.fail(HTTP2ErrorCode.enhanceYourCalm, conn: true)
            : HTTP2Connection.pass(start: rawStart, length: 4)
        }
        if hdr.frameType == HTTP2FrameType.priority {
            if payLen != 5 {
                return HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: false)
            }
            return HTTP2FrameEncoder.readBe31(buffer, at: rawStart) == hdr.streamIdentifier
            ? HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: false)
            : HTTP2Connection.pass(start: rawStart, length: 5)
        }
        if hdr.frameType == HTTP2FrameType.pushPromise {
            return self.validatePushPromise(buffer, hdr, rawStart: rawStart, payLen: payLen)
        }
        if hdr.frameType == HTTP2FrameType.data {
            return self.validateDataFrame(buffer, hdr, rawStart: rawStart, payLen: payLen)
        }
        if hdr.frameType == HTTP2FrameType.headers {
            return self.validateHeadersFrame(buffer, hdr, rawStart: rawStart, payLen: payLen)
        }
        HTTP2Connection.pass(start: rawStart, length: payLen)
    }

    private mutating fun validateContinuation(_ hdr: HTTP2FrameHeader, rawStart: usize, payLen: usize) -> HTTP2FrameCheck
    spec { effects no_alloc, no_recursion } {
        if hdr.frameType != HTTP2FrameType.continuation || hdr.streamIdentifier != self.expectingContinuationStream {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        // CVE-2024-27316 / HIGH-06: cap consecutive CONTINUATION frames per header block to stop flood DoS.
        self.continuationCount = self.continuationCount +% 1
        if self.continuationCount > 16 {
            return HTTP2Connection.fail(HTTP2ErrorCode.enhanceYourCalm, conn: true)
        }
        if (hdr.flags & HTTP2Flags.endHeaders) != 0 {
            self.expectingContinuationStream = 0
            self.continuationCount = 0
        }
        HTTP2Connection.pass(start: rawStart, length: payLen)
    }

    /// Validates an incoming RFC 9113 frame header + payload slice (`buffer[offset .. offset + 9 + hdr.length)`).
    pub mutating fun validateIncomingFrame(_ buffer: Span<u8>, at offset: usize, available: usize) -> HTTP2FrameCheck
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && available <= 65_536 && offset + available <= buffer.count
    } {
        if available < 9 {
            return HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
        }
        let hdr: HTTP2FrameHeader = HTTP2Codec.decodeHeader(buffer, at: offset)
        let payLen = hdr.length as usize
        if hdr.length > self.maxFrameSize || available < 9 +% payLen {
            return HTTP2Connection.fail(HTTP2ErrorCode.frameSizeError, conn: true)
        }
        let rawStart: usize = offset +% 9
        if self.expectingContinuationStream != 0 {
            return self.validateContinuation(hdr, rawStart: rawStart, payLen: payLen)
        }
        if hdr.frameType == HTTP2FrameType.continuation {
            return HTTP2Connection.fail(HTTP2ErrorCode.protocolError, conn: true)
        }
        if hdr.frameType == HTTP2FrameType.settings || hdr.frameType == HTTP2FrameType.ping || hdr.frameType == HTTP2FrameType.goaway {
            return self.validateControlFrame(buffer, hdr, rawStart: rawStart, payLen: payLen)
        }
        if hdr.frameType == HTTP2FrameType.windowUpdate {
            return self.validateWindowUpdate(buffer, hdr, rawStart: rawStart, payLen: payLen)
        }
        self.validateStreamFrame(buffer, hdr, rawStart: rawStart, payLen: payLen)
    }
}

test "HTTP2Connection enforces RFC 9113 framing, CONTINUATION lock & CVE-2023-44487 rapid-reset defense" {
    var conn = HTTP2Connection(isServer: true, maxConcurrentStreams: 100, maxResetsAllowed: 2)
    var frame = Span<u8>(capacity: 64)
    let setLen: usize = HTTP2FrameEncoder.encodeSettings(&frame, at: 0, isAck: false, maxConcurrentStreams: 256, initialWindowSize: 131_072, maxFrameSize: 32_768)
    let setOk: bool = conn.validateIncomingFrame(frame, at: 0, available: setLen).ok && conn.maxFrameSize == 32_768
    HTTP2Codec.encodeHeader(&frame, at: 0, hdr: HTTP2FrameHeader(length: 2, frameType: HTTP2FrameType.headers, flags: 0, streamIdentifier: 1))
    let hOk: bool = conn.validateIncomingFrame(frame, at: 0, available: 11).ok
    var pingData = Span<u8>(capacity: 8)
    let pingLen: usize = HTTP2FrameEncoder.encodePing(&frame, at: 0, isAck: false, opaqueData: pingData, at: 0)
    let interleaveBlocked: bool = !conn.validateIncomingFrame(frame, at: 0, available: pingLen).ok
    HTTP2Codec.encodeHeader(&frame, at: 0, hdr: HTTP2FrameHeader(length: 1, frameType: HTTP2FrameType.continuation, flags: HTTP2Flags.endHeaders, streamIdentifier: 1))
    let cOk: bool = conn.validateIncomingFrame(frame, at: 0, available: 10).ok
    let rstLen: usize = HTTP2FrameEncoder.encodeResetStream(&frame, at: 0, streamId: 1, errorCode: HTTP2ErrorCode.cancel)
    let r1: bool = conn.validateIncomingFrame(frame, at: 0, available: rstLen).ok
    let r2: bool = conn.validateIncomingFrame(frame, at: 0, available: rstLen).ok
    let r3: HTTP2FrameCheck = conn.validateIncomingFrame(frame, at: 0, available: rstLen)
    // CVE-2024-27316 / HIGH-06: verify >16 consecutive CONTINUATION frames trigger ENHANCE_YOUR_CALM.
    var floodConn = HTTP2Connection(isServer: true, maxConcurrentStreams: 100, maxResetsAllowed: 10)
    HTTP2Codec.encodeHeader(&frame, at: 0, hdr: HTTP2FrameHeader(length: 2, frameType: HTTP2FrameType.headers, flags: 0, streamIdentifier: 1))
    let fhOk: bool = floodConn.validateIncomingFrame(frame, at: 0, available: 11).ok
    HTTP2Codec.encodeHeader(&frame, at: 0, hdr: HTTP2FrameHeader(length: 1, frameType: HTTP2FrameType.continuation, flags: 0, streamIdentifier: 1))
    for _c in 0..16 {
        let _okC: bool = floodConn.validateIncomingFrame(frame, at: 0, available: 10).ok
    }
    let floodCheck: HTTP2FrameCheck = floodConn.validateIncomingFrame(frame, at: 0, available: 10)
    expect(setOk)
    expect(hOk)
    expect(interleaveBlocked)
    expect(cOk)
    expect(r1)
    expect(r2)
    expect(!r3.ok)
    expect(r3.errorCode == HTTP2ErrorCode.enhanceYourCalm)
    expect(fhOk && !floodCheck.ok && floodCheck.errorCode == HTTP2ErrorCode.enhanceYourCalm)
}
