# testing/assert.al · Source · al

> Syntax-highlighted source code for al.std.testing.assert (testing/assert.al) with line anchors and clickable API links.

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
3. testing/assert.al

SOURCE · al.std.testing.assert

## testing/assert.al

Formally verified equality and inclusive range-check assertion helpers for native `al test` suites.

[← Back to al.std.testing.assert API](https://g-cqd.github.io/al/fr/api/al-std-testing-assert) [View testing/assert.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al)

Jump to definition

[Assert :5](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L5)

1.

/// Formally verified equality and inclusive range-check assertion helpers for native `al test` suites.

2.

mod al.std.testing.assert

3.
4.

/// Formally verified assertion helpers organized on the `Assert` value namespace.

5.

pub struct Assert {

6.

    /// Checks exact 32-bit signed integer equality (`actual == expected`).

7.

    ///

8.

    /// @param actual Observed value under test.

9.

    /// @param expected Reference value to compare against.

10.

    /// @returns `true` iff `actual == expected`.

11.

    pub fun eq_i32(_ actual: i32, _ expected: i32) -> bool

12.

    spec {

13.

        ensures result == (actual == expected)

14.

    } {

15.

        actual == expected

16.

    }

17.
18.

    /// Checks exact 64-bit unsigned integer equality (`actual == expected`).

19.

    ///

20.

    /// @param actual Observed `u64` value.

21.

    /// @param expected Expected `u64` value.

22.

    /// @returns `true` iff `actual == expected`.

23.

    pub fun eq_u64(_ actual: u64, _ expected: u64) -> bool

24.

    spec {

25.

        ensures result == (actual == expected)

26.

    } {

27.

        actual == expected

28.

    }

29.
30.

    /// Checks exact pointer-sized unsigned integer equality (`actual == expected`).

31.

    ///

32.

    /// @param actual Observed `usize` value.

33.

    /// @param expected Expected `usize` value.

34.

    /// @returns `true` iff `actual == expected`.

35.

    pub fun eq_usize(_ actual: usize, _ expected: usize) -> bool

36.

    spec {

37.

        ensures result == (actual == expected)

38.

    } {

39.

        actual == expected

40.

    }

41.
42.

    /// Checks whether `value` lies within the closed interval `[lo, hi]`.

43.

    ///

44.

    /// @param value Value to check.

45.

    /// @param lo Inclusive lower bound (`lo <= hi`).

46.

    /// @param hi Inclusive upper bound.

47.

    /// @returns `true` iff `lo <= value && value <= hi`.

48.

    pub fun in_range(_ value: i32, from lo: i32, to hi: i32) -> bool

49.

    spec {

50.

        requires lo <= hi

51.

        ensures result == (value >= lo && value <= hi)

52.

    } {

53.

        value >= lo && value <= hi

54.

    }

55.

}

56.
57.

suite "Assert" {

58.

    test "Assert comparisons and bounds match exact predicates" for v in [0, 5, 10] {

59.

        Assert.eq_i32(v, v)

60.

            && Assert.eq_u64(42, 42)

61.

            && Assert.eq_usize(128, 128)

62.

            && Assert.in_range(v, from: 0, to: 10)

63.

    }

64.

}

65.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
