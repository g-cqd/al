/// RFC 9114 HTTP/3 frame codec & RFC 9204 QPACK static-table / blocked-stream guard (`proven`, zero heap).
proven mod al.std.http.h3

use al.std.http.quic

/// RFC 9114 §7.2 HTTP/3 frame type constants.
pub struct HTTP3FrameType {
    pub fun data() -> u64 spec { ensures result == 0 } { 0 }
    pub fun headers() -> u64 spec { ensures result == 1 } { 1 }
    pub fun cancelPush() -> u64 spec { ensures result == 3 } { 3 }
    pub fun settings() -> u64 spec { ensures result == 4 } { 4 }
    pub fun pushPromise() -> u64 spec { ensures result == 5 } { 5 }
    pub fun goaway() -> u64 spec { ensures result == 7 } { 7 }
    pub fun maximumPushIdentifier() -> u64 spec { ensures result == 13 } { 13 }

    /// RFC 9114 §7.2.8 GREASE / reserved frame type predicate (`0x1f * N + 0x21`).
    pub fun isGREASE(_ ft: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (ft >= 33 && ((ft -% 33) % 31) == 0)
    } {
        ft >= 33 && ((ft -% 33) % 31) == 0
    }
}

/// Decoded HTTP/3 frame header (`frame_type`, `payload_len`, `header_bytes`).
pub struct HTTP3FrameHeader {
    pub let ok: bool
    pub let frameType: u64
    pub let payloadLength: u64
    pub let headerBytes: usize
}

/// RFC 9114 HTTP/3 varint frame codec & RFC 9204 QPACK stream caps (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP3Codec {
    /// Encodes one HTTP/3 frame header (`varint(type) || varint(len)`) into `out[off..)`.
    pub fun encodeFrameHeader(mut out: Span<u8>, at offset: usize, frameType: u64, payloadLength: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 999_992 && offset + 16 <= out.count
        requires frameType <= 4_611_686_018_427_387_903 && payloadLength <= 4_611_686_018_427_387_903
        ensures  result >= 2 && result <= 16
    } {
        let n1: usize = QUICWire.encodeVariableInteger(mut out, at: offset, frameType)
        let n2: usize = QUICWire.encodeVariableInteger(mut out, at: offset + n1, payloadLength)
        n1 + n2
    }

    /// Decodes one HTTP/3 frame header from `buf[off..lim)`.
    pub fun decodeFrameHeader(_ buffer: Span<u8>, at offset: usize, limit: usize) -> HTTP3FrameHeader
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
    pub fun canBlockStream(currentBlocked: u32, maximumBlocked: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (currentBlocked < maximumBlocked)
    } {
        currentBlocked < maximumBlocked
    }
}

test "H3Codec frame header round-trips, detects RFC 9114 GREASE frames & enforces QPACK blocked-stream cap" {
    var b = Span<u8>(capacity: 32)
    let w: usize = HTTP3Codec.encodeFrameHeader(mut b, at: 0, frameType: HTTP3FrameType.headers(), payloadLength: 2048)
    let d: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(b, at: 0, limit: w)

    let headerValid: bool = w == 3 && d.ok && d.frameType == HTTP3FrameType.headers() && d.payloadLength == 2048 && d.headerBytes == 3
    let greaseValid: bool = HTTP3FrameType.isGREASE(33) && HTTP3FrameType.isGREASE(64) && !HTTP3FrameType.isGREASE(HTTP3FrameType.data())
    let qpackValid: bool = HTTP3Codec.canBlockStream(currentBlocked: 15, maximumBlocked: 16)
        && !HTTP3Codec.canBlockStream(currentBlocked: 16, maximumBlocked: 16)
    headerValid && greaseValid && qpackValid
}
