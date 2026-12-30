/// Generational Object Pool (`ObjectPool<T>`) & ABA-Safe `ObjectHandle` —
/// the canonical `al` pattern for shared object identities, cyclic graphs, DOM/scene trees,
/// and entity registries without `class`, reference cycles, or garbage collection.
///
/// Allocates a single contiguous 16-byte-section-aligned `[values | generations | occupancy]` slab
/// sized by `UnsafeRawBuffer.stride<T>()` (or explicit `slotBytes:` for multi-word structs).
///
/// ```al
/// var pool = ObjectPool<u64>(capacity: 8)
/// let h: ObjectHandle = pool.insert(42)
/// expect(pool.isLive(h) && pool.getOr(h, fallback: 0) == 42)
/// expect(pool.remove(h) && !pool.isLive(h))
/// pool.release()
/// ```
proven mod al.std.core.object_pool

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Compact 64-bit generational object handle (`index` + `generation`) preventing ABA / use-after-free bugs.
/// `Equatable` and `Hashable` are compiler-synthesized directly from the protocol conformance.
pub struct ObjectHandle: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Zero-based slot index inside the owning `ObjectPool`.
    pub let index: u32
    /// Non-zero generation counter (`0` denotes the null/invalid handle).
    pub let generation: u32

    /// Canonical invalid/null handle (`generation == 0`) supporting dot-shorthand `.invalid`.
    pub static let invalid: ObjectHandle = ObjectHandle(index: 0, generation: 0)

    /// Canonical invalid/null handle (`generation == 0`) supporting dot-shorthand `.null`.
    pub static var null: ObjectHandle spec { effects no_alloc, no_recursion } {
        ObjectHandle(index: 0, generation: 0)
    }

    /// `true` iff this handle is valid (non-zero generation).
    pub var isValid: bool spec { effects no_alloc, no_recursion } { self.generation != 0 }

    /// `true` iff this handle is null (`generation == 0`).
    pub var isNull: bool spec { effects no_alloc, no_recursion } {
        self.generation == 0
    }

    /// Returns `true` iff `self` and `other` reference the exact same slot and generation.
    pub fun equals(_ other: ObjectHandle) -> bool
    spec { effects no_alloc, no_recursion } {
        self == other
    }

    /// Packs `(generation << 32) | index` into a single 64-bit integer key.
    pub var packed: u64 spec { effects no_alloc, no_recursion } {
        ((self.generation as u64) << 32) | (self.index as u64)
    }

    /// `TextOutputStreamable`: streams `"ObjectHandle(idx=<i>, gen=<g>)"` or `"ObjectHandle(null)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.generation == 0 { return TextStreamFmt.writeText(to: &out, b"ObjectHandle(null)") }
        TextStreamFmt.writeText(to: &out, b"ObjectHandle(idx=")
            && TextStreamFmt.writeU64(to: &out, self.index as u64)
            && TextStreamFmt.writeText(to: &out, b", gen=")
            && TextStreamFmt.writeU64(to: &out, self.generation as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this handle into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// Linear generational arena managing up to `capacity` live objects of type `T` with O(1) insert/get/remove.
pub linear struct ObjectPool<T>: Releasable {
    private var valuesPtr: u64
    private var gensPtr: u64
    private var statePtr: u64
    private var capCount: usize
    private var liveCount: usize
    private var slotStride: u64

    private static fun alignUp8(_ bytes: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        (bytes +% 7) & (~7)
    }

    private static fun alignUp16(_ bytes: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        (bytes +% 15) & (~15)
    }

    private static fun rawElementStride() -> u64
    spec { effects no_alloc, no_recursion } {
        let s: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        s > 0 ? s : 8
    }

    private static fun allocSlab(capacity: usize, stride: u64) -> ObjectPool<T> {
        let cap: usize = capacity == 0 ? 1 : (capacity > 4_194_304 ? 4_194_304 : capacity)
        let clampedStride: u64 = stride > 1_048_576 ? 1_048_576 : (stride > 0 ? stride : 8)
        let vBytes: u64 = ObjectPool<T>.alignUp16((cap as u64) *% clampedStride)
        let gBytes: u64 = ObjectPool<T>.alignUp16((cap as u64) *% 4)
        let sBytes: u64 = ObjectPool<T>.alignUp16(cap as u64)
        let base: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: vBytes +% gBytes +% sBytes) }
        if base == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let gp: u64 = base +% vBytes
        let sp: u64 = gp +% gBytes
        unsafe {
            var gArr: *u32 = gp
            var sArr: *u8 = sp
            for i in 0..cap {
                gArr[i] = 1
                sArr[i] = 0
            }
        }
        ObjectPool<T>(valuesPtr: base, gensPtr: gp, statePtr: sp, capCount: cap, liveCount: 0, slotStride: clampedStride)
    }

    /// Allocates a new generational `ObjectPool<T>` holding up to `capacity` objects (`1..=1_048_576`)
    /// in a single contiguous 16-byte-section-aligned `[values | generations | occupancy]` slab
    /// using exact `UnsafeRawBuffer.stride<T>()` bytes per slot.
    pub init(capacity: usize) {
        ObjectPool<T>.allocSlab(capacity: capacity, stride: ObjectPool<T>.rawElementStride())
    }

    /// Allocates a single contiguous 16-byte-section-aligned `ObjectPool<T>` with at least `slotBytes`
    /// (8-byte aligned) per slot for multi-word structs without adjacent-slot overlap.
    pub init(capacity: usize, slotBytes: usize) {
        let minStride: u64 = ObjectPool<T>.rawElementStride()
        let reqStride: u64 = ObjectPool<T>.alignUp8(slotBytes as u64)
        let stride: u64 = reqStride > minStride ? reqStride : minStride
        ObjectPool<T>.allocSlab(capacity: capacity, stride: stride)
    }

    /// Number of currently live objects in the pool.
    pub var count: usize spec { effects no_alloc, no_recursion } { self.liveCount }

    /// Maximum number of concurrent objects this pool can hold.
    pub var capacity: usize spec { effects no_alloc, no_recursion } { self.capCount }

    /// Per-slot byte stride inside the contiguous values slab.
    pub var elementStride: u64 spec { effects no_alloc, no_recursion } { self.slotStride }

    /// `true` when zero objects are currently live.
    pub var isEmpty: bool spec { effects no_alloc, no_recursion } { self.liveCount == 0 }

    /// `true` when all pool slots are currently occupied (`count >= capacity`).
    pub var isFull: bool spec { effects no_alloc, no_recursion } { self.liveCount >= self.capCount }

    /// Free slots currently available without removing live objects (`capacity - count`).
    pub var remainingCapacity: usize spec { effects no_alloc, no_recursion } {
        self.capCount > self.liveCount ? (self.capCount -% self.liveCount) : 0
    }

    /// Streams a non-consuming summary `"ObjectPool(live=<n>/<cap>, stride=<s>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"ObjectPool(live=")
            && TextStreamFmt.writeU64(to: &out, self.liveCount as u64)
            && TextStreamFmt.writeByte(to: &out, '/')
            && TextStreamFmt.writeU64(to: &out, self.capCount as u64)
            && TextStreamFmt.writeText(to: &out, b", stride=")
            && TextStreamFmt.writeU64(to: &out, self.slotStride)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this pool's live/capacity summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 64)
        _ = self.writeSummary(to: &s)
        s
    }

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

    /// Returns the stable byte address of the live slot at `handle` (`0` if stale or null).
    pub fun slotAddress(_ handle: ObjectHandle) -> u64 {
        if !self.isLive(handle) || self.valuesPtr == 0 {
            return 0
        }
        self.valuesPtr +% ((handle.index as u64) *% self.slotStride)
    }

    /// Reserves the first free zero-initialized slot of `elementStride` bytes and returns its handle (or `.null` if full).
    pub mutating fun allocSlot() -> ObjectHandle {
        if self.liveCount >= self.capCount || self.statePtr == 0 {
            return ObjectHandle.null
        }
        for i in 0..self.capCount {
            if unsafe { (self.statePtr as *u8)[i] } == 0 {
                let slotAddr: u64 = self.valuesPtr +% ((i as u64) *% self.slotStride)
                unsafe {
                    var sArr: *u8 = self.statePtr
                    sArr[i] = 1
                    var raw: Span<u8> = Span(slotAddr as *u8, count: self.slotStride as usize)
                    for b in 0..raw.count {
                        raw[b] = 0
                    }
                }
                let gen: u32 = unsafe { (self.gensPtr as *u32)[i] }
                self.liveCount +%= 1
                return ObjectHandle(index: i as u32, generation: gen)
            }
        }
        ObjectHandle.null
    }

    /// Inserts `value` into the first free slot and returns its generational `ObjectHandle` (or `.null` if full).
    pub mutating fun insert(_ value: T) -> ObjectHandle {
        if self.liveCount >= self.capCount || self.statePtr == 0 {
            return ObjectHandle.null
        }
        for i in 0..self.capCount {
            if unsafe { (self.statePtr as *u8)[i] } == 0 {
                let slotAddr: u64 = self.valuesPtr +% ((i as u64) *% self.slotStride)
                unsafe {
                    var sArr: *u8 = self.statePtr
                    sArr[i] = 1
                    UnsafeRawBuffer.store<T>(slotAddr, at: 0, value)
                }
                let gen: u32 = unsafe { (self.gensPtr as *u32)[i] }
                self.liveCount +%= 1
                return ObjectHandle(index: i as u32, generation: gen)
            }
        }
        ObjectHandle.null
    }

    /// Returns the object stored at `handle`, or `fallback` when `handle` is stale or null.
    pub fun getOr(_ handle: ObjectHandle, fallback: T) -> T {
        if !self.isLive(handle) {
            return fallback
        }
        let slotAddr: u64 = self.valuesPtr +% ((handle.index as u64) *% self.slotStride)
        unsafe { UnsafeRawBuffer.load<T>(slotAddr, at: 0) }
    }

    /// Overwrites the live object at `handle`; returns `false` if `handle` is stale or null.
    pub mutating fun set(_ handle: ObjectHandle, _ value: T) -> bool {
        if !self.isLive(handle) {
            return false
        }
        let slotAddr: u64 = self.valuesPtr +% ((handle.index as u64) *% self.slotStride)
        unsafe { UnsafeRawBuffer.store<T>(slotAddr, at: 0, value) }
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

    /// Releases the single backing pool slab deterministically (zero leaks).
    pub consuming fun release() {
        if self.valuesPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.valuesPtr) }
        }
    }
}

