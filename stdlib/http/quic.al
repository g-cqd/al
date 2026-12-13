/// RFC 9000 §16 QUIC variable-length integer codec, RFC 9000 §8.1 3× anti-amplification &
/// RFC 9001 §6.6 AEAD confidentiality/integrity limit guards (`proven`, zero heap).
proven mod al.std.http.quic

/// Result of decoding an RFC 9000 §16 QUIC variable-length integer (`0 .. 2^62 - 1`).
pub struct QuicVarintResult {
    pub let ok: bool
    pub let value: u64
    pub let consumed: usize
}

/// RFC 9000 & RFC 9001 QUIC wire primitives (`proven`, `no_alloc`, `no_recursion`).
pub struct QuicWire {
    pub fun max_varint() -> u64 spec { ensures result == 4_611_686_018_427_387_903 } { 4_611_686_018_427_387_903 }

    /// Returns minimal RFC 9000 §16 byte length (`1`, `2`, `4`, or `8`) for `v <= 2^62 - 1`.
    pub fun encodedLength(_ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires v <= 4_611_686_018_427_387_903
        ensures  result == 1 || result == 2 || result == 4 || result == 8
    } {
        if v <= 63 { return 1 }
        if v <= 16_383 { return 2 }
        if v <= 1_073_741_823 { return 4 }
        8
    }

    /// Encodes `v <= 2^62 - 1` into `out[off..)` in minimal RFC 9000 §16 big-endian varint format.
    pub fun encode_varint(mut out: Span<u8>, at off: usize, _ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= out.count && v <= 4_611_686_018_427_387_903
        ensures  result == 1 || result == 2 || result == 4 || result == 8
    } {
        if v <= 63 {
            out[off] = v as u8
            return 1
        }
        if v <= 16_383 {
            out[off] = 0x40 | (((v >> 8) & 0x3F) as u8)
            out[off + 1] = (v & 0xFF) as u8
            return 2
        }
        if v <= 1_073_741_823 {
            out[off] = 0x80 | (((v >> 24) & 0x3F) as u8)
            out[off + 1] = ((v >> 16) & 0xFF) as u8
            out[off + 2] = ((v >> 8) & 0xFF) as u8
            out[off + 3] = (v & 0xFF) as u8
            return 4
        }
        out[off] = 0xC0 | (((v >> 56) & 0x3F) as u8)
        out[off + 1] = ((v >> 48) & 0xFF) as u8
        out[off + 2] = ((v >> 40) & 0xFF) as u8
        out[off + 3] = ((v >> 32) & 0xFF) as u8
        out[off + 4] = ((v >> 24) & 0xFF) as u8
        out[off + 5] = ((v >> 16) & 0xFF) as u8
        out[off + 6] = ((v >> 8) & 0xFF) as u8
        out[off + 7] = (v & 0xFF) as u8
        8
    }

    /// Decodes an RFC 9000 §16 varint from `buf[off..lim)`.
    pub fun decode_varint(_ buf: Span<u8>, at off: usize, lim: usize) -> QuicVarintResult
    spec {
        effects no_alloc, no_recursion
        requires off <= lim && lim <= buf.count && lim <= 1_000_000
    } {
        if off >= lim { return QuicVarintResult(ok: false, value: 0, consumed: 0) }
        let b0: u8 = buf[off]
        let tag: u8 = b0 >> 6
        let top6: u64 = (b0 & 0x3F) as u64
        switch tag {
            case 0 { return QuicVarintResult(ok: true, value: top6, consumed: 1) }
            case 1 {
                if off +% 2 > lim { return QuicVarintResult(ok: false, value: 0, consumed: 0) }
                let v: u64 = (top6 << 8) | (buf[off + 1] as u64)
                return QuicVarintResult(ok: true, value: v, consumed: 2)
            }
            case 2 {
                if off +% 4 > lim { return QuicVarintResult(ok: false, value: 0, consumed: 0) }
                let v: u64 = (top6 << 24) | ((buf[off + 1] as u64) << 16) |
                    ((buf[off + 2] as u64) << 8) | (buf[off + 3] as u64)
                return QuicVarintResult(ok: true, value: v, consumed: 4)
            }
            default {
                if off +% 8 > lim { return QuicVarintResult(ok: false, value: 0, consumed: 0) }
                let hi: u64 = (top6 << 56) | ((buf[off + 1] as u64) << 48) |
                    ((buf[off + 2] as u64) << 40) | ((buf[off + 3] as u64) << 32)
                let lo: u64 = ((buf[off + 4] as u64) << 24) | ((buf[off + 5] as u64) << 16) |
                    ((buf[off + 6] as u64) << 8) | (buf[off + 7] as u64)
                return QuicVarintResult(ok: true, value: hi | lo, consumed: 8)
            }
        }
        QuicVarintResult(ok: false, value: 0, consumed: 0)
    }

