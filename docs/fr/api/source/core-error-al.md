# core/error.al · Source · al

> Syntax-highlighted source code for al.std.core.error (core/error.al) with line anchors and clickable API links.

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
3. core/error.al

SOURCE · al.std.core.error

## core/error.al

Zero-cost typed error handling ([`MathError`](/fr/api/al-std-core-error/matherror), [`CheckedMath`](/fr/api/al-std-core-error/checkedmath)) demonstrating `throws(E)`, `throw`, `try`, `do/catch`, and `defer(on_error)`.

[← Back to al.std.core.error API](https://g-cqd.github.io/al/fr/api/al-std-core-error) [View core/error.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al)

Jump to definition

[MathError :5](https://g-cqd.github.io/al/fr/api/source/core-error-al#L5) [CheckedMath :20](https://g-cqd.github.io/al/fr/api/source/core-error-al#L20)

```al
/// Zero-cost typed error handling (`MathError`, `CheckedMath`) demonstrating `throws(E)`, `throw`, `try`, `do/catch`, and `defer(on_error)`.
mod al.std.core.error

/// Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in pure `al`.
pub enum MathError {
    case division_by_zero
    case out_of_bounds(usize)

    /// Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).
    pub fun code(self) -> i32 {
        switch self {
            case .division_by_zero { 1 }
            case .out_of_bounds(_) { 2 }
        }
    }
}

/// Pure-`al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`,
/// `defer`, and `defer(on_error)` with zero stack-unwinding overhead.
pub struct CheckedMath {
    /// Divides `a` by `b`, throwing [[MathError]] when `b == 0`.
    ///
    /// `FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.
    ///
    /// @param a Unsigned 64-bit dividend.
    /// @param b Unsigned 64-bit divisor (must be non-zero).
    /// @returns Exact integer quotient `a / b`.
    /// @throws MathError `division_by_zero` when `b == 0`.
    /// @see CheckedMath.divide_twice
    pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {
        if b == 0 {
            throw MathError.division_by_zero
        }
        a / b
    }

    /// Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.
    pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span<u64>) throws(MathError) -> u64 {
        defer { stats[0] = stats[0] +% 1 }
        defer(on_error) { stats[1] = stats[1] +% 1 }
        let q1: u64 = try CheckedMath.divide(a, by: b)
        let q2: u64 = try CheckedMath.divide(q1, by: c)
        q2
    }

    /// Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.
    pub fun element_at(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64 {
        if idx >= xs.len {
            throw MathError.out_of_bounds(idx)
        }
        xs[idx]
    }

    /// Sums two elements using `try` propagation.
    pub fun sum_pair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64 {
        let a: u64 = try CheckedMath.element_at(xs, at: i)
        let b: u64 = try CheckedMath.element_at(xs, at: j)
        a +% b
    }
}

suite "Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)" {
    throws test "Typed throws(MathError) happy path propagates cleanly without firing defer(on_error)" {
        var stats: Span<u64> = StackBuf.alloc_u64(2)
        stats[0] = 0; stats[1] = 0
        let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)
        q == 10 && stats[0] == 1 && stats[1] == 0
    }

    test "do { ... } catch err catches typed MathError payloads and triggers defer(on_error)" {
        var stats: Span<u64> = StackBuf.alloc_u64(2)
        stats[0] = 0; stats[1] = 0
        let div_err_code: i32 = do {
            let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)
            0
        } catch err {
            err.code()
        }

        var xs: Span<u64> = StackBuf.alloc_u64(3)
        xs[0] = 10; xs[1] = 20; xs[2] = 30
        let bad_idx: usize = do {
            let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)
            0
        } catch err {
            switch err {
                case .division_by_zero { 0 }
                case .out_of_bounds(i) { i }
            }
        }
        div_err_code == 1 && stats[0] == 1 && stats[1] == 1 && bad_idx == 99
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
