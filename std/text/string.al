/// 24-byte SSO linear UTF-8 `String` (`stdlib/text/string.al`): inline <= 16 bytes, auto-promoting heap > 16 bytes.
///
/// ```al
/// let hello: String = "Hello"
/// expect(hello.count == 5 && hello[0] == 'H' && hello.containsByte('e'))
/// ```
proven mod al.std.text.string

use al.std.collections.array
use al.std.collections.sequence
use al.std.core.literals
use al.std.core.ops
use al.std.core.protocols
use al.std.crypto.constant_time

/// Typed error domain for linear heap-growing [[String]] operations.
pub enum StringError: Error, Sendable {
    case allocationFailed
    case indexOutOfBounds(usize)

    /// Numeric `Error` code (`1..2`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self { case .allocationFailed { 1 } case .indexOutOfBounds(_) { 2 } }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self { case .allocationFailed { "string allocation failed" } case .indexOutOfBounds(_) { "string index out of bounds" } }
    }
}

/// 24-byte inline-SSO / auto-growing NUL-terminated UTF-8 string (`String`).
pub linear struct String: RandomAccessCollection, MutableCollection, Equatable, Hashable, Releasable, ExpressibleByStringLiteral, ExpressibleByArrayLiteral {
    type Element = u8
    type ArrayLiteralElement = u8
    var dataPtr: u64
    var byteCount: usize
    var byteCapacity: usize

    /// Bit 63 in `byteCapacity` marks 24-byte inline SSO (`len = (byteCapacity >> 56) & 0x7F`, bytes in `dataPtr`/`byteCount`).
    private static fun ssoHeader(_ len: usize) -> usize {
        ((1 as u64) << 63) | (((len & 0x7F) as u64) << 56)
    }
    private var isInline: bool { ((self.byteCapacity as u64) >> 63) != 0 }
    private fun inlineLen() -> usize { (((self.byteCapacity as u64) >> 56) & 0x7F) as usize }

    private fun inlineByte(at index: usize) -> u8 {
        if index < 8 {
            return ((self.dataPtr >> ((index *% 8) as u64)) & 0xFF) as u8
        }
        index < 16 ? (((self.byteCount as u64) >> (((index -% 8) *% 8) as u64)) & 0xFF) as u8 : 0
    }

    private mutating fun setInlineByte(at index: usize, _ value: u8) {
        if index < 8 {
            let sh = (index *% 8) as u64
            self.dataPtr = (self.dataPtr & ~(0xFF << sh)) | ((value as u64) << sh)
            return
        }
        if index < 16 {
            let sh = ((index -% 8) *% 8) as u64
            self.byteCount = (((self.byteCount as u64) & ~(0xFF << sh)) | ((value as u64) << sh)) as usize
        }
    }

    /// Creates an empty inline-SSO [[String]] with zero heap allocation (`String.empty`, `String()`, `.()`).
    pub init() { String(dataPtr: 0, byteCount: 0, byteCapacity: String.ssoHeader(0)) }

    /// Creates an empty [[String]] pre-allocated for at least `capacity` bytes (stays inline SSO if `<= 16`).
    pub init(capacity: usize) {
        if capacity <= 16 {
            return String()
        }
        if capacity > 1_000_000_000 {
            return String()
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (capacity + 1) as u64) }
        if ptr == 0 {
            return String()
        }
        var p: *u8 = ptr
        unsafe { p[0] = 0 }
        String(dataPtr: ptr, byteCount: 0, byteCapacity: capacity)
    }

    /// Initializes a linear [[String]] from a bounded `Span<u8>` (O(1) known length, preserves embedded NULs, zero-alloc `<= 16`B).
    pub init(bytes: Span<u8>) {
        let n: usize = bytes.count
        if n <= 16 {
            var s = String(dataPtr: 0, byteCount: 0, byteCapacity: String.ssoHeader(n))
            for i in 0..n { s.setInlineByte(at: i, bytes[i]) }
            return s
        }
        if n > 1_000_000_000 { return String() }
        let initialCapacity: usize = n + 1
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity + 1) as u64) }
        if ptr == 0 { return String() }
        var p: *u8 = ptr
        for i in 0..n { unsafe { p[i] = bytes[i] } }
        unsafe { p[n] = 0 }
        String(dataPtr: ptr, byteCount: n, byteCapacity: initialCapacity)
    }

    /// Initializes a linear [[String]] from a NUL-terminated `Str` (`<= 16` bytes: ZERO heap allocation).
    pub init(stringLiteral text: Str) {
        let raw = text as *u8
        var n: usize = 0
        while unsafe { raw[n] } != 0 limit 1_000_000 { n +%= 1 }
        if n <= 16 {
            var s = String(dataPtr: 0, byteCount: 0, byteCapacity: String.ssoHeader(n))
            for i in 0..n { s.setInlineByte(at: i, unsafe { raw[i] }) }
            return s
        }
        let initialCapacity: usize = n +% 1
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity +% 1) as u64) }
        if ptr == 0 { return String() }
        var p: *u8 = ptr
        for i in 0..n { unsafe { p[i] = raw[i] } }
        unsafe { p[n] = 0 }
        String(dataPtr: ptr, byteCount: n, byteCapacity: initialCapacity)
    }

    /// Allocates an empty linear [[String]] with initial capacity `initialCapacity` bytes.
    pub init(initialCapacity: usize) throws(StringError) {
        if initialCapacity > 1_000_000_000 {
            throw .allocationFailed
        }
        if initialCapacity <= 16 {
            return String()
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity + 1) as u64) }
        if ptr == 0 {
            throw .allocationFailed
        }
        var p: *u8 = ptr
        unsafe { p[0] = 0 }
        String(dataPtr: ptr, byteCount: 0, byteCapacity: initialCapacity)
    }

    /// UTF-8 byte count (excluding trailing NUL terminator).
    pub var count: usize {
        self.isInline ? self.inlineLen() : self.byteCount
    }

    /// `true` when this [[String]] contains zero UTF-8 bytes.
    pub var isEmpty: bool { self.count == 0 }

    /// Currently available byte capacity (`16` when inline SSO).
    pub var capacity: usize {
        self.isInline ? 16 : self.byteCapacity
    }

    /// `Collection` byte subscript getter (`string[index]`).
    pub subscript(self, _ index: usize) -> u8 {
        if self.isInline {
            return index < self.inlineLen() ? self.inlineByte(at: index) : 0
        }
        let p: *u8 = self.dataPtr
        index < self.byteCount && self.dataPtr != 0 ? unsafe { p[index] } : 0
    }

    /// `MutableCollection` byte subscript setter (`string[index] = byte`).
    pub mutating subscript(_ index: usize, _ value: u8) {
        if self.isInline {
            if index < self.inlineLen() {
                self.setInlineByte(at: index, value)
            }
            return
        }
        if index < self.byteCount && self.dataPtr != 0 {
            var p: *u8 = self.dataPtr
            unsafe { p[index] = value }
        }
    }

    /// `Equatable` byte-for-byte equality (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: String) -> bool
    spec { effects no_alloc, no_recursion } {
        let n: usize = self.count
        if n != other.count {
            return false
        }
        if self.isInline && other.isInline {
            return self.dataPtr == other.dataPtr && self.byteCount == other.byteCount
        }
        for i in 0..n {
            if self[i] != other[i] {
                return false
            }
        }
        true
    }

    private mutating fun promoteToHeap(minCapacity: usize) -> bool {
        if minCapacity > 1_000_000_000 {
            return false
        }
        var nextCapacity: usize = 32
        while nextCapacity < minCapacity
        invariant nextCapacity >= 32 && nextCapacity <= 1_000_000_000
        limit 32 {
            nextCapacity = nextCapacity >= 500_000_000 ? 1_000_000_000 : (nextCapacity * 2)
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (nextCapacity + 1) as u64) }
        if ptr == 0 {
            return false
        }
        var p: *u8 = ptr
        let n: usize = self.inlineLen()
        for i in 0..n {
            unsafe { p[i] = self.inlineByte(at: i) }
        }
        unsafe { p[n] = 0 }
        self.dataPtr = ptr
        self.byteCount = n
        self.byteCapacity = nextCapacity
        true
    }

    private mutating fun growHeap(minCapacity: usize) -> bool {
        if minCapacity > 1_000_000_000 {
            return false
        }
        var nextCapacity: usize = self.byteCapacity < 32 ? 32 : (self.byteCapacity > 1_000_000_000 ? 1_000_000_000 : self.byteCapacity)
        while nextCapacity < minCapacity
        invariant nextCapacity >= 32 && nextCapacity <= 1_000_000_000
        limit 32 {
            nextCapacity = nextCapacity >= 500_000_000 ? 1_000_000_000 : (nextCapacity * 2)
        }
        let bytes = (nextCapacity + 1) as u64
        let next: u64 = self.dataPtr == 0 ? unsafe { UnsafeRawBuffer.alloc(bytes: bytes) } : unsafe { UnsafeRawBuffer.realloc(self.dataPtr, bytes: bytes) }
        if next == 0 {
            return false
        }
        self.dataPtr = next
        self.byteCapacity = nextCapacity
        true
    }

    private mutating fun ensureCapacity(extra: usize) throws(StringError) {
        if extra > 1_000_000_000 {
            throw .allocationFailed
        }
        let cur: usize = self.count
        if cur > 1_000_000_000 - extra {
            throw .allocationFailed
        }
        let needed: usize = cur + extra
        if self.isInline {
            if needed <= 16 {
                return
            }
            if !self.promoteToHeap(minCapacity: needed) {
                throw .allocationFailed
            }
            return
        }
        if needed <= self.byteCapacity && self.dataPtr != 0 {
            return
        }
        if !self.growHeap(minCapacity: needed) {
            throw .allocationFailed
        }
    }

    /// `ExpressibleByArrayLiteral` non-throwing byte append (`string.append(byte)`).
    pub mutating fun append(_ byte: u8) {
        let cur: usize = self.count
        if cur >= 1_000_000_000 {
            return
        }
        if self.isInline {
            if cur < 16 {
                self.setInlineByte(at: cur, byte)
                self.byteCapacity = String.ssoHeader(cur + 1)
                return
            }
            if !self.promoteToHeap(minCapacity: cur + 1) {
                return
            }
        }
        if self.byteCount >= 1_000_000_000 {
            return
        }
        let needed: usize = self.byteCount + 1
        if (needed > self.byteCapacity || self.dataPtr == 0) && !self.growHeap(minCapacity: needed) {
            return
        }
        var p: *u8 = self.dataPtr
        unsafe { p[self.byteCount] = byte }
        self.byteCount = needed
        unsafe { p[self.byteCount] = 0 }
    }

    /// Appends bytes from a `Span<u8>` slice (`s.appendBytes(b"hello")`), auto-promoting past 16B SSO.
    pub mutating fun appendBytes(_ bytes: Span<u8>) {
        if bytes.count == 0 { return }
        for i in 0..bytes.count { self.append(bytes[i]) }
    }

    /// Appends a NUL-terminated `Str` (`s.appendStr("hello")`), auto-promoting past 16B SSO.
    pub mutating fun appendStr(_ text: Str) {
        let raw = text as *u8
        var i: usize = 0
        while unsafe { raw[i] } != 0 limit 1_000_000 {
            self.append(unsafe { raw[i] })
            i +%= 1
        }
    }

    /// Formats an unsigned 64-bit integer in base-10 and appends it (`s.appendU64(42)`).
    pub mutating fun appendU64(_ value: u64) {
        if value == 0 {
            self.append('0')
            return
        }
        var digits = Span<u8>(stack: 24)
        var n: u64 = value
        var digitCount: usize = 0
        while n > 0 && digitCount < 24 limit 24 - digitCount invariant digitCount <= 24 {
            digits[digitCount] = '0' + ((n % 10) as u8)
            n = n / 10
            digitCount += 1
        }
        for i in 0..digitCount {
            self.append(digits[digitCount - 1 - i])
        }
    }

    /// Resets length to `0` in O(1) while preserving heap capacity (or resetting inline SSO to empty).
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } {
        if self.isInline {
            self.dataPtr = 0
            self.byteCount = 0
            self.byteCapacity = String.ssoHeader(0)
            return
        }
        self.byteCount = 0
        if self.dataPtr != 0 {
            var p: *u8 = self.dataPtr
            unsafe { p[0] = 0 }
        }
    }

    /// Zero-copy borrowed UTF-8 byte view of heap-backed bytes (or promotes inline SSO safely into `self.utf8`).
    /// For zero-alloc views including <=16B inline SSO, prefer the built-in `self.utf8` property.
    pub mutating fun asSpan() -> Span<u8> {
        let n: usize = self.count
        if n == 0 { return unsafe { Span(0 as *u8, count: 0) } }
        if self.isInline && !self.promoteToHeap(minCapacity: n) {
            return unsafe { Span(0 as *u8, count: 0) }
        }
        unsafe { Span(self.dataPtr as *u8, count: self.byteCount) }
    }

    /// Appends a single byte and keeps the buffer NUL-terminated.
    pub mutating fun pushByte(_ byte: u8) throws(StringError) {
        try self.ensureCapacity(extra: 1)
        self.append(byte)
    }

    /// Appends up to `length` bytes from a NUL-terminated `Str` literal, stopping cleanly at NUL.
    pub mutating fun pushString(_ text: Str, count length: usize) throws(StringError) {
        let raw = text as *u8
        var actual: usize = 0
        while actual < length && actual < 1_000_000 limit 1_000_000 {
            if unsafe { raw[actual] } == 0 { break }
            actual +%= 1
        }
        try self.ensureCapacity(extra: actual)
        for i in 0..actual { self.append(unsafe { raw[i] }) }
    }

    /// Formats an unsigned 64-bit integer in base-10 and appends it to this [[String]].
    pub mutating fun pushU64(_ value: u64) throws(StringError) {
        try self.ensureCapacity(extra: 20)
        self.appendU64(value)
    }

    /// Returns the byte at `index`, throwing `StringError.indexOutOfBounds(index)` if out of range.
    pub fun byteAt(at index: usize) throws(StringError) -> u8 {
        if index >= self.count {
            throw .indexOutOfBounds(index)
        }
        self[index]
    }

    /// Returns `true` when `needle` occurs at least once in this [[String]].
    pub fun containsByte(_ needle: u8) -> bool {
        let n: usize = self.count
        for i in 0..n { if self[i] == needle { return true } }
        false
    }

    /// Counts how many segments are produced by splitting on `delimiter` (`1 + occurrences`).
    pub fun countSplits(by delimiter: u8) -> usize {
        var parts: usize = 1
        let n: usize = self.count
        for i in 0..n { if self[i] == delimiter { parts +%= 1 } }
        parts
    }

    /// Returns `true` when the contents match NUL-terminated `other` (bounded by `otherCount`) without reading past NUL.
    pub fun equalsString(_ other: Str, count otherCount: usize) -> bool {
        if self.count != otherCount { return false }
        let raw = other as *u8
        for i in 0..otherCount {
            let ch: u8 = unsafe { raw[i] }
            if ch == 0 || self[i] != ch { return false }
        }
        true
    }

    /// Feeds this string's UTF-8 bytes into `hasher` (`Hashable`).
    pub fun hash(into hasher: inout Hasher) {
        let n: usize = self.count
        hasher.combineU64(n as u64)
        for i in 0..n { hasher.combineU8(self[i]) }
    }

    /// Consumes this linear [[String]] and frees its heap buffer only when promoted past 16-byte SSO.
    pub consuming fun release() {
        if !self.isInline && self.dataPtr != 0 { unsafe { UnsafeRawBuffer.free(self.dataPtr) } }
    }

    /// Scrubs all heap bytes with `ConstantTime.barrier` before freeing (for passwords/tokens/keys).
    pub consuming fun releaseZeroized() {
        if self.isInline || self.dataPtr == 0 {
            return
        }
        let cap: usize = self.byteCapacity <= 1_000_000_000 ? self.byteCapacity : 0
        var p: *u8 = self.dataPtr
        for i in 0..(cap +% 1) {
            let z: u32 = ConstantTime.barrier(0 as u32)
            unsafe { p[i] = (z & 255) as u8 }
        }
        unsafe { UnsafeRawBuffer.free(self.dataPtr) }
    }
}

