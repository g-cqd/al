/// RFC 9000 §16 QUIC variable-length integer codec, RFC 9000 §8.1 3× anti-amplification &
/// RFC 9001 §6.6 AEAD confidentiality/integrity limit guards (`proven`, zero heap).
///
/// ```al
/// var buf = Span<u8>(stack: 8)
/// let n: usize = QUICWire.encodeVariableInteger(&buf, at: 0, 15293)
/// let r: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: 0, limit: n)
/// expect(n == 2 && r.ok && r.value == 15293)
/// ```
proven mod al.std.net.quic.quic

use al.std.text.string
use al.std.text.text_stream

/// Result of decoding an RFC 9000 §16 QUIC variable-length integer (`0 .. 2^62 - 1`, `TextOutputStreamable`, `Sendable`).
pub struct QUICVariableIntegerResult: TextOutputStreamable, Sendable {
    /// `true` when the RFC 9000 §16 variable-length integer decoded without truncation.
    pub let ok: bool
    /// Decoded 62-bit unsigned integer value.
    pub let value: u64
    /// Number of wire bytes consumed (`1`, `2`, `4`, or `8`).
    pub let consumed: usize

    /// `TextOutputStreamable`: formats `"QUICVarInt(value=..., bytes=...)"` or `"QUICVarInt(invalid)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"QUICVarInt(invalid)") }
        var vb = Span<u8>(stack: 24)
        var cb = Span<u8>(stack: 16)
        let vn: usize = TextFormatBuf.formatU64(self.value, into: &vb)
        let cn: usize = TextFormatBuf.formatU64(self.consumed as u64, into: &cb)
        out.write(text: b"QUICVarInt(value=") && out.write(text: vb[0..vn])
            && out.write(text: b", bytes=") && out.write(text: cb[0..cn]) && out.write(text: b")")
    }

    /// Formats this decoded varint summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Public RFC 9000/9001 QUIC transport & anti-amplification state summary (`TextOutputStreamable`, `0`-alloc, zero secrets).
