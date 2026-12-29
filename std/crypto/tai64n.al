/// Pure-`al` 12-byte big-endian monotonic TAI64N timestamp encoder, constant-time comparator,
/// and `TextOutputStreamable` value struct (`proven`, zero heap).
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
use al.std.crypto.constant_time
use al.std.text.string
use al.std.text.text_stream

/// 12-byte big-endian TAI64N timestamp value struct (`TextOutputStreamable`, `Equatable`, `Sendable`)
/// with static `encode` / `isStrictlyGreater` primitives (`Donenfeld NDSS 2017 §5.1`).
pub struct Tai64n: Equatable, TextOutputStreamable, Sendable {
    /// TAI64 epoch offset (`2^62 + 10` seconds).
    pub static var epochOffset: u64 spec { effects no_alloc, no_recursion } { 0x4000_0000_0000_000A }

    /// 64-bit TAI64 seconds (`unixSeconds + 2^62 + 10`).
    pub let taiSeconds: u64
    /// 32-bit sub-second nanoseconds (`0..999_999_999`).
    pub let nanos: u32

    /// Constructs a monotonic `Tai64n` value from `(unixSeconds, nanos)` (clamping `nanos` to `999_999_999`).
    pub static fun fromUnix(seconds unixSeconds: u64, nanos: u32) -> Tai64n
    spec { effects constant_time, no_alloc, no_recursion } {
        let ns64 = nanos as u64
        let clamped64: u64 = ConstantTime.select(nanos > 999_999_999, 999_999_999, ns64)
        Tai64n(taiSeconds: unixSeconds +% Tai64n.epochOffset, nanos: clamped64 as u32)
    }

    /// Decodes a 12-byte big-endian TAI64N buffer into a `Tai64n` value struct (`requires raw12.count >= 12`).
    pub static fun fromBytes(_ raw12: Span<u8>) -> Tai64n
    spec { effects constant_time, no_alloc, no_recursion; requires raw12.count >= 12 } {
        Tai64n(taiSeconds: Endian.loadBE64(raw12, at: 0), nanos: Endian.loadBE32(raw12, at: 8))
    }

    /// Encodes `(unixSeconds, nanos)` into 12 big-endian bytes.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun encode(unixSeconds: u64, nanos: u32, out12: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires out12.count >= 12
    } {
        let taiSec: u64 = unixSeconds +% Tai64n.epochOffset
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

    private static fun hexNibble(_ v: u8) -> u8 spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0x0F
        let lo = ('0' +% n) as u64
        let hi = ('a' +% (n -% 10)) as u64
        ConstantTime.select(n < 10, lo, hi) as u8
    }

    private static fun formatHex24(taiSec: u64, nanos: u32, hex24: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires hex24.count >= 24 } {
        var raw = Span<u8>(stack: 12)
        let _w0: usize = Endian.storeBE64(&raw, at: 0, taiSec)
        let _w1: usize = Endian.storeBE32(&raw, at: 8, nanos)
        for i in 0..12 {
            let b: u8 = raw[i]
            hex24[i << 1] = Tai64n.hexNibble(b >> 4)
            hex24[(i << 1) +% 1] = Tai64n.hexNibble(b)
        }
    }

    /// `TextOutputStreamable`: writes the canonical 24 lowercase hex characters of this TAI64N label straight into `out` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var hex = Span<u8>(stack: 24)
        Tai64n.formatHex24(taiSec: self.taiSeconds, nanos: self.nanos, &hex)
        out.write(text: hex)
    }

    /// Streams the canonical 24 lowercase hex characters of this TAI64N timestamp into any `TextOutputStream`.
    pub fun writeHex(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var hex = Span<u8>(stack: 24)
        Tai64n.formatHex24(taiSec: self.taiSeconds, nanos: self.nanos, &hex)
        out.write(text: hex)
    }

    /// Formats the canonical 24 lowercase hex characters into an owned `String`.
    pub fun toHexString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }

    /// Streams canonical 24 lowercase hex TAI64N characters directly from `(unixSeconds, nanos)` into any `TextOutputStream` (`0` allocs).
    pub static fun writeUnixHex(to out: inout some TextOutputStream, unixSeconds: u64, nanos: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let t: Tai64n = Tai64n.fromUnix(seconds: unixSeconds, nanos: nanos)
        var hex = Span<u8>(stack: 24)
        Tai64n.formatHex24(taiSec: t.taiSeconds, nanos: t.nanos, &hex)
        out.write(text: hex)
    }
}

