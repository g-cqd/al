// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
mod al.std.collections.owned

use al.std.core.ops
use al.std.core.literals
use al.std.collections.sequence

/// Typed error domain for linear heap-growing [[OwnedVectorU64]] and [[OwnedMapU64]] containers.
pub enum OwnedError: Sendable {
    case allocationFailed
    case outOfBounds(usize)
    case empty
    case keyNotFound
}

/// Generic linear auto-growing heap-backed vector (`OwnedVector<T>`) backed by `realloc` + typed `UnsafeRawBuffer`.
pub linear struct OwnedVector<T>: MutableCollection, Releasable, ExpressibleByArrayLiteral {
    type Element = T
    type ArrayLiteralElement = T
    var dataPointer: u64
    var elementCount: usize
    var cap: usize

    /// Creates an empty [[OwnedVector]] with zero initial heap allocation (satisfies `ExpressibleByArrayLiteral`).
    pub init()
    spec { ensures result.elementCount == 0 && result.cap == 0 } { OwnedVector<T>(dataPointer: 0, elementCount: 0, cap: 0) }

    /// Infallibly appends `value` (auto-growing heap storage), enabling `var v: OwnedVector<f32> = [1.0, 2.0, 3.0]`.
    pub fun append(mut self, _ value: T) {
        if self.elementCount >= self.cap {
            if self.cap >= 268_435_456 { return }
            let nextCapacity: usize = self.cap < 4 ? 4 : self.cap * 2
            let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
            if stride == 0 || (nextCapacity as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) { return }
            let bytes: u64 = (nextCapacity as u64) * stride
            let nextPointer: u64 = self.dataPointer == 0
                ? unsafe { UnsafeRawBuffer.alloc(bytes: bytes) }
                : unsafe { UnsafeRawBuffer.realloc(self.dataPointer, bytes: bytes) }
            if nextPointer == 0 { return }
            self.dataPointer = nextPointer
            self.cap = nextCapacity
        }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPointer, at: self.elementCount as u64, value) }
        self.elementCount = self.elementCount +% 1
    }

    /// Allocates an empty linear [[OwnedVector]] with initial capacity `initial_cap`.
    pub init(initialCapacity: usize) throws(OwnedError)
    spec { ensures result.elementCount == 0 && result.cap >= 4 } {
        let cap: usize = initialCapacity < 4 ? 4 : initialCapacity
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (cap as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) { throw .allocationFailed }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (cap as u64) * stride) }
        if ptr == 0 { throw .allocationFailed }
        OwnedVector<T>(dataPointer: ptr, elementCount: 0, cap: cap)
    }

    /// Returns the number of elements currently stored in this [[OwnedVector]].
    pub fun count(self) -> usize spec { ensures result == self.elementCount } { self.elementCount }

    /// Returns the allocated element capacity of this [[OwnedVector]].
    pub fun capacity(self) -> usize spec { ensures result == self.cap } { self.cap }

    /// `Collection` subscript getter (`v[idx]`), returning zero when `idx` is out of range.
    pub subscript(self, _ idx: usize) -> T {
        idx < self.elementCount && self.dataPointer != 0 ? unsafe { UnsafeRawBuffer.load<T>(self.dataPointer, at: idx as u64) } : (0 as T)
    }

    /// `MutableCollection` subscript setter (`v[idx] = val`).
    pub subscript(mut self, _ idx: usize, _ val: T) {
        if idx < self.elementCount && self.dataPointer != 0 { unsafe { UnsafeRawBuffer.store<T>(self.dataPointer, at: idx as u64, val) } }
    }

    private fun grow(mut self) throws(OwnedError) {
        if self.cap >= 268_435_456 { throw .allocationFailed }
        let newCapacity: usize = self.cap * 2
        let nextPointer: u64 = unsafe { UnsafeRawBuffer.realloc(self.dataPointer, bytes: (newCapacity as u64) *% UnsafeRawBuffer.stride<T>()) }
        if nextPointer == 0 { throw .allocationFailed }
        self.dataPointer = nextPointer
        self.cap = newCapacity
    }

    /// Appends `value`, automatically doubling heap capacity via `realloc` when full.
    pub fun push(mut self, _ value: T) throws(OwnedError) {
        if self.elementCount >= self.cap { try self.grow() }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPointer, at: self.elementCount as u64, value) }
        self.elementCount = self.elementCount +% 1
    }

    /// Returns the element at `index`, throwing `OwnedError.out_of_bounds(index)` if out of range.
    pub fun get(self, at index: usize) throws(OwnedError) -> T {
        if index >= self.elementCount { throw .outOfBounds(index) }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPointer, at: index as u64) }
    }

    /// Pops and returns the last element, throwing `OwnedError.empty` when empty.
    pub fun pop(mut self) throws(OwnedError) -> T {
        if self.elementCount == 0 { throw .empty }
        self.elementCount -= 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPointer, at: self.elementCount as u64) }
    }

    /// Transforms every element in place using a capturing or non-capturing closure `(T) -> T`.
    pub fun mapInPlace(mut self, _ transform: (T) -> T) {
        for i in 0..self.elementCount {
            unsafe { UnsafeRawBuffer.store<T>(self.dataPointer, at: i as u64, transform(UnsafeRawBuffer.load<T>(self.dataPointer, at: i as u64))) }
        }
    }

    /// Consumes this linear [[OwnedVector]] and frees its heap buffer.
    pub fun release(move self) { if self.dataPointer != 0 { unsafe { UnsafeRawBuffer.free(self.dataPointer) } } }
}

