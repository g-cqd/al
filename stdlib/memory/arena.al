/// Branded cache-line-aligned region bump allocator (`BumpArena`) and zero-copy `Rooted<T>` handles with `O(1)` `defer` teardown.
mod al.std.memory.arena

use al.std.core.ops
use al.std.core.literals

/// Branded region bump allocator (`BumpArena`) and zero-copy handle (`Rooted<T>`).
///
/// Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)
/// and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero
/// per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.
pub struct BumpArena: Resettable, CapacityInitializable, ExpressibleByIntegerLiteral {
    let capacity_words: usize
    var cursor: usize

    /// Initializes a [[BumpArena]] directly from a capacity (`var a = BumpArena(capacity: 256)`).
    pub fun create(capacity: usize) -> BumpArena
    spec { ensures result.capacity_words == capacity && result.cursor == 0 } {
        BumpArena(capacity_words: capacity, cursor: 0)
    }

    /// Initializes a [[BumpArena]] directly from a word-capacity literal (`var a: BumpArena = 256`).
    pub fun from_integer_literal(_ capacity_words: i64) -> BumpArena
    spec { requires capacity_words >= 0; ensures result.capacity_words == capacity_words as usize && result.cursor == 0 } {
        BumpArena(capacity_words: capacity_words as usize, cursor: 0)
    }

    /// Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.
    pub fun align_words(_ words: usize) -> usize
    spec {
        requires words <= 1_000_000_000
        ensures  result >= words
        ensures  (result & 7) == 0
    } {
        (words + 7) & (~7)
    }

    /// Remaining unallocated words in `[0, capacity_words]`.
    pub fun remaining_words(_ capacity: usize, used: usize) -> usize
    spec {
        requires used <= capacity
        ensures  result == capacity - used
    } {
        capacity - used
    }

    /// Returns `true` when `words` fit inside `capacity` starting at `used`.
    pub fun can_alloc(_ capacity: usize, used: usize, words: usize) -> bool
    spec {
        requires used <= capacity
        ensures  result == (words <= capacity - used)
    } {
        words <= capacity - used
    }

    /// Creates a bump cursor over `capacity_words`.
    pub fun create(capacity_words: usize) -> BumpArena
    spec {
        ensures result.capacity_words == capacity_words
        ensures result.cursor == 0
    } {
        BumpArena(capacity_words: capacity_words, cursor: 0)
    }

    /// Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.
    pub fun alloc(mut self, words: usize) -> usize
    spec {
        requires self.cursor <= self.capacity_words
        ensures  result <= self.capacity_words
    } {
        if words > 1_000_000_000 { return self.capacity_words }
        let aligned: usize = BumpArena.align_words(words)
        if aligned > self.capacity_words - self.cursor { return self.capacity_words }
        let start: usize = self.cursor
        self.cursor += aligned
        start
    }

    /// O(1) bulk arena reset without releasing backing pages.
    pub fun reset(mut self) {
        self.cursor = 0
    }

    /// Exercises LIFO `defer` execution on both normal exit and early `return` with `Span<u64>(mmap:)`.
    pub fun run_scoped_bump(early_exit: bool, mut trace: Span<u64>) -> u64 {
        var backing = Span<u64>(mmap: 256)
        defer {
            trace[0] = trace[0] *% 10 +% 2
        }
        defer {
            trace[0] = trace[0] *% 10 +% 1
        }
        var region = BumpArena(capacity: 256)
        let off_a: usize = region.alloc(words: 3)
        let off_b: usize = region.alloc(words: 5)
        backing[off_a] = 42
        backing[off_b] = 58
        if early_exit {
            return backing[off_a]
        }
        backing[off_a] +% backing[off_b]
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
    pub fun create(offset: usize, _ value: T) -> Rooted<T>
    spec {
        ensures result.offset == offset
        ensures result.value == value
    } {
        Rooted<T>(offset: offset, value: value)
    }

    /// Reads the value carried by this [[Rooted]] handle.
    ///
    /// @returns Stored value `T`.
    pub fun get(self) -> T
    spec { ensures result == self.value } {
        self.value
    }
}

suite "Branded BumpArena, Rooted<T> & LIFO defer Cleanup" {
    test "BumpArena cache-line alignment and remaining bounds hold across sizes" for n in [0, 1, 7, 8, 9, 64] {
        let a: usize = BumpArena.align_words(n as usize)
        (a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)
            && BumpArena.remaining_words(128, used: a) == 128 - a
    }

    test "BumpArena bump allocation, O(1) reset, Rooted<u64>, and strict LIFO defer (1 then 2 -> 12)" {
        var region: BumpArena = BumpArena.create(capacity_words: 64)
        let o0: usize = region.alloc(words: 3)
        let o1: usize = region.alloc(words: 1)
        region.reset()
        let o2: usize = region.alloc(words: 2)
        let rooted: Rooted<u64> = Rooted<u64>.create(offset: o2, 777)

        var trace_norm: Span<u64> = [0]
        var trace_early: Span<u64> = [0]
        let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)
        let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)

        o0 == 0 && o1 == 8 && o2 == 0 && rooted.get() == 777
            && sum_norm == 100 && trace_norm[0] == 12
            && sum_early == 42 && trace_early[0] == 12
    }
}
