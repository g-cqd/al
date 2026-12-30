/// Bounds-contracted byte-span helpers shared by response builders and parsers: exact/prefix compare, literal append,
/// decimal rendering and strict decimal parsing. Appends return the new cursor and never write past `out.count`.
///
/// ```al
/// let s: Span<u8> = b"hello-world"
/// expect(Bytes.hasPrefix(s, at: 0, len: s.count, b"hello"))
/// expect(Bytes.indexOf(s, '-', at: 0, len: s.count) == 5)
/// ```
proven mod al.std.core.bytes

use al.std.core.endian
use al.std.text.text_stream

/// Byte-span comparison, appending and decimal conversion.
pub struct Bytes: Sendable {
    /// `buf[at..at+len)` equals `literal` exactly.
    pub static fun equals(_ buf: Span<u8>, at position: usize, len count: usize, _ literal: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && buf.count <= 1_000_000_000
    } {
        if count != literal.count {
            return false
        }
        if position + count > buf.count {
            return false
        }
        for i in 0..count {
            if buf[position + i] != literal[i] {
                return false
            }
        }
        true
    }

    /// `buf[at..at+len)` starts with `literal`.
    pub static fun hasPrefix(_ buf: Span<u8>, at position: usize, len count: usize, _ literal: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && buf.count <= 1_000_000_000
    } {
        if count < literal.count {
            return false
        }
        if position + literal.count > buf.count {
            return false
        }
        for i in 0..literal.count {
            if buf[position + i] != literal[i] {
                return false
            }
        }
        true
    }

    /// Index of the first `needle` byte in `buf[at..at+len)`, or `at + len` when absent.
    pub static fun indexOf(_ buf: Span<u8>, _ needle: u8, at position: usize, len count: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && position + count <= buf.count && buf.count <= 1_000_000_000
        ensures result >= position && result <= position + count
    } {
        var i: usize = position
        while i < position + count invariant i >= position && i <= position + count limit position + count - i {
            if buf[i] == needle {
                return i
            }
            i += 1
        }
        position + count
    }

    /// Copies `n` bytes using 32-byte and 8-byte word strides, returning the byte offset where the tail begins.
    private static fun copyWords(
        _ source: Span<u8>,
        from start: usize,
        destination: inout Span<u8>,
        at position: usize,
        count n: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= 1_000_000_000 && position <= 1_000_000_000 && n <= 1_000_000_000
        requires start + n <= source.count && position + n <= destination.count
        ensures result <= n
    } {
        var i: usize = 0
        while i + 32 <= n invariant i <= n limit n - i + 1 {
            let w0: u64 = Endian.loadLE64(source, at: start + i)
            let w1: u64 = Endian.loadLE64(source, at: start + i + 8)
            let w2: u64 = Endian.loadLE64(source, at: start + i + 16)
            let w3: u64 = Endian.loadLE64(source, at: start + i + 24)
            let _a: usize = Endian.storeLE64(&destination, at: position + i, w0)
            let _b: usize = Endian.storeLE64(&destination, at: position + i + 8, w1)
            let _c: usize = Endian.storeLE64(&destination, at: position + i + 16, w2)
            let _d: usize = Endian.storeLE64(&destination, at: position + i + 24, w3)
            i += 32
        }
        while i + 8 <= n invariant i <= n limit n - i + 1 {
            let word: u64 = Endian.loadLE64(source, at: start + i)
            let _next: usize = Endian.storeLE64(&destination, at: position + i, word)
            i += 8
        }
        i
    }

    /// Copies up to `count` bytes from `source[from..)` to `destination[at..)`, four words per step, and returns how many it
    /// copied: `count`, or fewer when either span ends first (nothing is ever written past `destination`). The ranges must not
    /// overlap.
    pub static fun copy(_ source: Span<u8>, from start: usize, destination: inout Span<u8>, at position: usize, count wanted: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= 1_000_000_000 && position <= 1_000_000_000 && wanted <= 1_000_000_000
        requires source.count <= 1_000_000_000 && destination.count <= 1_000_000_000
        ensures result <= wanted
    } {
        if start > source.count || position > destination.count {
            return 0
        }
        var n: usize = wanted
        if n > source.count - start {
            n = source.count - start
        }
        if n > destination.count - position {
            n = destination.count - position
        }
        var i: usize = Bytes.copyWords(source, from: start, &destination, at: position, count: n)
        while i < n invariant i <= n && start + n <= source.count && position + n <= destination.count limit n - i + 1 {
            destination[position + i] = source[start + i]
            i += 1
        }
        n
    }

