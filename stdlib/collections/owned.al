mod al.std.collections.owned

use al.std.core.ops
use al.std.core.literals
use al.std.collections.sequence

/// Typed error domain for linear heap-growing [[OwnedVecU64]] and [[OwnedMapU64]] containers.
pub enum OwnedError {
    case allocation_failed
    case out_of_bounds(usize)
    case empty
    case key_not_found
}

/// Generic linear auto-growing heap-backed vector (`OwnedVec<T>`) backed by `realloc` + typed `RawBuf`.
pub linear struct OwnedVec<T>: MutableCollection, EmptyInitializable, Releasable, ExpressibleByArrayLiteral {
    type Element = T
    type ArrayLiteralElement = T
    var data_ptr: u64
    var elementCount: usize
    var cap: usize

    /// Creates an empty [[OwnedVec]] with zero initial heap allocation (satisfies `ExpressibleByArrayLiteral`).
    pub fun empty() -> OwnedVec<T>
    spec { ensures result.elementCount == 0 && result.cap == 0 } { OwnedVec<T>(data_ptr: 0, elementCount: 0, cap: 0) }

    /// Infallibly appends `value` (auto-growing heap storage), enabling `var v: OwnedVec<f32> = [1.0, 2.0, 3.0]`.
    pub fun append(mut self, _ value: T) {
        if self.elementCount >= self.cap {
            let next_cap: usize = self.cap < 4 ? 4 : self.cap *% 2
            let stride: u64 = RawBuf.elem_size<T>()
            let next_ptr: u64 = self.data_ptr == 0
                ? RawBuf.alloc(bytes: (next_cap as u64) *% stride)
                : RawBuf.realloc(self.data_ptr, bytes: (next_cap as u64) *% stride)
            if next_ptr == 0 { return }
            self.data_ptr = next_ptr; self.cap = next_cap
        }
        RawBuf.store<T>(self.data_ptr, at: self.elementCount as u64, value)
        self.elementCount += 1
    }

    /// Allocates an empty linear [[OwnedVec]] with initial capacity `initial_cap`.
    pub fun create(initial_cap: usize) throws(OwnedError) -> OwnedVec<T>
    spec { ensures result.elementCount == 0 && result.cap >= 4 } {
        let cap: usize = initial_cap < 4 ? 4 : initial_cap
        let ptr: u64 = RawBuf.alloc(bytes: (cap as u64) *% RawBuf.elem_size<T>())
        if ptr == 0 { throw .allocation_failed }
        OwnedVec<T>(data_ptr: ptr, elementCount: 0, cap: cap)
    }

    pub fun count(self) -> usize spec { ensures result == self.elementCount } { self.elementCount }
    pub fun capacity(self) -> usize spec { ensures result == self.cap } { self.cap }
    pub subscript(self, _ idx: usize) -> T { RawBuf.load<T>(self.data_ptr, at: idx as u64) }
    pub subscript(mut self, _ idx: usize, _ val: T) {
        if idx < self.elementCount && self.data_ptr != 0 { RawBuf.store<T>(self.data_ptr, at: idx as u64, val) }
    }

    private fun grow(mut self) throws(OwnedError) {
        if self.cap >= 268_435_456 { throw .allocation_failed }
        let new_cap: usize = self.cap * 2
        let next_ptr: u64 = RawBuf.realloc(self.data_ptr, bytes: (new_cap as u64) *% RawBuf.elem_size<T>())
        if next_ptr == 0 { throw .allocation_failed }
        self.data_ptr = next_ptr; self.cap = new_cap
    }

    /// Appends `value`, automatically doubling heap capacity via `realloc` when full.
    pub fun push(mut self, _ value: T) throws(OwnedError) {
        if self.elementCount >= self.cap { try self.grow() }
        RawBuf.store<T>(self.data_ptr, at: self.elementCount as u64, value)
        self.elementCount += 1
    }

    /// Returns the element at `index`, throwing `OwnedError.out_of_bounds(index)` if out of range.
    pub fun get(self, at index: usize) throws(OwnedError) -> T {
        if index >= self.elementCount { throw .out_of_bounds(index) }
        RawBuf.load<T>(self.data_ptr, at: index as u64)
    }

    /// Pops and returns the last element, throwing `OwnedError.empty` when empty.
    pub fun pop(mut self) throws(OwnedError) -> T {
        if self.elementCount == 0 { throw .empty }
        self.elementCount -= 1
        RawBuf.load<T>(self.data_ptr, at: self.elementCount as u64)
    }

    /// Transforms every element in place using a capturing or non-capturing closure `(T) -> T`.
    pub fun mapInPlace(mut self, _ transform: (T) -> T) {
        for i in 0..self.elementCount {
            RawBuf.store<T>(self.data_ptr, at: i as u64, transform(RawBuf.load<T>(self.data_ptr, at: i as u64)))
        }
    }

    /// Consumes this linear [[OwnedVec]] and frees its heap buffer.
    pub fun release(move self) { if self.data_ptr != 0 { RawBuf.free(self.data_ptr) } }
}

