/// Generational Object Pool (`ObjectPool<T>`) & ABA-Safe `ObjectHandle` —
/// the canonical `al` pattern for shared object identities, cyclic graphs, DOM/scene trees,
/// and entity registries without `class`, reference cycles, or garbage collection.
///
/// ```al
/// var pool = ObjectPool<u64>.create(capacity: 8)
/// let h: ObjectHandle = pool.insert(42)
/// expect(pool.isLive(h) && pool.getOr(h, fallback: 0) == 42)
/// expect(pool.remove(h) && !pool.isLive(h))
/// pool.release()
/// ```
proven mod al.std.core.object_pool

use al.std.core.ops

/// Compact 64-bit generational object handle (`index` + `generation`) preventing ABA / use-after-free bugs.
/// `Equatable` and `Hashable` are compiler-synthesized directly from the protocol conformance.
pub struct ObjectHandle: Equatable, Hashable, Sendable {
    /// Zero-based slot index inside the owning `ObjectPool`.
    pub let index: u32
    /// Non-zero generation counter (`0` denotes the null/invalid handle).
    pub let generation: u32

    /// Canonical invalid/null handle (`generation == 0`) supporting dot-shorthand `.invalid`.
    pub static let invalid: ObjectHandle = ObjectHandle(index: 0, generation: 0)

    /// Canonical invalid/null handle (`generation == 0`).
    pub static fun null() -> ObjectHandle
    spec { effects no_alloc, no_recursion } {
        ObjectHandle(index: 0, generation: 0)
    }

    /// `true` iff this handle is valid (non-zero generation).
    pub var isValid: bool { self.generation != 0 }

    /// `true` iff this handle is null (`generation == 0`).
    pub var isNullValue: bool { self.generation == 0 }

    /// Returns `true` iff this handle is null (`generation == 0`).
    pub fun isNull() -> bool
    spec { effects no_alloc, no_recursion } {
        self.generation == 0
    }

    /// Returns `true` iff `self` and `other` reference the exact same slot and generation.
    pub fun equals(_ other: ObjectHandle) -> bool
    spec { effects no_alloc, no_recursion } {
        self == other
    }

    /// Packs `(generation << 32) | index` into a single 64-bit integer key.
    pub fun packed() -> u64
    spec { effects no_alloc, no_recursion } {
        ((self.generation as u64) << 32) | (self.index as u64)
    }
}