    /// RFC 9000 §8.1 3× anti-amplification budget for unvalidated peer addresses.
    /// Guaranteed overflow-free and never allows sending more than `3 * bytes_received`.
    pub fun anti_amplification_allowance(
        address_validated: bool,
        bytes_received: u64,
        bytes_sent: u64,
        want: u64
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bytes_received <= 1_000_000_000_000 && want <= 1_000_000_000_000
        ensures  result <= want
        ensures  address_validated || (bytes_sent >= bytes_received * 3 ? result == 0 : result <= (bytes_received * 3) - bytes_sent)
    } {
        if address_validated { return want }
        let cap: u64 = bytes_received * 3
        if bytes_sent >= cap { return 0 }
        let rem: u64 = cap - bytes_sent
        want <= rem ? want : rem
    }

    /// RFC 9001 §6.6 AEAD confidentiality limit check (`2^23 = 8_388_608` packets for AES-GCM;
    /// triggers proactive Key Phase rotation before limit is ever reached).
    pub fun needs_key_update(packets_encrypted: u64, is_aes_gcm: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !is_aes_gcm || (packets_encrypted >= 8_388_608 ? result : !result)
    } {
        let cap: u64 = is_aes_gcm ? 8_388_608 : 1_000_000_000_000
        packets_encrypted >= cap
    }
}

test "QuicWire matches RFC 9000 §16 test vectors (37, 15293, 494878333, 151288809941952652) & 3x anti-amplification" {
    var b: Span<u8> = StackBuf.alloc(16)
    let l1: usize = QuicWire.encode_varint(mut b, at: 0, 37)
    let d1: QuicVarintResult = QuicWire.decode_varint(b, at: 0, lim: l1)

    let l2: usize = QuicWire.encode_varint(mut b, at: 0, 15_293)
    let d2: QuicVarintResult = QuicWire.decode_varint(b, at: 0, lim: l2)

    let l4: usize = QuicWire.encode_varint(mut b, at: 0, 494_878_333)
    let d4: QuicVarintResult = QuicWire.decode_varint(b, at: 0, lim: l4)

    let l8: usize = QuicWire.encode_varint(mut b, at: 0, 151_288_809_941_952_652)
    let d8: QuicVarintResult = QuicWire.decode_varint(b, at: 0, lim: l8)

    let amp1: u64 = QuicWire.anti_amplification_allowance(address_validated: false, bytes_received: 1200, bytes_sent: 3000, want: 1200)
    let amp2: u64 = QuicWire.anti_amplification_allowance(address_validated: true, bytes_received: 1200, bytes_sent: 3000, want: 1200)

    l1 == 1 && d1.ok && d1.value == 37
        && l2 == 2 && d2.ok && d2.value == 15_293
        && l4 == 4 && d4.ok && d4.value == 494_878_333
        && l8 == 8 && d8.ok && d8.value == 151_288_809_941_952_652
        && amp1 == 600 && amp2 == 1200
        && QuicWire.needs_key_update(packets_encrypted: 8_388_608, is_aes_gcm: true)
}