    /// Appends `literal` at `out[at..)`; returns the new cursor, or `at` unchanged when it would not fit.
    pub static fun put(out: inout Span<u8>, at position: usize, _ literal: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000 && literal.count <= 1_000_000_000
        ensures result >= position && result <= out.count
    } {
        if position + literal.count > out.count {
            return position
        }
        for i in 0..literal.count {
            out[position + i] = literal[i]
        }
        position + literal.count
    }

    /// Appends the decimal digits of `value` (no sign, no padding); returns the new cursor, or `at` unchanged when fewer than
    /// 20 bytes remain.
    pub static fun putDecimal(out: inout Span<u8>, at position: usize, _ value: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000
        ensures result >= position && result <= out.count
    } {
        if position + 20 > out.count {
            return position
        }
        if value == 0 {
            out[position] = 48
            return position + 1
        }
        var digits: usize = 0
        var t: u64 = value
        for j in 0..20 invariant digits <= j {
            if t == 0 {
                break
            }
            digits += 1
            t = t / 10
        }
        if digits == 0 || digits > 20 {
            return position
        }
        var y: u64 = value
        for k in 0..digits {
            let index: usize = position + (digits - 1 - k)
            out[index] = ((y % 10) as u8) + 48
            y = y / 10
        }
        position + digits
    }

    /// Appends signed 64-bit decimal `value` (including `i64.min` = `-9223372036854775808`) at `out[at..)`;
    /// returns the new cursor, or `at` unchanged when fewer than 20 bytes remain.
    pub static fun putSigned(out: inout Span<u8>, at position: usize, _ value: i64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000
        ensures result >= position && result <= out.count
    } {
        if position + 20 > out.count { return position }
        if value >= 0 { return Bytes.putDecimal(&out, at: position, value as u64) }
        let zero: u64 = 0
        let mag: u64 = zero -% (value as u64)
        var rev = Span<u8>(stack: 24)
        var digits: usize = 0
        var t: u64 = mag
        for j in 0..19 invariant digits <= j {
            if t == 0 { break }
            rev[digits] = ((t % 10) as u8) + 48
            digits += 1
            t = t / 10
        }
        if digits == 0 || digits > 19 { return position }
        out[position] = 45
        for k in 0..digits {
            out[position + 1 + k] = rev[digits - 1 - k]
        }
        position + 1 + digits
    }

    private static fun hexNibble(_ v: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0xF
        n < 10 ? (48 +% n) : (87 +% n)
    }

    /// Appends lowercase hex for `data` (`2 * data.count` bytes) at `out[at..)`; returns `at` unchanged if it would not fit.
    pub static fun putHex(out: inout Span<u8>, at position: usize, _ data: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000 && data.count <= 500_000_000
        ensures result >= position && result <= out.count
    } {
        let need: usize = data.count * 2
        if position + need > out.count { return position }
        for i in 0..data.count {
            let b: u8 = data[i]
            out[position + i * 2] = Bytes.hexNibble(b >> 4)
            out[position + i * 2 + 1] = Bytes.hexNibble(b & 0xF)
        }
        position + need
    }

    /// Streams `data` as lowercase hexadecimal directly into any `TextOutputStream` (`0` allocs on `TextSpanSink`).
    pub static fun writeHex(to out: inout some TextOutputStream, _ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var pair = Span<u8>(stack: 2)
        for i in 0..data.count {
            let b: u8 = data[i]
            pair[0] = Bytes.hexNibble(b >> 4)
            pair[1] = Bytes.hexNibble(b & 0xF)
            if !out.write(text: pair) { return false }
        }
        true
    }

    /// Verdict of parsing `buf[at..at+len)` as an unsigned decimal (digits only, no sign, no leading `+`):
    /// 0 = ok, 1 = empty or non-digit, 2 = overflows `u64`. Read the number with `parseDecimalValue`.
    pub static fun parseDecimalStatus(_ buf: Span<u8>, at position: usize, len count: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && position + count <= buf.count && buf.count <= 1_000_000_000
        ensures result <= 2
    } {
        if count == 0 {
            return 1
        }
        var overflow = false
        var v: u64 = 0
        for i in 0..count invariant v <= 18_446_744_073_709_551_615 {
            let c: u8 = buf[position + i]
            if c < '0' || c > '9' {
                return 1
            }
            let d = (c - '0') as u64
            if v > 1_844_674_407_370_955_161 || (v == 1_844_674_407_370_955_161 && d > 5) {
                overflow = true
            }
            if !overflow {
                v = v * 10 + d
            }
        }
        overflow ? 2 : 0
    }

