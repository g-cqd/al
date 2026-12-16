/// RFC 9113 HTTP/2 IC3-verified stream session, 9-byte frame codec & `FormalSAT` flow control (`proven`).
///
/// Replaces external Python/Z3/fcheck state-machine harnesses with compiler-native `session` IC3
/// unbounded verification (`forbid protocol_violation`) + `FormalSAT` window overflow proofs!
proven mod al.std.http.h2

/// IC3/PDR-verified RFC 9113 §5.1 HTTP/2 stream lifecycle state machine.
session HTTP2StreamSession {
    state idle -> open | reservedLocal | reservedRemote
    state reservedLocal -> closed
    state reservedRemote -> closed
    state open -> halfClosedLocal | halfClosedRemote | closed
    state halfClosedLocal -> closed
    state halfClosedRemote -> closed
    state closed -> closed
    forbid protocolViolation
}

/// HTTP/2 frame type & flag constants (RFC 9113 §6).
pub struct HTTP2FrameType {
    pub fun data() -> u8 spec { ensures result == 0 } { 0 }
    pub fun headers() -> u8 spec { ensures result == 1 } { 1 }
    pub fun priority() -> u8 spec { ensures result == 2 } { 2 }
    pub fun resetStream() -> u8 spec { ensures result == 3 } { 3 }
    pub fun settings() -> u8 spec { ensures result == 4 } { 4 }
    pub fun pushPromise() -> u8 spec { ensures result == 5 } { 5 }
    pub fun ping() -> u8 spec { ensures result == 6 } { 6 }
    pub fun goaway() -> u8 spec { ensures result == 7 } { 7 }
    pub fun windowUpdate() -> u8 spec { ensures result == 8 } { 8 }
    pub fun continuation() -> u8 spec { ensures result == 9 } { 9 }
}

/// Decoded 9-byte HTTP/2 frame header (RFC 9113 §4.1).
pub struct HTTP2FrameHeader {
    pub let length: u32
    pub let frameType: u8
    pub let flags: u8
    pub let streamIdentifier: u32
}

/// RFC 9113 9-byte frame header codec & `FormalSAT`-proven flow-control window math (`proven`).
pub struct HTTP2Codec {
    /// Maximum legal HTTP/2 flow-control window (`2^31 - 1`, RFC 9113 §6.9.1).
    pub fun maximumWindow() -> u32 spec { ensures result == 2_147_483_647 } { 2_147_483_647 }

    /// Encodes a 9-byte RFC 9113 §4.1 frame header into `out[off..off+9)`.
    pub fun encodeHeader(mut out: Span<u8>, at offset: usize, hdr: HTTP2FrameHeader)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 9 <= out.count
        requires hdr.length <= 16_777_215 && hdr.streamIdentifier <= 2_147_483_647
    } {
        out[offset] = ((hdr.length >> 16) & 0xFF) as u8
        out[offset + 1] = ((hdr.length >> 8) & 0xFF) as u8
        out[offset + 2] = (hdr.length & 0xFF) as u8
        out[offset + 3] = hdr.frameType
        out[offset + 4] = hdr.flags
        let sid: u32 = hdr.streamIdentifier & 0x7FFF_FFFF
        out[offset + 5] = ((sid >> 24) & 0xFF) as u8
        out[offset + 6] = ((sid >> 16) & 0xFF) as u8
        out[offset + 7] = ((sid >> 8) & 0xFF) as u8
        out[offset + 8] = (sid & 0xFF) as u8
    }

    /// Decodes a 9-byte RFC 9113 §4.1 frame header from `buf[off..off+9)` (clears reserved R bit per spec).
    pub fun decodeHeader(_ buffer: Span<u8>, at offset: usize) -> HTTP2FrameHeader
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 9 <= buffer.count
        ensures  result.length <= 16_777_215 && result.streamIdentifier <= 2_147_483_647
    } {
        let length: u32 = ((buffer[offset] as u32) << 16) | ((buffer[offset + 1] as u32) << 8) | (buffer[offset + 2] as u32)
        let sid: u32 = (((buffer[offset + 5] & 0x7F) as u32) << 24) |
            ((buffer[offset + 6] as u32) << 16) |
            ((buffer[offset + 7] as u32) << 8) |
            (buffer[offset + 8] as u32)
        HTTP2FrameHeader(length: length, frameType: buffer[offset + 3], flags: buffer[offset + 4], streamIdentifier: sid)
    }

    /// RFC 9113 §6.9.1 overflow-proof window increment check (`window + increment <= 2^31 - 1`).
    pub fun canIncreaseWindow(current: i64, increment: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires current >= -2_147_483_648 && current <= 2_147_483_647
        requires increment >= 1 && increment <= 2_147_483_647
        ensures  result == (current + (increment as i64) <= 2_147_483_647)
    } {
        current + (increment as i64) <= 2_147_483_647
    }

    /// RFC 9218 O(1) extensible-priority urgency selector: returns lowest set urgency bucket (`0..7`) from `mask`.
    pub fun pickHighestUrgency(_ nonEmptyMask: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires nonEmptyMask != 0
        ensures  result <= 7
    } {
        for u in 0..8 {
            if ((nonEmptyMask >> (u as u8)) & 1) != 0 { return u as u8 }
        }
        7
    }
}

test "H2Codec frame header round-trips, enforces 2^31-1 flow-control cap & RFC 9218 urgency" {
    var b = Span<u8>(capacity: 16)
    let h: HTTP2FrameHeader = HTTP2FrameHeader(length: 16_384, frameType: HTTP2FrameType.headers(), flags: 0x05, streamIdentifier: 13)
    HTTP2Codec.encodeHeader(mut b, at: 0, hdr: h)
    b[5] = b[5] | 0x80 // set reserved R bit; decoder MUST ignore it per RFC 9113 §4.1!
    let d: HTTP2FrameHeader = HTTP2Codec.decodeHeader(b, at: 0)

    let headerValid: bool = d.length == 16_384 && d.frameType == HTTP2FrameType.headers() && d.flags == 0x05 && d.streamIdentifier == 13
    let flowControlValid: bool = HTTP2Codec.canIncreaseWindow(current: 65_535, increment: 1_000)
        && !HTTP2Codec.canIncreaseWindow(current: 2_147_483_640, increment: 10)
    let priorityValid: bool = HTTP2Codec.pickHighestUrgency(0b0010_1000) == 3
    headerValid && flowControlValid && priorityValid
}
