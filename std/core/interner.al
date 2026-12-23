/// Bounded string interner & scratch-pool bump allocator (port of `AemiKernel` `StringInterner` / `ScratchPool`).
/// Fixed-capacity, open-addressed FNV-1a hash table over a caller-provided byte slab + index table (`proven`, zero heap).
///
/// ```al
/// let h1: u64 = StringInterner.fnv1a(b"alpha", at: 0, length: 5)
/// let h2: u64 = StringInterner.fnv1a(b"alpha", at: 0, length: 5)
/// expect(h1 == h2 && h1 != 0)
/// ```
proven mod al.std.core.interner

use al.std.core.bytes

/// FNV-1a 64-bit hash and bounded byte-slab string interner.
/// `slots` holds 2 words per hash bucket (`[offset, length]`, with `length == 0xFFFF_FFFF` marking empty);
/// `state` holds 2 words (`[usedBytes, count]`).
pub struct StringInterner: Sendable {
    /// Sentinel length value indicating an unoccupied slot (`0xFFFF_FFFF`).
    pub static let emptySlot: u64 = 0xFFFF_FFFF
    /// Returned when the interner table or byte slab is full (`0xFFFF_FFFF`).
    pub static let full: usize = 0xFFFF_FFFF

    /// 64-bit FNV-1a hash of `buf[start..start + len)` (deterministic, non-cryptographic).
    pub static fun fnv1a(_ buf: Span<u8>, at start: usize, length len: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= buf.count && len <= buf.count - start && buf.count <= 1_000_000_000
    } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..len {
            h = h ^ (buf[start + i] as u64)
            h *%= 0x0000_0100_0000_01B3
        }
        h
    }

    /// Initializes an interner's bucket table (`slots.count == 2 * capacity`) and `state[0..2)`.
    pub static fun reset(slots: inout Span<u64>, state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires slots.count <= 1_000_000 && state.count >= 2
    } {
        for i in 0..slots.count {
            slots[i] = StringInterner.emptySlot
        }
        state[0] = 0
        state[1] = 0
    }

    private static fun slabMatches(_ slab: Span<u8>, slabOff: usize, slabLen: usize, _ key: Span<u8>, at start: usize, length len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires slab.count <= 1_000_000_000 && start <= key.count && len <= key.count - start && key.count <= 1_000_000_000
    } {
        if slabLen != len || slabOff > slab.count || len > slab.count - slabOff {
            return false
        }
        for i in 0..len {
            if slab[slabOff + i] != key[start + i] {
                return false
            }
        }
        true
    }

    /// Interns `key[start..start + len)` into `slab`/`slots`/`state` and returns its stable symbol ID (`0..<bucketCount`),
    /// or `StringInterner.full` when the table or slab lacks space.
    pub static fun intern(
        slab: inout Span<u8>,
        slots: inout Span<u64>,
        state: inout Span<usize>,
        _ key: Span<u8>,
        at start: usize,
        length len: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires slab.count <= 1_000_000_000 && slots.count >= 2 && slots.count <= 1_000_000 && state.count >= 2
        requires start <= key.count && len <= key.count - start && key.count <= 1_000_000_000
    } {
        let cap: usize = slots.count / 2
        if cap == 0 || len >= 0xFFFF_FFFF {
            return StringInterner.full
        }
        let h: u64 = StringInterner.fnv1a(key, at: start, length: len)
        let first = (h % (cap as u64)) as usize
        for probe in 0..cap {
            let bucket: usize = (first + probe) % cap
            let base: usize = bucket * 2
            let storedLen: u64 = slots[base + 1]
            if storedLen == StringInterner.emptySlot {
                let used: usize = state[0]
                if used > slab.count || len > slab.count - used {
                    return StringInterner.full
                }
                let copied: usize = Bytes.copy(key, from: start, &slab, at: used, count: len)
                if copied != len {
                    return StringInterner.full
                }
                slots[base] = used as u64
                slots[base + 1] = len as u64
                state[0] = used + len
                if state[1] < cap {
                    state[1] += 1
                }
                return bucket
            }
            if StringInterner.slabMatches(slab, slabOff: slots[base] as usize, slabLen: storedLen as usize, key, at: start, length: len) {
                return bucket
            }
        }
        StringInterner.full
    }
}

/// Fixed-capacity bump/scratch arena pool (`state[0]` = cursor, `state[1]` = high-water mark).
pub struct ScratchPool: Sendable {
    /// Resets the scratch cursor to `0` while keeping the high-water mark in `state[1]`.
    pub static fun reset(state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2
    } {
        state[0] = 0
    }

    /// Reserves `bytes` aligned to `align` (power of 2) from `capacity`; returns start offset, or `capacity + 1` on overflow.
    pub static fun allocate(state: inout Span<usize>, capacity: usize, bytes: usize, align: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && capacity <= 1_000_000_000 && bytes <= 1_000_000_000
        requires align == 1 || align == 2 || align == 4 || align == 8 || align == 16 || align == 32 || align == 64
        ensures result <= capacity + 1
    } {
        let cur: usize = state[0]
        if cur > capacity {
            return capacity + 1
        }
        let mask: usize = align - 1
        let low: usize = cur & mask
        let pad: usize = low == 0 ? 0 : (align - low)
        if pad > capacity - cur {
            return capacity + 1
        }
        let aligned: usize = cur + pad
        if bytes > capacity - aligned {
            return capacity + 1
        }
        let next: usize = aligned + bytes
        state[0] = next
        if next > state[1] {
            state[1] = next
        }
        aligned
    }
}

test "StringInterner deduplicates symbols and ScratchPool aligns and tracks high-water mark" {
    var slab = Span<u8>(stack: 128)
    var slots = Span<u64>(stack: 32)
    var state = Span<usize>(stack: 2)
    StringInterner.reset(&slots, &state)
    let a: Span<u8> = "content-type"
    let b: Span<u8> = "host"
    let id1: usize = StringInterner.intern(&slab, &slots, &state, a, at: 0, length: a.count)
    let id2: usize = StringInterner.intern(&slab, &slots, &state, b, at: 0, length: b.count)
    let id3: usize = StringInterner.intern(&slab, &slots, &state, a, at: 0, length: a.count)
    var pState = Span<usize>(stack: 2)
    pState[0] = 0
    pState[1] = 0
    let o1: usize = ScratchPool.allocate(&pState, capacity: 256, bytes: 5, align: 8)
    let o2: usize = ScratchPool.allocate(&pState, capacity: 256, bytes: 16, align: 8)
    expect(id1 != StringInterner.full)
    expect(id2 != StringInterner.full)
    expect(id1 != id2)
    expect(id1 == id3)
    expect(state[1] == 2)
    expect(o1 == 0)
    expect(o2 == 8)
    expect(pState[1] == 24)
}
