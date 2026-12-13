/// Compile-time monomorphized generic growable vector (`Vec<T>`) with `FormalSAT`-proven capacity bounds and typed `throws(VecError)`.
mod al.std.collections.vec

use al.std.core.ops

/// Typed error domain for checked generic [[Vec]] operations.
pub enum VecError {
    case capacityExceeded
    case outOfBounds(usize)
    case empty
}

/// Pure-`al` compile-time monomorphized generic vector (`Vec<T>`) with `FormalSAT`-proven
/// capacity growth, bounds checks, and zero-cost typed `throws(VecError)` accessors.
pub struct Vec<T>: Resettable {
    var elementCount: usize
    let cap: usize

    /// Resets `len` to `0` without reallocating backing storage (`Resettable`).
    pub fun reset(mut self) spec { ensures self.elementCount == 0 } { self.elementCount = 0 }

    /// Creates an empty vector metadata cursor over a backing `Span<T>` of `capacity` elements.
    pub fun create(capacity: usize) -> Vec<T>
    spec {
        ensures result.elementCount == 0
        ensures result.cap == capacity
    } {
        Vec<T>(elementCount: 0, cap: capacity)
    }

    /// Computes next geometric growth capacity (`max(min_needed, cap * 2)`) without overflow.
    ///
    /// @param current Current capacity in elements.
    /// @param min_needed Minimum required capacity.
    /// @returns New capacity `>= max(current, min_needed)`.
    pub fun nextCapacity(_ current: usize, minimumNeeded: usize) -> usize
    spec {
        requires current <= 1_000_000_000
        requires minimumNeeded <= 1_000_000_000
        ensures  result >= minimumNeeded
        ensures  result >= current
    } {
        let doubled: usize = current == 0 ? 8 : (current * 2)
        doubled >= minimumNeeded ? doubled : minimumNeeded
    }

    /// Returns `true` when `index` is strictly within `[0, length)`.
    pub fun indexInBounds(_ index: usize, length: usize) -> bool
    spec {
        ensures result == (index < length)
    } {
        index < length
    }

    /// Appends `value` into `storage` at `self.elementCount`, throwing [[VecError]] if full.
    ///
    /// @param storage Backing mutable `Span<T>`.
    /// @param value Element to append.
    /// @throws VecError `capacity_exceeded` when `self.elementCount >= storage.count`.
    pub fun push(mut self, mut storage: Span<T>, _ value: T) throws(VecError)
    spec {
        requires self.elementCount < self.cap && self.elementCount < storage.count && self.elementCount < 1_000_000_000
    } {
        if self.elementCount >= self.cap || self.elementCount >= storage.count {
            throw .capacityExceeded
        }
        storage[self.elementCount] = value
        self.elementCount += 1
    }

    /// Reads element at `index`, throwing `VecError.out_of_bounds(index)` if out of range.
    ///
    /// @param storage Backing `Span<T>`.
    /// @param index Zero-based element index.
    /// @returns Element value at `storage[index]`.
    /// @throws VecError `out_of_bounds` when `index >= self.elementCount`.
    pub fun get(self, _ storage: Span<T>, at index: usize) throws(VecError) -> T
    spec {
        requires index < self.elementCount && index < storage.count
    } {
        if index >= self.elementCount || index >= storage.count {
            throw .outOfBounds(index)
        }
        storage[index]
    }

    /// Pops and returns the last element, throwing `VecError.empty` when empty.
    pub fun pop(mut self, _ storage: Span<T>) throws(VecError) -> T
    spec {
        requires self.elementCount > 0 && self.elementCount <= storage.count
    } {
        if self.elementCount == 0 || self.elementCount > storage.count {
            throw .empty
        }
        self.elementCount -= 1
        storage[self.elementCount]
    }

    /// Reverses `storage[0..<self.elementCount]` in place.
    pub fun reverse(self, mut storage: Span<T>)
    spec {
        requires self.elementCount <= storage.count && self.elementCount <= 1_000_000_000
    } {
        if self.elementCount <= 1 || self.elementCount > storage.count { return }
        var lo: usize = 0
        var hi: usize = self.elementCount - 1
        for lo < hi limit hi invariant lo < storage.count && hi < storage.count {
            let tmp: T = storage[lo]
            storage[lo] = storage[hi]
            storage[hi] = tmp
            lo += 1
            hi -= 1
        }
    }
}

suite "Generic Vec<T> Monomorphization & Typed throws(VecError)" {
    test "Vec<u64> geometric growth and bounds hold across capacities" for c in [0, 4, 8, 64] {
        let next: usize = Vec<u64>.nextCapacity(c as usize, minimumNeeded: (c as usize) + 1)
        next >= (c as usize) + 1 && Vec<u64>.indexInBounds(c as usize, length: next)
    }

    throws test "Generic Vec<u64>, Vec<u32>, and Vec<f32> monomorphize, push, reverse, pop & throw VecError" {
        var b64 = Span<u64>(heap: 8)
        var v64: Vec<u64> = Vec<u64>.create(capacity: 8)
        for i in 1..6 { try v64.push(mut b64, (i * 10) as u64) }
        v64.reverse(mut b64)
        let last64: u64 = try v64.pop(b64)
        let first64: u64 = try v64.get(b64, at: 0)

        var b32 = Span<u32>(capacity: 4)
        var v32: Vec<u32> = Vec<u32>.create(capacity: 4)
        try v32.push(mut b32, 7)
        try v32.push(mut b32, 99)
        let second32: u32 = try v32.get(b32, at: 1)

        var bf32 = Span<f32>(capacity: 4)
        var vf32: Vec<f32> = Vec<f32>.create(capacity: 4)
        try vf32.push(mut bf32, 2.5)
        try vf32.push(mut bf32, 7.5)
        let sumF32: f32 = (try vf32.get(bf32, at: 0)) + (try vf32.get(bf32, at: 1))

        let outOfBoundsIndex: usize = do {
            let _bad: u32 = try v32.get(b32, at: 42)
            0
        } catch err {
            switch err {
                case .outOfBounds(i) { i }
                default { 0 }
            }
        }

        first64 == 50 && last64 == 10 && v64.elementCount == 4 && second32 == 99 && sumF32 == 10.0 && outOfBoundsIndex == 42
    }
}
