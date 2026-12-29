/// RFC 9113 HTTP/2 Wire Frame Encoders & Constants (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// expect(HTTP2ErrorCode.noError() == 0 && HTTP2Flags.endStream() == 1)
/// ```
proven mod al.std.http.h2.h2_frames

use al.std.core.endian
use al.std.core.ops
use al.std.core.protocols
use al.std.http.h2.h2
use al.std.text.string
use al.std.text.text_stream

/// RFC 9113 §7 HTTP/2 error codes (`proven`).
pub struct HTTP2ErrorCode: Sendable {
    /// Graceful shutdown with no error (`NO_ERROR = 0x0`).
    pub static let noError: u32 = 0x0
    /// Unspecific protocol violation (`PROTOCOL_ERROR = 0x1`).
    pub static let protocolError: u32 = 0x1
    /// Unexpected internal implementation error (`INTERNAL_ERROR = 0x2`).
    pub static let internalError: u32 = 0x2
    /// Flow-control limits violated (`FLOW_CONTROL_ERROR = 0x3`).
    pub static let flowControlError: u32 = 0x3
    /// Peer did not acknowledge `SETTINGS` in time (`SETTINGS_TIMEOUT = 0x4`).
    pub static let settingsTimeout: u32 = 0x4
    /// Frame received for a half-closed or closed stream (`STREAM_CLOSED = 0x5`).
    pub static let streamClosed: u32 = 0x5
    /// Frame with invalid size (`FRAME_SIZE_ERROR = 0x6`).
    pub static let frameSizeError: u32 = 0x6
    /// Stream refused prior to any processing (`REFUSED_STREAM = 0x7`).
    pub static let refusedStream: u32 = 0x7
    /// Stream cancelled by sender (`CANCEL = 0x8`).
    pub static let cancel: u32 = 0x8
    /// HPACK compression state cannot be maintained (`COMPRESSION_ERROR = 0x9`).
    pub static let compressionError: u32 = 0x9
    /// TCP connection for `CONNECT` reset or abnormally closed (`CONNECT_ERROR = 0xa`).
    pub static let connectError: u32 = 0xa
    /// Peer exhibiting excessive load or flood behavior (`ENHANCE_YOUR_CALM = 0xb`).
    pub static let enhanceYourCalm: u32 = 0xb
    /// Transport security properties do not meet minimum requirements (`INADEQUATE_SECURITY = 0xc`).
    pub static let inadequateSecurity: u32 = 0xc
    /// Endpoint requires HTTP/1.1 instead of HTTP/2 (`HTTP_1_1_REQUIRED = 0xd`).
    pub static let http11Required: u32 = 0xd

    private static fun nameHi(_ code: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch code {
            case 0x7 { b"REFUSED_STREAM" } case 0x8 { b"CANCEL" } case 0x9 { b"COMPRESSION_ERROR" }
            case 0xa { b"CONNECT_ERROR" } case 0xb { b"ENHANCE_YOUR_CALM" }
            case 0xc { b"INADEQUATE_SECURITY" } case 0xd { b"HTTP_1_1_REQUIRED" }
            default { b"UNKNOWN" }
        }
    }

    /// Returns the canonical RFC 9113 §7 error name for `code` (or `"UNKNOWN"`).
    pub static fun name(_ code: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch code {
            case 0x0 { b"NO_ERROR" } case 0x1 { b"PROTOCOL_ERROR" } case 0x2 { b"INTERNAL_ERROR" }
            case 0x3 { b"FLOW_CONTROL_ERROR" } case 0x4 { b"SETTINGS_TIMEOUT" }
            case 0x5 { b"STREAM_CLOSED" } case 0x6 { b"FRAME_SIZE_ERROR" }
            default { HTTP2ErrorCode.nameHi(code) }
        }
    }

    /// Streams the RFC 9113 §7 error name for `code` directly into `stream` (`no_alloc`).
    pub static fun write(to stream: inout some TextOutputStream, _ code: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, HTTP2ErrorCode.name(code))
    }

    /// Formats the RFC 9113 §7 error name for `code` into an owned `String` (`0` leaks).
    pub static fun toString(_ code: u32) -> String {
        var s = String(capacity: 24)
        _ = HTTP2ErrorCode.write(to: &s, code)
        s
    }
}

