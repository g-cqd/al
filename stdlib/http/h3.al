/// RFC 9114 HTTP/3 frame codec & RFC 9204 QPACK static-table / blocked-stream guard (`proven`, zero heap).
proven mod al.std.http.h3

use al.std.http.quic

/// RFC 9114 §7.2 HTTP/3 frame type constants.
pub struct H3FrameType {
    pub fun data() -> u64 spec { ensures result == 0 } { 0 }
    pub fun headers() -> u64 spec { ensures result == 1 } { 1 }
    pub fun cancel_push() -> u64 spec { ensures result == 3 } { 3 }
    pub fun settings() -> u64 spec { ensures result == 4 } { 4 }
    pub fun push_promise() -> u64 spec { ensures result == 5 } { 5 }
    pub fun goaway() -> u64 spec { ensures result == 7 } { 7 }
    pub fun max_push_id() -> u64 spec { ensures result == 13 } { 13 }

    /// RFC 9114 §7.2.8 GREASE / reserved frame type predicate (`0x1f * N + 0x21`).
    pub fun is_grease(_ ft: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (ft >= 33 && ((ft -% 33) % 31) == 0)
    } {
        ft >= 33 && ((ft -% 33) % 31) == 0
    }
}

/// Decoded HTTP/3 frame header (`frame_type`, `payload_len`, `header_bytes`).
pub struct H3FrameHeader {
    pub let ok: bool
    pub let frame_type: u64
    pub let payload_len: u64
    pub let header_bytes: usize
}

/// RFC 9114 HTTP/3 varint frame codec & RFC 9204 QPACK stream caps (`proven`, `no_alloc`, `no_recursion`).
pub struct H3Codec {
    /// Encodes one HTTP/3 frame header (`varint(type) || varint(len)`) into `out[off..)`.
    pub fun encode_frame_header(mut out: Span<u8>, at off: usize, frame_type: u64, payload_len: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 999_992 && off + 16 <= out.count
        requires frame_type <= 4_611_686_018_427_387_903 && payload_len <= 4_611_686_018_427_387_903
        ensures  result >= 2 && result <= 16
    } {
        let n1: usize = QuicWire.encode_varint(mut out, at: off, frame_type)
        let n2: usize = QuicWire.encode_varint(mut out, at: off + n1, payload_len)
        n1 + n2
    }

    /// Decodes one HTTP/3 frame header from `buf[off..lim)`.
    pub fun decode_frame_header(_ buf: Span<u8>, at off: usize, lim: usize) -> H3FrameHeader
    spec {
        effects no_alloc, no_recursion
        requires off <= lim && lim <= buf.count && lim <= 1_000_000
    } {
        let t: QuicVarintResult = QuicWire.decode_varint(buf, at: off, lim: lim)
        if !t.ok || off +% t.consumed > lim {
            return H3FrameHeader(ok: false, frame_type: 0, payload_len: 0, header_bytes: 0)
        }
        let l: QuicVarintResult = QuicWire.decode_varint(buf, at: off +% t.consumed, lim: lim)
        if !l.ok {
            return H3FrameHeader(ok: false, frame_type: 0, payload_len: 0, header_bytes: 0)
        }
        H3FrameHeader(ok: true, frame_type: t.value, payload_len: l.value, header_bytes: t.consumed +% l.consumed)
    }

    /// RFC 9204 §2.1.2 QPACK blocked-stream admission guard (`blocked + 1 <= max_blocked_streams`).
    pub fun can_block_stream(current_blocked: u32, max_blocked: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (current_blocked < max_blocked)
    } {
        current_blocked < max_blocked
    }
}

test "H3Codec frame header round-trips, detects RFC 9114 GREASE frames & enforces QPACK blocked-stream cap" {
    var b: Span<u8> = StackBuf.alloc(32)
    let w: usize = H3Codec.encode_frame_header(mut b, at: 0, frame_type: H3FrameType.headers(), payload_len: 2048)
    let d: H3FrameHeader = H3Codec.decode_frame_header(b, at: 0, lim: w)

    let ok_hdr: bool = w == 3 && d.ok && d.frame_type == H3FrameType.headers() && d.payload_len == 2048 && d.header_bytes == 3
    let ok_grease: bool = H3FrameType.is_grease(33) && H3FrameType.is_grease(64) && !H3FrameType.is_grease(H3FrameType.data())
    let ok_qpack: bool = H3Codec.can_block_stream(current_blocked: 15, max_blocked: 16)
        && !H3Codec.can_block_stream(current_blocked: 16, max_blocked: 16)
    ok_hdr && ok_grease && ok_qpack
}
