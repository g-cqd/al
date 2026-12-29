/// RFC 9000 §19.8 QUIC `STREAM` frame encoder and bounds-checked zero-copy decoder (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var wire = Span<u8>(stack: 32)
/// let payload: Span<u8> = "hi"
/// let n: usize = QUICStreamFrame.encode(&wire, at: 0, streamId: 4, streamOffset: 0, payload, dataLen: payload.count, fin: true)
/// let f: QUICStreamFrameResult = QUICStreamFrame.decode(wire, at: 0, limit: n)
/// expect(f.ok && f.streamId == 4 && f.fin && f.dataLength == 2)
/// ```
proven mod al.std.net.quic.quic_stream

use al.std.net.quic.quic
use al.std.text.string
use al.std.text.text_stream

/// Decoded RFC 9000 §19.8 `STREAM` frame header & zero-copy slice offsets (`TextOutputStreamable`, `Sendable`).
pub struct QUICStreamFrameResult: TextOutputStreamable, Sendable {
    /// `true` when the `STREAM` frame decoded cleanly.
    pub let ok: bool
    /// 62-bit QUIC stream identifier.
    pub let streamId: u64
    /// Byte offset of this chunk within the stream.
    pub let offset: u64
    /// Start offset of stream payload bytes inside the packet buffer.
    pub let dataStart: usize
    /// Byte length of stream payload data.
    pub let dataLength: usize
    /// `true` when the `FIN` bit (`0x01`) marks the end of the stream.
    pub let fin: bool
    /// Total wire bytes consumed by this `STREAM` frame.
    pub let consumed: usize

    /// Fail-closed invalid `QUICStreamFrameResult`.
    pub static var invalid: QUICStreamFrameResult spec {
        effects no_alloc, no_recursion
        ensures !result.ok && result.dataLength == 0 && result.consumed == 0
    } {
        QUICStreamFrameResult(ok: false, streamId: 0, offset: 0, dataStart: 0, dataLength: 0, fin: false, consumed: 0)
    }

    /// Zero-copy borrowed payload bytes within `buf` (empty slice if invalid or out of bounds).
    pub fun payloadSpan(_ buf: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        (self.ok && self.dataStart <= buf.count && self.dataLength <= buf.count -% self.dataStart)
            ? buf[self.dataStart..(self.dataStart +% self.dataLength)]
            : b""
    }

    private static fun appendLit(_ lit: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..lit.count {
            if p >= dst.count { return dst.count +% 1 }
            dst[p] = lit[i]
            p +%= 1
        }
        p
    }

