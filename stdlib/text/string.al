/// First-class linear auto-growing UTF-8 `String` (`stdlib/text/string.al`).
///
/// Conforms to `MutableCollection`, `Equatable`, `ExpressibleByStringLiteral`, and
/// `ExpressibleByArrayLiteral`. Supports zero-alloc `String.empty` / `String()` / `.()`,
/// `var s: String = "Hello"`, zero-copy `s.utf8` (`Span<u8>`), `Array(s)`, `Array(s.utf8)`,
/// `[...s]`, `String(bytes)`, `s == other`, `s[i]`, `for b in s`, and compile-time linear cleanup.
mod al.std.text.string

use al.std.core.ops
use al.std.core.literals
use al.std.collections.sequence
use al.std.collections.array

/// Typed error domain for linear heap-growing [[String]] operations.
pub enum StringError {
    case allocation_failed
    case index_out_of_bounds(usize)
}

/// Linear auto-growing NUL-terminated UTF-8 string (`String`) backed by `realloc`.
pub linear struct String: RandomAccessCollection, MutableCollection, Equatable, EmptyInitializable, CapacityInitializable, Releasable, ExpressibleByStringLiteral, ExpressibleByArrayLiteral {
    type Element = u8
    type ArrayLiteralElement = u8
    var data_ptr: u64
    var len: usize
    var cap: usize

    /// Creates an empty [[String]] with zero heap allocation (`String.empty()`, `String.empty`, `String()`, `.()`).
    pub fun empty() -> String
    spec {
        ensures result.len == 0
        ensures result.cap == 0
    } {
        String(data_ptr: 0, len: 0, cap: 0)
    }

    /// Creates an empty [[String]] pre-allocated for at least `capacity` bytes (`var s = String(capacity: 64)`).
    pub fun create(capacity: usize) -> String
    spec { ensures result.len == 0 } {
        let cap: usize = capacity < 16 ? 16 : capacity
        let ptr: u64 = RawBuf.alloc(bytes: cap as u64)
        if ptr == 0 { return String(data_ptr: 0, len: 0, cap: 0) }
        RawBuf.store_u8(ptr, at: 0, 0)
        String(data_ptr: ptr, len: 0, cap: cap)
    }

    /// Initializes a linear [[String]] directly from a string literal (`var s: String = "Hello"`).
    pub fun from_string_literal(_ text: Str) -> String {
        var n: usize = 0
        for RawBuf.str_byte(text, at: n as u64) != 0 limit 1_000_000 { n = n +% 1 }
        let cap: usize = n < 15 ? 16 : (n +% 1)
        let ptr: u64 = RawBuf.alloc(bytes: cap as u64)
        if ptr == 0 { return String(data_ptr: 0, len: 0, cap: 0) }
        for i in 0..n { RawBuf.store_u8(ptr, at: i as u64, RawBuf.str_byte(text, at: i as u64)) }
        RawBuf.store_u8(ptr, at: n as u64, 0)
        String(data_ptr: ptr, len: n, cap: cap)
    }

    /// Allocates an empty linear [[String]] with initial capacity `initial_cap` bytes.
    pub fun create(initial_cap: usize) throws(StringError) -> String
    spec {
        requires initial_cap <= 1_000_000_000
        ensures  result.len == 0
    } {
        let cap: usize = initial_cap < 16 ? 16 : initial_cap
        let ptr: u64 = RawBuf.alloc(bytes: (cap + 1) as u64)
        if ptr == 0 { throw .allocation_failed }
        RawBuf.store_u8(ptr, at: 0, 0)
        String(data_ptr: ptr, len: 0, cap: cap)
    }

    /// Returns the UTF-8 byte length (excluding trailing NUL terminator).
    pub fun byte_len(self) -> usize
    spec { ensures result == self.len } { self.len }

    /// `Collection` element count (`byte_len`).
    pub fun count(self) -> usize
    spec { ensures result == self.len } { self.len }

    /// Returns `true` when this [[String]] contains zero UTF-8 bytes.
    pub fun is_empty(self) -> bool
    spec { ensures result == (self.len == 0) } { self.len == 0 }

    /// Returns the currently allocated byte capacity.
    pub fun capacity(self) -> usize
    spec { ensures result == self.cap } { self.cap }

    /// `Collection` byte subscript getter (`s[idx]`).
    pub subscript(self, _ idx: usize) -> u8 {
        idx < self.len && self.data_ptr != 0 ? RawBuf.load_u8(self.data_ptr, at: idx as u64) : 0
    }

    /// `MutableCollection` byte subscript setter (`s[idx] = b`).
    pub subscript(mut self, _ idx: usize, _ val: u8) {
        if idx < self.len && self.data_ptr != 0 { RawBuf.store_u8(self.data_ptr, at: idx as u64, val) }
    }

    /// `Equatable` byte-for-byte equality (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: String) -> bool {
        if self.len != other.len { return false }
        for i in 0..self.len {
            if RawBuf.load_u8(self.data_ptr, at: i as u64) != RawBuf.load_u8(other.data_ptr, at: i as u64) {
                return false
            }
        }
        true
    }

    private fun grow_to(mut self, min_cap: usize) -> bool {
        var new_cap: usize = self.cap < 16 ? 16 : self.cap
        for new_cap < min_cap limit 32 { new_cap = new_cap *% 2 }
        let bytes: u64 = (new_cap +% 1) as u64
        let next: u64 = self.data_ptr == 0 ? RawBuf.alloc(bytes: bytes) : RawBuf.realloc(self.data_ptr, bytes: bytes)
        if next == 0 { return false }
        self.data_ptr = next
        self.cap = new_cap
        true
    }

    private fun ensure_capacity(mut self, extra: usize) throws(StringError) {
        let needed: usize = self.len +% extra
        if needed <= self.cap && self.data_ptr != 0 { return }
        if !self.grow_to(min_cap: needed) { throw .allocation_failed }
    }

    /// `ExpressibleByArrayLiteral` non-throwing byte append (`s.append(b)`).
    pub fun append(mut self, _ b: u8) {
        let needed: usize = self.len +% 1
        if (needed > self.cap || self.data_ptr == 0) && !self.grow_to(min_cap: needed) { return }
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, b)
        self.len = self.len +% 1
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, 0)
    }

    /// Appends a single byte and keeps the buffer NUL-terminated.
    pub fun push_byte(mut self, _ b: u8) throws(StringError) {
        try self.ensure_capacity(extra: 1)
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, b)
        self.len += 1
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, 0)
    }

    /// Appends `str_len` bytes from a `Str` literal.
    pub fun push_str(mut self, _ text: Str, len str_len: usize) throws(StringError) {
        try self.ensure_capacity(extra: str_len)
        for i in 0..str_len {
            let ch: u8 = RawBuf.str_byte(text, at: i as u64)
            RawBuf.store_u8(self.data_ptr, at: (self.len +% i) as u64, ch)
        }
        self.len += str_len
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, 0)
    }

    /// Formats an unsigned 64-bit integer in base-10 and appends it to this [[String]].
    pub fun push_u64(mut self, _ value: u64) throws(StringError) {
        if value == 0 {
            try self.push_byte(48)
            return
        }
        var digits: Span<u8> = StackBuf.alloc(24)
        var n: u64 = value
        var count: usize = 0
        for n > 0 && count < 24 limit 24 - count invariant count <= 24 {
            digits[count] = (48 + ((n % 10) as u8))
            n = n / 10
            count += 1
        }
        try self.ensure_capacity(extra: count)
        for i in 0..count {
            let idx: usize = count - 1 - i
            if idx < digits.len {
                let d: u8 = digits[idx]
                RawBuf.store_u8(self.data_ptr, at: (self.len +% i) as u64, d)
            }
        }
        self.len += count
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, 0)
    }

    /// Returns the byte at `index`, throwing `StringError.index_out_of_bounds(index)` if out of range.
    pub fun byte_at(self, at index: usize) throws(StringError) -> u8 {
        if index >= self.len { throw .index_out_of_bounds(index) }
        RawBuf.load_u8(self.data_ptr, at: index as u64)
    }

    /// Returns `true` when `needle` occurs at least once in this [[String]].
    pub fun contains_byte(self, _ needle: u8) -> bool {
        for i in 0..self.len {
            if RawBuf.load_u8(self.data_ptr, at: i as u64) == needle { return true }
        }
        false
    }

    /// Counts how many segments are produced by splitting on `delim` (`1 + occurrences`).
    pub fun count_splits(self, by delim: u8) -> usize {
        var parts: usize = 1
        for i in 0..self.len {
            if RawBuf.load_u8(self.data_ptr, at: i as u64) == delim { parts += 1 }
        }
        parts
    }

    /// Returns `true` when the contents match `other` (of length `other_len`) byte-for-byte.
    pub fun equals_str(self, _ other: Str, len other_len: usize) -> bool {
        if self.len != other_len { return false }
        for i in 0..other_len {
            if RawBuf.load_u8(self.data_ptr, at: i as u64) != RawBuf.str_byte(other, at: i as u64) {
                return false
            }
        }
        true
    }

    /// Consumes this linear [[String]] and frees its heap buffer if allocated.
    pub fun release(move self) {
        if self.data_ptr != 0 { RawBuf.free(self.data_ptr) }
    }
}