/// Linear auto-growing heap-backed `u64` vector (`realloc` geometric doubling).
///
/// Declared `linear` so `AlCheck` proves at compile time that every `OwnedVectorU64` is
/// explicitly released (`defer { v.release() }`) on both normal return and `throw` paths.
pub linear struct OwnedVectorU64: MutableCollection, Releasable, ExpressibleByArrayLiteral {
    type Element = u64
    type ArrayLiteralElement = u64
    var dataPointer: u64
    var elementCount: usize
    var cap: usize

    /// Creates an empty [[OwnedVectorU64]] with zero initial heap allocation (satisfies `ExpressibleByArrayLiteral`).
    pub init()
    spec { ensures result.elementCount == 0 && result.cap == 0 } { OwnedVectorU64(dataPointer: 0, elementCount: 0, cap: 0) }

    /// Infallibly appends `value` (auto-growing heap storage), enabling `var v: OwnedVectorU64 = [1, 2, 3]`.
    pub fun append(mut self, _ value: u64) {
        if self.elementCount >= self.cap {
            let nextCapacity: usize = self.cap < 4 ? 4 : self.cap *% 2
            let nextPointer: u64 = self.dataPointer == 0
                ? unsafe { UnsafeRawBuffer.alloc(bytes: (nextCapacity *% 8) as u64) }
                : unsafe { UnsafeRawBuffer.realloc(self.dataPointer, bytes: (nextCapacity *% 8) as u64) }
            if nextPointer == 0 { return }
            self.dataPointer = nextPointer
            self.cap = nextCapacity
        }
        unsafe { UnsafeRawBuffer.store<u64>(self.dataPointer, at: self.elementCount as u64, value) }
        self.elementCount = self.elementCount +% 1
    }

    /// Allocates an empty linear [[OwnedVectorU64]] with initial capacity `initial_cap`.
    pub init(initialCapacity: usize) throws(OwnedError)
    spec {
        requires initialCapacity <= 268_435_456
        ensures result.elementCount == 0 && result.cap >= 4
    } {
        let cap: usize = initialCapacity < 4 ? 4 : initialCapacity
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (cap * 8) as u64) }
        if ptr == 0 { throw .allocationFailed }
        OwnedVectorU64(dataPointer: ptr, elementCount: 0, cap: cap)
    }

    /// Returns the number of `u64` elements currently stored in this [[OwnedVectorU64]].
    pub fun count(self) -> usize spec { ensures result == self.elementCount } { self.elementCount }

    /// Returns the allocated `u64` capacity of this [[OwnedVectorU64]].
    pub fun capacity(self) -> usize spec { ensures result == self.cap } { self.cap }

    /// `Collection` subscript getter (`v[idx]`), returning `0` if out of range.
    pub subscript(self, _ idx: usize) -> u64 { idx < self.elementCount ? unsafe { UnsafeRawBuffer.load<u64>(self.dataPointer, at: idx as u64) } : 0 }

    /// `MutableCollection` subscript setter (`v[idx] = val`).
    pub subscript(mut self, _ idx: usize, _ val: u64) { if idx < self.elementCount { unsafe { UnsafeRawBuffer.store<u64>(self.dataPointer, at: idx as u64, val) } } }

    private fun grow(mut self) throws(OwnedError) {
        if self.cap >= 268_435_456 { throw .allocationFailed }
        let newCapacity: usize = self.cap * 2
        let nextPointer: u64 = unsafe { UnsafeRawBuffer.realloc(self.dataPointer, bytes: (newCapacity * 8) as u64) }
        if nextPointer == 0 { throw .allocationFailed }
        self.dataPointer = nextPointer
        self.cap = newCapacity
    }

    /// Appends `value`, automatically doubling heap capacity via `realloc` when full.
    pub fun push(mut self, _ value: u64) throws(OwnedError) {
        if self.elementCount >= self.cap { try self.grow() }
        unsafe { UnsafeRawBuffer.store<u64>(self.dataPointer, at: self.elementCount as u64, value) }
        self.elementCount = self.elementCount +% 1
    }

    /// Returns the element at `index`, throwing `OwnedError.out_of_bounds(index)` if out of range.
    pub fun get(self, at index: usize) throws(OwnedError) -> u64 {
        if index >= self.elementCount { throw .outOfBounds(index) }
        unsafe { UnsafeRawBuffer.load<u64>(self.dataPointer, at: index as u64) }
    }

    /// Pops and returns the last element, throwing `OwnedError.empty` when empty.
    pub fun pop(mut self) throws(OwnedError) -> u64 {
        if self.elementCount == 0 { throw .empty }
        self.elementCount -= 1
        unsafe { UnsafeRawBuffer.load<u64>(self.dataPointer, at: self.elementCount as u64) }
    }

    /// Consumes this linear [[OwnedVectorU64]] and frees its heap buffer.
    pub fun release(move self) { if self.dataPointer != 0 { unsafe { UnsafeRawBuffer.free(self.dataPointer) } } }
}

