/// Unsigned LEB128 (DWARF, WebAssembly, protobuf varints): 7 bits per byte, high bit set on every byte but the last.
proven mod al.std.encoding.leb128

use al.std.core.ops
use al.std.encoding.base64

/// A decoded value and how many input bytes it used.
pub struct LebValue: Equatable, Hashable {
    let value: u64
    let length: usize

    /// Value equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: LebValue) -> bool
    spec { effects no_alloc, no_recursion } { self.value == other.value && self.length == other.length }

    /// Deterministic 64-bit hash (`Hashable`).
    pub fun hash_u64(self) -> u64
    spec { effects no_alloc, no_recursion } { self.value ^ (self.length as u64) }
}

pub struct Leb128 {
    /// Writes the LEB128 form of `value` at `out[pos..]`; returns the number of bytes written (1–10).
    pub fun encode_u64(_ value: u64, mut out: Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000_000 && pos + 10 <= out.len
        ensures  result >= 1 && result <= 10
    } {
        var v: u64 = value
        var n: usize = 0
        for n < 10 invariant n <= 9 || v == 0 limit 10 - n {
            let low: u8 = (v & 127) as u8
            v = v >> 7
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
    pub fun decode_u64(_ src: Span<u8>, at pos: usize, len count: usize) throws(EncodingError) -> LebValue
    spec {
        effects no_alloc, no_recursion
        requires count <= src.len && count <= 1_000_000_000 && pos <= count
    } {
        var value: u64 = 0
        var n: usize = 0
        for n < 10 invariant n <= 10 limit 10 - n {
            if pos + n >= count { throw EncodingError.bad_length }
            let byte: u8 = src[pos + n]
            if n == 9 && byte > 1 { throw EncodingError.bad_character }
            value = value | (((byte & 127) as u64) << ((7 * n) as u64))
            n += 1
            if byte < 128 { return LebValue(value: value, length: n) }
        }
        throw EncodingError.bad_character
    }
}

suite "LEB128" {
    throws test "known encodings and round trips" {
        var buf: Span<u8> = StackBuf.alloc(32)
        let n0: usize = Leb128.encode_u64(0, mut buf, at: 0)
        let n1: usize = Leb128.encode_u64(624485, mut buf, at: 1)  // DWARF example: e5 8e 26
        let max_at: usize = 1 + n1
        let n2: usize = Leb128.encode_u64(0xFFFFFFFFFFFFFFFF, mut buf, at: max_at)
        let a: LebValue = try Leb128.decode_u64(buf, at: 0, len: 32)
        let b: LebValue = try Leb128.decode_u64(buf, at: 1, len: 32)
        let c: LebValue = try Leb128.decode_u64(buf, at: max_at, len: 32)
        n0 == 1 && buf[0] == 0 && n1 == 3 && buf[1] == 0xe5 && buf[2] == 0x8e && buf[3] == 0x26 && n2 == 10
            && a.value == 0 && b.value == 624485 && b.length == 3
            && c.value == 0xFFFFFFFFFFFFFFFF && c.length == 10
    }

    test "truncated and oversized input is rejected" {
        var buf: Span<u8> = StackBuf.alloc(12)
        for i in 0..12 { buf[i] = 0x80 }
        let truncated: bool = do {
            let _v: LebValue = try Leb128.decode_u64(buf, at: 0, len: 3)
            false
        } catch _ {
            true
        }
        buf[9] = 0x02
        let oversized: bool = do {
            let _v: LebValue = try Leb128.decode_u64(buf, at: 0, len: 12)
            false
        } catch _ {
            true
        }
        truncated && oversized
    }
}