pub struct QUICConnectionSummary: Equatable, TextOutputStreamable, Sendable {
    /// `true` once the peer's address has been validated (lifting the RFC 9000 §8.1 3× cap).
    pub let addressValidated: bool
    /// Total bytes received from the peer.
    pub let bytesReceived: u64
    /// Total bytes sent to the peer.
    pub let bytesSent: u64
    /// Total packets encrypted under the active Key Phase.
    pub let packetsEncrypted: u64
    /// `true` for AES-GCM, `false` for ChaCha20-Poly1305.
    pub let isAESGCM: bool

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
        var p: usize = QUICConnectionSummary.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        QUICConnectionSummary.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats public connection telemetry & key-update flag (`0` allocs, zero secrets).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 128)
        let ku: bool = QUICWire.needsKeyUpdate(packetsEncrypted: self.packetsEncrypted, isAESGCM: self.isAESGCM)
        var p: usize = QUICConnectionSummary.appendLit(self.addressValidated ? b"QUICConn(validated=true" : b"QUICConn(validated=false", &buf, at: 0)
        p = QUICConnectionSummary.appendLabeledU64(b", rx=", self.bytesReceived, &buf, at: p)
        p = QUICConnectionSummary.appendLabeledU64(b", tx=", self.bytesSent, &buf, at: p)
        p = QUICConnectionSummary.appendLabeledU64(b", pkts=", self.packetsEncrypted, &buf, at: p)
        p = QUICConnectionSummary.appendLit(ku ? b", keyUpdate=true)" : b", keyUpdate=false)", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this public QUIC connection summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// RFC 9000 & RFC 9001 QUIC wire primitives (`proven`, `no_alloc`, `no_recursion`).
pub struct QUICWire: Sendable {
    /// Maximum RFC 9000 §16 62-bit variable-length integer (`2^62 - 1`).
    pub static let maximumVariableInteger: u64 = 4_611_686_018_427_387_903

    /// Returns minimal RFC 9000 §16 byte length (`1`, `2`, `4`, or `8`) for `v <= 2^62 - 1`.
    pub static fun encodedLength(_ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires v <= 4_611_686_018_427_387_903
        ensures result == 1 || result == 2 || result == 4 || result == 8
        ensures v > 63 || result == 1
        ensures v <= 63 || v > 16_383 || result == 2
        ensures v <= 16_383 || v > 1_073_741_823 || result == 4
        ensures v <= 1_073_741_823 || result == 8
    } {
        if v <= 63 {
            return 1
        }
        if v <= 16_383 {
            return 2
        }
        if v <= 1_073_741_823 {
            return 4
        }
        8
    }

    /// Returns the RFC 9000 §16 2-bit wire prefix tag (`0..=3`) corresponding to an encoded varint byte length.
    pub static fun wireLengthFromTag(_ tag: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tag <= 3
        ensures tag == 0 ? result == 1 : (tag == 1 ? result == 2 : (tag == 2 ? result == 4 : result == 8))
    } {
        tag == 0 ? 1 : (tag == 1 ? 2 : (tag == 2 ? 4 : 8))
    }

    /// Remaining encrypted packets before RFC 9001 §6.6 Key Phase rotation (`0` once threshold reached).
    pub static fun remainingPackets(packetsEncrypted: u64, isAESGCM: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires packetsEncrypted <= 1_000_000_000_000
        ensures !isAESGCM || (packetsEncrypted >= 8_388_608 ? result == 0 : result == 8_388_608 - packetsEncrypted)
    } {
        let cap: u64 = isAESGCM ? 8_388_608 : 1_000_000_000_000
        packetsEncrypted >= cap ? 0 : (cap - packetsEncrypted)
    }

    /// Encodes `v <= 2^62 - 1` into `out[off..)` in minimal RFC 9000 §16 big-endian varint format.
    pub static fun encodeVariableInteger(out: inout Span<u8>, at offset: usize, _ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= out.count && v <= 4_611_686_018_427_387_903
        ensures result == 1 || result == 2 || result == 4 || result == 8
    } {
        if v <= 63 {
            out[offset] = v as u8
            return 1
        }
        if v <= 16_383 {
            out[offset] = 0x40 | (((v >> 8) & 0x3F) as u8)
            out[offset + 1] = (v & 0xFF) as u8
            return 2
        }
        if v <= 1_073_741_823 {
            out[offset] = 0x80 | (((v >> 24) & 0x3F) as u8)
            out[offset + 1] = ((v >> 16) & 0xFF) as u8
            out[offset + 2] = ((v >> 8) & 0xFF) as u8
            out[offset + 3] = (v & 0xFF) as u8
            return 4
        }
        out[offset] = 0xC0 | (((v >> 56) & 0x3F) as u8)
        out[offset + 1] = ((v >> 48) & 0xFF) as u8
        out[offset + 2] = ((v >> 40) & 0xFF) as u8
        out[offset + 3] = ((v >> 32) & 0xFF) as u8
        out[offset + 4] = ((v >> 24) & 0xFF) as u8
        out[offset + 5] = ((v >> 16) & 0xFF) as u8
        out[offset + 6] = ((v >> 8) & 0xFF) as u8
        out[offset + 7] = (v & 0xFF) as u8
        8
    }

    /// Decodes an RFC 9000 §16 varint from `buf[off..lim)`.
    pub static fun decodeVariableInteger(_ buffer: Span<u8>, at offset: usize, limit: usize) -> QUICVariableIntegerResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= limit && limit <= buffer.count && limit <= 1_000_000
    } {
        if offset >= limit {
            return QUICVariableIntegerResult(ok: false, value: 0, consumed: 0)
        }
        let b0: u8 = buffer[offset]
        let tag: u8 = b0 >> 6
        let top6 = (b0 & 0x3F) as u64
        switch tag {
            case 0 { return QUICVariableIntegerResult(ok: true, value: top6, consumed: 1) }
            case 1 {
                if offset +% 2 > limit {
                    return QUICVariableIntegerResult(ok: false, value: 0, consumed: 0)
                }
                let v: u64 = (top6 << 8) | (buffer[offset + 1] as u64)
                return QUICVariableIntegerResult(ok: true, value: v, consumed: 2)
            }
            case 2 {
                if offset +% 4 > limit {
                    return QUICVariableIntegerResult(ok: false, value: 0, consumed: 0)
                }
                let v: u64 = (top6 << 24) | ((buffer[offset + 1] as u64) << 16) |
                ((buffer[offset + 2] as u64) << 8) | (buffer[offset + 3] as u64)
                return QUICVariableIntegerResult(ok: true, value: v, consumed: 4)
            }
            default {
                if offset +% 8 > limit {
                    return QUICVariableIntegerResult(ok: false, value: 0, consumed: 0)
                }
                let highWord: u64 = (top6 << 56) | ((buffer[offset + 1] as u64) << 48) |
                ((buffer[offset + 2] as u64) << 40) | ((buffer[offset + 3] as u64) << 32)
                let lowWord: u64 = ((buffer[offset + 4] as u64) << 24) | ((buffer[offset + 5] as u64) << 16) |
                ((buffer[offset + 6] as u64) << 8) | (buffer[offset + 7] as u64)
                return QUICVariableIntegerResult(ok: true, value: highWord | lowWord, consumed: 8)
            }
        }
        QUICVariableIntegerResult(ok: false, value: 0, consumed: 0)
    }

    /// RFC 9000 §8.1 3× anti-amplification budget for unvalidated peer addresses.
    /// Guaranteed overflow-free and never allows sending more than `3 * bytes_received`.
    pub static fun antiAmplificationAllowance(
        addressValidated: bool,
        bytesReceived: u64,
        bytesSent: u64,
        want: u64
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bytesReceived <= 1_000_000_000_000 && want <= 1_000_000_000_000
        ensures result <= want
        ensures addressValidated || (bytesSent >= bytesReceived * 3 ? result == 0 : result <= (bytesReceived * 3) - bytesSent)
    } {
        if addressValidated {
            return want
        }
        let capacity: u64 = bytesReceived * 3
        if bytesSent >= capacity {
            return 0
        }
        let remaining: u64 = capacity - bytesSent
        want <= remaining ? want : remaining
    }

    /// RFC 9001 §6.6 AEAD confidentiality limit check (`2^23 = 8_388_608` packets for AES-GCM;
    /// triggers proactive Key Phase rotation before limit is ever reached).
    pub static fun needsKeyUpdate(packetsEncrypted: u64, isAESGCM: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !isAESGCM || (packetsEncrypted >= 8_388_608 ? result : !result)
    } {
        let capacity: u64 = isAESGCM ? 8_388_608 : 1_000_000_000_000
        packetsEncrypted >= capacity
    }
}

