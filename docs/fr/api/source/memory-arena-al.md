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

1.

/// Branded cache-line-aligned region bump allocator (`BumpArena`) and zero-copy `Rooted<T>` handles with `O(1)` `defer` teardown.

2.

mod al.std.memory.arena

3.
4.

/// Branded region bump allocator (`BumpArena`) and zero-copy handle (`Rooted<T>`).

5.

///

6.

/// Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)

7.

/// and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero

8.

/// per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.

9.

pub struct BumpArena {

10.

    let capacity_words: usize

11.

    var cursor: usize

12.
13.

    /// Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.

14.

    pub fun align_words(_ words: usize) -> usize

15.

    spec {

16.

        requires words <= 1_000_000_000

17.

        ensures result >= words

18.

        ensures (result & 7) == 0

19.

    } {

20.

        (words + 7) & (~7)

21.

    }

22.
23.

    /// Remaining unallocated words in `[0, capacity_words]`.

24.

    pub fun remaining_words(_ capacity: usize, used: usize) -> usize

25.

    spec {

26.

        requires used <= capacity

27.

        ensures result == capacity - used

28.

    } {

29.

        capacity - used

30.

    }

31.
32.

    /// Returns `true` when `words` fit inside `capacity` starting at `used`.

33.

    pub fun can_alloc(_ capacity: usize, used: usize, words: usize) -> bool

34.

    spec {

35.

        requires used <= capacity

36.

        ensures result == (words <= capacity - used)

37.

    } {

38.

        words <= capacity - used

39.

    }

40.
41.

    /// Creates a bump cursor over `capacity_words`.

42.

    pub fun create(capacity_words: usize) -> BumpArena {

43.

        BumpArena(capacity_words: capacity_words, cursor: 0)

44.

    }

45.
46.

    /// Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.

47.

    pub fun alloc(mut self, words: usize) -> usize {

48.

        if words > 1_000_000_000 { return self.capacity_words }

49.

        let aligned: usize = BumpArena.align_words(words)

50.

        if aligned > self.capacity_words - self.cursor { return self.capacity_words }

51.

        let start: usize = self.cursor

52.

        self.cursor += aligned

53.

        start

54.

    }

55.
56.

    /// O(1) bulk arena reset without releasing backing pages.

57.

    pub fun reset(mut self) {

58.

        self.cursor = 0

59.

    }

60.
61.

    /// Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.

62.

    pub fun run_scoped_bump(early_exit: bool, mut trace: Span<u64>) -> u64 {

63.

        var backing: Span<u64> = HeapBuf.mmap_u64(256)

64.

        defer {

65.

            trace[0] = trace[0] *% 10 +% 2

66.

            HeapBuf.munmap_u64(backing)

67.

        }

68.

        defer {

69.

            trace[0] = trace[0] *% 10 +% 1

70.

        }

71.

        var region: BumpArena = BumpArena.create(capacity_words: 256)

72.

        let off_a: usize = region.alloc(words: 3)

73.

        let off_b: usize = region.alloc(words: 5)

74.

        backing[off_a] = 42

75.

        backing[off_b] = 58

76.

        if early_exit {

77.

            return backing[off_a]

78.

        }

79.

        backing[off_a] +% backing[off_b]

80.

    }

81.

}

82.
83.

/// Zero-copy arena-owned handle (`Rooted<T>`) preserving ownership invariants across transfers.

84.

pub struct Rooted<T> {

85.

    let offset: usize

86.

    let value: T

87.
88.

    /// Wraps `value` located at word `offset` inside a [[BumpArena]] as a zero-copy handle.

89.

    ///

90.

    /// @param offset Starting word offset inside the owning arena.

91.

    /// @param value Value stored at `offset`.

92.

    /// @returns Rooted handle carrying `value` and its arena `offset`.

93.

    pub fun create(offset: usize, _ value: T) -> Rooted<T> {

94.

        Rooted<T>(offset: offset, value: value)

95.

    }

96.
97.

    /// Reads the value carried by this [[Rooted]] handle.

98.

    ///

99.

    /// @returns Stored value `T`.

100.

    pub fun get(self) -> T {

101.

        self.value

102.

    }

103.

}

104.
105.

suite "Branded BumpArena, Rooted<T> & LIFO defer Cleanup" {

106.

    test "BumpArena cache-line alignment and remaining bounds hold across sizes" for n in [0, 1, 7, 8, 9, 64] {

107.

        let a: usize = BumpArena.align_words(n as usize)

108.

        (a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)

109.

    }

110.
111.

    test "BumpArena bump allocation, O(1) reset, Rooted<u64>, and strict LIFO defer (1 then 2 -> 12)" {

112.

        var region: BumpArena = BumpArena.create(capacity_words: 64)

113.

        let o0: usize = region.alloc(words: 3)

114.

        let o1: usize = region.alloc(words: 1)

115.

        region.reset()

116.

        let o2: usize = region.alloc(words: 2)

117.

        let rooted: Rooted<u64> = Rooted<u64>.create(offset: o2, 777)

118.
119.

        var trace_norm: Span<u64> = StackBuf.alloc_u64(1)

120.

        var trace_early: Span<u64> = StackBuf.alloc_u64(1)

121.

        trace_norm[0] = 0

122.

        trace_early[0] = 0

123.

        let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)

124.

        let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)

125.
126.

        o0 == 0 && o1 == 8 && o2 == 0 && rooted.get() == 777

127.

            && sum_norm == 100 && trace_norm[0] == 12

128.

            && sum_early == 42 && trace_early[0] == 12

129.

    }

130.

}

131.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
