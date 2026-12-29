/// Unsigned LEB128 (DWARF, WebAssembly, protobuf varints): 7 bits per byte, high bit set on every byte but the last.
///
/// ```al
/// var buf = Span<u8>(stack: 10)
/// let n: usize = LEB128.encodeU64(624_485, &buf, at: 0)
/// let v: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: n)
/// expect(n == 3 && v.value == 624_485 && v.length == 3)
/// ```
proven mod al.std.encoding.leb128

use al.std.core.ops
use al.std.encoding.base64
use al.std.text.string
use al.std.text.text_stream

/// A decoded value and how many input bytes it used.
/// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized directly from protocol conformance.
pub struct LEB128Value: Equatable, Hashable, TextOutputStreamable, Sendable {
    let value: u64
    let length: usize

    /// `TextOutputStreamable`: formats `"LEB128(value=<value>, bytes=<length>)"` straight into `out` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var vb = Span<u8>(stack: 24)
        var lb = Span<u8>(stack: 16)
        let vn: usize = TextFormatBuf.formatU64(self.value, into: &vb)
        let ln: usize = TextFormatBuf.formatU64(self.length as u64, into: &lb)
        out.write(text: b"LEB128(value=") && out.write(text: vb[0..vn])
            && out.write(text: b", bytes=") && out.write(text: lb[0..ln]) && out.write(text: b")")
    }

    /// Formats this decoded LEB128 value into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Unsigned LEB128 varint encoder and decoder for `u64` values (DWARF, WebAssembly, protobuf).
pub struct LEB128: Sendable {
    /// Writes the LEB128 form of `value` at `out[pos..]`; returns the number of bytes written (1–10).
    pub static fun encodeU64(_ value: u64, out: inout Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000_000 && pos + 10 <= out.count
        ensures result >= 1 && result <= 10
    } {
        var v: u64 = value
        var n: usize = 0
        while n < 10 invariant n <= 9 || v == 0 limit 10 - n {
            let low = (v & 127) as u8
            v >>= 7
            if v == 0 || n == 9 {
                out[pos + n] = low
                return n + 1
            }
            out[pos + n] = low | 128
            n += 1
        }
        10
    }

    /// Reads one LEB128 value from `src[pos..count]`; rejects truncated input and values above 64 bits.
    pub static fun decodeU64(_ src: Span<u8>, at pos: usize, len count: usize) throws(EncodingError) -> LEB128Value
    spec {
        effects no_alloc, no_recursion
        requires count <= src.count && count <= 1_000_000_000 && pos <= count
    } {
        var value: u64 = 0
        var n: usize = 0
        while n < 10 invariant n <= 10 limit 10 - n {
            if pos + n >= count {
                throw .badLength
            }
            let byte: u8 = src[pos + n]
            if n == 9 && byte > 1 {
                throw .badCharacter
            }
            value = value | (((byte & 127) as u64) << ((7 * n) as u64))
            n += 1
            if byte < 128 {
                return LEB128Value(value: value, length: n)
            }
        }
        throw .badCharacter
    }
}

suite "LEB128" {
    throws test "known encodings and round trips" {
        var buf = Span<u8>(stack: 32)
        let n0: usize = LEB128.encodeU64(0, &buf, at: 0)
        let n1: usize = LEB128.encodeU64(624485, &buf, at: 1) // DWARF example: e5 8e 26
        let maximumAt: usize = 1 + n1
        let n2: usize = LEB128.encodeU64(0xFFFFFFFFFFFFFFFF, &buf, at: maximumAt)
        let a: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: 32)
        let b: LEB128Value = try LEB128.decodeU64(buf, at: 1, len: 32)
        let c: LEB128Value = try LEB128.decodeU64(buf, at: maximumAt, len: 32)
        expect(n0 == 1)
        expect(buf[0] == 0)
        expect(n1 == 3)
        expect(buf[1] == 0xe5)
        expect(buf[2] == 0x8e)
        expect(buf[3] == 0x26)
        expect(n2 == 10)
        expect(a.value == 0)
        expect(b.value == 624485)
        expect(b.length == 3)
        expect(c.value == 0xFFFFFFFFFFFFFFFF)
        expect(c.length == 10)
    }

    test "truncated and oversized input is rejected" {
        var buf = Span<u8>(stack: 12)
        for i in 0..12 {
            buf[i] = 0x80
        }
        let truncated: bool = do {
            let _v: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: 3)
            false
        } catch _ {
            true
        }
        buf[9] = 0x02
        let oversized: bool = do {
            let _v: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: 12)
            false
        } catch _ {
            true
        }
        expect(truncated)
        expect(oversized)
    }

    throws test "boundary widths (127/128, 16383/16384) and LEB128Value Equatable/Hashable" {
        var buf = Span<u8>(stack: 32)
        expect(LEB128.encodeU64(127, &buf, at: 0) == 1)
        expect(LEB128.encodeU64(128, &buf, at: 0) == 2)
        expect(LEB128.encodeU64(16_383, &buf, at: 0) == 2)
        expect(LEB128.encodeU64(16_384, &buf, at: 0) == 3)
        let n: usize = LEB128.encodeU64(16_384, &buf, at: 0)
        let v1: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: n)
        let v2: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: n)
        var h1 = Hasher(k0: 7, k1: 11)
        var h2 = Hasher(k0: 7, k1: 11)
        v1.hash(into: &h1)
        v2.hash(into: &h2)
        expect(v1 == v2 && h1.finalize() == h2.finalize())
    }
}
