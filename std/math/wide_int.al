/// 128-bit integers (`u128`, `i128`) and exact integer constants.
///
/// Integer literals and literal-only expressions are exact (up to 256 bits) and must fit the type of their use:
/// `(1 << 64) - 1` is `u64.max`, `1 << 100` needs a `u128`, and `let x: u8 = 256` is a compile error.
/// `FormalSAT` reasons about `u128`/`i128` exactly, as 128-bit bit-vectors.
proven mod al.std.math.wide_int

use al.std.text.string
use al.std.text.text_stream

/// Pure `u64`-limb 128-bit integer decimal & hex formatters (`0` `__divti3`, `0` heap allocs, Linux ORC JIT safe).
pub struct WideIntFmt: Sendable {
    private static fun hexNibble(_ v: u8) -> u8 spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0x0F
        n < 10 ? ('0' +% n) : ('a' +% (n -% 10))
    }

    private static fun formatU128Limbs(hi0: u64, lo0: u64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 40 } {
        if hi0 == 0 && lo0 == 0 {
            out[0] = '0'
            return 1
        }
        var rev = Span<u8>(stack: 40)
        var hi: u64 = hi0
        var lo: u64 = lo0
        var len: usize = 0
        while (hi != 0 || lo != 0) && len < 40 limit 40 {
            let qHi: u64 = hi / 10
            let r0: u64 = hi % 10
            let n1: u64 = (r0 << 32) | (lo >> 32)
            let q1: u64 = n1 / 10
            let r1: u64 = n1 % 10
            let n2: u64 = (r1 << 32) | (lo & 0xFFFF_FFFF)
            let q2: u64 = n2 / 10
            let rem = (n2 % 10) as u8
            rev[len] = '0' +% rem
            hi = qHi
            lo = (q1 << 32) | q2
            len +%= 1
        }
        for i in 0..len { out[i] = rev[len -% 1 -% i] }
        len
    }

    private static fun formatU128HexLimbs(hi: u64, lo: u64, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 32 } {
        if hi == 0 && lo == 0 {
            out[0] = '0'
            return 1
        }
        var rev = Span<u8>(stack: 32)
        var h: u64 = hi
        var l: u64 = lo
        var len: usize = 0
        while (h != 0 || l != 0) && len < 32 limit 32 {
            rev[len] = WideIntFmt.hexNibble((l & 0xF) as u8)
            l = (l >> 4) | ((h & 0xF) << 60)
            h = h >> 4
            len +%= 1
        }
        for i in 0..len { out[i] = rev[len -% 1 -% i] }
        len
    }

    /// Streams unsigned 128-bit `v` in decimal straight into any `TextOutputStream` (`0` heap allocs, `0` `__divti3`).
    pub static fun writeU128(to out: inout some TextOutputStream, _ v: u128) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 40)
        let n: usize = WideIntFmt.formatU128Limbs(hi0: high64(v), lo0: low64(v), &buf)
        out.write(text: buf[0..n])
    }

    /// Streams unsigned 128-bit `v` in lowercase hexadecimal straight into any `TextOutputStream` (`0` heap allocs).
    pub static fun writeU128Hex(to out: inout some TextOutputStream, _ v: u128) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 32)
        let n: usize = WideIntFmt.formatU128HexLimbs(hi: high64(v), lo: low64(v), &buf)
        out.write(text: buf[0..n])
    }

    /// Streams signed 128-bit `v` (including exact `i128.min`) in decimal straight into any `TextOutputStream` (`0` heap allocs).
    pub static fun writeI128(to out: inout some TextOutputStream, _ v: i128) -> bool
    spec { effects no_alloc, no_recursion } {
        let raw = v as u128
        let rawHi: u64 = high64(raw)
        let rawLo: u64 = low64(raw)
        let neg: bool = (rawHi >> 63) != 0
        let zero: u64 = 0
        let magLo: u64 = neg ? (zero -% rawLo) : rawLo
        let borrow: u64 = (neg && rawLo != 0) ? 1 : 0
        let magHi: u64 = neg ? ((zero -% rawHi) -% borrow) : rawHi
        var buf = Span<u8>(stack: 40)
        let n: usize = WideIntFmt.formatU128Limbs(hi0: magHi, lo0: magLo, &buf)
        if neg { guard out.write(text: b"-") else { return false } }
        out.write(text: buf[0..n])
    }
}

/// 128-bit unsigned integer value struct conforming to `Equatable` & `TextOutputStreamable` (decimal + hex, `0` `__divti3`).
pub struct UInt128: Equatable, TextOutputStreamable, Sendable {
    pub let value: u128

    /// Creates a `UInt128` from a raw `u128`.
    pub init(_ value: u128) spec { effects no_alloc, no_recursion } { UInt128(value: value) }

    /// Creates a `UInt128` from `(high, low)` 64-bit limbs.
    pub static fun fromLimbs(high: u64, low: u64) -> UInt128 spec { effects no_alloc, no_recursion } {
        UInt128(value: ((high as u128) << 64) | (low as u128))
    }

    /// Upper 64 bits.
    pub var high: u64 spec { effects no_alloc, no_recursion } { high64(self.value) }
    /// Lower 64 bits.
    pub var low: u64 spec { effects no_alloc, no_recursion } { low64(self.value) }

    /// `TextOutputStreamable`: writes exact base-10 digits straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        WideIntFmt.writeU128(to: &out, self.value)
    }

    /// Streams lowercase hexadecimal digits straight into `out` (`0` heap allocs).
    pub fun writeHex(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        WideIntFmt.writeU128Hex(to: &out, self.value)
    }

    /// Formats exact base-10 decimal into an owned `String` (inline SSO for `<= 16` digits).
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }

    /// Formats lowercase hexadecimal into an owned `String` (inline SSO for `<= 16` hex digits).
    pub fun toHexString() -> String {
        var s = String(capacity: 32)
        _ = self.writeHex(to: &s)
        s
    }
}

