/// First-class linear auto-growing UTF-8 `String` (`stdlib/text/string.al`).
///
/// Conforms to `MutableCollection`, `Equatable`, `ExpressibleByStringLiteral`, and
/// `ExpressibleByArrayLiteral`. Supports zero-alloc `String.empty` / `String()` / `.()`,
/// `var s: String = "Hello"`, zero-copy `s.utf8` (`Span<u8>`), `Array(s)`, `Array(s.utf8)`,
/// `[...s]`, `String(bytes)`, `s == other`, `s[i]`, `for b in s`, and automatic RAII cleanup.
mod al.std.text.string

use al.std.core.ops
use al.std.core.literals
use al.std.collections.sequence
use al.std.collections.array

/// Typed error domain for linear heap-growing [[String]] operations.
pub enum StringError {
    case allocationFailed
    case indexOutOfBounds(usize)
}

/// Linear auto-growing NUL-terminated UTF-8 string (`String`) backed by `realloc`.
pub linear struct String: RandomAccessCollection, MutableCollection, Equatable, EmptyInitializable, CapacityInitializable, Releasable, ExpressibleByStringLiteral, ExpressibleByArrayLiteral {
    type Element = u8
    type ArrayLiteralElement = u8
    var dataPtr: u64
    var byteCount: usize
    var byteCapacity: usize

    /// Creates an empty [[String]] with zero heap allocation (`String.empty()`, `String.empty`, `String()`, `.()`).
    pub fun empty() -> String
    spec {
        ensures result.byteCount == 0
        ensures result.byteCapacity == 0
    } {
        String(dataPtr: 0, byteCount: 0, byteCapacity: 0)
    }

    /// Creates an empty [[String]] pre-allocated for at least `capacity` bytes (`var s = String(capacity: 64)`).
    pub fun create(capacity: usize) -> String
    spec { ensures result.byteCount == 0 } {
        if capacity > 1_000_000_000 { return String(dataPtr: 0, byteCount: 0, byteCapacity: 0) }
        let initialCapacity: usize = capacity < 16 ? 16 : capacity
        let ptr: u64 = RawBuf.alloc(bytes: (initialCapacity + 1) as u64)
        if ptr == 0 { return String(dataPtr: 0, byteCount: 0, byteCapacity: 0) }
        RawBuf.store_u8(ptr, at: 0, 0)
        String(dataPtr: ptr, byteCount: 0, byteCapacity: initialCapacity)
    }

    /// Initializes a linear [[String]] directly from a string literal (`var s: String = "Hello"`).
    pub fun fromStringLiteral(_ text: Str) -> String {
        var n: usize = 0
        for RawBuf.str_byte(text, at: n as u64) != 0 limit 1_000_000 { n = n +% 1 }
        let initialCapacity: usize = n < 15 ? 16 : (n +% 1)
        let ptr: u64 = RawBuf.alloc(bytes: initialCapacity as u64)
        if ptr == 0 { return String(dataPtr: 0, byteCount: 0, byteCapacity: 0) }
        for i in 0..n { RawBuf.store_u8(ptr, at: i as u64, RawBuf.str_byte(text, at: i as u64)) }
        RawBuf.store_u8(ptr, at: n as u64, 0)
        String(dataPtr: ptr, byteCount: n, byteCapacity: initialCapacity)
    }

    /// Allocates an empty linear [[String]] with initial capacity `initialCapacity` bytes.
    pub fun create(initialCapacity: usize) throws(StringError) -> String
    spec {
        requires initialCapacity <= 1_000_000_000
        ensures  result.byteCount == 0
    } {
        let actualCapacity: usize = initialCapacity < 16 ? 16 : initialCapacity
        let ptr: u64 = RawBuf.alloc(bytes: (actualCapacity + 1) as u64)
        if ptr == 0 { throw .allocationFailed }
        RawBuf.store_u8(ptr, at: 0, 0)
        String(dataPtr: ptr, byteCount: 0, byteCapacity: actualCapacity)
    }

    /// Returns the UTF-8 byte count (excluding trailing NUL terminator).
    pub fun count(self) -> usize
    spec { ensures result == self.byteCount } { self.byteCount }

    /// Returns `true` when this [[String]] contains zero UTF-8 bytes.
    pub fun isEmpty(self) -> bool
    spec { ensures result == (self.byteCount == 0) } { self.byteCount == 0 }

    /// Returns the currently allocated byte capacity.
    pub fun capacity(self) -> usize
    spec { ensures result == self.byteCapacity } { self.byteCapacity }

    /// `Collection` byte subscript getter (`string[index]`).
    pub subscript(self, _ index: usize) -> u8 {
        index < self.byteCount && self.dataPtr != 0 ? RawBuf.load_u8(self.dataPtr, at: index as u64) : 0
    }

    /// `MutableCollection` byte subscript setter (`string[index] = byte`).
    pub subscript(mut self, _ index: usize, _ value: u8) {
        if index < self.byteCount && self.dataPtr != 0 { RawBuf.store_u8(self.dataPtr, at: index as u64, value) }
    }

    /// `Equatable` byte-for-byte equality (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: String) -> bool {
        if self.byteCount != other.byteCount { return false }
        for i in 0..self.byteCount {
            if RawBuf.load_u8(self.dataPtr, at: i as u64) != RawBuf.load_u8(other.dataPtr, at: i as u64) {
                return false
            }
        }
        true
    }

    private fun growTo(mut self, minCapacity: usize) -> bool {
        if minCapacity > 1_000_000_000 { return false }
        var nextCapacity: usize = self.byteCapacity < 16 ? 16 : (self.byteCapacity > 1_000_000_000 ? 1_000_000_000 : self.byteCapacity)
        for nextCapacity < minCapacity
        invariant nextCapacity >= 16 && nextCapacity <= 1_000_000_000
        limit 32 {
            nextCapacity = nextCapacity >= 500_000_000 ? 1_000_000_000 : (nextCapacity * 2)
        }
        let bytes: u64 = (nextCapacity + 1) as u64
        let next: u64 = self.dataPtr == 0 ? RawBuf.alloc(bytes: bytes) : RawBuf.realloc(self.dataPtr, bytes: bytes)
        if next == 0 { return false }
        self.dataPtr = next
        self.byteCapacity = nextCapacity
        true
    }

    private fun ensureCapacity(mut self, extra: usize) throws(StringError) {
        if extra > 1_000_000_000 { throw .allocationFailed }
        if self.byteCount > 1_000_000_000 - extra { throw .allocationFailed }
        let needed: usize = self.byteCount + extra
        if needed <= self.byteCapacity && self.dataPtr != 0 { return }
        if !self.growTo(minCapacity: needed) { throw .allocationFailed }
    }

    /// `ExpressibleByArrayLiteral` non-throwing byte append (`string.append(byte)`).
    pub fun append(mut self, _ byte: u8) {
        if self.byteCount >= 1_000_000_000 { return }
        let needed: usize = self.byteCount + 1
        if (needed > self.byteCapacity || self.dataPtr == 0) && !self.growTo(minCapacity: needed) { return }
        RawBuf.store_u8(self.dataPtr, at: self.byteCount as u64, byte)
        self.byteCount = needed
        RawBuf.store_u8(self.dataPtr, at: self.byteCount as u64, 0)
    }

    /// Appends a single byte and keeps the buffer NUL-terminated.
    pub fun pushByte(mut self, _ byte: u8) throws(StringError) {
        try self.ensureCapacity(extra: 1)
        RawBuf.store_u8(self.dataPtr, at: self.byteCount as u64, byte)
        self.byteCount = self.byteCount +% 1
        RawBuf.store_u8(self.dataPtr, at: self.byteCount as u64, 0)
    }

    /// Appends `length` bytes from a `Str` literal.
    pub fun pushString(mut self, _ text: Str, count length: usize) throws(StringError) {
        try self.ensureCapacity(extra: length)
        for i in 0..length {
            let ch: u8 = RawBuf.str_byte(text, at: i as u64)
            RawBuf.store_u8(self.dataPtr, at: (self.byteCount +% i) as u64, ch)
        }
        self.byteCount = self.byteCount +% length
        RawBuf.store_u8(self.dataPtr, at: self.byteCount as u64, 0)
    }

    /// Formats an unsigned 64-bit integer in base-10 and appends it to this [[String]].
    pub fun pushU64(mut self, _ value: u64) throws(StringError) {
        if value == 0 {
            try self.pushByte(48)
            return
        }
        var digits = Span<u8>(capacity: 24)
        var n: u64 = value
        var digitCount: usize = 0
        for n > 0 && digitCount < 24 limit 24 - digitCount invariant digitCount <= 24 {
            digits[digitCount] = (48 + ((n % 10) as u8))
            n = n / 10
            digitCount += 1
        }
        try self.ensureCapacity(extra: digitCount)
        for i in 0..digitCount {
            let index: usize = digitCount - 1 - i
            if index < digits.count {
                let d: u8 = digits[index]
                RawBuf.store_u8(self.dataPtr, at: (self.byteCount +% i) as u64, d)
            }
        }
        self.byteCount = self.byteCount +% digitCount
        RawBuf.store_u8(self.dataPtr, at: self.byteCount as u64, 0)
    }

    /// Returns the byte at `index`, throwing `StringError.indexOutOfBounds(index)` if out of range.
    pub fun byteAt(self, at index: usize) throws(StringError) -> u8 {
        if index >= self.byteCount { throw .indexOutOfBounds(index) }
        RawBuf.load_u8(self.dataPtr, at: index as u64)
    }

    /// Returns `true` when `needle` occurs at least once in this [[String]].
    pub fun containsByte(self, _ needle: u8) -> bool {
        for i in 0..self.byteCount {
            if RawBuf.load_u8(self.dataPtr, at: i as u64) == needle { return true }
        }
        false
    }

    /// Counts how many segments are produced by splitting on `delimiter` (`1 + occurrences`).
    pub fun countSplits(self, by delimiter: u8) -> usize {
        var parts: usize = 1
        for i in 0..self.byteCount {
            if RawBuf.load_u8(self.dataPtr, at: i as u64) == delimiter { parts = parts +% 1 }
        }
        parts
    }

    /// Returns `true` when the contents match `other` (of length `otherCount`) byte-for-byte.
    pub fun equalsString(self, _ other: Str, count otherCount: usize) -> bool {
        if self.byteCount != otherCount { return false }
        for i in 0..otherCount {
            if RawBuf.load_u8(self.dataPtr, at: i as u64) != RawBuf.str_byte(other, at: i as u64) {
                return false
            }
        }
        true
    }

    /// Consumes this linear [[String]] and frees its heap buffer if allocated.
    pub fun release(move self) {
        if self.dataPtr != 0 { RawBuf.free(self.dataPtr) }
    }
}

