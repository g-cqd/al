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

Compile-time monomorphized generic growable vector (\`Vec\<T>\`) with \`FormalSAT\`-proven capacity bounds and typed \`throws(VecError)\`.

[← Back to al.std.collections.vec API](https://g-cqd.github.io/al/fr/api/al-std-collections-vec)· [View collections/vec.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al)

Jump to definition

[VecError :5](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L5) [Vec :13](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L13)

```al
/// Compile-time monomorphized generic growable vector (`Vec<T>`) with `FormalSAT`-proven capacity bounds and typed `throws(VecError)`.
mod al.std.collections.vec

/// Typed error domain for checked generic [[Vec]] operations.
pub enum VecError {
    case capacity_exceeded
    case out_of_bounds(usize)
    case empty
}

/// Pure-`al` compile-time monomorphized generic vector (`Vec<T>`) with `FormalSAT`-proven
/// capacity growth, bounds checks, and zero-cost typed `throws(VecError)` accessors.
pub struct Vec<T> {
    var len: usize
    let cap: usize

    /// Creates an empty vector metadata cursor over a backing `Span<T>` of `capacity` elements.
    pub fun create(capacity: usize) -> Vec<T> {
        Vec<T>(len: 0, cap: capacity)
    }

    /// Computes next geometric growth capacity (`max(min_needed, cap * 2)`) without overflow.
    ///
    /// @param current Current capacity in elements.
    /// @param min_needed Minimum required capacity.
    /// @returns New capacity `>= max(current, min_needed)`.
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

    /// Appends `value` into `storage` at `self.len`, throwing [[VecError]] if full.
    ///
    /// @param storage Backing mutable `Span<T>`.
    /// @param value Element to append.
    /// @throws VecError `capacity_exceeded` when `self.len >= storage.len`.
    pub fun push(mut self, mut storage: Span<T>, _ value: T) throws(VecError) {
        if self.len >= self.cap || self.len >= storage.len {
            throw VecError.capacity_exceeded
        }
        storage[self.len] = value
        self.len += 1
    }

    /// Reads element at `index`, throwing `VecError.out_of_bounds(index)` if out of range.
    ///
    /// @param storage Backing `Span<T>`.
    /// @param index Zero-based element index.
    /// @returns Element value at `storage[index]`.
    /// @throws VecError `out_of_bounds` when `index >= self.len`.
    pub fun get(self, _ storage: Span<T>, at index: usize) throws(VecError) -> T {
        if index >= self.len || index >= storage.len {
            throw VecError.out_of_bounds(index)
        }
        storage[index]
    }

    /// Pops and returns the last element, throwing `VecError.empty` when empty.
    pub fun pop(mut self, _ storage: Span<T>) throws(VecError) -> T {
        if self.len == 0 || self.len > storage.len {
            throw VecError.empty
        }
        self.len -= 1
        storage[self.len]
    }

    /// Reverses `storage[0..<self.len]` in place.
    pub fun reverse(self, mut storage: Span<T>) {
        if self.len <= 1 || self.len > storage.len { return }
        var lo: usize = 0
        var hi: usize = self.len - 1
        for lo < hi limit hi - lo {
            let tmp: T = storage[lo]
            storage[lo] = storage[hi]
            storage[hi] = tmp
            lo += 1
            hi -= 1
        }
    }
}

suite "Generic Vec<T> Monomorphization & Typed throws(VecError)" {
    test "Vec<u64> geometric growth and bounds hold across capacities" for c in [0, 4, 8, 64] {
        let next: usize = Vec<u64>.next_capacity(c as usize, min_needed: (c as usize) + 1)
        next >= (c as usize) + 1 && Vec<u64>.index_in_bounds(c as usize, length: next)
    }

    throws test "Generic Vec<u64>, Vec<u32>, and Vec<f32> monomorphize, push, reverse, pop & throw VecError" {
        var b64: Span<u64> = HeapBuf.alloc_u64(8)
        defer { HeapBuf.free_u64(b64) }
        var v64: Vec<u64> = Vec<u64>.create(capacity: 8)
        for i in 1..6 { try v64.push(mut b64, (i * 10) as u64) }
        v64.reverse(mut b64)
        let last64: u64 = try v64.pop(b64)
        let first64: u64 = try v64.get(b64, at: 0)

        var b32: Span<u32> = StackBuf.alloc_u32(4)
        var v32: Vec<u32> = Vec<u32>.create(capacity: 4)
        try v32.push(mut b32, 7)
        try v32.push(mut b32, 99)
        let second32: u32 = try v32.get(b32, at: 1)

        var bf32: Span<f32> = StackBuf.alloc_f32(4)
        var vf32: Vec<f32> = Vec<f32>.create(capacity: 4)
        try vf32.push(mut bf32, 2.5)
        try vf32.push(mut bf32, 7.5)
        let sum_f32: f32 = (try vf32.get(bf32, at: 0)) + (try vf32.get(bf32, at: 1))

        let oob_idx: usize = do {
            let _bad: u32 = try v32.get(b32, at: 42)
            0
        } catch err {
            switch err {
                case .out_of_bounds(i) { i }
                default { 0 }
            }
        }

        first64 == 50 && last64 == 10 && v64.len == 4 && second32 == 99 && sum_f32 == 10.0 && oob_idx == 42
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
