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

1.

/// Zero-cost typed error handling (`MathError`, `CheckedMath`) demonstrating `throws(E)`, `throw`, `try`, `do/catch`, and `defer(on_error)`.

2.

mod al.std.core.error

3.
4.

/// Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in pure `al`.

5.

pub enum MathError {

6.

    case division_by_zero

7.

    case out_of_bounds(usize)

8.
9.

    /// Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).

10.

    pub fun code(self) -> i32 {

11.

        switch self {

12.

            case .division_by_zero { 1 }

13.

            case .out_of_bounds(_) { 2 }

14.

        }

15.

    }

16.

}

17.
18.

/// Pure-`al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`,

19.

/// `defer`, and `defer(on_error)` with zero stack-unwinding overhead.

20.

pub struct CheckedMath {

21.

    /// Divides `a` by `b`, throwing [[MathError]] when `b == 0`.

22.

    ///

23.

    /// `FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.

24.

    ///

25.

    /// @param a Unsigned 64-bit dividend.

26.

    /// @param b Unsigned 64-bit divisor (must be non-zero).

27.

    /// @returns Exact integer quotient `a / b`.

28.

    /// @throws MathError `division_by_zero` when `b == 0`.

29.

    /// @see CheckedMath.divide_twice

30.

    pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {

31.

        if b == 0 {

32.

            throw MathError.division_by_zero

33.

        }

34.

        a / b

35.

    }

36.
37.

    /// Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.

38.

    pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span<u64>) throws(MathError) -> u64 {

39.

        defer { stats[0] = stats[0] +% 1 }

40.

        defer(on_error) { stats[1] = stats[1] +% 1 }

41.

        let q1: u64 = try CheckedMath.divide(a, by: b)

42.

        let q2: u64 = try CheckedMath.divide(q1, by: c)

43.

        q2

44.

    }

45.
46.

    /// Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.

47.

    pub fun element_at(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64 {

48.

        if idx >= xs.len {

49.

            throw MathError.out_of_bounds(idx)

50.

        }

51.

        xs[idx]

52.

    }

53.
54.

    /// Sums two elements using `try` propagation.

55.

    pub fun sum_pair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64 {

56.

        let a: u64 = try CheckedMath.element_at(xs, at: i)

57.

        let b: u64 = try CheckedMath.element_at(xs, at: j)

58.

        a +% b

59.

    }

60.

}

61.
62.

suite "Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)" {

63.

    throws test "Typed throws(MathError) happy path propagates cleanly without firing defer(on_error)" {

64.

        var stats: Span<u64> = StackBuf.alloc_u64(2)

65.

        stats[0] = 0; stats[1] = 0

66.

        let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)

67.

        q == 10 && stats[0] == 1 && stats[1] == 0

68.

    }

69.
70.

    test "do { ... } catch err catches typed MathError payloads and triggers defer(on_error)" {

71.

        var stats: Span<u64> = StackBuf.alloc_u64(2)

72.

        stats[0] = 0; stats[1] = 0

73.

        let div_err_code: i32 = do {

74.

            let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)

75.

            0

76.

        } catch err {

77.

            err.code()

78.

        }

79.
80.

        var xs: Span<u64> = StackBuf.alloc_u64(3)

81.

        xs[0] = 10; xs[1] = 20; xs[2] = 30

82.

        let bad_idx: usize = do {

83.

            let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)

84.

            0

85.

        } catch err {

86.

            switch err {

87.

                case .division_by_zero { 0 }

88.

                case .out_of_bounds(i) { i }

89.

            }

90.

        }

91.

        div_err_code == 1 && stats[0] == 1 && stats[1] == 1 && bad_idx == 99

92.

    }

93.

}

94.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