/// Linear auto-growing heap-backed `u64` vector (`realloc` geometric doubling).
///
/// Declared `linear` so `AlCheck` proves at compile time that every `OwnedVecU64` is
/// explicitly released (`defer { v.release() }`) on both normal return and `throw` paths.
pub linear struct OwnedVecU64: MutableCollection, EmptyInitializable, Releasable, ExpressibleByArrayLiteral {
    type Element = u64
    type ArrayLiteralElement = u64
    var data_ptr: u64
    var elementCount: usize
    var cap: usize

    /// Creates an empty [[OwnedVecU64]] with zero initial heap allocation (satisfies `ExpressibleByArrayLiteral`).
    pub fun empty() -> OwnedVecU64
    spec { ensures result.elementCount == 0 && result.cap == 0 } { OwnedVecU64(data_ptr: 0, elementCount: 0, cap: 0) }

    /// Infallibly appends `value` (auto-growing heap storage), enabling `var v: OwnedVecU64 = [1, 2, 3]`.
    pub fun append(mut self, _ value: u64) {
        if self.elementCount >= self.cap {
            let next_cap: usize = self.cap < 4 ? 4 : self.cap *% 2
            let next_ptr: u64 = self.data_ptr == 0
                ? RawBuf.alloc(bytes: (next_cap *% 8) as u64)
                : RawBuf.realloc(self.data_ptr, bytes: (next_cap *% 8) as u64)
            if next_ptr == 0 { return }
            self.data_ptr = next_ptr; self.cap = next_cap
        }
        RawBuf.store_u64(self.data_ptr, at: self.elementCount as u64, value)
        self.elementCount += 1
    }

    /// Allocates an empty linear [[OwnedVecU64]] with initial capacity `initial_cap`.
    pub fun create(initial_cap: usize) throws(OwnedError) -> OwnedVecU64
    spec { requires initial_cap <= 268_435_456; ensures result.elementCount == 0 && result.cap >= 4 } {
        let cap: usize = initial_cap < 4 ? 4 : initial_cap
        let ptr: u64 = RawBuf.alloc(bytes: (cap * 8) as u64)
        if ptr == 0 { throw .allocation_failed }
        OwnedVecU64(data_ptr: ptr, elementCount: 0, cap: cap)
    }

    pub fun count(self) -> usize spec { ensures result == self.elementCount } { self.elementCount }
    pub fun capacity(self) -> usize spec { ensures result == self.cap } { self.cap }

    /// `Collection` subscript getter (`v[idx]`), returning `0` if out of range.
    pub subscript(self, _ idx: usize) -> u64 { idx < self.elementCount ? RawBuf.load_u64(self.data_ptr, at: idx as u64) : 0 }

    /// `MutableCollection` subscript setter (`v[idx] = val`).
    pub subscript(mut self, _ idx: usize, _ val: u64) { if idx < self.elementCount { RawBuf.store_u64(self.data_ptr, at: idx as u64, val) } }

    private fun grow(mut self) throws(OwnedError) {
        if self.cap >= 268_435_456 { throw .allocation_failed }
        let new_cap: usize = self.cap * 2
        let next_ptr: u64 = RawBuf.realloc(self.data_ptr, bytes: (new_cap * 8) as u64)
        if next_ptr == 0 { throw .allocation_failed }
        self.data_ptr = next_ptr; self.cap = new_cap
    }

    /// Appends `value`, automatically doubling heap capacity via `realloc` when full.
    pub fun push(mut self, _ value: u64) throws(OwnedError) {
        if self.elementCount >= self.cap { try self.grow() }
        RawBuf.store_u64(self.data_ptr, at: self.elementCount as u64, value)
        self.elementCount += 1
    }

    /// Returns the element at `index`, throwing `OwnedError.out_of_bounds(index)` if out of range.
    pub fun get(self, at index: usize) throws(OwnedError) -> u64 {
        if index >= self.elementCount { throw .out_of_bounds(index) }
        RawBuf.load_u64(self.data_ptr, at: index as u64)
    }

    /// Pops and returns the last element, throwing `OwnedError.empty` when empty.
    pub fun pop(mut self) throws(OwnedError) -> u64 {
        if self.elementCount == 0 { throw .empty }
        self.elementCount -= 1
        RawBuf.load_u64(self.data_ptr, at: self.elementCount as u64)
    }

    /// Consumes this linear [[OwnedVecU64]] and frees its heap buffer.
    pub fun release(move self) { if self.data_ptr != 0 { RawBuf.free(self.data_ptr) } }
}

