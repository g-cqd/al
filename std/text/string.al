// style:disable:file lint file_length -- linear SSO String + zeroized teardown and tests
/// 24-byte SSO linear UTF-8 `String` (`stdlib/text/string.al`): inline <= 16 bytes, auto-promoting heap > 16 bytes.
mod al.std.text.string

use al.std.collections.array
use al.std.collections.sequence
use al.std.core.literals
use al.std.core.ops
use al.std.crypto.constant_time

/// Typed error domain for linear heap-growing [[String]] operations.
pub enum StringError: Sendable {
    case allocationFailed
    case indexOutOfBounds(usize)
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
    private fun isInline() -> bool { ((self.byteCapacity as u64) >> 63) != 0 }
    private fun inlineLen() -> usize { (((self.byteCapacity as u64) >> 56) & 0x7F) as usize }

    private fun inlineByte(at index: usize) -> u8 {
        if index < 8 {
            return ((self.dataPtr >> ((index *% 8) as u64)) & 0xFF) as u8
        }
        index < 16 ? (((self.byteCount as u64) >> (((index -% 8) *% 8) as u64)) & 0xFF) as u8 : 0
    }

    private mutating fun setInlineByte(at index: usize, _ value: u8) {
        if index < 8 {
            let sh: u64 = (index *% 8) as u64
            self.dataPtr = (self.dataPtr & ~(0xFF << sh)) | ((value as u64) << sh)
            return
        }
        if index < 16 {
            let sh: u64 = ((index -% 8) *% 8) as u64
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
        unsafe { UnsafeRawBuffer.store<u8>(ptr, at: 0, 0) }
        String(dataPtr: ptr, byteCount: 0, byteCapacity: capacity)
    }

    /// Initializes a linear [[String]] from a bounded `Span<u8>` (O(1) known length, preserves embedded NULs, zero-alloc `<= 16`B!).
    pub init(bytes: Span<u8>) {
        let n: usize = bytes.count
        if n <= 16 {
            var s: String = String(dataPtr: 0, byteCount: 0, byteCapacity: String.ssoHeader(n))
            for i in 0..n {
                s.setInlineByte(at: i, bytes[i])
            }
            return s
        }
        if n > 1_000_000_000 {
            return String()
        }
        let initialCapacity: usize = n + 1
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity + 1) as u64) }
        if ptr == 0 {
            return String()
        }
        for i in 0..n {
            unsafe { UnsafeRawBuffer.store<u8>(ptr, at: i as u64, bytes[i]) }
        }
        unsafe { UnsafeRawBuffer.store<u8>(ptr, at: n as u64, 0) }
        String(dataPtr: ptr, byteCount: n, byteCapacity: initialCapacity)
    }

    /// Initializes a linear [[String]] from a NUL-terminated `Str` (`<= 16` bytes: ZERO heap allocation!).
    pub init(stringLiteral text: Str) {
        var n: usize = 0
        for unsafe { UnsafeRawBuffer.stringByte(text, at: n as u64) } != 0 limit 1_000_000 {
            n = n +% 1
        }
        if n <= 16 {
            var s: String = String(dataPtr: 0, byteCount: 0, byteCapacity: String.ssoHeader(n))
            for i in 0..n {
                s.setInlineByte(at: i, unsafe { UnsafeRawBuffer.stringByte(text, at: i as u64) })
            }
            return s
        }
        let initialCapacity: usize = n +% 1
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity +% 1) as u64) }
        if ptr == 0 {
            return String()
        }
        for i in 0..n {
            unsafe { UnsafeRawBuffer.store<u8>(ptr, at: i as u64, unsafe { UnsafeRawBuffer.stringByte(text, at: i as u64) }) }
        }
        unsafe { UnsafeRawBuffer.store<u8>(ptr, at: n as u64, 0) }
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
        unsafe { UnsafeRawBuffer.store<u8>(ptr, at: 0, 0) }
        String(dataPtr: ptr, byteCount: 0, byteCapacity: initialCapacity)
    }

    /// Returns the UTF-8 byte count (excluding trailing NUL terminator).
    pub fun count() -> usize {
        self.isInline() ? self.inlineLen() : self.byteCount
    }

    /// Returns `true` when this [[String]] contains zero UTF-8 bytes.
    pub fun isEmpty() -> bool { self.count() == 0 }

    /// Returns the currently available byte capacity (`16` when inline SSO).
    pub fun capacity() -> usize {
        self.isInline() ? 16 : self.byteCapacity
    }

    /// `Collection` byte subscript getter (`string[index]`).
    pub subscript(self, _ index: usize) -> u8 {
        if self.isInline() {
            return index < self.inlineLen() ? self.inlineByte(at: index) : 0
        }
        index < self.byteCount && self.dataPtr != 0 ? unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: index as u64) } : 0
    }

    /// `MutableCollection` byte subscript setter (`string[index] = byte`).
    pub subscript(mut self, _ index: usize, _ value: u8) {
        if self.isInline() {
            if index < self.inlineLen() {
                self.setInlineByte(at: index, value)
            }
            return
        }
        if index < self.byteCount && self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: index as u64, value) }
        }
    }

    /// `Equatable` byte-for-byte equality (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: String) -> bool
    spec { effects no_alloc, no_recursion } {
        let n: usize = self.count()
        if n != other.count() {
            return false
        }
        if self.isInline() && other.isInline() {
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
        for nextCapacity < minCapacity
        invariant nextCapacity >= 32 && nextCapacity <= 1_000_000_000
        limit 32 {
            nextCapacity = nextCapacity >= 500_000_000 ? 1_000_000_000 : (nextCapacity * 2)
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (nextCapacity + 1) as u64) }
        if ptr == 0 {
            return false
        }
        let n: usize = self.inlineLen()
        for i in 0..n {
            unsafe { UnsafeRawBuffer.store<u8>(ptr, at: i as u64, self.inlineByte(at: i)) }
        }
        unsafe { UnsafeRawBuffer.store<u8>(ptr, at: n as u64, 0) }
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
        for nextCapacity < minCapacity
        invariant nextCapacity >= 32 && nextCapacity <= 1_000_000_000
        limit 32 {
            nextCapacity = nextCapacity >= 500_000_000 ? 1_000_000_000 : (nextCapacity * 2)
        }
        let bytes: u64 = (nextCapacity + 1) as u64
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
        let cur: usize = self.count()
        if cur > 1_000_000_000 - extra {
            throw .allocationFailed
        }
        let needed: usize = cur + extra
        if self.isInline() {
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
        let cur: usize = self.count()
        if cur >= 1_000_000_000 {
            return
        }
        if self.isInline() {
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
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.byteCount as u64, byte) }
        self.byteCount = needed
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.byteCount as u64, 0) }
    }

    /// Appends a single byte and keeps the buffer NUL-terminated.
    pub mutating fun pushByte(_ byte: u8) throws(StringError) {
        try self.ensureCapacity(extra: 1)
        if self.isInline() {
            let cur: usize = self.inlineLen()
            self.setInlineByte(at: cur, byte)
            self.byteCapacity = String.ssoHeader(cur +% 1)
            return
        }
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.byteCount as u64, byte) }
        self.byteCount = self.byteCount +% 1
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.byteCount as u64, 0) }
    }

    /// Appends up to `length` bytes from a NUL-terminated `Str` literal, stopping cleanly at NUL (prevents `.rodata` OOB reads!).
    pub mutating fun pushString(_ text: Str, count length: usize) throws(StringError) {
        var actual: usize = 0
        for actual < length && actual < 1_000_000 limit 1_000_000 {
            if unsafe { UnsafeRawBuffer.stringByte(text, at: actual as u64) } == 0 {
                break
            }
            actual = actual +% 1
        }
        try self.ensureCapacity(extra: actual)
        if self.isInline() {
            let base: usize = self.inlineLen()
            for i in 0..actual {
                self.setInlineByte(at: base +% i, unsafe { UnsafeRawBuffer.stringByte(text, at: i as u64) })
            }
            self.byteCapacity = String.ssoHeader(base +% actual)
            return
        }
        for i in 0..actual {
            let ch: u8 = unsafe { UnsafeRawBuffer.stringByte(text, at: i as u64) }
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: (self.byteCount +% i) as u64, ch) }
        }
        self.byteCount = self.byteCount +% actual
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.byteCount as u64, 0) }
    }

    /// Formats an unsigned 64-bit integer in base-10 and appends it to this [[String]].
    pub mutating fun pushU64(_ value: u64) throws(StringError) {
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
        for i in 0..digitCount {
            let index: usize = digitCount - 1 - i
            if index < digits.count {
                try self.pushByte(digits[index])
            }
        }
    }

    /// Returns the byte at `index`, throwing `StringError.indexOutOfBounds(index)` if out of range.
    pub fun byteAt(at index: usize) throws(StringError) -> u8 {
        if index >= self.count() {
            throw .indexOutOfBounds(index)
        }
        self[index]
    }

    /// Returns `true` when `needle` occurs at least once in this [[String]].
    pub fun containsByte(_ needle: u8) -> bool {
        let n: usize = self.count()
        for i in 0..n {
            if self[i] == needle {
                return true
            }
        }
        false
    }

    /// Counts how many segments are produced by splitting on `delimiter` (`1 + occurrences`).
    pub fun countSplits(by delimiter: u8) -> usize {
        var parts: usize = 1
        let n: usize = self.count()
        for i in 0..n {
            if self[i] == delimiter {
                parts = parts +% 1
            }
        }
        parts
    }

    /// Returns `true` when the contents match NUL-terminated `other` (bounded by `otherCount`) without reading past NUL.
    pub fun equalsString(_ other: Str, count otherCount: usize) -> bool {
        if self.count() != otherCount {
            return false
        }
        for i in 0..otherCount {
            let ch: u8 = unsafe { UnsafeRawBuffer.stringByte(other, at: i as u64) }
            if ch == 0 || self[i] != ch {
                return false
            }
        }
        true
    }

    /// Feeds this string's UTF-8 bytes into `hasher` (`Hashable`).
    pub fun hash(into hasher: mut Hasher) {
        let n: usize = self.count()
        hasher.combineU64(n as u64)
        for i in 0..n {
            hasher.combineU8(self[i])
        }
    }

    /// Consumes this linear [[String]] and frees its heap buffer only when promoted past 16-byte SSO.
    pub consuming fun release() {
        if !self.isInline() && self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }

    /// Scrubs all heap bytes with `ConstantTime.barrier` before freeing (for passwords/tokens/keys).
    pub consuming fun releaseZeroized() {
        if self.isInline() || self.dataPtr == 0 {
            return
        }
        let cap: usize = self.byteCapacity <= 1_000_000_000 ? self.byteCapacity : 0
        for i in 0..(cap +% 1) {
            let z: u32 = ConstantTime.barrier(0 as u32)
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: i as u64, (z & 255) as u8) }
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
            if ch == 44 {
                commas = commas +% 1
            }
        }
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

        s.count == 20 && firstByte == 112 && commas == 1
            && s.containsByte(61) && s.countSplits(by: 44) == 2
            && s.equalsString("port=8080,workers=16", count: 20)
            && reserved.capacity == 64 && reserved.count == 1 && reserved[0] == 65
            && hello.capacity == 16 && hello == hello2 && hello[0] == 72 && rawSpan.count == 5
            && utf8View.count == 5 && utf8View[0] == 72 && utf8View[4] == 111
            && middleSlice.count == 3 && middleSlice[0] == 101 && middleSlice[2] == 108
            && firstChar == 72 && remainingChars.count == 4 && remainingChars[0] == 101
            && a1.count == 5 && a1[0] == 72 && a1[4] == 111
            && a2.count == 5 && a2[1] == 101 && a3.count == 5 && a3[4] == 111
            && a4.count == 7 && a4[0] == 60 && a4[1] == 72 && a4[6] == 62
            && rebuilt == hello
    }

    test "releaseZeroized scrubs heap-promoted secret String safely" {
        var secret: String = "super-secret-bearer-token-1234567890"
        let ok: bool = secret.count == 36 && secret[0] == 115
        secret.releaseZeroized()
        ok
    }
}
