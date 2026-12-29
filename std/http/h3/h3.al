/// RFC 9114 HTTP/3 frame codec & RFC 9204 QPACK static-table / blocked-stream guard (`proven`, zero heap).
///
/// ```al
/// expect(HTTP3FrameType.data == 0 && HTTP3FrameType.headers == 1 && HTTP3FrameType.isGREASE(33))
/// ```
proven mod al.std.http.h3.h3

use al.std.core.ops
use al.std.net.quic.quic
use al.std.text.string
use al.std.text.text_stream

/// RFC 9114 §7.2 HTTP/3 frame type constants.
pub struct HTTP3FrameType: Sendable {
    /// RFC 9114 §7.2.1 `DATA` frame (`0x00`).
    pub static let data: u64 = 0
    /// RFC 9114 §7.2.2 `HEADERS` frame (`0x01`).
    pub static let headers: u64 = 1
    /// RFC 9114 §7.2.3 `CANCEL_PUSH` frame (`0x03`).
    pub static let cancelPush: u64 = 3
    /// RFC 9114 §7.2.4 `SETTINGS` frame (`0x04`).
    pub static let settings: u64 = 4
    /// RFC 9114 §7.2.5 `PUSH_PROMISE` frame (`0x05`).
    pub static let pushPromise: u64 = 5
    /// RFC 9114 §7.2.6 `GOAWAY` frame (`0x07`).
    pub static let goaway: u64 = 7
    /// RFC 9114 §7.2.7 `MAX_PUSH_ID` frame (`0x0d`).
    pub static let maximumPushIdentifier: u64 = 13

    /// RFC 9114 §7.2.4.1 / RFC 9204 §5 HTTP/3 `SETTINGS` parameter identifiers.
    pub static let settingQpackMaxTableCapacity: u64 = 1
    /// RFC 9114 §7.2.4.1 `SETTINGS_MAX_FIELD_SECTION_SIZE` (`0x06`).
    pub static let settingMaxFieldSectionSize: u64 = 6
    /// RFC 9204 §5 `SETTINGS_QPACK_BLOCKED_STREAMS` (`0x07`).
    pub static let settingQpackBlockedStreams: u64 = 7

    /// RFC 9114 §7.2.8 GREASE / reserved frame type predicate (`0x1f * N + 0x21`).
    pub static fun isGREASE(_ ft: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (ft >= 33 && ((ft -% 33) % 31) == 0)
    } {
        ft >= 33 && ((ft -% 33) % 31) == 0
    }

    /// Returns the canonical RFC 9114 §7.2 frame type name (`"DATA"`..`"MAX_PUSH_ID"`, `"GREASE"`, or `"UNKNOWN"`).
    pub static fun name(_ ft: u64) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch ft {
            case 0 { b"DATA" } case 1 { b"HEADERS" } case 3 { b"CANCEL_PUSH" }
            case 4 { b"SETTINGS" } case 5 { b"PUSH_PROMISE" } case 7 { b"GOAWAY" }
            case 13 { b"MAX_PUSH_ID" }
            default { HTTP3FrameType.isGREASE(ft) ? b"GREASE" : b"UNKNOWN" }
        }
    }
}

/// Decoded HTTP/3 frame header (`frame_type`, `payload_len`, `header_bytes`).
pub struct HTTP3FrameHeader: Equatable, TextOutputStreamable, Sendable {
    /// `true` when both `Type` and `Length` varints decoded cleanly.
    pub let ok: bool
    /// Decoded 62-bit HTTP/3 frame type identifier (see [[HTTP3FrameType]]).
    pub let frameType: u64
    /// Decoded 62-bit HTTP/3 frame payload byte length.
    pub let payloadLength: u64
    /// Total wire bytes consumed by the frame header (`2..16`).
    pub let headerBytes: usize