/// Linear auto-rehashing open-addressing `u64 -> u64` hash map (doubles at > 70% load factor).
pub linear struct OwnedMapU64: Releasable {
    var keys_ptr: u64
    var vals_ptr: u64
    var states_ptr: u64
    var mask: usize
    var elementCount: usize

    private fun hash_key(_ key: u64) -> u64 {
        let m1: u64 = (key ^ (key >> 30)) *% 0xBF58476D1CE4E5B9
        let m2: u64 = (m1 ^ (m1 >> 27)) *% 0x94D049BB133111EB
        m2 ^ (m2 >> 31)
    }

    /// Allocates a new linear [[OwnedMapU64]] with initial power-of-two capacity (`8`).
    pub fun create() throws(OwnedError) -> OwnedMapU64
    spec { ensures result.mask == 7 && result.elementCount == 0 } {
        let kp: u64 = RawBuf.alloc(bytes: 64)
        let vp: u64 = RawBuf.alloc(bytes: 64)
        let sp: u64 = RawBuf.alloc(bytes: 8)
        if kp == 0 || vp == 0 || sp == 0 {
            if kp != 0 { RawBuf.free(kp) }
            if vp != 0 { RawBuf.free(vp) }
            if sp != 0 { RawBuf.free(sp) }
            throw .allocation_failed
        }
        OwnedMapU64(keys_ptr: kp, vals_ptr: vp, states_ptr: sp, mask: 7, elementCount: 0)
    }

    pub fun count(self) -> usize spec { ensures result == self.elementCount } { self.elementCount }
    pub fun capacity(self) -> usize
    spec { requires self.mask < 1_000_000_000; ensures result == self.mask + 1 } { self.mask + 1 }

    private fun insert_into(
        kp: u64, vp: u64, sp: u64, mask: usize, key: u64, value: u64
    ) -> bool {
        if mask >= 1_000_000_000 { return false }
        let cap: usize = mask + 1
        let h: u64 = OwnedMapU64.hash_key(key)
        let start: usize = (h as usize) & mask
        var first_tomb: usize = cap
        for step in 0..cap {
            let idx: usize = (start +% step) & mask
            let st: u8 = RawBuf.load_u8(sp, at: idx as u64)
            if st == 1 && RawBuf.load_u64(kp, at: idx as u64) == key {
                RawBuf.store_u64(vp, at: idx as u64, value)
                return false
            }
            if st == 2 && first_tomb == cap { first_tomb = idx }
            if st == 0 {
                let dst: usize = first_tomb < cap ? first_tomb : idx
                RawBuf.store_u64(kp, at: dst as u64, key)
                RawBuf.store_u64(vp, at: dst as u64, value)
                RawBuf.store_u8(sp, at: dst as u64, 1)
                return true
            }
        }
        false
    }

    private fun rehash(mut self) throws(OwnedError) {
        if self.mask >= 134_217_728 { throw .allocation_failed }
        let old_cap: usize = self.mask + 1
        let new_cap: usize = old_cap * 2
        let new_mask: usize = new_cap - 1
        let nkp: u64 = RawBuf.alloc(bytes: (new_cap * 8) as u64)
        let nvp: u64 = RawBuf.alloc(bytes: (new_cap * 8) as u64)
        let nsp: u64 = RawBuf.alloc(bytes: new_cap as u64)
        if nkp == 0 || nvp == 0 || nsp == 0 {
            if nkp != 0 { RawBuf.free(nkp) }
            if nvp != 0 { RawBuf.free(nvp) }
            if nsp != 0 { RawBuf.free(nsp) }
            throw .allocation_failed
        }
        for i in 0..old_cap {
            if RawBuf.load_u8(self.states_ptr, at: i as u64) == 1 {
                let k: u64 = RawBuf.load_u64(self.keys_ptr, at: i as u64)
                let v: u64 = RawBuf.load_u64(self.vals_ptr, at: i as u64)
                let _ins: bool = OwnedMapU64.insert_into(nkp, nvp, nsp, mask: new_mask, key: k, value: v)
            }
        }
        RawBuf.free(self.keys_ptr); RawBuf.free(self.vals_ptr); RawBuf.free(self.states_ptr)
        self.keys_ptr = nkp; self.vals_ptr = nvp; self.states_ptr = nsp; self.mask = new_mask
    }

    /// Inserts or updates `(key, value)`, automatically rehashing when load exceeds 70%.
    pub fun put(mut self, key: u64, value: u64) throws(OwnedError) {
        if self.mask >= 134_217_728 || self.elementCount >= 134_217_728 { throw .allocation_failed }
        if (self.elementCount + 1) * 10 >= (self.mask + 1) * 7 { try self.rehash() }
        if OwnedMapU64.insert_into(self.keys_ptr, self.vals_ptr, self.states_ptr, mask: self.mask, key: key, value: value) {
            self.elementCount += 1
        }
    }

    /// Looks up `key`, throwing `OwnedError.key_not_found` when absent.
    pub fun get(self, key: u64) throws(OwnedError) -> u64 {
        if self.mask >= 1_000_000_000 { throw .key_not_found }
        let cap: usize = self.mask + 1
        let start: usize = (OwnedMapU64.hash_key(key) as usize) & self.mask
        for step in 0..cap {
            let idx: usize = (start +% step) & self.mask
            let st: u8 = RawBuf.load_u8(self.states_ptr, at: idx as u64)
            if st == 0 { throw .key_not_found }
            if st == 1 && RawBuf.load_u64(self.keys_ptr, at: idx as u64) == key {
                return RawBuf.load_u64(self.vals_ptr, at: idx as u64)
            }
        }
        throw .key_not_found
    }

    /// Consumes this linear [[OwnedMapU64]] and frees all backing heap buffers.
    pub fun release(move self) {
        if self.keys_ptr != 0 { RawBuf.free(self.keys_ptr) }
        if self.vals_ptr != 0 { RawBuf.free(self.vals_ptr) }
        if self.states_ptr != 0 { RawBuf.free(self.states_ptr) }
    }
}

