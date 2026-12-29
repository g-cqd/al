/// RFC 9113 HTTP/2 IC3-verified stream session, 9-byte frame codec & `FormalSAT` flow control (`proven`).
///
/// ```al
/// var buf = Span<u8>(stack: 16)
/// let hdr = HTTP2FrameHeader(length: 12, frameType: 0, flags: 1, streamIdentifier: 3)
/// HTTP2Codec.encodeHeader(&buf, at: 0, hdr: hdr)
/// let dec: HTTP2FrameHeader = HTTP2Codec.decodeHeader(buf, at: 0)
/// expect(dec.length == 12 && dec.flags == 1 && dec.streamIdentifier == 3)
/// ```
///
/// Replaces external Python/Z3/fcheck state-machine harnesses with compiler-native `session` IC3
/// unbounded verification (`forbid protocol_violation`) + `FormalSAT` window overflow proofs.
proven mod al.std.http.h2.h2

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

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
pub struct HTTP2FrameType: Sendable {
    /// RFC 9113 §6.1 `DATA` frame type (`0x00`).
    pub static let data: u8 = 0
    /// RFC 9113 §6.2 `HEADERS` frame type (`0x01`).
    pub static let headers: u8 = 1
    /// RFC 9113 §6.3 `PRIORITY` frame type (`0x02`).
    pub static let priority: u8 = 2
    /// RFC 9113 §6.4 `RST_STREAM` frame type (`0x03`).
    pub static let resetStream: u8 = 3
    /// RFC 9113 §6.5 `SETTINGS` frame type (`0x04`).
    pub static let settings: u8 = 4
    /// RFC 9113 §6.6 `PUSH_PROMISE` frame type (`0x05`).
    pub static let pushPromise: u8 = 5
    /// RFC 9113 §6.7 `PING` frame type (`0x06`).
    pub static let ping: u8 = 6
    /// RFC 9113 §6.8 `GOAWAY` frame type (`0x07`).
    pub static let goaway: u8 = 7
    /// RFC 9113 §6.9 `WINDOW_UPDATE` frame type (`0x08`).
    pub static let windowUpdate: u8 = 8
    /// RFC 9113 §6.10 `CONTINUATION` frame type (`0x09`).
    pub static let continuation: u8 = 9

    /// Returns the canonical RFC 9113 frame type name (or `"UNKNOWN"`).
    pub static fun name(_ frameType: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch frameType {
            case 0 { b"DATA" } case 1 { b"HEADERS" } case 2 { b"PRIORITY" }
            case 3 { b"RST_STREAM" } case 4 { b"SETTINGS" } case 5 { b"PUSH_PROMISE" }
            case 6 { b"PING" } case 7 { b"GOAWAY" } case 8 { b"WINDOW_UPDATE" }
            case 9 { b"CONTINUATION" } default { b"UNKNOWN" }
        }
    }
}

/// RFC 9113 §4.1 9-byte big-endian HTTP/2 wire frame header (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct HTTP2WireHeader: Sendable {
    /// 24-bit frame payload length in bytes.
    @bits(24) pub let length: u32
    /// 8-bit frame type identifier (see [[HTTP2FrameType]]).
    pub let frameType: u8
    /// 8-bit frame flags bitmask (see [[HTTP2Flags]]).
    pub let flags: u8
    /// 1-bit reserved field (`R`, must be `0` on send and ignored on receive per RFC 9113 §4.1).
    @bits(1) pub let reserved: u8
    /// 31-bit stream identifier (`0` for connection-level frames).
    @bits(31) pub let streamIdentifier: u32
}

#assert(reflect.sizeOf(HTTP2WireHeader) == 9)
#assert(reflect.alignOf(HTTP2WireHeader) == 1)
#assert(reflect.layout(HTTP2WireHeader).bits == 72)
#assert(reflect.layout(HTTP2WireHeader).isPacked)

/// Decoded 9-byte HTTP/2 frame header (RFC 9113 §4.1).
pub struct HTTP2FrameHeader: Equatable, TextOutputStreamable, Sendable {
    /// 24-bit frame payload length in bytes.
    pub let length: u32
    /// 8-bit frame type identifier (see [[HTTP2FrameType]]).
    pub let frameType: u8
    /// 8-bit frame flags bitmask (see [[HTTP2Flags]]).
    pub let flags: u8
    /// 31-bit stream identifier (`0` for connection-level frames).
    pub let streamIdentifier: u32