/// 128-bit signed integer value struct conforming to `Equatable` & `TextOutputStreamable` (incl. `i128.min`, `0` `__divti3`).
pub struct Int128: Equatable, TextOutputStreamable, Sendable {
    pub let value: i128

    /// Creates an `Int128` from a raw `i128`.
    pub init(_ value: i128) spec { effects no_alloc, no_recursion } { Int128(value: value) }

    /// `TextOutputStreamable`: writes exact signed base-10 digits straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        WideIntFmt.writeI128(to: &out, self.value)
    }

    /// Streams two's-complement 128-bit lowercase hex straight into `out` (`0` heap allocs).
    pub fun writeHex(to out: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        WideIntFmt.writeU128Hex(to: &out, self.value as u128)
    }

    /// Formats exact signed base-10 decimal into an owned `String` (inline SSO for `<= 16` bytes).
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }

    /// Formats two's-complement lowercase hex into an owned `String`.
    pub fun toHexString() -> String {
        var s = String(capacity: 32)
        _ = self.writeHex(to: &s)
        s
    }
}

/// A pair carrying an 8-bit tag alongside a 128-bit payload to verify 16-byte alignment in struct layout.
pub struct TaggedU128: Sendable {
    /// Leading 8-bit discriminant tag stored before the 16-byte aligned payload.
    pub let tag: u8
    /// Unsigned 128-bit payload value.
    pub let value: u128
}

/// Full 64 x 64 -> 128-bit product of two `u64` values; never overflows.
///
/// ```al
/// let p: u128 = mulWide(3, 4)
/// p == 12
/// ```
///
/// @param a First factor.
/// @param b Second factor.
/// @returns The exact product `a * b` as a `u128`.
pub fun mulWide(_ a: u64, _ b: u64) -> u128
spec {
    ensures result <= 340282366920938463426481119284349108225
} {
    let x = a as u128
    let y = b as u128
    x * y
}

/// The high 64 bits of a `u128`.
///
/// @param v Input 128-bit unsigned integer.
/// @returns Upper 64 bits `v >> 64`.
pub fun high64(_ v: u128) -> u64
spec {
    ensures (result as u128) == v >> 64
} {
    (v >> 64) as u64
}

/// The low 64 bits of a `u128` (truncating cast).
///
/// @param v Input 128-bit unsigned integer.
/// @returns Lower 64 bits `v & 0xFFFF_FFFF_FFFF_FFFF`.
pub fun low64(_ v: u128) -> u64
spec {
    ensures (result as u128) == v & 0xFFFF_FFFF_FFFF_FFFF
} {
    v as u64
}

/// Truncating signed 128-bit division with the two trapping cases ruled out by the contract.
///
/// @param a Signed 128-bit dividend.
/// @param b Signed 128-bit non-zero divisor.
/// @returns Truncating quotient `a / b`.
pub fun divI128(_ a: i128, by b: i128) -> i128
spec {
    requires b != 0
    requires a != -(1 << 127) || b != -1
} {
    a / b
}

/// Unsigned 128-bit saturating addition.
///
/// @param a First addend.
/// @param b Second addend.
/// @returns `a + b` clamped to `u128.max`.
pub fun addSatU128(_ a: u128, _ b: u128) -> u128
spec {
    ensures result >= a
    ensures result >= b
} {
    a +| b
}

/// Signed 128-bit saturating multiplication.
///
/// @param a First factor.
/// @param b Second factor.
/// @returns `a * b` clamped to `i128.min ... i128.max`.
pub fun mulSatI128(_ a: i128, _ b: i128) -> i128
spec {
    effects no_alloc, no_recursion
} {
    a *| b
}

suite "128-bit integers and exact constants" {
    test "u64 x u64 widening multiply keeps every bit" {
        let p: u128 = mulWide(0xFFFF_FFFF_FFFF_FFFF, 0xFFFF_FFFF_FFFF_FFFF)
        expect(high64(p) == 0xFFFF_FFFF_FFFF_FFFE)
        expect(low64(p) == 1)
    }

    test "literals beyond 64 bits are exact" {
        let big: u128 = 1267650600228229401496703205376
        let casted = (1 << 100) as u128
        expect(big == 1 << 100)
        expect(big == casted)
        expect(high64(big) == 1 << 36)
        expect(low64(big) == 0)
    }

    test "i128 extremes, casts, signed division, and saturating multiplication" {
        let minV: i128 = -170141183460469231731687303715884105728
        let maxV: i128 = (1 << 127) - 1
        let castMin = (-170141183460469231731687303715884105728) as i128
        expect(divI128(minV, by: 2) == -85070591730234615865843651857942052864)
        expect(divI128(-7, by: 2) == -3)
        expect(castMin == minV)
        expect(mulSatI128(maxV, 2) == maxV)
        expect(mulSatI128(maxV, -2) == minV)
        expect(mulSatI128(minV, 2) == minV)
    }

    test "u128 saturating add and 16-byte aligned struct field" {
        let top: u128 = (1 << 128) - 1
        let item = TaggedU128(tag: 7, value: (1 << 100) + 42)
        expect(addSatU128(top, 1) == top)
        expect(item.tag == 7)
        expect(high64(item.value) == 1 << 36)
        expect(low64(item.value) == 42)
    }

    test "constant expressions fold exactly before narrowing" {
        let allOnes: u64 = (1 << 64) - 1
        let top: u128 = (1 << 128) - 1
        expect(allOnes == 0xFFFF_FFFF_FFFF_FFFF)
        expect(high64(top) == allOnes)
        expect(low64(top) == allOnes)
    }
}
