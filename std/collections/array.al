/// Human-friendly generic dynamic array (`Array<T>`, sugar `[T]`) conforming to `MutableCollection`.
///
/// Supports zero-allocation lazy construction via `let a = [u8]()`, literal initialization
/// `var nums: [u64] = [10, 20, 30]`, `for x in nums`, subscript read/write `nums[i]` / `nums[i] = v`,
/// automatic geometric growth via `realloc`, and automatic RAII linear cleanup at scope exit.
///
/// ```al
/// var nums = Array<u64>()
/// nums.append(10)
/// nums.append(32)
/// expect(nums.count() == 2 && nums[0] +% nums[1] == 42)
/// nums.release()
/// ```
proven mod al.std.collections.array

use al.std.collections.sequence
use al.std.core.literals
use al.std.core.ops
use al.std.crypto.constant_time

/// Linear auto-growing heap-backed dynamic array (`Array<T>`, type sugar `[T]`).
pub linear struct Array<T>: RandomAccessCollection, MutableCollection, Releasable, ExpressibleByArrayLiteral {
    type Element = T
    type ArrayLiteralElement = T
    var dataPtr: u64
    var elementCount: usize
    var elementCapacity: usize

    /// Creates an empty `Array<T>` with zero heap allocation (`let a = [u8]()`).
    pub init()
    spec {
        ensures result.elementCount == 0
        ensures result.elementCapacity == 0
    } {
        Array<T>(dataPtr: 0, elementCount: 0, elementCapacity: 0)
    }

    /// Creates an empty `Array<T>` pre-allocated for at least `capacity` elements (`let a = [u8](capacity: 16)`).
    pub init(capacity: usize)
    spec {
        ensures result.elementCount == 0
    } {
        let initialCapacity: usize = capacity < 4 ? 4 : capacity
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (initialCapacity as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) {
            return Array<T>(dataPtr: 0, elementCount: 0, elementCapacity: 0)
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity as u64) * stride) }
        Array<T>(dataPtr: ptr, elementCount: 0, elementCapacity: ptr != 0 ? initialCapacity : 0)
    }

    /// Returns the number of elements stored in this `Array<T>`.
    pub fun count() -> usize
    spec { ensures result == self.elementCount } { self.elementCount }

    /// Returns `true` when this `Array<T>` contains zero elements.
    pub fun isEmpty() -> bool
    spec { ensures result == (self.elementCount == 0) } { self.elementCount == 0 }

    /// Returns the currently allocated element capacity.
    pub fun capacity() -> usize
    spec { ensures result == self.elementCapacity } { self.elementCapacity }

    /// Random-access `Collection` subscript getter (`array[index]`); traps cleanly on out-of-bounds.
    pub subscript(self, _ index: usize) -> T {
        if index >= self.elementCount || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    /// Random-access `MutableCollection` subscript setter (`array[index] = value`); traps cleanly on out-of-bounds.
    pub subscript(mut self, _ index: usize, _ value: T) {
        if index >= self.elementCount || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: index as u64, value) }
    }

    /// Reads element at `index`; traps cleanly on out-of-bounds.
    pub fun get(_ index: usize) -> T {
        if index >= self.elementCount || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    /// Writes `value` at `index`; traps cleanly on out-of-bounds.
    pub mutating fun set(_ index: usize, _ value: T) {
        if index >= self.elementCount || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: index as u64, value) }
    }

    /// Removes and returns the final element, or `fallback` if empty.
    pub mutating fun popOr(_ fallback: T) -> T {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return fallback
        }
        self.elementCount = self.elementCount -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.elementCount as u64) }
    }

    private mutating fun grow() {
        if self.elementCapacity >= 0x1FFF_FFFF_FFFF_FFFF {
            return
        }
        let nextCapacity: usize = self.elementCapacity < 4 ? 4 : (self.elementCapacity * 2)
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (nextCapacity as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) {
            return
        }
        let bytes: u64 = (nextCapacity as u64) * stride
        let ptr: u64 = self.dataPtr == 0 ? unsafe { UnsafeRawBuffer.alloc(bytes: bytes) } : unsafe { UnsafeRawBuffer.realloc(self.dataPtr, bytes: bytes) }
        if ptr != 0 {
            self.dataPtr = ptr
            self.elementCapacity = nextCapacity
        }
    }

    /// Appends `value` to the end of this `Array<T>`, lazily allocating or doubling capacity as needed.
    pub mutating fun append(_ value: T) {
        let prevCount: usize = self.elementCount
        if self.elementCount >= self.elementCapacity {
            self.grow()
        }
        if self.elementCount >= self.elementCapacity || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: prevCount as u64, value) }
        self.elementCount = prevCount +% 1
    }

    /// Returns the first element as `T?` (`nil` when empty).
    pub fun first() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return nil
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: 0) }
    }

    /// Returns the last element as `T?` (`nil` when empty; satisfies `BidirectionalCollection`).
    pub fun last() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return nil
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: (self.elementCount -% 1) as u64) }
    }

    /// Removes and returns the last element as `T?` (`nil` when empty; safe for arbitrary structs & scalars).
    pub mutating fun pop() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return nil
        }
        self.elementCount = self.elementCount -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.elementCount as u64) }
    }

    /// Transforms every element in place using a closure `(T) -> T`.
    pub mutating fun mapInPlace(_ transform: (T) -> T) {
        for i in 0..self.elementCount {
            let current: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: i as u64, transform(current)) }
        }
    }

    /// Consumes this linear `Array<T>` and frees its backing heap buffer if allocated.
    /// Zero-copy borrowed byte view of the live initialized element bytes `[0..self.count * stride<T>())`.
    /// Valid while `self` is not mutated or released.
    pub fun asRawByteSpan() -> Span<u8>
    spec { effects unsafe } {
        let stride: u64 = UnsafeRawBuffer.stride<T>()
        let byteLen: u64 = (self.elementCount as u64) *% stride
        UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, byteLen)
    }

    /// Consumes this linear `Array<T>` and frees its backing heap buffer.
    pub consuming fun release() {
        if self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }

    /// Securely scrubs all allocated element bytes with volatile `ConstantTime.wipe` + memory barrier
    /// (`MED-09`, non-eliminable under `-O3` DSE) before releasing backing storage.
    pub consuming fun releaseZeroized() {
        if self.dataPtr != 0 {
            let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
            if stride > 0 && (self.elementCapacity as u64) <= (0x3FFF_FFFF_FFFF_FFFF / stride) {
                let totalBytes: u64 = (self.elementCapacity as u64) * stride
                var raw: Span<u8> = unsafe {
                    UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, totalBytes)
                }
                ConstantTime.wipe(&raw)
            }
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }
}