    /// Value of a decimal accepted by `parseDecimalStatus` (0 when it overflowed or was not a number).
    pub static fun parseDecimalValue(_ buf: Span<u8>, at position: usize, len count: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && count <= 1_000_000_000 && position + count <= buf.count && buf.count <= 1_000_000_000
    } {
        var v: u64 = 0
        for i in 0..count invariant v <= 18_446_744_073_709_551_615 {
            let c: u8 = buf[position + i]
            if c < '0' || c > '9' {
                return 0
            }
            let d = (c - '0') as u64
            if v > 1_844_674_407_370_955_161 || (v == 1_844_674_407_370_955_161 && d > 5) {
                return 0
            }
            v = v * 10 + d
        }
        v
    }
}

test "Bytes compares, appends and converts decimals with exact bounds" {
    let abc: Span<u8> = "abcdef"
    var ok: bool = Bytes.equals(abc, at: 1, len: 3, "bcd") && !Bytes.equals(abc, at: 1, len: 3, "bce") && !Bytes.equals(abc, at: 4, len: 3, "efx")
    ok = ok && Bytes.hasPrefix(abc, at: 2, len: 4, "cd") && !Bytes.hasPrefix(abc, at: 2, len: 1, "cd")
    ok = ok && Bytes.indexOf(abc, 'd', at: 0, len: 6) == 3 && Bytes.indexOf(abc, 'z', at: 0, len: 6) == 6
    var out = Span<u8>(stack: 64)
    var p: usize = Bytes.put(&out, at: 0, "n=")
    p = Bytes.putDecimal(&out, at: p, 18_446_744_073_709_551_615)
    ok = ok && p == 22 && out[2] == '1' && out[21] == '5'
    let z: usize = Bytes.putDecimal(&out, at: 22, 0)
    ok = ok && z == 23 && out[22] == '0'
    var tiny = Span<u8>(stack: 10)
    ok = ok && Bytes.putDecimal(&tiny, at: 0, 5) == 0 && Bytes.put(&tiny, at: 8, "abc") == 8
    let max: Span<u8> = "18446744073709551615"
    let over: Span<u8> = "18446744073709551616"
    let junk: Span<u8> = "12a"
    ok = ok && Bytes.parseDecimalStatus(max, at: 0, len: 20) == 0 && Bytes.parseDecimalValue(max, at: 0, len: 20) == 18_446_744_073_709_551_615
    ok = ok && Bytes.parseDecimalStatus(over, at: 0, len: 20) == 2 && Bytes.parseDecimalStatus(junk, at: 0, len: 3) == 1 && Bytes.parseDecimalStatus(junk, at: 0, len: 0) == 1
    expect(ok)
    expect(Bytes.parseDecimalValue(over, at: 0, len: 20) == 0)
}

test "Bytes.copy copies 32 bytes per step (four words), clamps to both spans and never writes past the destination" {
    var src = Span<u8>(stack: 40)
    for i in 0..40 {
        src[i] = (i as u8) + 1
    }
    var dst = Span<u8>(stack: 40)
    var ok: bool = Bytes.copy(src, from: 3, &dst, at: 5, count: 21) == 21
    for i in 0..21 {
        ok = ok && dst[5 + i] == src[3 + i]
    }
    ok = ok && dst[4] == 0 && dst[26] == 0
    ok = ok && Bytes.copy(src, from: 30, &dst, at: 0, count: 100) == 10
    ok = ok && Bytes.copy(src, from: 0, &dst, at: 35, count: 100) == 5 && dst[39] == 5
    ok = ok && Bytes.copy(src, from: 41, &dst, at: 0, count: 4) == 0 && Bytes.copy(src, from: 0, &dst, at: 41, count: 4) == 0
    for len in 0..20 {
        var d2 = Span<u8>(stack: 24)
        ok = ok && Bytes.copy(src, from: 1, &d2, at: 2, count: len) == len
        for k in 0..len {
            ok = ok && d2[2 + k] == src[1 + k]
        }
        ok = ok && d2[2 + len] == 0 && d2[1] == 0
    }
    expect(ok)
}
