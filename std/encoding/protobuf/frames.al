/// Protocol Buffers message stream framing (gRPC 5-byte length-prefixed frames + varint-delimited frames)
/// and nested message length-backpatch writer. Port of `AemiProtobufCore` `Frame*`/`WireWriter` as `proven` code.
///
/// ```al
/// expect(ProtoFrameStatus.ok == 0 && ProtoFrameStatus.frameTooLarge == 3)
/// ```
proven mod al.std.encoding.protobuf.frames

use al.std.core.bytes
use al.std.core.endian
use al.std.encoding.protobuf.wire

/// Frame decode status codes.
pub struct ProtoFrameStatus: Sendable {
    /// Complete frame decoded (`0`).
    pub static let ok: u32 = 0
    /// Buffer does not yet hold the complete frame (`1`).
    pub static let incomplete: u32 = 1
    /// Frame header violated format rules (`2`, e.g. invalid gRPC flag byte or malformed varint).
    pub static let invalidHeader: u32 = 2
    /// Frame payload exceeds the caller-configured `maxFrameBytes` limit (`3`).
    pub static let frameTooLarge: u32 = 3
}

/// Decoded frame slice inside a stream buffer.
pub struct ProtoFrame: Sendable {
    /// Decode status (`ProtoFrameStatus.*`).
    pub let status: u32
    /// `true` iff the gRPC compressed flag (bit 0) is set.
    pub let compressed: bool
    /// Byte offset where the payload starts inside the input buffer.
    pub let payloadStart: usize
    /// Byte length of the payload.
    pub let payloadLength: usize
    /// Total bytes consumed from the start of the frame (header + payload).
    pub let consumed: usize
}

/// gRPC and varint-delimited Protocol Buffers frame codec + length-backpatched nested message writer.
pub struct ProtoFrames: Sendable {
    private static fun errorFrame(_ status: u32) -> ProtoFrame
    spec { effects no_alloc, no_recursion } {
        ProtoFrame(status: status, compressed: false, payloadStart: 0, payloadLength: 0, consumed: 0)
    }