    /// `TextOutputStreamable`: writes `"H2Frame(<TYPE>, stream=<id>, len=<len>, flags=0x<hex>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let ok1: bool = TextStreamFmt.writeText(to: &stream, b"H2Frame(")
            && TextStreamFmt.writeText(to: &stream, HTTP2FrameType.name(self.frameType))
            && TextStreamFmt.writeText(to: &stream, b", stream=")
            && TextStreamFmt.writeU64(to: &stream, self.streamIdentifier as u64)
        if !ok1 { return false }
        TextStreamFmt.writeText(to: &stream, b", len=")
            && TextStreamFmt.writeU64(to: &stream, self.length as u64)
            && TextStreamFmt.writeText(to: &stream, b", flags=0x")
            && TextStreamFmt.writeHex(to: &stream, self.flags as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats this decoded HTTP/2 frame header into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 56)
        _ = self.write(to: &s)
        s
    }
}

#assert(reflect.sizeOf(HTTP2FrameHeader) == 32)
#assert(reflect.alignOf(HTTP2FrameHeader) == 8)
#assert(reflect.hasField(HTTP2FrameHeader, "streamIdentifier"))
#assert(reflect.isValueType(HTTP2FrameHeader))
#assert(!reflect.isLinear(HTTP2FrameHeader))

/// RFC 9113 9-byte frame header codec & `FormalSAT`-proven flow-control window math (`proven`).
pub struct HTTP2Codec: Sendable {
    /// Maximum legal HTTP/2 flow-control window (`2^31 - 1`, RFC 9113 §6.9.1).
    pub static let maximumWindow: u32 = 2_147_483_647

    /// Encodes a 9-byte RFC 9113 §4.1 frame header into `out[off..off+9)` via [[HTTP2WireHeader]].
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun encodeHeader(out: inout Span<u8>, at offset: usize, hdr: HTTP2FrameHeader)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 9 <= out.count
        requires hdr.length <= 16_777_215 && hdr.streamIdentifier <= 2_147_483_647
    } {
        var slice: Span<u8> = out[offset..(offset +% 9)]
        HTTP2WireHeader(
            length: hdr.length,
            frameType: hdr.frameType,
            flags: hdr.flags,
            reserved: 0,
            streamIdentifier: hdr.streamIdentifier
        ).encode(&slice)
    }

    /// Decodes a 9-byte RFC 9113 §4.1 frame header from `buf[off..off+9)` via [[HTTP2WireHeader]] (ignores reserved R bit).
    pub static fun decodeHeader(_ buffer: Span<u8>, at offset: usize) -> HTTP2FrameHeader
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 9 <= buffer.count
        ensures result.length <= 16_777_215 && result.streamIdentifier <= 2_147_483_647
    } {
        let w: HTTP2WireHeader = HTTP2WireHeader.decode(buffer[offset..(offset +% 9)])
        HTTP2FrameHeader(length: w.length, frameType: w.frameType, flags: w.flags, streamIdentifier: w.streamIdentifier)
    }

    /// RFC 9113 §6.9.1 overflow-proof window increment check (`window + increment <= 2^31 - 1`).
    pub static fun canIncreaseWindow(current: i64, increment: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires current >= -2_147_483_648 && current <= 2_147_483_647
        requires increment >= 1 && increment <= 2_147_483_647
        ensures result == (current + (increment as i64) <= 2_147_483_647)
    } {
        current + (increment as i64) <= 2_147_483_647
    }

    /// RFC 9218 O(1) extensible-priority urgency selector: returns lowest set urgency bucket (`0..7`) from `mask`.
    pub static fun pickHighestUrgency(_ nonEmptyMask: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires nonEmptyMask != 0
        ensures result <= 7
    } {
        for u in 0..8 {
            if ((nonEmptyMask >> (u as u8)) & 1) != 0 {
                return u as u8
            }
        }
        7
    }
}

test "H2Codec frame header round-trips, enforces 2^31-1 flow-control cap & RFC 9218 urgency" {
    var b = Span<u8>(capacity: 16)
    let h = HTTP2FrameHeader(length: 16_384, frameType: HTTP2FrameType.headers, flags: 0x05, streamIdentifier: 13)
    HTTP2Codec.encodeHeader(&b, at: 0, hdr: h)
    b[5] = b[5] | 0x80 // set reserved R bit; decoder MUST ignore it per RFC 9113 §4.1.
    let d: HTTP2FrameHeader = HTTP2Codec.decodeHeader(b, at: 0)

    let headerValid: bool = d.length == 16_384 && d.frameType == HTTP2FrameType.headers && d.flags == 0x05 && d.streamIdentifier == 13
    let flowControlValid: bool = HTTP2Codec.canIncreaseWindow(current: 65_535, increment: 1_000)
        && !HTTP2Codec.canIncreaseWindow(current: 2_147_483_640, increment: 10)
    let priorityValid: bool = HTTP2Codec.pickHighestUrgency(0b0010_1000) == 3
    expect(HTTP2WireHeader.wireSize == 9)
    expect(headerValid)
    expect(flowControlValid)
    expect(priorityValid)
}