/// Linear generational arena managing up to `capacity` live objects of type `T` with O(1) insert/get/remove.
pub linear struct ObjectPool<T>: Releasable {
    private var valuesPtr: u64
    private var gensPtr: u64
    private var statePtr: u64
    private var capCount: usize
    private var liveCount: usize

    /// Allocates a new generational `ObjectPool<T>` holding up to `capacity` objects (`1..=1_048_576`).
    pub static fun create(capacity: usize) -> ObjectPool<T> {
        let cap: usize = capacity == 0 ? 1 : (capacity > 1_048_576 ? 1_048_576 : capacity)
        let vBytes: u64 = (cap as u64) *% 8
        let gBytes: u64 = (cap as u64) *% 4
        let sBytes = cap as u64
        let vp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: vBytes) }
        let gp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: gBytes) }
        let sp: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: sBytes) }
        if vp == 0 || gp == 0 || sp == 0 {
            if vp != 0 {
                unsafe { UnsafeRawBuffer.free(vp) }
            }
            if gp != 0 {
                unsafe { UnsafeRawBuffer.free(gp) }
            }
            if sp != 0 {
                unsafe { UnsafeRawBuffer.free(sp) }
            }
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            var gArr: *u32 = gp
            var sArr: *u8 = sp
            for i in 0..cap {
                gArr[i] = 1
                sArr[i] = 0
            }
        }
        ObjectPool<T>(valuesPtr: vp, gensPtr: gp, statePtr: sp, capCount: cap, liveCount: 0)
    }

    /// Number of currently live objects in the pool.
    pub fun count() -> usize
    spec { effects no_alloc, no_recursion } { self.liveCount }

    /// Maximum number of concurrent objects this pool can hold.
    pub fun capacity() -> usize
    spec { effects no_alloc, no_recursion } { self.capCount }

    /// Returns `true` when zero objects are currently live.
    pub fun isEmpty() -> bool
    spec { effects no_alloc, no_recursion } { self.liveCount == 0 }

    /// Returns `true` iff `handle` refers to a currently live object with matching generation.
    pub fun isLive(_ handle: ObjectHandle) -> bool {
        if handle.generation == 0 || (handle.index as usize) >= self.capCount || self.statePtr == 0 {
            return false
        }
        let idx = handle.index as usize
        let occupied: u8 = unsafe { (self.statePtr as *u8)[idx] }
        let gen: u32 = unsafe { (self.gensPtr as *u32)[idx] }
        occupied != 0 && gen == handle.generation
    }

    /// Inserts `value` into the first free slot and returns its generational `ObjectHandle` (or `.null()` if full).
    pub mutating fun insert(_ value: T) -> ObjectHandle {
        if self.liveCount >= self.capCount || self.statePtr == 0 {
            return ObjectHandle.null()
        }
        for i in 0..self.capCount {
            if unsafe { (self.statePtr as *u8)[i] } == 0 {
                unsafe {
                    var sArr: *u8 = self.statePtr
                    var vArr: *u64 = self.valuesPtr
                    sArr[i] = 1
                    vArr[i] = value as u64
                }
                let gen: u32 = unsafe { (self.gensPtr as *u32)[i] }
                self.liveCount +%= 1
                return ObjectHandle(index: i as u32, generation: gen)
            }
        }
        ObjectHandle.null()
    }

    /// Returns the object stored at `handle`, or `fallback` when `handle` is stale or null.
    pub fun getOr(_ handle: ObjectHandle, fallback: T) -> T {
        if !self.isLive(handle) {
            return fallback
        }
        let idx = handle.index as usize
        unsafe { ((self.valuesPtr as *u64)[idx]) as T }
    }

    /// Overwrites the live object at `handle`; returns `false` if `handle` is stale or null.
    pub mutating fun set(_ handle: ObjectHandle, _ value: T) -> bool {
        if !self.isLive(handle) {
            return false
        }
        let idx = handle.index as usize
        unsafe {
            var vArr: *u64 = self.valuesPtr
            vArr[idx] = value as u64
        }
        true
    }

    /// Removes the object at `handle` and increments the slot's generation so all stale handles become invalid.
    pub mutating fun remove(_ handle: ObjectHandle) -> bool {
        if !self.isLive(handle) {
            return false
        }
        let idx = handle.index as usize
        unsafe {
            var sArr: *u8 = self.statePtr
            var gArr: *u32 = self.gensPtr
            sArr[idx] = 0
            let nextGen: u32 = gArr[idx] +% 1
            gArr[idx] = nextGen == 0 ? 1 : nextGen
        }
        self.liveCount -%= 1
        true
    }

    /// Releases all backing pool buffers deterministically (zero leaks).
    pub consuming fun release() {
        if self.valuesPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.valuesPtr) }
        }
        if self.gensPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.gensPtr) }
        }
        if self.statePtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.statePtr) }
        }
    }
}

test "ObjectPool<T> provides ABA-safe generational object handles without class or GC" {
    var pool = ObjectPool<u64>.create(capacity: 4)
    expect(pool.isEmpty() && pool.capacity() == 4)
    let h1: ObjectHandle = pool.insert(10)
    let h2: ObjectHandle = pool.insert(20)
    expect(!h1.isNull() && pool.count() == 2 && pool.getOr(h1, fallback: 0) == 10 && pool.getOr(h2, fallback: 0) == 20)
    expect(pool.set(h1, 15) && pool.getOr(h1, fallback: 0) == 15)
    expect(pool.remove(h1) && !pool.isLive(h1) && pool.getOr(h1, fallback: 999) == 999)
    // Re-inserting reuses slot 0 with generation 2 — stale h1 stays invalid!
    let h3: ObjectHandle = pool.insert(30)
    var hx1 = Hasher(k0: 1, k1: 2)
    var hx2 = Hasher(k0: 1, k1: 2)
    h3.hash(into: &hx1)
    h3.hash(into: &hx2)
    let inv: ObjectHandle = .invalid
    expect(inv.isNullValue && !inv.isValid && h3.isValid)
    expect(h3.index == h1.index && h3.generation != h1.generation && h1 != h3 && !h1.equals(h3))
    expect(hx1.finalize() == hx2.finalize())
    expect(!pool.isLive(h1) && pool.isLive(h3) && pool.getOr(h3, fallback: 0) == 30)
    pool.release()
}