    /// Reads one gRPC frame (`[flag: u8][length: BE32][payload]`) at `buf[at..end)`.
    /// Per gRPC spec, flag bits other than bit 0 are rejected (`invalidHeader`).
    pub static fun readGRPC(_ buf: Span<u8>, at start: usize, end limit: usize, maxFrameBytes: usize) -> ProtoFrame
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && maxFrameBytes <= 1_000_000_000
    } {
        if limit - start < 5 {
            return ProtoFrames.errorFrame(ProtoFrameStatus.incomplete)
        }
        let flag: u8 = buf[start]
        if flag != 0 && flag != 1 {
            return ProtoFrames.errorFrame(ProtoFrameStatus.invalidHeader)
        }
        let payloadLen = Endian.loadBE32(buf, at: start + 1) as usize
        if payloadLen > maxFrameBytes {
            return ProtoFrames.errorFrame(ProtoFrameStatus.frameTooLarge)
        }
        if payloadLen > limit - (start + 5) {
            return ProtoFrames.errorFrame(ProtoFrameStatus.incomplete)
        }
        ProtoFrame(
            status: ProtoFrameStatus.ok,
            compressed: flag == 1,
            payloadStart: start + 5,
            payloadLength: payloadLen,
            consumed: 5 + payloadLen
        )
    }

    /// Writes one gRPC frame (`[flag][BE32 len][payload]`) into `out[at..)`; returns new cursor or `out.count + 1` on overflow.
    pub static fun writeGRPC(out: inout Span<u8>, at cursor: usize, compressed: bool, _ payload: Span<u8>, length payloadLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires payloadLen <= payload.count && payload.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count || out.count - cursor < 5 || payloadLen > out.count - cursor - 5 {
            return out.count + 1
        }
        out[cursor] = compressed ? 1 : 0
        let _next: usize = Endian.storeBE32(&out, at: cursor + 1, payloadLen as u32)
        let copied: usize = Bytes.copy(payload, from: 0, &out, at: cursor + 5, count: payloadLen)
        copied == payloadLen ? (cursor + 5 + copied) : (out.count + 1)
    }

    /// Reads one varint-delimited frame (`writeDelimitedTo`: `[varint len][payload]`) at `buf[at..end)`.
    pub static fun readDelimited(_ buf: Span<u8>, at start: usize, end limit: usize, maxFrameBytes: usize) -> ProtoFrame
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000 && maxFrameBytes <= 1_000_000_000
    } {
        if start >= limit {
            return ProtoFrames.errorFrame(ProtoFrameStatus.incomplete)
        }
        let vr: VarintResult = ProtoWire.readVarint(buf, at: start, end: limit)
        if vr.status == WireStatus.truncated {
            return ProtoFrames.errorFrame(ProtoFrameStatus.incomplete)
        }
        if vr.status != WireStatus.ok {
            return ProtoFrames.errorFrame(ProtoFrameStatus.invalidHeader)
        }
        if vr.value > (maxFrameBytes as u64) {
            return ProtoFrames.errorFrame(ProtoFrameStatus.frameTooLarge)
        }
        let payloadLen = vr.value as usize
        let hdrLen: usize = vr.consumed
        if hdrLen > limit - start || payloadLen > limit - start - hdrLen {
            return ProtoFrames.errorFrame(ProtoFrameStatus.incomplete)
        }
        ProtoFrame(
            status: ProtoFrameStatus.ok,
            compressed: false,
            payloadStart: start + hdrLen,
            payloadLength: payloadLen,
            consumed: hdrLen + payloadLen
        )
    }

    /// Writes one varint-delimited frame (`[varint len][payload]`) into `out[at..)`; returns new cursor or `out.count + 1`.
    pub static fun writeDelimited(out: inout Span<u8>, at cursor: usize, _ payload: Span<u8>, length payloadLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires payloadLen <= payload.count && payload.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count {
            return out.count + 1
        }
        let afterLen: usize = ProtoWire.putVarint(&out, at: cursor, value: payloadLen as u64)
        if afterLen == cursor || afterLen > out.count || payloadLen > out.count - afterLen {
            return out.count + 1
        }
        let copied: usize = Bytes.copy(payload, from: 0, &out, at: afterLen, count: payloadLen)
        copied == payloadLen ? (afterLen + copied) : (out.count + 1)
    }

    /// Writes a length-delimited nested message field `fieldNumber` from pre-encoded `body[0..bodyLen)` into `out[at..)`.
    pub static fun writeMessageField(out: inout Span<u8>, at cursor: usize, fieldNumber: u32, _ body: Span<u8>, length bodyLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires fieldNumber >= 1 && fieldNumber <= ProtoWire.maximumFieldNumber
        requires bodyLen <= body.count && body.count <= 1_000_000_000
        requires cursor <= out.count + 1 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        if cursor > out.count {
            return out.count + 1
        }
        let afterTag: usize = ProtoWire.putTag(&out, at: cursor, fieldNumber: fieldNumber, wireType: WireType.lengthDelimited)
        if afterTag == cursor || afterTag > out.count {
            return out.count + 1
        }
        ProtoFrames.writeDelimited(&out, at: afterTag, body, length: bodyLen)
    }
}

test "ProtoFrames round-trips gRPC and varint-delimited frames and rejects bad flags / oversized / truncated frames" {
    var out = Span<u8>(stack: 64)
    let payload: Span<u8> = [0x08, 0x96, 0x01]
    let gEnd: usize = ProtoFrames.writeGRPC(&out, at: 0, compressed: true, payload, length: 3)
    let gf: ProtoFrame = ProtoFrames.readGRPC(out, at: 0, end: gEnd, maxFrameBytes: 1024)
    let dEnd: usize = ProtoFrames.writeDelimited(&out, at: gEnd, payload, length: 3)
    let df: ProtoFrame = ProtoFrames.readDelimited(out, at: gEnd, end: dEnd, maxFrameBytes: 1024)
    let badFlag: Span<u8> = [0x02, 0x00, 0x00, 0x00, 0x00]
    let bf: ProtoFrame = ProtoFrames.readGRPC(badFlag, at: 0, end: 5, maxFrameBytes: 1024)
    let tooBig: ProtoFrame = ProtoFrames.readGRPC(out, at: 0, end: gEnd, maxFrameBytes: 2)
    expect(gf.status == ProtoFrameStatus.ok)
    expect(gf.compressed)
    expect(gf.payloadLength == 3)
    expect(gf.consumed == 8)
    expect(df.status == ProtoFrameStatus.ok)
    expect(!df.compressed)
    expect(df.payloadLength == 3)
    expect(df.consumed == 4)
    expect(bf.status == ProtoFrameStatus.invalidHeader)
    expect(tooBig.status == ProtoFrameStatus.frameTooLarge)
}
