mod al.std.text.string_buf

use al.std.core.literals
use al.std.collections.sequence

/// Typed error domain for linear heap-growing [[StringBuf]] operations.
pub enum StringError {
    case allocation_failed
    case index_out_of_bounds(usize)
}

/// Linear auto-growing UTF-8 string builder (`StringBuf`) backed by `realloc`.
///
/// Supports byte/string appending, unsigned integer decimal formatting (`push_u64`),
/// delimiter split counting, and exact comparison — with compile-time linear cleanup via `defer { s.release() }`.
pub linear struct StringBuf: MutableCollection, ExpressibleByStringLiteral {
    type Element = u8
    var data_ptr: u64
    var len: usize
    var cap: usize

    /// Initializes a linear [[StringBuf]] directly from a string literal (`var s: StringBuf = "hello"`).
    pub fun from_string_literal(_ text: Str) -> StringBuf {
        var n: usize = 0
        for RawBuf.str_byte(text, at: n as u64) != 0 limit 65_536 { n += 1 }
        let cap: usize = n < 16 ? 16 : n
        let ptr: u64 = RawBuf.alloc(bytes: cap as u64)
        if ptr == 0 { return StringBuf(data_ptr: 0, len: 0, cap: 0) }
        for i in 0..n { RawBuf.store_u8(ptr, at: i as u64, RawBuf.str_byte(text, at: i as u64)) }
        StringBuf(data_ptr: ptr, len: n, cap: cap)
    }

    /// Allocates an empty linear [[StringBuf]] with initial capacity `initial_cap` bytes.
    pub fun create(initial_cap: usize) throws(StringError) -> StringBuf
    spec {
        ensures result.len == 0
        ensures result.cap >= 16
    } {
        let cap: usize = initial_cap < 16 ? 16 : initial_cap
        let ptr: u64 = RawBuf.alloc(bytes: cap as u64)
        if ptr == 0 { throw StringError.allocation_failed }
        StringBuf(data_ptr: ptr, len: 0, cap: cap)
    }

    pub fun byte_len(self) -> usize
    spec { ensures result == self.len } { self.len }

    /// `Collection` element count (`byte_len`).
    pub fun count(self) -> usize
    spec { ensures result == self.len } { self.len }

    /// `Collection` byte subscript getter (`sb[idx]`).
    pub subscript(self, _ idx: usize) -> u8 {
        idx < self.len ? RawBuf.load_u8(self.data_ptr, at: idx as u64) : 0
    }

    /// `MutableCollection` byte subscript setter (`sb[idx] = b`).
    pub subscript(mut self, _ idx: usize, _ val: u8) {
        if idx < self.len { RawBuf.store_u8(self.data_ptr, at: idx as u64, val) }
    }

    private fun ensure_capacity(mut self, extra: usize) throws(StringError) {
        if self.len >= 1_000_000_000 || extra >= 1_000_000_000 { throw StringError.allocation_failed }
        let needed: usize = self.len + extra + 1
        if needed <= self.cap { return }
        var new_cap: usize = self.cap < 16 ? 16 : self.cap
        for new_cap < needed limit 32 {
            new_cap = new_cap *% 2
        }
        let next_ptr: u64 = RawBuf.realloc(self.data_ptr, bytes: new_cap as u64)
        if next_ptr == 0 { throw StringError.allocation_failed }
        self.data_ptr = next_ptr
        self.cap = new_cap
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
            RawBuf.store_u8(self.data_ptr, at: (self.len + i) as u64, ch)
        }
        self.len += str_len
        RawBuf.store_u8(self.data_ptr, at: self.len as u64, 0)
    }

    /// Formats an unsigned 64-bit integer in base-10 and appends it to this [[StringBuf]].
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
        if index >= self.len { throw StringError.index_out_of_bounds(index) }
        RawBuf.load_u8(self.data_ptr, at: index as u64)
    }

    /// Returns `true` when `needle` occurs at least once in this buffer.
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

    /// Consumes this linear [[StringBuf]] and frees its heap buffer.
    pub fun release(move self) {
        if self.data_ptr != 0 { RawBuf.free(self.data_ptr) }
    }
}

suite "Linear Heap-Growing UTF-8 StringBuf" {
    throws test "StringBuf formats text + u64, auto-grows, splits & compares byte-for-byte" {
        var sb: StringBuf = "port="
        defer { sb.release() }
        try sb.push_u64(8080)
        try sb.push_str(",workers=", len: 9)
        try sb.push_u64(16)
        let b0: u8 = try sb.byte_at(at: 0)
        var commas: usize = 0
        for ch in sb { if ch == 44 { commas = commas +% 1 } }
        sb.byte_len() == 20
            && sb.count() == 20
            && sb[0] == 112
            && commas == 1
            && sb.equals_str("port=8080,workers=16", len: 20)
            && sb.contains_byte(44)
            && sb.count_splits(by: 44) == 2
            && b0 == 112
    }
}
