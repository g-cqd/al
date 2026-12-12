mod al.std.collections.vec

/// Pure-`al` fixed/growable vector geometry & operations (`VecU64`) with `FormalSAT`-proven bounds.
pub struct VecU64 {
    /// Computes next geometric growth capacity (`max(min_cap, cap * 2)`) without overflow.
    pub fun next_capacity(_ current: usize, min_needed: usize) -> usize
    spec {
        requires current <= 1_000_000_000
        requires min_needed <= 1_000_000_000
        ensures  result >= min_needed
        ensures  result >= current
    } {
        let doubled: usize = current == 0 ? 8 : (current * 2)
        doubled >= min_needed ? doubled : min_needed
    }

    /// Returns `true` when `index` is strictly within `[0, length)`.
    pub fun index_in_bounds(_ index: usize, length: usize) -> bool
    spec {
        ensures result == (index < length)
    } {
        index < length
    }

    /// Appends `value` into `storage` at `len`, returning `len + 1` (proven `<= storage.len`).
    pub fun push(mut storage: Span<u64>, len: usize, _ value: u64) -> usize
    spec {
        requires len < storage.len
        ensures  result == len + 1
        ensures  result <= storage.len
    } {
        storage[len] = value
        len + 1
    }

    /// Pops the last element length (`len - 1` when non-empty, `0` when empty).
    pub fun pop_len(_ len: usize) -> usize
    spec {
        ensures len == 0 ==> result == 0
        ensures len > 0 ==> result == len - 1
    } {
        len == 0 ? 0 : (len - 1)
    }

    /// Reverses `storage[0..<len]` in place.
    pub fun reverse(mut storage: Span<u64>, len: usize) {
        if len <= 1 || len > storage.len { return }
        var lo: usize = 0
        var hi: usize = len - 1
        for lo < hi limit hi - lo {
            let tmp: u64 = storage[lo]
            storage[lo] = storage[hi]
            storage[hi] = tmp
            lo += 1
            hi -= 1
        }
    }
}

suite "VecU64 Pure-al Growable Vector" {
    test "Geometric growth and bounds hold across capacities" for c in [0, 4, 8, 64] {
        let next: usize = VecU64.next_capacity(c as usize, min_needed: (c as usize) + 1)
        next >= (c as usize) + 1 && VecU64.index_in_bounds(c as usize, length: next)
    }

    test "VecU64 push, pop, reverse & heap growth execute natively" {
        var buf: Span<u64> = HeapBuf.alloc_u64(16)
        defer { HeapBuf.free_u64(buf) }
        var n: usize = 0
        for i in 1..6 {
            n = VecU64.push(mut buf, len: n, (i * 10) as u64)
        }
        VecU64.reverse(mut buf, len: n)
        let popped: usize = VecU64.pop_len(n)
        n == 5 && popped == 4 && buf[0] == 50 && buf[4] == 10
    }
}
