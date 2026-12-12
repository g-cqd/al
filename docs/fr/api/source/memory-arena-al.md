# memory/arena.al · Source · al

> Syntax-highlighted source code for al.std.memory.arena (memory/arena.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. memory/arena.al

SOURCE · al.std.memory.arena

## memory/arena.al

Branded cache-line-aligned region bump allocator ([`BumpArena`](/fr/api/al-std-memory-arena/bumparena)) and zero-copy `Rooted<T>` handles with `O(1)` `defer` teardown.

[← Back to al.std.memory.arena API](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) [View memory/arena.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al)

Jump to definition

[BumpArena :9](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L9) [Rooted :84](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L84)

```al
/// Branded cache-line-aligned region bump allocator (`BumpArena`) and zero-copy `Rooted<T>` handles with `O(1)` `defer` teardown.
mod al.std.memory.arena

/// Branded region bump allocator (`BumpArena`) and zero-copy handle (`Rooted<T>`).
///
/// Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)
/// and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero
/// per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.
pub struct BumpArena {
    let capacity_words: usize
    var cursor: usize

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
    pub fun create(capacity_words: usize) -> BumpArena {
        BumpArena(capacity_words: capacity_words, cursor: 0)
    }

    /// Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.
    pub fun alloc(mut self, words: usize) -> usize {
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

    /// Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.
    pub fun run_scoped_bump(early_exit: bool, mut trace: Span<u64>) -> u64 {
        var backing: Span<u64> = HeapBuf.mmap_u64(256)
        defer {
            trace[0] = trace[0] *% 10 +% 2
            HeapBuf.munmap_u64(backing)
        }
        defer {
            trace[0] = trace[0] *% 10 +% 1
        }
        var region: BumpArena = BumpArena.create(capacity_words: 256)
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
    pub fun create(offset: usize, _ value: T) -> Rooted<T> {
        Rooted<T>(offset: offset, value: value)
    }

    /// Reads the value carried by this [[Rooted]] handle.
    ///
    /// @returns Stored value `T`.
    pub fun get(self) -> T {
        self.value
    }
}

suite "Branded BumpArena, Rooted<T> & LIFO defer Cleanup" {
    test "BumpArena cache-line alignment and remaining bounds hold across sizes" for n in [0, 1, 7, 8, 9, 64] {
        let a: usize = BumpArena.align_words(n as usize)
        (a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)
    }

    test "BumpArena bump allocation, O(1) reset, Rooted<u64>, and strict LIFO defer (1 then 2 -> 12)" {
        var region: BumpArena = BumpArena.create(capacity_words: 64)
        let o0: usize = region.alloc(words: 3)
        let o1: usize = region.alloc(words: 1)
        region.reset()
        let o2: usize = region.alloc(words: 2)
        let rooted: Rooted<u64> = Rooted<u64>.create(offset: o2, 777)

        var trace_norm: Span<u64> = StackBuf.alloc_u64(1)
        var trace_early: Span<u64> = StackBuf.alloc_u64(1)
        trace_norm[0] = 0
        trace_early[0] = 0
        let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)
        let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)

        o0 == 0 && o1 == 8 && o2 == 0 && rooted.get() == 777
            && sum_norm == 100 && trace_norm[0] == 12
            && sum_early == 42 && trace_early[0] == 12
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