/// Linear auto-rehashing open-addressing `u64 -> u64` hash map (doubles at > 70% load factor).
pub linear struct OwnedMapU64: Releasable {
    var keysPointer: u64
    var valuesPointer: u64
    var statesPointer: u64
    var mask: usize
    var elementCount: usize

    private fun hashKey(_ key: u64) -> u64 {
        let m1: u64 = (key ^ (key >> 30)) *% 0xBF58476D1CE4E5B9
        let m2: u64 = (m1 ^ (m1 >> 27)) *% 0x94D049BB133111EB
        m2 ^ (m2 >> 31)
    }

    /// Allocates a new linear [[OwnedMapU64]] with initial power-of-two capacity (`8`).
    pub init() throws(OwnedError)
    spec { ensures result.mask == 7 && result.elementCount == 0 } {
        let kp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
        let vp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
        let sp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 8) }
        if kp == 0 || vp == 0 || sp == 0 {
            if kp != 0 { unsafe { UnsafeRawBuffer.free(kp) } }
            if vp != 0 { unsafe { UnsafeRawBuffer.free(vp) } }
            if sp != 0 { unsafe { UnsafeRawBuffer.free(sp) } }
            throw .allocationFailed
        }
        OwnedMapU64(keysPointer: kp, valuesPointer: vp, statesPointer: sp, mask: 7, elementCount: 0)
    }

    /// Returns the number of live key-value entries in this [[OwnedMapU64]].
    pub fun count(self) -> usize spec { ensures result == self.elementCount } { self.elementCount }

    /// Returns the total power-of-two slot capacity of this [[OwnedMapU64]].
    pub fun capacity(self) -> usize
    spec {
        requires self.mask < 1_000_000_000
        ensures result == self.mask + 1
    } { self.mask + 1 }

    private fun insertInto(
        kp: u64, vp: u64, sp: u64, mask: usize, key: u64, value: u64
    ) -> bool {
        if mask >= 1_000_000_000 { return false }
        let cap: usize = mask + 1
        let h: u64 = OwnedMapU64.hashKey(key)
        let start: usize = (h as usize) & mask
        var firstTombstone: usize = cap
        for step in 0..cap {
            let idx: usize = (start +% step) & mask
            let st: u8 = unsafe { UnsafeRawBuffer.load<u8>(sp, at: idx as u64) }
            if st == 1 && unsafe { UnsafeRawBuffer.load<u64>(kp, at: idx as u64) } == key {
                unsafe { UnsafeRawBuffer.store<u64>(vp, at: idx as u64, value) }
                return false
            }
            if st == 2 && firstTombstone == cap { firstTombstone = idx }
            if st == 0 {
                let dst: usize = firstTombstone < cap ? firstTombstone : idx
                unsafe { UnsafeRawBuffer.store<u64>(kp, at: dst as u64, key) }
                unsafe { UnsafeRawBuffer.store<u64>(vp, at: dst as u64, value) }
                unsafe { UnsafeRawBuffer.store<u8>(sp, at: dst as u64, 1) }
                return true
            }
        }
        false
    }

    private fun rehash(mut self) throws(OwnedError) {
        if self.mask >= 134_217_728 { throw .allocationFailed }
        let oldCapacity: usize = self.mask + 1
        let newCapacity: usize = oldCapacity * 2
        let newMask: usize = newCapacity - 1
        let nkp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (newCapacity * 8) as u64) }
        let nvp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (newCapacity * 8) as u64) }
        let nsp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: newCapacity as u64) }
        if nkp == 0 || nvp == 0 || nsp == 0 {
            if nkp != 0 { unsafe { UnsafeRawBuffer.free(nkp) } }
            if nvp != 0 { unsafe { UnsafeRawBuffer.free(nvp) } }
            if nsp != 0 { unsafe { UnsafeRawBuffer.free(nsp) } }
            throw .allocationFailed
        }
        for i in 0..oldCapacity {
            if unsafe { UnsafeRawBuffer.load<u8>(self.statesPointer, at: i as u64) } == 1 {
                let k: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.keysPointer, at: i as u64) }
                let v: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.valuesPointer, at: i as u64) }
                let _ins: bool = OwnedMapU64.insertInto(nkp, nvp, nsp, mask: newMask, key: k, value: v)
            }
        }
        unsafe { UnsafeRawBuffer.free(self.keysPointer) }
        unsafe { UnsafeRawBuffer.free(self.valuesPointer) }
        unsafe { UnsafeRawBuffer.free(self.statesPointer) }
        self.keysPointer = nkp
        self.valuesPointer = nvp
        self.statesPointer = nsp
        self.mask = newMask
    }

    /// Inserts or updates `(key, value)`, automatically rehashing when load exceeds 70%.
    pub fun put(mut self, key: u64, value: u64) throws(OwnedError) {
        if self.mask >= 134_217_728 || self.elementCount >= 134_217_728 { throw .allocationFailed }
        if (self.elementCount + 1) * 10 >= (self.mask + 1) * 7 { try self.rehash() }
        if OwnedMapU64.insertInto(self.keysPointer, self.valuesPointer, self.statesPointer, mask: self.mask, key: key, value: value) {
            self.elementCount = self.elementCount +% 1
        }
    }

    /// Looks up `key`, throwing `OwnedError.key_not_found` when absent.
    pub fun get(self, key: u64) throws(OwnedError) -> u64 {
        if self.mask >= 1_000_000_000 { throw .keyNotFound }
        let cap: usize = self.mask + 1
        let start: usize = (OwnedMapU64.hashKey(key) as usize) & self.mask
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = unsafe { UnsafeRawBuffer.load<u8>(self.statesPointer, at: idx as u64) }
            if st == 0 { throw .keyNotFound }
            if st == 1 && unsafe { UnsafeRawBuffer.load<u64>(self.keysPointer, at: idx as u64) } == key {
                return unsafe { UnsafeRawBuffer.load<u64>(self.valuesPointer, at: idx as u64) }
            }
        }
        throw .keyNotFound
    }

    /// Consumes this linear [[OwnedMapU64]] and frees all backing heap buffers.
    pub fun release(move self) {
        if self.keysPointer != 0 { unsafe { UnsafeRawBuffer.free(self.keysPointer) } }
        if self.valuesPointer != 0 { unsafe { UnsafeRawBuffer.free(self.valuesPointer) } }
        if self.statesPointer != 0 { unsafe { UnsafeRawBuffer.free(self.statesPointer) } }
    }
}

