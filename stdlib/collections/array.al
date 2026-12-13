/// Human-friendly generic dynamic array (`Array<T>`, sugar `[T]`) conforming to `MutableCollection`.
///
/// Supports zero-allocation lazy construction via `let a = [u8]()`, literal initialization
/// `var nums: [u64] = [10, 20, 30]`, `for x in nums`, subscript read/write `nums[i]` / `nums[i] = v`,
/// automatic geometric growth via `realloc`, and compile-time linear cleanup (`defer { a.release() }`).
mod al.std.collections.array

use al.std.core.ops
use al.std.core.literals
use al.std.collections.sequence

/// Linear auto-growing heap-backed dynamic array (`Array<T>`, type sugar `[T]`).
pub linear struct Array<T>: RandomAccessCollection, MutableCollection, EmptyInitializable, Releasable, ExpressibleByArrayLiteral {
    type Element = T
    type ArrayLiteralElement = T
    var data_ptr: u64
    var len: usize
    var cap: usize

    /// Creates an empty `Array<T>` with zero heap allocation (`let a = [u8]()`).
    pub fun empty() -> Array<T>
    spec {
        ensures result.len == 0
        ensures result.cap == 0
    } {
        Array<T>(data_ptr: 0, len: 0, cap: 0)
    }

    /// Creates an empty `Array<T>` pre-allocated for at least `capacity` elements (`let a = [u8](capacity: 16)`).
    pub fun create(capacity: usize) -> Array<T>
    spec {
        ensures result.len == 0
    } {
        let cap: usize = capacity < 4 ? 4 : capacity
        let stride: u64 = RawBuf.elem_size<T>()
        let ptr: u64 = RawBuf.alloc(bytes: (cap as u64) *% stride)
        Array<T>(data_ptr: ptr, len: 0, cap: ptr != 0 ? cap : 0)
    }

    /// Returns the number of elements stored in this `Array<T>`.
    pub fun count(self) -> usize
    spec { ensures result == self.len } { self.len }

    /// Returns `true` when this `Array<T>` contains zero elements.
    pub fun is_empty(self) -> bool
    spec { ensures result == (self.len == 0) } { self.len == 0 }

    /// Returns the currently allocated element capacity.
    pub fun capacity(self) -> usize
    spec { ensures result == self.cap } { self.cap }

    /// Random-access `Collection` subscript getter (`arr[idx]`).
    pub subscript(self, _ idx: usize) -> T {
        RawBuf.load<T>(self.data_ptr, at: idx as u64)
    }

    /// Random-access `MutableCollection` subscript setter (`arr[idx] = val`).
    pub subscript(mut self, _ idx: usize, _ val: T) {
        if idx < self.len && self.data_ptr != 0 {
            RawBuf.store<T>(self.data_ptr, at: idx as u64, val)
        }
    }

    private fun grow(mut self) {
        let next_cap: usize = self.cap < 4 ? 4 : (self.cap *% 2)
        let stride: u64 = RawBuf.elem_size<T>()
        let bytes: u64 = (next_cap as u64) *% stride
        let ptr: u64 = self.data_ptr == 0 ? RawBuf.alloc(bytes: bytes) : RawBuf.realloc(self.data_ptr, bytes: bytes)
        if ptr != 0 {
            self.data_ptr = ptr
            self.cap = next_cap
        }
    }

    /// Appends `value` to the end of this `Array<T>`, lazily allocating or doubling capacity as needed.
    pub fun append(mut self, _ value: T) {
        if self.len >= self.cap { self.grow() }
        if self.len < self.cap && self.data_ptr != 0 {
            RawBuf.store<T>(self.data_ptr, at: self.len as u64, value)
            self.len = self.len +% 1
        }
    }

    /// Removes and returns the last element (caller ensures `!self.is_empty()`).
    pub fun pop(mut self) -> T {
        if self.len > 0 { self.len = self.len -% 1 }
        RawBuf.load<T>(self.data_ptr, at: self.len as u64)
    }

    /// Transforms every element in place using a closure `(T) -> T`.
    pub fun map_in_place(mut self, _ transform: (T) -> T) {
        for i in 0..self.len {
            let cur: T = RawBuf.load<T>(self.data_ptr, at: i as u64)
            RawBuf.store<T>(self.data_ptr, at: i as u64, transform(cur))
        }
    }

    /// Consumes this linear `Array<T>` and frees its backing heap buffer if allocated.
    pub fun release(move self) {
        if self.data_ptr != 0 { RawBuf.free(self.data_ptr) }
    }
}

suite "Array" {
    test "All 6 empty construction forms, typed literals, subscript, for-in & partial decomposition" {
        var a = Array<u8>.empty()
        defer { a.release() }
        var b = Array<u8>.empty
        defer { b.release() }
        var c = Array<u8>()
        defer { c.release() }
        var d: Array<u8> = .()
        defer { d.release() }
        var e: Array<u8> = []
        defer { e.release() }
        var f = [u8]()
        defer { f.release() }

        a.append(65); b.append(66); c.append(67); d.append(68); e.append(69); f.append(70)

        var nums: [u64] = [10, 20, 30, 40]
        defer { nums.release() }
        nums[1] = 25
        var total: u64 = 0
        for x in nums { total = total +% x }

        let [first, ...remaining] = [100, 200, 300, 400]
        var rem_sum: u64 = 0
        for r in remaining { rem_sum = rem_sum +% r }

        a[0] == 65 && b[0] == 66 && c[0] == 67 && d[0] == 68 && e[0] == 69 && f[0] == 70
            && nums.count() == 4 && nums[1] == 25 && total == 105
            && first == 100 && remaining.len == 3 && rem_sum == 900
    }
}