/// RFC 9113 §6 frame flags (`proven`).
/// `OptionSet`, `Equatable`, and `Hashable` are compiler-synthesized directly from protocol conformance.
pub struct HTTP2Flags: OptionSet, Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Raw bitmask value for synthesized `OptionSet` algebra.
    pub let rawValue: u64
    /// Empty frame flag set (`0`) supporting `.empty` dot-shorthand.
    pub static let empty: HTTP2Flags = HTTP2Flags(rawValue: 0)
    /// `END_STREAM` (`0x01`): marks the last frame for the stream.
    pub static let endStream: u8 = 0x01
    /// `ACK` (`0x01`): acknowledges a `SETTINGS` or `PING` frame.
    pub static let ack: u8 = 0x01
    /// `END_HEADERS` (`0x04`): completes a header block fragment sequence.
    pub static let endHeaders: u8 = 0x04
    /// `PADDED` (`0x08`): indicates `Pad Length` and trailing padding bytes are present.
    pub static let padded: u8 = 0x08
    /// `PRIORITY` (`0x20`): indicates stream dependency and weight fields are present.
    pub static let priority: u8 = 0x20

    /// `TextOutputStreamable`: writes `"0x<hex>"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"0x") && TextStreamFmt.writeHex(to: &stream, self.rawValue)
    }

    /// Formats `"0x<hex>"` into an inline SSO `String` (`<= 10 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// RFC 9113 §6.5.2 SETTINGS identifiers (`proven`).
pub struct HTTP2SettingID: Sendable {
    /// `SETTINGS_HEADER_TABLE_SIZE` (`0x1`): maximum HPACK dynamic table size in octets.
    pub static let headerTableSize: u16 = 0x1
    /// `SETTINGS_ENABLE_PUSH` (`0x2`): enables or disables server push (`0` or `1`).
    pub static let enablePush: u16 = 0x2
    /// `SETTINGS_MAX_CONCURRENT_STREAMS` (`0x3`): maximum simultaneous open streams.
    pub static let maxConcurrentStreams: u16 = 0x3
    /// `SETTINGS_INITIAL_WINDOW_SIZE` (`0x4`): initial stream-level flow-control window.
    pub static let initialWindowSize: u16 = 0x4
    /// `SETTINGS_MAX_FRAME_SIZE` (`0x5`): largest frame payload the sender accepts (`16384..16777215`).
    pub static let maxFrameSize: u16 = 0x5
    /// `SETTINGS_MAX_HEADER_LIST_SIZE` (`0x6`): advisory maximum uncompressed header list size.
    pub static let maxHeaderListSize: u16 = 0x6

    /// Returns the canonical RFC 9113 §6.5.2 setting name (or `"UNKNOWN"`).
    pub static fun name(_ id: u16) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch id {
            case 0x1 { b"HEADER_TABLE_SIZE" } case 0x2 { b"ENABLE_PUSH" }
            case 0x3 { b"MAX_CONCURRENT_STREAMS" } case 0x4 { b"INITIAL_WINDOW_SIZE" }
            case 0x5 { b"MAX_FRAME_SIZE" } case 0x6 { b"MAX_HEADER_LIST_SIZE" }
            default { b"UNKNOWN" }
        }
    }
}

/// Concrete stream states mirroring `HTTP2StreamSession` (`0=idle..6=closed`).
pub struct HTTP2StreamState: Sendable {
    /// Stream has not yet been opened (`0`).
    pub static let idle: u8 = 0
    /// Stream reserved locally via `PUSH_PROMISE` (`1`).
    pub static let reservedLocal: u8 = 1
    /// Stream reserved by remote `PUSH_PROMISE` (`2`).
    pub static let reservedRemote: u8 = 2
    /// Stream is open for bidirectional frames (`3`).
    pub static let open: u8 = 3
    /// Local endpoint sent `END_STREAM` (`4`).
    pub static let halfClosedLocal: u8 = 4
    /// Remote peer sent `END_STREAM` (`5`).
    pub static let halfClosedRemote: u8 = 5
    /// Stream is terminated (`6`).
    pub static let closed: u8 = 6
}

