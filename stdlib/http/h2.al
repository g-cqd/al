/// RFC 9113 HTTP/2 IC3-verified stream session, 9-byte frame codec & `FormalSAT` flow control (`proven`).
///
/// Replaces external Python/Z3/fcheck state-machine harnesses with compiler-native `session` IC3
/// unbounded verification (`forbid protocol_violation`) + `FormalSAT` window overflow proofs!
proven mod al.std.http.h2

/// IC3/PDR-verified RFC 9113 §5.1 HTTP/2 stream lifecycle state machine.
session H2StreamSession {
    state idle -> open | reserved_local | reserved_remote
    state reserved_local -> closed
    state reserved_remote -> closed
    state open -> half_closed_local | half_closed_remote | closed
    state half_closed_local -> closed
    state half_closed_remote -> closed
    state closed -> closed
    forbid protocol_violation
}

/// HTTP/2 frame type & flag constants (RFC 9113 §6).
pub struct H2FrameType {
    pub fun data() -> u8 spec { ensures result == 0 } { 0 }
    pub fun headers() -> u8 spec { ensures result == 1 } { 1 }
    pub fun priority() -> u8 spec { ensures result == 2 } { 2 }
    pub fun rst_stream() -> u8 spec { ensures result == 3 } { 3 }
    pub fun settings() -> u8 spec { ensures result == 4 } { 4 }
    pub fun push_promise() -> u8 spec { ensures result == 5 } { 5 }
    pub fun ping() -> u8 spec { ensures result == 6 } { 6 }
    pub fun goaway() -> u8 spec { ensures result == 7 } { 7 }
    pub fun window_update() -> u8 spec { ensures result == 8 } { 8 }
    pub fun continuation() -> u8 spec { ensures result == 9 } { 9 }
}

/// Decoded 9-byte HTTP/2 frame header (RFC 9113 §4.1).
pub struct H2FrameHeader {
    pub let length: u32
    pub let frame_type: u8
    pub let flags: u8
    pub let stream_id: u32
}

/// RFC 9113 9-byte frame header codec & `FormalSAT`-proven flow-control window math (`proven`).
pub struct H2Codec {
    /// Maximum legal HTTP/2 flow-control window (`2^31 - 1`, RFC 9113 §6.9.1).
    pub fun max_window() -> u32 spec { ensures result == 2_147_483_647 } { 2_147_483_647 }

    /// Encodes a 9-byte RFC 9113 §4.1 frame header into `out[off..off+9)`.
    pub fun encode_header(mut out: Span<u8>, at off: usize, hdr: H2FrameHeader)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 9 <= out.count
        requires hdr.length <= 16_777_215 && hdr.stream_id <= 2_147_483_647
    } {
        out[off] = ((hdr.length >> 16) & 0xFF) as u8
        out[off + 1] = ((hdr.length >> 8) & 0xFF) as u8
        out[off + 2] = (hdr.length & 0xFF) as u8
        out[off + 3] = hdr.frame_type
        out[off + 4] = hdr.flags
        let sid: u32 = hdr.stream_id & 0x7FFF_FFFF
        out[off + 5] = ((sid >> 24) & 0xFF) as u8
        out[off + 6] = ((sid >> 16) & 0xFF) as u8
        out[off + 7] = ((sid >> 8) & 0xFF) as u8
        out[off + 8] = (sid & 0xFF) as u8
    }

    /// Decodes a 9-byte RFC 9113 §4.1 frame header from `buf[off..off+9)` (clears reserved R bit per spec).
    pub fun decode_header(_ buf: Span<u8>, at off: usize) -> H2FrameHeader
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 9 <= buf.count
        ensures  result.length <= 16_777_215 && result.stream_id <= 2_147_483_647
    } {
        let len: u32 = ((buf[off] as u32) << 16) | ((buf[off + 1] as u32) << 8) | (buf[off + 2] as u32)
        let sid: u32 = (((buf[off + 5] & 0x7F) as u32) << 24) |
            ((buf[off + 6] as u32) << 16) |
            ((buf[off + 7] as u32) << 8) |
            (buf[off + 8] as u32)
        H2FrameHeader(length: len, frame_type: buf[off + 3], flags: buf[off + 4], stream_id: sid)
    }

    /// RFC 9113 §6.9.1 overflow-proof window increment check (`window + increment <= 2^31 - 1`).
    pub fun can_increase_window(current: i64, increment: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires current >= -2_147_483_648 && current <= 2_147_483_647
        requires increment >= 1 && increment <= 2_147_483_647
        ensures  result == (current + (increment as i64) <= 2_147_483_647)
    } {
        current + (increment as i64) <= 2_147_483_647
    }

    /// RFC 9218 O(1) extensible-priority urgency selector: returns lowest set urgency bucket (`0..7`) from `mask`.
    pub fun pick_highest_urgency(_ non_empty_mask: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires non_empty_mask != 0
        ensures  result <= 7
    } {
        for u in 0..8 {
            if ((non_empty_mask >> (u as u8)) & 1) != 0 { return u as u8 }
        }
        7
    }
}

test "H2Codec frame header round-trips, enforces 2^31-1 flow-control cap & RFC 9218 urgency" {
    var b: Span<u8> = StackBuf.alloc(16)
    let h: H2FrameHeader = H2FrameHeader(length: 16_384, frame_type: H2FrameType.headers(), flags: 0x05, stream_id: 13)
    H2Codec.encode_header(mut b, at: 0, hdr: h)
    b[5] = b[5] | 0x80 // set reserved R bit; decoder MUST ignore it per RFC 9113 §4.1!
    let d: H2FrameHeader = H2Codec.decode_header(b, at: 0)

    let ok_hdr: bool = d.length == 16_384 && d.frame_type == H2FrameType.headers() && d.flags == 0x05 && d.stream_id == 13
    let ok_fc: bool = H2Codec.can_increase_window(current: 65_535, increment: 1_000)
        && !H2Codec.can_increase_window(current: 2_147_483_640, increment: 10)
    let ok_prio: bool = H2Codec.pick_highest_urgency(0b0010_1000) == 3
    ok_hdr && ok_fc && ok_prio
}
