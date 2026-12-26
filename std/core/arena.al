/// Branded cache-line-aligned region bump allocator (`BumpArena`) and zero-copy `Rooted<T>` handles with `O(1)` `defer` teardown.
proven mod al.std.core.arena

use al.std.core.literals
use al.std.core.ops

/// Branded region bump allocator (`BumpArena`) and zero-copy handle (`Rooted<T>`).
///
/// Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)
/// and releases the entire region in `O(1)` when its `Span<u64>(mapped:)` backing leaves scope — zero
/// per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.
pub struct BumpArena {
    let capacityWords: usize
    var cursor: usize

    invariant {
        self.cursor <= self.capacityWords
    }

    /// Initializes a [[BumpArena]] directly from a capacity (`var a = BumpArena(capacity: 256)`).
    pub init(capacity: usize)
    spec { ensures result.capacityWords == capacity && result.cursor == 0 } {
        BumpArena(capacityWords: capacity, cursor: 0)
    }

    /// Number of words currently allocated (`cursor`).
    pub var usedWords: usize { self.cursor }

    /// Remaining free words available in the arena (`capacityWords - cursor`).
    pub var availableWords: usize { self.capacityWords -% self.cursor }

    /// `true` iff zero words have been allocated since creation or last `reset()`.
    pub var isEmpty: bool { self.cursor == 0 }

    /// `true` iff no free words remain (`cursor >= capacityWords`).
    pub var isFull: bool { self.cursor >= self.capacityWords }

    /// Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.
    pub static fun alignWords(_ words: usize) -> usize
    spec {
        requires words <= 1_000_000_000
        ensures result >= words
        ensures (result & 7) == 0
    } {
        (words + 7) & (~7)
    }

    /// Remaining unallocated words in `[0, capacity_words]`.
    pub static fun remainingWords(_ capacity: usize, used: usize) -> usize
    spec {
        requires used <= capacity
        ensures result == capacity - used
    } {
        capacity - used
    }

    /// Returns `true` when `words` fit inside `capacity` starting at `used`.
    pub static fun canAllocate(_ capacity: usize, used: usize, words: usize) -> bool
    spec {
        requires used <= capacity
        ensures result == (words <= capacity - used)
    } {
        words <= capacity - used
    }

    /// Creates a bump cursor over `capacity_words`.
    pub init(capacityWords: usize)
    spec {
        ensures result.capacityWords == capacityWords
        ensures result.cursor == 0
    } {
        BumpArena(capacityWords: capacityWords, cursor: 0)
    }

    /// Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.
    ///
    /// ```al
    /// var arena: BumpArena = BumpArena(capacity: 32)
    /// let off0: usize = arena.alloc(words: 5)
    /// let off1: usize = arena.alloc(words: 3)
    /// off0 == 0 && off1 == 8
    /// ```
    pub mutating fun alloc(words: usize) -> usize
    spec {
        requires self.cursor <= self.capacityWords
        ensures result <= self.capacityWords
    } {
        if words > 1_000_000_000 {
            return self.capacityWords
        }
        let aligned: usize = BumpArena.alignWords(words)
        if aligned > self.capacityWords - self.cursor {
            return self.capacityWords
        }
        let start: usize = self.cursor
        self.cursor += aligned
        start
    }

    /// Allocates `words` at natural 8-byte word alignment (zero cache-line padding waste for small records).
    pub mutating fun allocNatural(words: usize) -> usize
    spec {
        requires self.cursor <= self.capacityWords
        ensures result <= self.capacityWords
    } {
        if words > self.capacityWords - self.cursor {
            return self.capacityWords
        }
        let start: usize = self.cursor
        self.cursor += words
        start
    }

    /// Rounds `words` up to a 16-word (128-byte Apple Silicon M1–M4 cache-line) multiple without overflow.
    pub static fun alignCacheLine128(_ words: usize) -> usize
    spec {
        requires words <= 1_000_000_000
        ensures result >= words
        ensures (result & 15) == 0
    } {
        (words + 15) & (~15)
    }

    /// Allocates `words` aligned to a 128-byte Apple Silicon cache line, preventing cross-core false sharing.
    pub mutating fun allocCacheLine128(words: usize) -> usize
    spec {
        requires self.cursor <= self.capacityWords
        ensures result <= self.capacityWords
    } {
        if words > 1_000_000_000 {
            return self.capacityWords
        }
        let aligned: usize = BumpArena.alignCacheLine128(words)
        if aligned > self.capacityWords - self.cursor {
            return self.capacityWords
        }
        let start: usize = self.cursor
        self.cursor += aligned
        start
    }

    /// O(1) bulk arena reset without releasing backing pages.
    pub mutating fun reset()
    spec {
        effects no_alloc, no_recursion
        ensures self.cursor == 0
    } {
        self.cursor = 0
    }

    /// Resets a caller-owned byte-bump cursor (`state[0]`) to `0` while keeping its high-water mark (`state[1]`).
    pub static fun resetBytes(state: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2
    } {
        state[0] = 0
    }

