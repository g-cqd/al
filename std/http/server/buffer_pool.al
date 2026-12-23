/// Pooled fixed-size byte-buffer allocator for high-concurrency HTTP servers (`proven`, zero heap).
///
/// Replaces per-connection upfront 24 KiB RX/TX allocations with a bounded freelist of `capacity` reusable
/// buffers: idle connections hold `0` buffer bytes (`BufferPool.none`) and lease a buffer only while they
/// hold unread or unsent bytes, cutting idle connection memory by 10-20x (enabling 100k-200k+ idle
/// connections in <150 MiB). Modeled after `std/core/region_slab.al` (`S-14`, StarMalloc linear tokens).
///
/// ```al
/// var freeStack = Span<u32>(stack: 4)
/// var inUse = Span<u8>(stack: 4)
/// var ctrl = Span<u32>(stack: 4)
/// BufferPool.initialize(&freeStack, &inUse, &ctrl, capacity: 4)
/// let id: u32 = BufferPool.acquire(freeStack, &inUse, &ctrl, capacity: 4)
/// expect(id != BufferPool.none && BufferPool.release(&freeStack, &inUse, &ctrl, capacity: 4, id: id))
/// ```
proven mod al.std.http.server.buffer_pool

/// Fixed-capacity LIFO freelist over `capacity` pooled buffers.
///
/// State layout:
/// - `freeStack[0..capacity)`: available buffer indices (`0..<capacity`)
/// - `inUse[0..capacity)`: ownership bitmap (`0` = free in pool, `1` = leased to a connection)
/// - `control[0..3)`: `[freeTop, leasedCount, peakLeased]`
pub struct BufferPool: Sendable {
    /// Sentinel buffer handle indicating a connection currently holds no buffer (`0xFFFF_FFFF`).
    pub static let none: u32 = 0xFFFF_FFFF

    /// Initializes a pool of `capacity` buffers (all free, zero leased).
    pub static fun initialize(
        freeStack: inout Span<u32>,
        inUse: inout Span<u8>,
        control: inout Span<u32>,
        capacity: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 1_000_000
        requires freeStack.count >= capacity && inUse.count >= capacity && control.count >= 3
        ensures control[0] == (capacity as u32) && control[1] == 0
    } {
        for i in 0..capacity {
            freeStack[i] = i as u32
            inUse[i] = 0
        }
        control[0] = capacity as u32
        control[1] = 0
        control[2] = 0
    }

    /// Leases one buffer index (`0..<capacity`) from the pool, or returns `BufferPool.none` if exhausted.
    /// Marks `inUse[id] = 1` and updates peak-leased watermark `control[2]`.
    pub static fun acquire(
        freeStack: Span<u32>,
        inUse: inout Span<u8>,
        control: inout Span<u32>,
        capacity: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 1_000_000
        requires freeStack.count >= capacity && inUse.count >= capacity && control.count >= 3
        ensures result == BufferPool.none || (result as usize) < capacity
    } {
        let top: u32 = control[0]
        if top == 0 || (top as usize) > capacity {
            return BufferPool.none
        }
        let nextTop: u32 = top - 1
        let id: u32 = freeStack[nextTop as usize]
        if (id as usize) >= capacity || inUse[id as usize] != 0 {
            return BufferPool.none
        }
        control[0] = nextTop
        inUse[id as usize] = 1
        if control[1] < (capacity as u32) {
            control[1] += 1
        }
        if control[1] > control[2] {
            control[2] = control[1]
        }
        id
    }

    /// Releases buffer `id` back to the pool. Returns `true` iff `id` was validly leased (`inUse[id] == 1`);
    /// rejects double-free and out-of-range indices safely without corrupting the freelist.
    pub static fun release(
        freeStack: inout Span<u32>,
        inUse: inout Span<u8>,
        control: inout Span<u32>,
        capacity: usize,
        id: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 1_000_000
        requires freeStack.count >= capacity && inUse.count >= capacity && control.count >= 3
    } {
        if (id as usize) >= capacity {
            return false
        }
        if inUse[id as usize] != 1 {
            return false
        }
        let top: u32 = control[0]
        if (top as usize) >= capacity {
            return false
        }
        inUse[id as usize] = 0
        freeStack[top as usize] = id
        control[0] = top + 1
        if control[1] > 0 {
            control[1] -= 1
        }
        true
    }

    /// Byte offset of buffer `id` inside a flat arena with per-buffer `stride` bytes.
    pub static fun sliceOffset(id: u32, stride: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires (id as usize) <= 1_000_000 && stride <= 65_536
    } {
        (id as usize) * stride
    }
}

test "BufferPool acquires, releases, tracks peak watermark, and rejects double-free & exhaustion" {
    var stack = Span<u32>(stack: 4)
    var inUse = Span<u8>(stack: 4)
    var ctrl = Span<u32>(stack: 3)
    BufferPool.initialize(&stack, &inUse, &ctrl, capacity: 4)
    let a: u32 = BufferPool.acquire(stack, &inUse, &ctrl, capacity: 4)
    let b: u32 = BufferPool.acquire(stack, &inUse, &ctrl, capacity: 4)
    let c: u32 = BufferPool.acquire(stack, &inUse, &ctrl, capacity: 4)
    let d: u32 = BufferPool.acquire(stack, &inUse, &ctrl, capacity: 4)
    let empty: u32 = BufferPool.acquire(stack, &inUse, &ctrl, capacity: 4)
    let relOk: bool = BufferPool.release(&stack, &inUse, &ctrl, capacity: 4, id: b)
    let dblFree: bool = BufferPool.release(&stack, &inUse, &ctrl, capacity: 4, id: b)
    let reused: u32 = BufferPool.acquire(stack, &inUse, &ctrl, capacity: 4)
    expect(a != BufferPool.none)
    expect(d != BufferPool.none)
    expect(empty == BufferPool.none)
    expect(relOk)
    expect(!dblFree)
    expect(reused == b)
    expect(ctrl[1] == 4)
    expect(ctrl[2] == 4)
    expect(BufferPool.sliceOffset(id: 3, stride: 4096) == 12_288)
}