struct Node3 {
    var a: u64
    var b: u64
    var c: u64
}

#assert(reflect.sizeOf(Node3) == 24)

private fun writeNode3(at addr: u64, _ node: Node3) {
    unsafe {
        var words: Span<u64> = Span(addr as *u64, count: 3)
        words[0] = node.a
        words[1] = node.b
        words[2] = node.c
    }
}

private fun readNode3(at addr: u64) -> Node3 {
    unsafe {
        let words: Span<u64> = Span(addr as *u64, count: 3)
        Node3(a: words[0], b: words[1], c: words[2])
    }
}

test "ObjectPool<T> provides ABA-safe generational object handles without class or GC" {
    var pool = ObjectPool<u64>(capacity: 4)
    expect(pool.isEmpty && pool.capacity == 4 && pool.elementStride == 8)
    let h1: ObjectHandle = pool.insert(10)
    let h2: ObjectHandle = pool.insert(20)
    expect(!h1.isNull && pool.count == 2 && pool.getOr(h1, fallback: 0) == 10 && pool.getOr(h2, fallback: 0) == 20)
    expect(pool.set(h1, 15) && pool.getOr(h1, fallback: 0) == 15)
    expect(pool.remove(h1) && !pool.isLive(h1) && pool.getOr(h1, fallback: 999) == 999)
    // Re-inserting reuses slot 0 with generation 2 — stale h1 stays invalid!
    let h3: ObjectHandle = pool.insert(30)
    var hx1 = Hasher(k0: 1, k1: 2)
    var hx2 = Hasher(k0: 1, k1: 2)
    h3.hash(into: &hx1)
    h3.hash(into: &hx2)
    let inv: ObjectHandle = .invalid
    expect(inv.isNull && !inv.isValid && h3.isValid && h3.packed != 0)
    expect(h3.index == h1.index && h3.generation != h1.generation && h1 != h3 && !h1.equals(h3))
    expect(hx1.finalize() == hx2.finalize())
    expect(!pool.isLive(h1) && pool.isLive(h3) && pool.getOr(h3, fallback: 0) == 30)
    pool.release()
}