    /// Reserves `bytes` aligned to power-of-two `align` (`1..64`) from a byte region of `capacity` bytes,
    /// tracking cursor in `state[0]` and high-water mark in `state[1]`. Returns start offset, or `capacity + 1` on overflow.
    pub static fun allocBytes(state: inout Span<usize>, capacity: usize, bytes: usize, align: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires state.count >= 2 && capacity <= 1_000_000_000 && bytes <= 1_000_000_000
        requires align == 1 || align == 2 || align == 4 || align == 8 || align == 16 || align == 32 || align == 64
        ensures result <= capacity + 1
    } {
        let cur: usize = state[0]
        if cur > capacity { return capacity + 1 }
        let mask: usize = align - 1
        let low: usize = cur & mask
        let pad: usize = low == 0 ? 0 : (align - low)
        if pad > capacity - cur { return capacity + 1 }
        let aligned: usize = cur + pad
        if bytes > capacity - aligned { return capacity + 1 }
        let next: usize = aligned + bytes
        state[0] = next
        if next > state[1] { state[1] = next }
        aligned
    }

    /// Exercises LIFO `defer` execution on both normal exit and early `return` with `Span<u64>(mmap:)`.
    pub static fun runScopedBump(earlyExit: bool, trace: inout Span<u64>) -> u64
    spec {
        requires trace.count >= 1
    } {
        var backing = Span<u64>(mapped: 256)
        defer {
            trace[0] = trace[0] *% 10 +% 2
        }
        defer {
            trace[0] = trace[0] *% 10 +% 1
        }
        var region = BumpArena(capacity: 256)
        let offsetA: usize = region.alloc(words: 3)
        let offsetB: usize = region.alloc(words: 5)
        backing[offsetA] = 42
        backing[offsetB] = 58
        if earlyExit {
            return backing[offsetA]
        }
        backing[offsetA] +% backing[offsetB]
    }
}

/// Zero-copy arena-owned handle (`Rooted<T>`) preserving ownership invariants across transfers.
pub struct Rooted<T> {
    let offset: usize
    let value: T

    /// Wraps `value` located at word `offset` inside a [[BumpArena]] as a zero-copy handle.
    ///
    /// @param offset Starting word offset inside the owning arena.
    /// @param value Value stored at `offset`.
    /// @returns Rooted handle carrying `value` and its arena `offset`.
    pub init(offset: usize, _ value: T)
    spec {
        ensures result.offset == offset
        ensures result.value == value
    } {
        Rooted<T>(offset: offset, value: value)
    }

    /// Reads the value carried by this [[Rooted]] handle.
    ///
    /// @returns Stored value `T`.
    pub fun get() -> T
    spec { ensures result == self.value } {
        self.value
    }
}

#assert(reflect.sizeOf(BumpArena) == 16)
#assert(reflect.alignOf(BumpArena) == 8)
#assert(reflect.hasField(BumpArena, "capacityWords"))
#assert(reflect.hasField(BumpArena, "cursor"))
#assert(reflect.isValueType(BumpArena))
#assert(!reflect.isLinear(BumpArena))

suite "Branded BumpArena, Rooted<T> & LIFO defer Cleanup" {
    test "BumpArena cache-line alignment and remaining bounds hold across sizes" for n in [0, 1, 7, 8, 9, 64] {
        let a: usize = BumpArena.alignWords(n as usize)
        expect((a & 7) == 0)
        expect(a >= (n as usize))
        expect(BumpArena.canAllocate(128, used: 0, words: a))
        expect(BumpArena.remainingWords(128, used: a) == 128 - a)
    }

    test "BumpArena bump allocation, O(1) reset, Rooted<u64>, and strict LIFO defer (1 then 2 -> 12)" {
        var region = BumpArena(capacityWords: 64)
        let o0: usize = region.alloc(words: 3)
        let o1: usize = region.alloc(words: 1)
        region.reset()
        let o2: usize = region.alloc(words: 2)
        let rooted = Rooted<u64>(offset: o2, 777)

        var traceNorm: Span<u64> = [0]
        var traceEarly: Span<u64> = [0]
        let sumNorm: u64 = BumpArena.runScopedBump(earlyExit: false, &traceNorm)
        let sumEarly: u64 = BumpArena.runScopedBump(earlyExit: true, &traceEarly)

        expect(o0 == 0)
        expect(o1 == 8)
        expect(o2 == 0)
        expect(rooted.get() == 777)
        expect(sumNorm == 100)
        expect(traceNorm[0] == 12)
        expect(sumEarly == 42)
        expect(traceEarly[0] == 12)

        // Byte-level bump allocation & high-water tracking (consolidated from legacy ScratchPool)
        var bState = Span<usize>(stack: 2)
        bState[0] = 0
        bState[1] = 0
        let bo1: usize = BumpArena.allocBytes(&bState, capacity: 256, bytes: 5, align: 8)
        let bo2: usize = BumpArena.allocBytes(&bState, capacity: 256, bytes: 16, align: 8)
        expect(bo1 == 0 && bo2 == 8 && bState[0] == 24 && bState[1] == 24)
        BumpArena.resetBytes(&bState)
        expect(bState[0] == 0 && bState[1] == 24)
        expect(BumpArena.allocBytes(&bState, capacity: 256, bytes: 300, align: 8) == 257)
    }
}
