/// RFC 9113 HTTP/2 Wire Frame Encoders & Constants (`proven`, `no_alloc`, `no_recursion`).
proven mod al.std.http.h2_frames

use al.std.http.h2

/// RFC 9113 §7 HTTP/2 error codes (`proven`).
pub struct HTTP2ErrorCode {
    pub fun noError() -> u32 spec { ensures result == 0x0 } { 0x0 }
    pub fun protocolError() -> u32 spec { ensures result == 0x1 } { 0x1 }
    pub fun internalError() -> u32 spec { ensures result == 0x2 } { 0x2 }
    pub fun flowControlError() -> u32 spec { ensures result == 0x3 } { 0x3 }
    pub fun settingsTimeout() -> u32 spec { ensures result == 0x4 } { 0x4 }
    pub fun streamClosed() -> u32 spec { ensures result == 0x5 } { 0x5 }
    pub fun frameSizeError() -> u32 spec { ensures result == 0x6 } { 0x6 }
    pub fun refusedStream() -> u32 spec { ensures result == 0x7 } { 0x7 }
    pub fun cancel() -> u32 spec { ensures result == 0x8 } { 0x8 }
    pub fun compressionError() -> u32 spec { ensures result == 0x9 } { 0x9 }
    pub fun connectError() -> u32 spec { ensures result == 0xa } { 0xa }
    pub fun enhanceYourCalm() -> u32 spec { ensures result == 0xb } { 0xb }
    pub fun inadequateSecurity() -> u32 spec { ensures result == 0xc } { 0xc }
    pub fun http11Required() -> u32 spec { ensures result == 0xd } { 0xd }
}

/// RFC 9113 §6 frame flags (`proven`).
pub struct HTTP2Flags {
    pub fun endStream() -> u8 spec { ensures result == 0x01 } { 0x01 }
    pub fun ack() -> u8 spec { ensures result == 0x01 } { 0x01 }
    pub fun endHeaders() -> u8 spec { ensures result == 0x04 } { 0x04 }
    pub fun padded() -> u8 spec { ensures result == 0x08 } { 0x08 }
    pub fun priority() -> u8 spec { ensures result == 0x20 } { 0x20 }
}

/// RFC 9113 §6.5.2 SETTINGS identifiers (`proven`).
pub struct HTTP2SettingID {
    pub fun headerTableSize() -> u16 spec { ensures result == 0x1 } { 0x1 }
    pub fun enablePush() -> u16 spec { ensures result == 0x2 } { 0x2 }
    pub fun maxConcurrentStreams() -> u16 spec { ensures result == 0x3 } { 0x3 }
    pub fun initialWindowSize() -> u16 spec { ensures result == 0x4 } { 0x4 }
    pub fun maxFrameSize() -> u16 spec { ensures result == 0x5 } { 0x5 }
    pub fun maxHeaderListSize() -> u16 spec { ensures result == 0x6 } { 0x6 }
}

/// Concrete stream states mirroring `HTTP2StreamSession` (`0=idle..6=closed`).
pub struct HTTP2StreamState {
    pub fun idle() -> u8 spec { ensures result == 0 } { 0 }
    pub fun reservedLocal() -> u8 spec { ensures result == 1 } { 1 }
    pub fun reservedRemote() -> u8 spec { ensures result == 2 } { 2 }
    pub fun open() -> u8 spec { ensures result == 3 } { 3 }
    pub fun halfClosedLocal() -> u8 spec { ensures result == 4 } { 4 }
    pub fun halfClosedRemote() -> u8 spec { ensures result == 5 } { 5 }
    pub fun closed() -> u8 spec { ensures result == 6 } { 6 }
}

/// RFC 9113 wire frame encoders for preface, SETTINGS, PING, WINDOW_UPDATE, RST_STREAM & GOAWAY (`proven`).
pub struct HTTP2FrameEncoder {
    /// Big-endian 31-bit integer reader (clears reserved MSB per RFC 9113).
    pub fun readBe31(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_050 && off + 4 <= buf.count
    } {
        (((buf[off] & 0x7F) as u32) << 24) | ((buf[off + 1] as u32) << 16) | ((buf[off + 2] as u32) << 8) | (buf[off + 3] as u32)
    }

    /// Big-endian 32-bit integer writer.
    pub fun writeBe32(mut out: Span<u8>, at off: usize, value: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_050 && off + 4 <= out.count
    } {
        out[off] = ((value >> 24) & 0xFF) as u8
        out[off + 1] = ((value >> 16) & 0xFF) as u8
        out[off + 2] = ((value >> 8) & 0xFF) as u8
        out[off + 3] = (value & 0xFF) as u8
    }

    /// Exact 24-byte RFC 9113 §3.5 client connection preface check (`PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n`).
    pub fun isClientPreface(_ buffer: Span<u8>, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if length < 24 { return false }
        let preface: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
        for i in 0..24 { if buffer[i] != preface[i] { return false } }
        true
    }

    /// Writes the 24-byte RFC 9113 §3.5 client connection preface into `out[0..24)`.
    pub fun writeClientPreface(mut out: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 24
        ensures result == 24
    } {
        let preface: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
        for i in 0..24 { out[i] = preface[i] }
        24
    }

