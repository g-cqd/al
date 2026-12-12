# collections/vec.al · Source · al

> Syntax-highlighted source code for al.std.collections.vec (collections/vec.al) with line anchors and clickable API links.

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
3. collections/vec.al

SOURCE · al.std.collections.vec

## collections/vec.al

Compile-time monomorphized generic growable vector (`Vec<T>`) with `FormalSAT`-proven capacity bounds and typed `throws(VecError)`.

[← Back to al.std.collections.vec API](https://g-cqd.github.io/al/fr/api/al-std-collections-vec) [View collections/vec.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al)

Jump to definition

[VecError :5](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L5) [Vec :13](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L13)

1.

/// Compile-time monomorphized generic growable vector (`Vec<T>`) with `FormalSAT`-proven capacity bounds and typed `throws(VecError)`.

2.

mod al.std.collections.vec

3.
4.

/// Typed error domain for checked generic [[Vec]] operations.

5.

pub enum VecError {

6.

    case capacity_exceeded

7.

    case out_of_bounds(usize)

8.

    case empty

9.

}

10.
11.

/// Pure-`al` compile-time monomorphized generic vector (`Vec<T>`) with `FormalSAT`-proven

12.

/// capacity growth, bounds checks, and zero-cost typed `throws(VecError)` accessors.

13.

pub struct Vec<T> {

14.

    var len: usize

15.

    let cap: usize

16.
17.

    /// Creates an empty vector metadata cursor over a backing `Span<T>` of `capacity` elements.

18.

    pub fun create(capacity: usize) -> Vec<T> {

19.

        Vec<T>(len: 0, cap: capacity)

20.

    }

21.
22.

    /// Computes next geometric growth capacity (`max(min_needed, cap * 2)`) without overflow.

23.

    ///

24.

    /// @param current Current capacity in elements.

25.

    /// @param min_needed Minimum required capacity.

26.

    /// @returns New capacity `>= max(current, min_needed)`.

27.

    pub fun next_capacity(_ current: usize, min_needed: usize) -> usize

28.

    spec {

29.

        requires current <= 1_000_000_000

30.

        requires min_needed <= 1_000_000_000

31.

        ensures result >= min_needed

32.

        ensures result >= current

33.

    } {

34.

        let doubled: usize = current == 0 ? 8 : (current * 2)

35.

        doubled >= min_needed ? doubled : min_needed

36.

    }

37.
38.

    /// Returns `true` when `index` is strictly within `[0, length)`.

39.

    pub fun index_in_bounds(_ index: usize, length: usize) -> bool

40.

    spec {

41.

        ensures result == (index < length)

42.

    } {

43.

        index < length

44.

    }

45.
46.

    /// Appends `value` into `storage` at `self.len`, throwing [[VecError]] if full.

47.

    ///

48.

    /// @param storage Backing mutable `Span<T>`.

49.

    /// @param value Element to append.

50.

    /// @throws VecError `capacity_exceeded` when `self.len >= storage.len`.

51.

    pub fun push(mut self, mut storage: Span<T>, _ value: T) throws(VecError) {

52.

        if self.len >= self.cap || self.len >= storage.len {

53.

            throw VecError.capacity_exceeded

54.

        }

55.

        storage[self.len] = value

56.

        self.len += 1

57.

    }

58.
59.

    /// Reads element at `index`, throwing `VecError.out_of_bounds(index)` if out of range.

60.

    ///

61.

    /// @param storage Backing `Span<T>`.

62.

    /// @param index Zero-based element index.

63.

    /// @returns Element value at `storage[index]`.

64.

    /// @throws VecError `out_of_bounds` when `index >= self.len`.

65.

    pub fun get(self, _ storage: Span<T>, at index: usize) throws(VecError) -> T {

66.

        if index >= self.len || index >= storage.len {

67.

            throw VecError.out_of_bounds(index)

68.

        }

69.

        storage[index]

70.

    }

71.
72.

    /// Pops and returns the last element, throwing `VecError.empty` when empty.

73.

    pub fun pop(mut self, _ storage: Span<T>) throws(VecError) -> T {

74.

        if self.len == 0 || self.len > storage.len {

75.

            throw VecError.empty

76.

        }

77.

        self.len -= 1

78.

        storage[self.len]

79.

    }

80.
81.

    /// Reverses `storage[0..<self.len]` in place.

82.

    pub fun reverse(self, mut storage: Span<T>) {

83.

        if self.len <= 1 || self.len > storage.len { return }

84.

        var lo: usize = 0

85.

        var hi: usize = self.len - 1

86.

        for lo < hi limit hi - lo {

87.

            let tmp: T = storage[lo]

88.

            storage[lo] = storage[hi]

89.

            storage[hi] = tmp

90.

            lo += 1

91.

            hi -= 1

92.

        }

93.

    }

94.

}

95.
96.

suite "Generic Vec<T> Monomorphization & Typed throws(VecError)" {

97.

    test "Vec<u64> geometric growth and bounds hold across capacities" for c in [0, 4, 8, 64] {

98.

        let next: usize = Vec<u64>.next_capacity(c as usize, min_needed: (c as usize) + 1)

99.

        next >= (c as usize) + 1 && Vec<u64>.index_in_bounds(c as usize, length: next)

100.

    }

101.
102.

    throws test "Generic Vec<u64>, Vec<u32>, and Vec<f32> monomorphize, push, reverse, pop & throw VecError" {

103.

        var b64: Span<u64> = HeapBuf.alloc_u64(8)

104.

        defer { HeapBuf.free_u64(b64) }

105.

        var v64: Vec<u64> = Vec<u64>.create(capacity: 8)

106.

        for i in 1..6 { try v64.push(mut b64, (i * 10) as u64) }

107.

        v64.reverse(mut b64)

108.

        let last64: u64 = try v64.pop(b64)

109.

        let first64: u64 = try v64.get(b64, at: 0)

110.
111.

        var b32: Span<u32> = StackBuf.alloc_u32(4)

112.

        var v32: Vec<u32> = Vec<u32>.create(capacity: 4)

113.

        try v32.push(mut b32, 7)

114.

        try v32.push(mut b32, 99)

115.

        let second32: u32 = try v32.get(b32, at: 1)

116.
117.

        var bf32: Span<f32> = StackBuf.alloc_f32(4)

118.

        var vf32: Vec<f32> = Vec<f32>.create(capacity: 4)

119.

        try vf32.push(mut bf32, 2.5)

120.

        try vf32.push(mut bf32, 7.5)

121.

        let sum_f32: f32 = (try vf32.get(bf32, at: 0)) + (try vf32.get(bf32, at: 1))

122.
123.

        let oob_idx: usize = do {

124.

            let _bad: u32 = try v32.get(b32, at: 42)

125.

            0

126.

        } catch err {

127.

            switch err {

128.

                case .out_of_bounds(i) { i }

129.

                default { 0 }

130.

            }

131.

        }

132.
133.

        first64 == 50 && last64 == 10 && v64.len == 4 && second32 == 99 && sum_f32 == 10.0 && oob_idx == 42

134.

    }

135.

}

136.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