test "ObjectPool<Node3> stores 24-byte multi-field structs with zero adjacent-slot corruption" {
    var pool = ObjectPool<Node3>(capacity: 4, slotBytes: 24)
    expect(pool.isEmpty && pool.capacity == 4 && pool.elementStride == 24)
    let h0: ObjectHandle = pool.allocSlot()
    let h1: ObjectHandle = pool.allocSlot()
    let h2: ObjectHandle = pool.allocSlot()
    let a0: u64 = pool.slotAddress(h0)
    let a1: u64 = pool.slotAddress(h1)
    let a2: u64 = pool.slotAddress(h2)
    expect(a0 != 0 && a1 == a0 +% 24 && a2 == a1 +% 24)
    writeNode3(at: a0, Node3(a: 0x1111_0001, b: 0x1111_0002, c: 0x1111_0003))
    writeNode3(at: a1, Node3(a: 0x2222_0001, b: 0x2222_0002, c: 0x2222_0003))
    writeNode3(at: a2, Node3(a: 0x3333_0001, b: 0x3333_0002, c: 0x3333_0003))
    let n0: Node3 = readNode3(at: a0)
    let n1: Node3 = readNode3(at: a1)
    let n2: Node3 = readNode3(at: a2)
    expect(n0.a == 0x1111_0001 && n0.b == 0x1111_0002 && n0.c == 0x1111_0003)
    expect(n1.a == 0x2222_0001 && n1.b == 0x2222_0002 && n1.c == 0x2222_0003)
    expect(n2.a == 0x3333_0001 && n2.b == 0x3333_0002 && n2.c == 0x3333_0003)
    // Remove middle slot and reuse it: stale h1 becomes invalid while h0 & h2 stay intact!
    expect(pool.remove(h1) && !pool.isLive(h1) && pool.slotAddress(h1) == 0)
    let h1New: ObjectHandle = pool.allocSlot()
    let a1New: u64 = pool.slotAddress(h1New)
    expect(h1New.index == h1.index && h1New.generation != h1.generation && a1New == a1)
    let z1: Node3 = readNode3(at: a1New)
    expect(z1.a == 0 && z1.b == 0 && z1.c == 0)
    writeNode3(at: a1New, Node3(a: 0x4444_0001, b: 0x4444_0002, c: 0x4444_0003))
    let n0After: Node3 = readNode3(at: a0)
    let n1After: Node3 = readNode3(at: a1New)
    let n2After: Node3 = readNode3(at: a2)
    expect(n0After.a == 0x1111_0001 && n0After.b == 0x1111_0002 && n0After.c == 0x1111_0003)
    expect(n1After.a == 0x4444_0001 && n1After.b == 0x4444_0002 && n1After.c == 0x4444_0003)
    expect(n2After.a == 0x3333_0001 && n2After.b == 0x3333_0002 && n2After.c == 0x3333_0003)
    pool.release()
}