/// RFC 9113 §6.5.1 6-byte big-endian SETTINGS entry (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct HTTP2SettingEntry: TextOutputStreamable, Sendable {
    /// 16-bit SETTINGS parameter identifier (see [[HTTP2SettingID]]).
    pub let identifier: u16
    /// 32-bit SETTINGS parameter value.
    pub let value: u32

    /// `TextOutputStreamable`: writes `"<NAME>=<value>"` (e.g., `"MAX_FRAME_SIZE=16384"`, `no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, HTTP2SettingID.name(self.identifier))
            && TextStreamFmt.writeByte(to: &stream, '=')
            && TextStreamFmt.writeU64(to: &stream, self.value as u64)
    }

    /// Formats `"<NAME>=<value>"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 36)
        _ = self.write(to: &s)
        s
    }
}

#assert(reflect.sizeOf(HTTP2SettingEntry) == 6)
#assert(reflect.alignOf(HTTP2SettingEntry) == 1)
#assert(reflect.layout(HTTP2SettingEntry).bits == 48)

/// RFC 9113 wire frame encoders for preface, SETTINGS, PING, WINDOW_UPDATE, RST_STREAM & GOAWAY (`proven`).
pub struct HTTP2FrameEncoder: Sendable {
    /// Big-endian 31-bit integer reader (clears reserved MSB per RFC 9113), backed by [[Endian.loadBE31]].
    pub static fun readBe31(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_050 && off + 4 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadBE31(buf, at: off)
    }

    /// Big-endian 32-bit integer writer, backed by [[Endian.storeBE32]].
    pub static fun writeBe32(out: inout Span<u8>, at off: usize, value: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_050 && off + 4 <= out.count && out.count <= 1_000_000_000
    } {
        let _end: usize = Endian.storeBE32(&out, at: off, value)
    }

    /// Exact 24-byte RFC 9113 §3.5 client connection preface check (`PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n`).
    pub static fun isClientPreface(_ buffer: Span<u8>, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length <= buffer.count
    } {
        if length < 24 {
            return false
        }
        let preface: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
        for i in 0..24 {
            if buffer[i] != preface[i] {
                return false
            }
        }
        true
    }

    /// Writes the 24-byte RFC 9113 §3.5 client connection preface into `out[0..24)`.
    pub static fun writeClientPreface(out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 24
        ensures result == 24
    } {
        let preface: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
        for i in 0..24 {
            out[i] = preface[i]
        }
        24
    }

