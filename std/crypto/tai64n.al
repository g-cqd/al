/// Pure-`al` 12-byte big-endian monotonic TAI64N timestamp encoder and constant-time comparator.
///
/// ```al
/// var a = Span<u8>(stack: 12)
/// var b = Span<u8>(stack: 12)
/// Tai64n.encode(unixSeconds: 1_766_500_000, nanos: 100, &a)
/// Tai64n.encode(unixSeconds: 1_766_500_000, nanos: 200, &b)
/// expect(Tai64n.isStrictlyGreater(b, than: a))
/// ```
proven mod al.std.crypto.tai64n

use al.std.core.endian

/// TAI64N 12-byte big-endian timestamp encoder and constant-time comparator (`Donenfeld NDSS 2017 §5.1`).
pub struct Tai64n: Sendable {
    /// TAI64 epoch offset (`2^62 + 10` seconds).
    pub static fun epochOffset() -> u64
    spec {
        effects no_alloc, no_recursion
    } { 0x4000_0000_0000_000A }

    /// Encodes `(unixSeconds, nanos)` into 12 big-endian bytes.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun encode(unixSeconds: u64, nanos: u32, out12: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires out12.count >= 12
    } {
        let taiSec: u64 = unixSeconds +% Tai64n.epochOffset()
        let clampedNs: u32 = if nanos > 999_999_999 { 999_999_999 } else { nanos }
        let _w0: usize = Endian.storeBE64(&out12, at: 0, taiSec)
        let _w1: usize = Endian.storeBE32(&out12, at: 8, clampedNs)
    }

    /// Returns `true` iff 12-byte big-endian timestamp `candidate` is strictly greater than `previous`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun isStrictlyGreater(_ candidate: Span<u8>, than previous: Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires candidate.count >= 12 && previous.count >= 12
    } {
        var gt: u32 = 0
        var eq: u32 = 1
        for i in 0..12 {
            let a = candidate[i] as u32
            let b = previous[i] as u32
            let isGt: u32 = if a > b { 1 } else { 0 }
            let isEq: u32 = if a == b { 1 } else { 0 }
            gt = gt | (eq & isGt)
            eq = eq & isEq
        }
        gt != 0
    }
}

suite "TAI64N Monotonic Handshake Timestamp" {
    test "Encodes big-endian TAI64N and rejects equal or older timestamps" {
        var t1 = Span<u8>(stack: 12)
        var t2 = Span<u8>(stack: 12)
        Tai64n.encode(unixSeconds: 1_766_500_000, nanos: 100, &t1)
        Tai64n.encode(unixSeconds: 1_766_500_000, nanos: 200, &t2)
        expect(t1[0] == 0x40)
        expect(Tai64n.isStrictlyGreater(t2, than: t1))
        expect(!Tai64n.isStrictlyGreater(t1, than: t1))
        expect(!Tai64n.isStrictlyGreater(t1, than: t2))
    }
}