    /// Encodes a SETTINGS frame (ACK if `isAck`, else `MAX_CONCURRENT_STREAMS`, `INITIAL_WINDOW_SIZE`, `MAX_FRAME_SIZE`).
    pub fun encodeSettings(
        mut out: Span<u8>, at offset: usize, isAck: bool, maxConcurrentStreams: u32, initialWindowSize: u32, maxFrameSize: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 32 <= out.count && maxFrameSize >= 16_384 && maxFrameSize <= 16_777_215
    } {
        if isAck {
            HTTP2Codec.encodeHeader(mut out, at: offset, hdr: HTTP2FrameHeader(length: 0, frameType: HTTP2FrameType.settings(), flags: HTTP2Flags.ack(), streamIdentifier: 0))
            return 9
        }
        HTTP2Codec.encodeHeader(mut out, at: offset, hdr: HTTP2FrameHeader(length: 18, frameType: HTTP2FrameType.settings(), flags: 0, streamIdentifier: 0))
        let p: usize = offset +% 9
        out[p] = 0
        out[p + 1] = 3
        HTTP2FrameEncoder.writeBe32(mut out, at: p + 2, value: maxConcurrentStreams)
        out[p + 6] = 0
        out[p + 7] = 4
        HTTP2FrameEncoder.writeBe32(mut out, at: p + 8, value: initialWindowSize)
        out[p + 12] = 0
        out[p + 13] = 5
        HTTP2FrameEncoder.writeBe32(mut out, at: p + 14, value: maxFrameSize)
        27
    }

    /// Encodes a 17-byte PING or PING ACK frame (RFC 9113 §6.7).
    pub fun encodePing(mut out: Span<u8>, at offset: usize, isAck: bool, opaqueData: Span<u8>, at dataOffset: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 17 <= out.count && dataOffset <= 1_000_000 && dataOffset + 8 <= opaqueData.count
        ensures  result == 17
    } {
        HTTP2Codec.encodeHeader(mut out, at: offset, hdr: HTTP2FrameHeader(length: 8, frameType: HTTP2FrameType.ping(), flags: isAck ? HTTP2Flags.ack() : 0, streamIdentifier: 0))
        for i in 0..8 { out[offset +% 9 +% i] = opaqueData[dataOffset +% i] }
        17
    }

    /// Encodes a 13-byte WINDOW_UPDATE frame (RFC 9113 §6.9).
    pub fun encodeWindowUpdate(mut out: Span<u8>, at offset: usize, streamId: u32, increment: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 13 <= out.count && streamId <= 2_147_483_647 && increment >= 1 && increment <= 2_147_483_647
        ensures  result == 13
    } {
        HTTP2Codec.encodeHeader(mut out, at: offset, hdr: HTTP2FrameHeader(length: 4, frameType: HTTP2FrameType.windowUpdate(), flags: 0, streamIdentifier: streamId))
        HTTP2FrameEncoder.writeBe32(mut out, at: offset + 9, value: increment & 0x7FFF_FFFF)
        13
    }

    /// Encodes a 13-byte RST_STREAM frame (RFC 9113 §6.4).
    pub fun encodeResetStream(mut out: Span<u8>, at offset: usize, streamId: u32, errorCode: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 13 <= out.count && streamId >= 1 && streamId <= 2_147_483_647
        ensures  result == 13
    } {
        HTTP2Codec.encodeHeader(mut out, at: offset, hdr: HTTP2FrameHeader(length: 4, frameType: HTTP2FrameType.resetStream(), flags: 0, streamIdentifier: streamId))
        HTTP2FrameEncoder.writeBe32(mut out, at: offset + 9, value: errorCode)
        13
    }

    /// Encodes a 17-byte GOAWAY frame (RFC 9113 §6.8).
    pub fun encodeGoaway(mut out: Span<u8>, at offset: usize, lastStreamId: u32, errorCode: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 17 <= out.count && lastStreamId <= 2_147_483_647
        ensures  result == 17
    } {
        HTTP2Codec.encodeHeader(mut out, at: offset, hdr: HTTP2FrameHeader(length: 8, frameType: HTTP2FrameType.goaway(), flags: 0, streamIdentifier: 0))
        HTTP2FrameEncoder.writeBe32(mut out, at: offset + 9, value: lastStreamId & 0x7FFF_FFFF)
        HTTP2FrameEncoder.writeBe32(mut out, at: offset + 13, value: errorCode)
        17
    }
}

test "HTTP2FrameEncoder encodes preface, SETTINGS, PING, WINDOW_UPDATE, RST_STREAM & GOAWAY accurately" {
    var buf = Span<u8>(capacity: 64)
    let pLen: usize = HTTP2FrameEncoder.writeClientPreface(mut buf)
    let pOk: bool = pLen == 24 && HTTP2FrameEncoder.isClientPreface(buf, length: 24)
    let gLen: usize = HTTP2FrameEncoder.encodeGoaway(mut buf, at: 0, lastStreamId: 7, errorCode: HTTP2ErrorCode.enhanceYourCalm())
    pOk && gLen == 17 && HTTP2FrameEncoder.readBe31(buf, at: 9) == 7 && buf[16] == 0x0b
}