suite "Array" {
    test "All 6 empty construction forms, capacity init, typed literals, subscript, for-in & partial decomposition" {
        var a = Array<u8>()
        var b = Array<u8>()
        var c = Array<u8>()
        var d: Array<u8> = .()
        var e: Array<u8> = []
        var f = [u8]()
        var g = [u8](capacity: 16)
        a.append(65)
        b.append(66)
        c.append(67)
        d.append(68)
        e.append(69)
        f.append(70)
        g.append(71)
        var numbers: [u64] = [10, 20, 30, 40]
        numbers[1] = 25
        var total: u64 = 0
        for x in numbers {
            total = total +% x
        }
        let [first, ...remaining] = [100, 200, 300, 400]
        var remainingSum: u64 = 0
        for r in remaining {
            remainingSum = remainingSum +% r
        }
        expect(a[0] == 65)
        expect(b[0] == 66)
        expect(c[0] == 67)
        expect(d[0] == 68)
        expect(e[0] == 69)
        expect(f[0] == 70)
        expect(g.capacity >= 16)
        expect(g[0] == 71)
        expect(numbers.count == 4)
        expect(!numbers.isEmpty)
        expect(numbers[1] == 25)
        expect((numbers.first() ?? 0) == 10 && (numbers.last() ?? 0) == 40)
        expect(total == 105)
        expect(first == 100)
        expect(remaining.count == 3)
        expect(remainingSum == 900)
    }

    test "releaseZeroized scrubs secret Array<u8> safely without leaking" {
        var secretKey = [u8](capacity: 32)
        secretKey.append(0xDE)
        secretKey.append(0xAD)
        let ok: bool = secretKey.count == 2 && secretKey[0] == 0xDE
        secretKey.releaseZeroized()
        expect(ok)
    }
}