suite "Linear Heap-Growing OwnedVectorU64 & Auto-Rehashing OwnedMapU64" {
    throws test "OwnedVectorU64 auto-grows via realloc across 64 pushes and throws out_of_bounds" {
        var v: OwnedVectorU64 = try OwnedVectorU64(initialCapacity: 4)
        for i in 0..64 { try v.push((i as u64) *% 3 +% 1) }
        let first: u64 = try v.get(at: 0)
        let last: u64 = try v.pop()
        let oob: usize = do {
            let _x: u64 = try v.get(at: 999)
            0
        } catch err {
            switch err { case .outOfBounds(i) { i } default { 0 } }
        }
        v.capacity() >= 64 && v.count() == 63 && first == 1 && last == 190 && oob == 999
    }

    throws test "OwnedMapU64 auto-rehashes from 8 -> 64 slots across 40 insertions without losing entries" {
        var m: OwnedMapU64 = try OwnedMapU64()
        for i in 1..41 { try m.put(key: (i as u64) *% 100, value: (i as u64) *% 7) }
        let v1: u64 = try m.get(key: 100)
        let v40: u64 = try m.get(key: 4000)
        let missing: bool = do {
            let _x: u64 = try m.get(key: 999_999)
            false
        } catch err {
            switch err { case .keyNotFound { true } default { false } }
        }
        m.count() == 40 && m.capacity() >= 64 && v1 == 7 && v40 == 280 && missing
    }

    throws test "Generic linear OwnedVector<u32> & OwnedVector<f32> auto-grow and run capturing mapInPlace closures" {
        var vu32: OwnedVector<u32> = try OwnedVector<u32>(initialCapacity: 4)
        for i in 0..20 { try vu32.push(i as u32) }
        let factor: u32 = 3
        let offset: u32 = 5
        vu32.mapInPlace({ x in x *% factor +% offset })
        let u0: u32 = try vu32.get(at: 0)
        let u19: u32 = try vu32.get(at: 19)

        var vf32: OwnedVector<f32> = [1.0, 2.0, 3.0]
        let gain: f32 = 2.5
        vf32.mapInPlace({ v in v * gain })
        let f2: f32 = try vf32.get(at: 2)

        var lit: OwnedVectorU64 = [10, 20, 30]

        vu32.capacity() >= 20 && u0 == 5 && u19 == 62 && f2 == 7.5
            && lit.count() == 3 && lit[0] == 10 && lit[2] == 30
    }
}