/// Canonical uppercase `TAI64N` facade matching RFC / WireGuard naming alongside `Tai64n`.
pub struct TAI64N: Sendable {
    pub static fun fromUnix(seconds unixSeconds: u64, nanos: u32) -> Tai64n
    spec { effects constant_time, no_alloc, no_recursion } { Tai64n.fromUnix(seconds: unixSeconds, nanos: nanos) }

    pub static fun encode(unixSeconds: u64, nanos: u32, out12: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires out12.count >= 12 } {
        Tai64n.encode(unixSeconds: unixSeconds, nanos: nanos, &out12)
    }

    pub static fun isStrictlyGreater(_ candidate: Span<u8>, than previous: Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires candidate.count >= 12 && previous.count >= 12 } {
        Tai64n.isStrictlyGreater(candidate, than: previous)
    }

    /// Streams canonical 24-hex TAI64N label straight into any `TextOutputStream` (zero caller scratch!).
    pub static fun writeHex(to out: inout some TextOutputStream, unixSeconds: u64, nanos: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let t: Tai64n = Tai64n.fromUnix(seconds: unixSeconds, nanos: nanos)
        var hex = Span<u8>(stack: 24)
        var raw = Span<u8>(stack: 12)
        let _w0: usize = Endian.storeBE64(&raw, at: 0, t.taiSeconds)
        let _w1: usize = Endian.storeBE32(&raw, at: 8, t.nanos)
        for i in 0..12 {
            let b: u8 = raw[i]
            let hi: u8 = (b >> 4) & 0x0F
            let lo: u8 = b & 0x0F
            let hiA = ('0' +% hi) as u64
            let hiB = ('a' +% (hi -% 10)) as u64
            let loA = ('0' +% lo) as u64
            let loB = ('a' +% (lo -% 10)) as u64
            hex[i << 1] = ConstantTime.select(hi < 10, hiA, hiB) as u8
            hex[(i << 1) +% 1] = ConstantTime.select(lo < 10, loA, loB) as u8
        }
        out.write(text: hex)
    }

    /// Formats canonical 24 lowercase hex TAI64N characters into an owned `String` (buffer-free).
    pub static fun toHexString(unixSeconds: u64, nanos: u32) -> String {
        Tai64n.fromUnix(seconds: unixSeconds, nanos: nanos).toHexString()
    }
}

suite "TAI64N Monotonic Handshake Timestamp" {
    test "Encodes big-endian TAI64N, streams 24-hex via TextOutputStream & rejects equal or older timestamps" {
        var t1 = Span<u8>(stack: 12)
        var t2 = Span<u8>(stack: 12)
        Tai64n.encode(unixSeconds: 1_766_500_000, nanos: 100, &t1)
        Tai64n.encode(unixSeconds: 1_766_500_000, nanos: 200, &t2)
        expect(t1[0] == 0x40 && Tai64n.isStrictlyGreater(t2, than: t1))
        expect(!Tai64n.isStrictlyGreater(t1, than: t1) && !Tai64n.isStrictlyGreater(t1, than: t2))
        let v0: Tai64n = Tai64n.fromUnix(seconds: 0, nanos: 1)
        var hb = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: hb)
        expect(v0.write(to: &sink) && sink.written == b"400000000000000a00000001")
        let hs: String = v0.toHexString()
        expect(hs.utf8 == b"400000000000000a00000001")
        hs.release()
    }
}