suite "First-Class UTF-8 String" {
    throws test "String formatting, capacity init, equality, zero-copy .utf8, Array(s), Array(s.utf8) & [...s]" {
        var s: String = "port="
        try s.push_u64(8080)
        try s.push_str(",workers=", len: 9)
        try s.push_u64(16)
        let b0: u8 = try s.byte_at(at: 0)
        var commas: usize = 0
        for ch in s { if ch == 44 { commas = commas +% 1 } }

        var reserved = String(capacity: 64)
        reserved.append(65)

        let hello: String = "Hello"
        let hello2: String = "Hello"
        let raw_span: Span<u8> = "Hello"
        let utf8_view: Span<u8> = hello.utf8
        let mid_slice: Span<u8> = hello.utf8[1..4]
        let [first_b, ...rest_b] = "Hello"

        let a1 = Array(hello)
        let a2 = Array(hello.utf8)
        let a3 = [...hello]
        let a4 = [60, ...hello, 62]
        let rebuilt = String(a1)

        s.byte_len() == 20 && s.count() == 20 && s[0] == 112 && commas == 1
            && reserved.capacity() >= 64 && reserved[0] == 65
            && s.equals_str("port=8080,workers=16", len: 20)
            && s.contains_byte(44) && s.count_splits(by: 44) == 2 && b0 == 112
            && hello == hello2 && hello != s
            && raw_span.len == 5 && raw_span[0] == 72 && raw_span[4] == 111
            && utf8_view.len == 5 && utf8_view[0] == 72
            && mid_slice.len == 3 && mid_slice[0] == 101 && mid_slice[2] == 108
            && first_b == 72 && rest_b.len == 4 && rest_b[0] == 101
            && a1.count() == 5 && a1[0] == 72 && a1[4] == 111
            && a2.count() == 5 && a2[1] == 101
            && a3.count() == 5 && a3[2] == 108
            && a4.count() == 7 && a4[0] == 60 && a4[1] == 72 && a4[6] == 62
            && rebuilt == hello
    }
}