    private static fun appendLabeledU64(_ label: Span<u8>, _ val: u64, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = QUICStreamFrameResult.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        QUICStreamFrameResult.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats `"QUICStream(id=..., off=..., len=..., fin=..., wire=...)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"QUICStream(invalid)") }
        var buf = Span<u8>(stack: 128)
        var p: usize = QUICStreamFrameResult.appendLabeledU64(b"QUICStream(id=", self.streamId, &buf, at: 0)
        p = QUICStreamFrameResult.appendLabeledU64(b", off=", self.offset, &buf, at: p)
        p = QUICStreamFrameResult.appendLabeledU64(b", len=", self.dataLength as u64, &buf, at: p)
        p = QUICStreamFrameResult.appendLit(self.fin ? b", fin=true" : b", fin=false", &buf, at: p)
        p = QUICStreamFrameResult.appendLabeledU64(b", wire=", self.consumed as u64, &buf, at: p)
        p = QUICStreamFrameResult.appendLit(b")", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this decoded QUIC `STREAM` frame summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// RFC 9000 §19.8 `STREAM` frame codec (`0x08..0x0F`, `proven`, `no_alloc`, `no_recursion`).
pub struct QUICStreamFrame: Sendable {
    /// Encodes one RFC 9000 §19.8 `STREAM` frame (`OFF=1, LEN=1, FIN=fin`) into `out[offset..)`.
    /// Returns the number of wire bytes written.
    pub static fun encode(
        out: inout Span<u8>,
        at offset: usize,
        streamId: u64,
        streamOffset: u64,
        _ data: Span<u8>,
        dataLen: usize,
        fin: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 100_000 && streamId <= 4_611_686_018_427_387_903 && streamOffset <= 4_611_686_018_427_387_903
        requires dataLen <= 65_536 && dataLen <= data.count && offset + 25 + dataLen <= out.count
    } {
        out[offset] = fin ? 0x0F : 0x0E
        var p: usize = offset +% 1
        p +%= QUICWire.encodeVariableInteger(&out, at: p, streamId)
        p +%= QUICWire.encodeVariableInteger(&out, at: p, streamOffset)
        p +%= QUICWire.encodeVariableInteger(&out, at: p, dataLen as u64)
        for i in 0..dataLen {
            out[p +% i] = data[i]
        }
        (p +% dataLen) -% offset
    }

    /// Decodes one RFC 9000 §19.8 `STREAM` frame (`0x08..0x0F`) from `buf[offset..limit)`.
    pub static fun decode(_ buf: Span<u8>, at offset: usize, limit: usize) -> QUICStreamFrameResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= limit && limit <= buf.count && limit <= 1_000_000
    } {
        if offset >= limit {
            return QUICStreamFrameResult.invalid
        }
        let fType: u8 = buf[offset]
        if (fType & 0xF8) != 0x08 {
            return QUICStreamFrameResult.invalid
        }
        var p: usize = offset +% 1
        let sid: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: p, limit: limit)
        if !sid.ok || sid.consumed > limit -% p {
            return QUICStreamFrameResult.invalid
        }
        p +%= sid.consumed
        var sOff: u64 = 0
        if (fType & 0x04) != 0 {
            let offR: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: p, limit: limit)
            if !offR.ok || offR.consumed > limit -% p {
                return QUICStreamFrameResult.invalid
            }
            sOff = offR.value
            p +%= offR.consumed
        }
        var dLen: usize = limit -% p
        if (fType & 0x02) != 0 {
            let lenR: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: p, limit: limit)
            if !lenR.ok || lenR.consumed > limit -% p || lenR.value > ((limit -% (p +% lenR.consumed)) as u64) {
                return QUICStreamFrameResult.invalid
            }
            dLen = lenR.value as usize
            p +%= lenR.consumed
        }
        QUICStreamFrameResult(
            ok: true,
            streamId: sid.value,
            offset: sOff,
            dataStart: p,
            dataLength: dLen,
            fin: (fType & 0x01) != 0,
            consumed: (p +% dLen) -% offset
        )
    }
}

suite "std.net.quic.quic_stream — RFC 9000 STREAM Frame Codec" {
    test "round-trips STREAM frames with non-zero offset, FIN flag & empty payload" {
        var buf = Span<u8>(stack: 128)
        let payload: Span<u8> = "quic-chunk"
        let n1: usize = QUICStreamFrame.encode(&buf, at: 0, streamId: 12, streamOffset: 4096, payload, dataLen: payload.count, fin: false)
        let r1: QUICStreamFrameResult = QUICStreamFrame.decode(buf, at: 0, limit: n1)
        expect(r1.ok && r1.streamId == 12 && r1.offset == 4096 && !r1.fin)
        expect(r1.dataLength == 10 && r1.consumed == n1 && buf[r1.dataStart] == 'q' && buf[r1.dataStart +% 9] == 'k')

        let empty: Span<u8> = ""
        let n2: usize = QUICStreamFrame.encode(&buf, at: 0, streamId: 0, streamOffset: 100, empty, dataLen: 0, fin: true)
        let r2: QUICStreamFrameResult = QUICStreamFrame.decode(buf, at: 0, limit: n2)
        expect(r2.ok && r2.streamId == 0 && r2.offset == 100 && r2.fin && r2.dataLength == 0 && r2.consumed == n2)
    }

    test "rejects non-STREAM frame types, truncated varints & declared length exceeding packet bounds" {
        var buf = Span<u8>(stack: 64)
        let payload: Span<u8> = "abcd"
        let n: usize = QUICStreamFrame.encode(&buf, at: 0, streamId: 4, streamOffset: 8, payload, dataLen: 4, fin: true)
        // Truncated payload
        expect(!QUICStreamFrame.decode(buf, at: 0, limit: n -% 1).ok)
        // Truncated header
        expect(!QUICStreamFrame.decode(buf, at: 0, limit: 1).ok)
        expect(!QUICStreamFrame.decode(buf, at: 0, limit: 0).ok)
        // Non-STREAM frame type (0x06 = CRYPTO)
        buf[0] = 0x06
        expect(!QUICStreamFrame.decode(buf, at: 0, limit: n).ok)
    }
}