suite "Linear Heap-Growing OwnedVecU64 & Auto-Rehashing OwnedMapU64" {
    throws test "OwnedVecU64 auto-grows via realloc across 64 pushes and throws out_of_bounds" {
        var v: OwnedVecU64 = try OwnedVecU64.create(initial_cap: 4)
        for i in 0..64 { try v.push((i as u64) *% 3 +% 1) }
        let first: u64 = try v.get(at: 0)
        let last: u64 = try v.pop()
        let oob: usize = do { let _x: u64 = try v.get(at: 999); 0 } catch err {
            switch err { case .out_of_bounds(i) { i } default { 0 } }
        }
        v.capacity() >= 64 && v.count() == 63 && first == 1 && last == 190 && oob == 999
    }

    throws test "OwnedMapU64 auto-rehashes from 8 -> 64 slots across 40 insertions without losing entries" {
        var m: OwnedMapU64 = try OwnedMapU64.create()
        for i in 1..41 { try m.put(key: (i as u64) *% 100, value: (i as u64) *% 7) }
        let v1: u64 = try m.get(key: 100)
        let v40: u64 = try m.get(key: 4000)
        let missing: bool = do { let _x: u64 = try m.get(key: 999_999); false } catch err {
            switch err { case .key_not_found { true } default { false } }
        }
        m.count() == 40 && m.capacity() >= 64 && v1 == 7 && v40 == 280 && missing
    }

    throws test "Generic linear OwnedVec<u32> & OwnedVec<f32> auto-grow and run capturing mapInPlace closures" {
        var vu32: OwnedVec<u32> = try OwnedVec<u32>.create(initial_cap: 4)
        for i in 0..20 { try vu32.push(i as u32) }
        let factor: u32 = 3
        let offset: u32 = 5
        vu32.mapInPlace({ x in x *% factor +% offset })
        let u0: u32 = try vu32.get(at: 0)
        let u19: u32 = try vu32.get(at: 19)

        var vf32: OwnedVec<f32> = [1.0, 2.0, 3.0]
        let gain: f32 = 2.5
        vf32.mapInPlace({ v in v * gain })
        let f2: f32 = try vf32.get(at: 2)

        var lit: OwnedVecU64 = [10, 20, 30]

        vu32.capacity() >= 20 && u0 == 5 && u19 == 62 && f2 == 7.5
            && lit.count() == 3 && lit[0] == 10 && lit[2] == 30
    }
}