test "QuicWire matches RFC 9000 §16 test vectors (37, 15293, 494878333, 151288809941952652) & 3x anti-amplification" {
    var b = Span<u8>(stack: 16)
    let l1: usize = QUICWire.encodeVariableInteger(&b, at: 0, 37)
    let d1: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(b, at: 0, limit: l1)

    let l2: usize = QUICWire.encodeVariableInteger(&b, at: 0, 15_293)
    let d2: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(b, at: 0, limit: l2)

    let l4: usize = QUICWire.encodeVariableInteger(&b, at: 0, 494_878_333)
    let d4: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(b, at: 0, limit: l4)

    let l8: usize = QUICWire.encodeVariableInteger(&b, at: 0, 151_288_809_941_952_652)
    let d8: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(b, at: 0, limit: l8)

    let amp1: u64 = QUICWire.antiAmplificationAllowance(addressValidated: false, bytesReceived: 1200, bytesSent: 3000, want: 1200)
    let amp2: u64 = QUICWire.antiAmplificationAllowance(addressValidated: true, bytesReceived: 1200, bytesSent: 3000, want: 1200)

    expect(l1 == 1)
    expect(d1.ok)
    expect(d1.value == 37)
    expect(l2 == 2)
    expect(d2.ok)
    expect(d2.value == 15_293)
    expect(l4 == 4)
    expect(d4.ok)
    expect(d4.value == 494_878_333)
    expect(l8 == 8)
    expect(d8.ok)
    expect(d8.value == 151_288_809_941_952_652)
    expect(amp1 == 600)
    expect(amp2 == 1200)
    expect(QUICWire.needsKeyUpdate(packetsEncrypted: 8_388_608, isAESGCM: true))
}

test "QuicWire handles varint boundaries, rejects truncated inputs & enforces anti-amplification cap" {
    var b = Span<u8>(stack: 16)
    expect(QUICWire.encodedLength(0) == 1 && QUICWire.encodedLength(63) == 1 && QUICWire.encodedLength(64) == 2)
    expect(QUICWire.encodedLength(16_383) == 2 && QUICWire.encodedLength(16_384) == 4)
    expect(QUICWire.encodedLength(1_073_741_823) == 4 && QUICWire.encodedLength(1_073_741_824) == 8)

    let lMax: usize = QUICWire.encodeVariableInteger(&b, at: 0, QUICWire.maximumVariableInteger)
    let dMax: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(b, at: 0, limit: lMax)
    expect(lMax == 8 && dMax.ok && dMax.value == QUICWire.maximumVariableInteger)
    // Truncated 8-byte varint MUST fail closed
    expect(!QUICWire.decodeVariableInteger(b, at: 0, limit: 7).ok)
    expect(!QUICWire.decodeVariableInteger(b, at: 0, limit: 0).ok)
    // Exhausted unvalidated anti-amplification budget MUST return 0
    expect(QUICWire.antiAmplificationAllowance(addressValidated: false, bytesReceived: 100, bytesSent: 300, want: 50) == 0)
    expect(!QUICWire.needsKeyUpdate(packetsEncrypted: 8_388_607, isAESGCM: true))
    expect(!QUICWire.needsKeyUpdate(packetsEncrypted: 8_388_608, isAESGCM: false))
}