    /// `TextOutputStreamable`: writes `"H3Frame(<TYPE>, len=<payloadLength>, hdrBytes=<headerBytes>)"` or `"H3Frame(INVALID)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return TextStreamFmt.writeText(to: &stream, b"H3Frame(INVALID)") }
        TextStreamFmt.writeText(to: &stream, b"H3Frame(")
            && TextStreamFmt.writeText(to: &stream, HTTP3FrameType.name(self.frameType))
            && TextStreamFmt.writeText(to: &stream, b", len=")
            && TextStreamFmt.writeU64(to: &stream, self.payloadLength)
            && TextStreamFmt.writeText(to: &stream, b", hdrBytes=")
            && TextStreamFmt.writeU64(to: &stream, self.headerBytes as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats this decoded HTTP/3 frame header into an owned `String` (inline SSO for `"H3Frame(INVALID)"`, `0` leaks).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// RFC 9114 HTTP/3 varint frame codec & RFC 9204 QPACK stream caps (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP3Codec: Sendable {
    /// Encodes one HTTP/3 frame header (`varint(type) || varint(len)`) into `out[off..)`.
    pub static fun encodeFrameHeader(out: inout Span<u8>, at offset: usize, frameType: u64, payloadLength: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 999_992 && offset + 16 <= out.count
        requires frameType <= 4_611_686_018_427_387_903 && payloadLength <= 4_611_686_018_427_387_903
        ensures result >= 2 && result <= 16
    } {
        let n1: usize = QUICWire.encodeVariableInteger(&out, at: offset, frameType)
        let n2: usize = QUICWire.encodeVariableInteger(&out, at: offset + n1, payloadLength)
        n1 + n2
    }

    /// Decodes one HTTP/3 frame header from `buf[off..lim)`.
    pub static fun decodeFrameHeader(_ buffer: Span<u8>, at offset: usize, limit: usize) -> HTTP3FrameHeader
    spec {
        effects no_alloc, no_recursion
        requires offset <= limit && limit <= buffer.count && limit <= 1_000_000
    } {
        let t: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buffer, at: offset, limit: limit)
        if !t.ok || offset +% t.consumed > limit {
            return HTTP3FrameHeader(ok: false, frameType: 0, payloadLength: 0, headerBytes: 0)
        }
        let l: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buffer, at: offset +% t.consumed, limit: limit)
        if !l.ok {
            return HTTP3FrameHeader(ok: false, frameType: 0, payloadLength: 0, headerBytes: 0)
        }
        HTTP3FrameHeader(ok: true, frameType: t.value, payloadLength: l.value, headerBytes: t.consumed +% l.consumed)
    }

    /// RFC 9204 §2.1.2 QPACK blocked-stream admission guard (`blocked + 1 <= max_blocked_streams`).
    pub static fun canBlockStream(currentBlocked: u32, maximumBlocked: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (currentBlocked < maximumBlocked)
    } {
        currentBlocked < maximumBlocked
    }
}

test "H3Codec frame header round-trips, detects RFC 9114 GREASE frames & enforces QPACK blocked-stream cap" {
    var b = Span<u8>(stack: 32)
    let w: usize = HTTP3Codec.encodeFrameHeader(&b, at: 0, frameType: HTTP3FrameType.headers, payloadLength: 2048)
    let d: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(b, at: 0, limit: w)

    let headerValid: bool = w == 3 && d.ok && d.frameType == HTTP3FrameType.headers && d.payloadLength == 2048 && d.headerBytes == 3
    let greaseValid: bool = HTTP3FrameType.isGREASE(33) && HTTP3FrameType.isGREASE(64) && !HTTP3FrameType.isGREASE(HTTP3FrameType.data)
    let qpackValid: bool = HTTP3Codec.canBlockStream(currentBlocked: 15, maximumBlocked: 16)
        && !HTTP3Codec.canBlockStream(currentBlocked: 16, maximumBlocked: 16)
    expect(headerValid)
    expect(greaseValid)
    expect(qpackValid)
}