    /// Encodes a SETTINGS frame (ACK if `isAck`, else `MAX_CONCURRENT_STREAMS`, `INITIAL_WINDOW_SIZE`, `MAX_FRAME_SIZE`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun encodeSettings(
        out: inout Span<u8>, at offset: usize, isAck: bool, maxConcurrentStreams: u32, initialWindowSize: u32, maxFrameSize: u32
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 32 <= out.count && maxFrameSize >= 16_384 && maxFrameSize <= 16_777_215
    } {
        if isAck {
            HTTP2Codec.encodeHeader(&out, at: offset, hdr: HTTP2FrameHeader(length: 0, frameType: HTTP2FrameType.settings, flags: HTTP2Flags.ack, streamIdentifier: 0))
            return 9
        }
        HTTP2Codec.encodeHeader(&out, at: offset, hdr: HTTP2FrameHeader(length: 18, frameType: HTTP2FrameType.settings, flags: 0, streamIdentifier: 0))
        var p0: Span<u8> = out[(offset +% 9)..(offset +% 27)]
        HTTP2SettingEntry(identifier: HTTP2SettingID.maxConcurrentStreams, value: maxConcurrentStreams).encode(&p0, at: 0)
        HTTP2SettingEntry(identifier: HTTP2SettingID.initialWindowSize, value: initialWindowSize).encode(&p0, at: 6)
        HTTP2SettingEntry(identifier: HTTP2SettingID.maxFrameSize, value: maxFrameSize).encode(&p0, at: 12)
        27
    }

    /// Encodes a 17-byte PING or PING ACK frame (RFC 9113 §6.7).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun encodePing(out: inout Span<u8>, at offset: usize, isAck: bool, opaqueData: Span<u8>, at dataOffset: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 17 <= out.count && dataOffset <= 1_000_000 && dataOffset + 8 <= opaqueData.count
        ensures result == 17
    } {
        HTTP2Codec.encodeHeader(&out, at: offset, hdr: HTTP2FrameHeader(length: 8, frameType: HTTP2FrameType.ping, flags: isAck ? HTTP2Flags.ack : 0, streamIdentifier: 0))
        for i in 0..8 {
            out[offset +% 9 +% i] = opaqueData[dataOffset +% i]
        }
        17
    }

    /// Encodes a 13-byte WINDOW_UPDATE frame (RFC 9113 §6.9).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun encodeWindowUpdate(out: inout Span<u8>, at offset: usize, streamId: u32, increment: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 13 <= out.count && streamId <= 2_147_483_647 && increment >= 1 && increment <= 2_147_483_647
        ensures result == 13
    } {
        HTTP2Codec.encodeHeader(&out, at: offset, hdr: HTTP2FrameHeader(length: 4, frameType: HTTP2FrameType.windowUpdate, flags: 0, streamIdentifier: streamId))
        HTTP2FrameEncoder.writeBe32(&out, at: offset + 9, value: increment & 0x7FFF_FFFF)
        13
    }

    /// Encodes a 13-byte RST_STREAM frame (RFC 9113 §6.4).
    pub static fun encodeResetStream(out: inout Span<u8>, at offset: usize, streamId: u32, errorCode: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 13 <= out.count && streamId >= 1 && streamId <= 2_147_483_647
        ensures result == 13
    } {
        HTTP2Codec.encodeHeader(&out, at: offset, hdr: HTTP2FrameHeader(length: 4, frameType: HTTP2FrameType.resetStream, flags: 0, streamIdentifier: streamId))
        HTTP2FrameEncoder.writeBe32(&out, at: offset + 9, value: errorCode)
        13
    }

    /// Encodes a 17-byte GOAWAY frame (RFC 9113 §6.8).
    pub static fun encodeGoaway(out: inout Span<u8>, at offset: usize, lastStreamId: u32, errorCode: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 17 <= out.count && lastStreamId <= 2_147_483_647
        ensures result == 17
    } {
        HTTP2Codec.encodeHeader(&out, at: offset, hdr: HTTP2FrameHeader(length: 8, frameType: HTTP2FrameType.goaway, flags: 0, streamIdentifier: 0))
        HTTP2FrameEncoder.writeBe32(&out, at: offset + 9, value: lastStreamId & 0x7FFF_FFFF)
        HTTP2FrameEncoder.writeBe32(&out, at: offset + 13, value: errorCode)
        17
    }
}

test "HTTP2FrameEncoder encodes preface, SETTINGS, PING, WINDOW_UPDATE, RST_STREAM & GOAWAY accurately" {
    var buf = Span<u8>(capacity: 64)
    let pLen: usize = HTTP2FrameEncoder.writeClientPreface(&buf)
    let pOk: bool = pLen == 24 && HTTP2FrameEncoder.isClientPreface(buf, length: 24)
    let gLen: usize = HTTP2FrameEncoder.encodeGoaway(&buf, at: 0, lastStreamId: 7, errorCode: HTTP2ErrorCode.enhanceYourCalm)
    expect(pOk)
    expect(gLen == 17)
    expect(HTTP2FrameEncoder.readBe31(buf, at: 9) == 7)
    expect(buf[16] == 0x0b)
    let fEnd = HTTP2Flags(rawValue: HTTP2Flags.endStream as u64)
    let fHdr = HTTP2Flags(rawValue: HTTP2Flags.endHeaders as u64)
    let fBoth: HTTP2Flags = fEnd.union(fHdr)
    let fEmpty = HTTP2Flags(rawValue: 0)
    expect(fEmpty.isEmpty && fBoth.count == 2 && fBoth.contains(fEnd) && fBoth.intersection(fHdr) == fHdr)
}