suite "First-Class UTF-8 String" {
    throws test "String formatting, capacity init, equality, zero-copy .utf8, Array(s), Array(s.utf8) & [...s]" {
        var s: String = "port="
        try s.pushU64(8080)
        try s.pushString(",workers=", count: 9)
        try s.pushU64(16)
        let firstByte: u8 = try s.byteAt(at: 0)
        var commas: usize = 0
        for ch in s { if ch == 44 { commas = commas +% 1 } }

        var reserved = String(capacity: 64)
        reserved.append(65)

        let hello: String = "Hello"
        let hello2: String = "Hello"
        let rawSpan: Span<u8> = "Hello"
        let utf8View: Span<u8> = hello.utf8
        let middleSlice: Span<u8> = hello.utf8[1..4]
        let [firstChar, ...remainingChars] = "Hello"

        let a1 = Array(hello)
        let a2 = Array(hello.utf8)
        let a3 = [...hello]
        let a4 = [60, ...hello, 62]
        let rebuilt = String(a1)

        s.count == 20 && !s.isEmpty && s[0] == 112 && commas == 1
            && reserved.capacity >= 64 && reserved[0] == 65
            && s.equalsString("port=8080,workers=16", count: 20)
            && s.containsByte(44) && s.countSplits(by: 44) == 2 && firstByte == 112
            && hello == hello2 && hello != s
            && rawSpan.count == 5 && rawSpan[0] == 72 && rawSpan[4] == 111
            && utf8View.count == 5 && utf8View[0] == 72
            && middleSlice.count == 3 && middleSlice[0] == 101 && middleSlice[2] == 108
            && firstChar == 72 && remainingChars.count == 4 && remainingChars[0] == 101
            && a1.count == 5 && a1[0] == 72 && a1[4] == 111
            && a2.count == 5 && a2[1] == 101
            && a3.count == 5 && a3[2] == 108
            && a4.count == 7 && a4[0] == 60 && a4[1] == 72 && a4[6] == 62
            && rebuilt == hello
    }
}