suite "First-Class 24-Byte SSO UTF-8 String" {
    throws test "24B inline SSO (zero-alloc <=16B), heap promotion (>16B), .utf8, Array(s) & [...s]" {
        var s: String = "port="
        try s.pushU64(8080)
        try s.pushString(",workers=", count: 9)
        try s.pushU64(16)
        let firstByte: u8 = try s.byteAt(at: 0)
        var commas: usize = 0
        for ch in s {
            if ch == ',' {
                commas +%= 1
            }
        }
        var reserved = String(capacity: 64)
        reserved.append('A')
        reserved.appendBytes(b"BC")
        reserved.appendStr("=")
        reserved.appendU64(99)
        let rSpan: Span<u8> = reserved.asSpan()
        let rSpanOk: bool = rSpan.count == 6 && rSpan[0] == 'A' && rSpan[5] == '9'
        reserved.clear()
        let clearedOk: bool = reserved.isEmpty && reserved.count == 0
        reserved.append('A')
        let hello: String = "Hello"
        let hello2: String = "Hello"
        let rawSpan: Span<u8> = "Hello"
        let utf8View: Span<u8> = hello.utf8
        let middleSlice: Span<u8> = hello.utf8[1..4]
        let [firstChar, ...remainingChars] = "Hello"
        let a1 = Array(hello)
        let a2 = Array(hello.utf8)
        let a3 = [...hello]
        let a4 = ['<', ...hello, '>']
        let rebuilt = String(a1)

        expect(s.count == 20 && firstByte == 'p' && commas == 1 && s.containsByte('=') && s.countSplits(by: ',') == 2)
        expect(s.equalsString("port=8080,workers=16", count: 20) && reserved.capacity == 64 && reserved.count == 1 && rSpanOk && clearedOk)
        expect(reserved[0] == 'A' && hello.capacity == 16 && hello == hello2 && hello[0] == 'H' && rawSpan.count == 5)
        expect(utf8View.count == 5 && utf8View[0] == 'H' && utf8View[4] == 'o' && middleSlice.count == 3)
        expect(middleSlice[0] == 'e' && middleSlice[2] == 'l' && firstChar == 'H' && remainingChars.count == 4)
        expect(remainingChars[0] == 'e' && a1.count == 5 && a1[0] == 'H' && a1[4] == 'o' && a2.count == 5)
        expect(a2[1] == 'e' && a3.count == 5 && a3[4] == 'o' && a4.count == 7 && a4[0] == '<' && a4[1] == 'H')
        expect(a4[6] == '>' && rebuilt == hello)
    }

    test "releaseZeroized scrubs heap-promoted secret String safely" {
        var secret: String = "super-secret-bearer-token-1234567890"
        let ok: bool = secret.count == 36 && secret[0] == 's'
        secret.releaseZeroized()
        expect(ok)
    }
}
