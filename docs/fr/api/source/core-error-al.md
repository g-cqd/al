# core/error.al · Source · al

> Syntax-highlighted source code for al.std.core.error (core/error.al) with line anchors.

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

[← Back to al.std.core.error API](https://g-cqd.github.io/al/fr/api/al-std-core-error) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al)

| [1](https://g-cqd.github.io/al/fr/api/source/core-error-al#L1) |

mod al.std.core.error

 |
| [2](https://g-cqd.github.io/al/fr/api/source/core-error-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/core-error-al#L3) |

/// Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in pure `al`.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/core-error-al#L4) |

pub enum MathError {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/core-error-al#L5) |

    case division_by_zero

 |
| [6](https://g-cqd.github.io/al/fr/api/source/core-error-al#L6) |

    case out_of_bounds(usize)

 |
| [7](https://g-cqd.github.io/al/fr/api/source/core-error-al#L7) | |
| [8](https://g-cqd.github.io/al/fr/api/source/core-error-al#L8) |

    /// Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).

 |
| [9](https://g-cqd.github.io/al/fr/api/source/core-error-al#L9) |

    pub fun code(self) -> i32 {

 |
| [10](https://g-cqd.github.io/al/fr/api/source/core-error-al#L10) |

        switch self {

 |
| [11](https://g-cqd.github.io/al/fr/api/source/core-error-al#L11) |

            case .division_by_zero { 1 }

 |
| [12](https://g-cqd.github.io/al/fr/api/source/core-error-al#L12) |

            case .out_of_bounds(_) { 2 }

 |
| [13](https://g-cqd.github.io/al/fr/api/source/core-error-al#L13) |

        }

 |
| [14](https://g-cqd.github.io/al/fr/api/source/core-error-al#L14) |

    }

 |
| [15](https://g-cqd.github.io/al/fr/api/source/core-error-al#L15) |

}

 |
| [16](https://g-cqd.github.io/al/fr/api/source/core-error-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/core-error-al#L17) |

/// Pure-`al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`,

 |
| [18](https://g-cqd.github.io/al/fr/api/source/core-error-al#L18) |

/// `defer`, and `defer(on_error)` with zero stack-unwinding overhead.

 |
| [19](https://g-cqd.github.io/al/fr/api/source/core-error-al#L19) |

pub struct CheckedMath {

 |
| [20](https://g-cqd.github.io/al/fr/api/source/core-error-al#L20) |

    /// Divides `a` by `b`, throwing [[MathError]] when `b == 0`.

 |
| [21](https://g-cqd.github.io/al/fr/api/source/core-error-al#L21) |

    ///

 |
| [22](https://g-cqd.github.io/al/fr/api/source/core-error-al#L22) |

    /// `FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.

 |
| [23](https://g-cqd.github.io/al/fr/api/source/core-error-al#L23) |

    ///

 |
| [24](https://g-cqd.github.io/al/fr/api/source/core-error-al#L24) |

    /// @param a Unsigned 64-bit dividend.

 |
| [25](https://g-cqd.github.io/al/fr/api/source/core-error-al#L25) |

    /// @param b Unsigned 64-bit divisor (must be non-zero).

 |
| [26](https://g-cqd.github.io/al/fr/api/source/core-error-al#L26) |

    /// @returns Exact integer quotient `a / b`.

 |
| [27](https://g-cqd.github.io/al/fr/api/source/core-error-al#L27) |

    /// @throws MathError `division_by_zero` when `b == 0`.

 |
| [28](https://g-cqd.github.io/al/fr/api/source/core-error-al#L28) |

    /// @see CheckedMath.divide_twice

 |
| [29](https://g-cqd.github.io/al/fr/api/source/core-error-al#L29) |

    pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {

 |
| [30](https://g-cqd.github.io/al/fr/api/source/core-error-al#L30) |

        if b == 0 {

 |
| [31](https://g-cqd.github.io/al/fr/api/source/core-error-al#L31) |

            throw MathError.division_by_zero

 |
| [32](https://g-cqd.github.io/al/fr/api/source/core-error-al#L32) |

        }

 |
| [33](https://g-cqd.github.io/al/fr/api/source/core-error-al#L33) |

        a / b

 |
| [34](https://g-cqd.github.io/al/fr/api/source/core-error-al#L34) |

    }

 |
| [35](https://g-cqd.github.io/al/fr/api/source/core-error-al#L35) | |
| [36](https://g-cqd.github.io/al/fr/api/source/core-error-al#L36) |

    /// Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.

 |
| [37](https://g-cqd.github.io/al/fr/api/source/core-error-al#L37) |

    pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span<u64>) throws(MathError) -> u64 {

 |
| [38](https://g-cqd.github.io/al/fr/api/source/core-error-al#L38) |

        defer { stats[0] = stats[0] +% 1 }

 |
| [39](https://g-cqd.github.io/al/fr/api/source/core-error-al#L39) |

        defer(on_error) { stats[1] = stats[1] +% 1 }

 |
| [40](https://g-cqd.github.io/al/fr/api/source/core-error-al#L40) |

        let q1: u64 = try CheckedMath.divide(a, by: b)

 |
| [41](https://g-cqd.github.io/al/fr/api/source/core-error-al#L41) |

        let q2: u64 = try CheckedMath.divide(q1, by: c)

 |
| [42](https://g-cqd.github.io/al/fr/api/source/core-error-al#L42) |

        q2

 |
| [43](https://g-cqd.github.io/al/fr/api/source/core-error-al#L43) |

    }

 |
| [44](https://g-cqd.github.io/al/fr/api/source/core-error-al#L44) | |
| [45](https://g-cqd.github.io/al/fr/api/source/core-error-al#L45) |

    /// Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.

 |
| [46](https://g-cqd.github.io/al/fr/api/source/core-error-al#L46) |

    pub fun element_at(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64 {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/core-error-al#L47) |

        if idx >= xs.len {

 |
| [48](https://g-cqd.github.io/al/fr/api/source/core-error-al#L48) |

            throw MathError.out_of_bounds(idx)

 |
| [49](https://g-cqd.github.io/al/fr/api/source/core-error-al#L49) |

        }

 |
| [50](https://g-cqd.github.io/al/fr/api/source/core-error-al#L50) |

        xs[idx]

 |
| [51](https://g-cqd.github.io/al/fr/api/source/core-error-al#L51) |

    }

 |
| [52](https://g-cqd.github.io/al/fr/api/source/core-error-al#L52) | |
| [53](https://g-cqd.github.io/al/fr/api/source/core-error-al#L53) |

    /// Sums two elements using `try` propagation.

 |
| [54](https://g-cqd.github.io/al/fr/api/source/core-error-al#L54) |

    pub fun sum_pair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64 {

 |
| [55](https://g-cqd.github.io/al/fr/api/source/core-error-al#L55) |

        let a: u64 = try CheckedMath.element_at(xs, at: i)

 |
| [56](https://g-cqd.github.io/al/fr/api/source/core-error-al#L56) |

        let b: u64 = try CheckedMath.element_at(xs, at: j)

 |
| [57](https://g-cqd.github.io/al/fr/api/source/core-error-al#L57) |

        a +% b

 |
| [58](https://g-cqd.github.io/al/fr/api/source/core-error-al#L58) |

    }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/core-error-al#L59) |

}

 |
| [60](https://g-cqd.github.io/al/fr/api/source/core-error-al#L60) | |
| [61](https://g-cqd.github.io/al/fr/api/source/core-error-al#L61) |

suite "Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)" {

 |
| [62](https://g-cqd.github.io/al/fr/api/source/core-error-al#L62) |

    throws test "Typed throws(MathError) happy path propagates cleanly without firing defer(on_error)" {

 |
| [63](https://g-cqd.github.io/al/fr/api/source/core-error-al#L63) |

        var stats: Span<u64> = StackBuf.alloc_u64(2)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/core-error-al#L64) |

        stats[0] = 0; stats[1] = 0

 |
| [65](https://g-cqd.github.io/al/fr/api/source/core-error-al#L65) |

        let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)

 |
| [66](https://g-cqd.github.io/al/fr/api/source/core-error-al#L66) |

        q == 10 && stats[0] == 1 && stats[1] == 0

 |
| [67](https://g-cqd.github.io/al/fr/api/source/core-error-al#L67) |

    }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/core-error-al#L68) | |
| [69](https://g-cqd.github.io/al/fr/api/source/core-error-al#L69) |

    test "do { ... } catch err catches typed MathError payloads and triggers defer(on_error)" {

 |
| [70](https://g-cqd.github.io/al/fr/api/source/core-error-al#L70) |

        var stats: Span<u64> = StackBuf.alloc_u64(2)

 |
| [71](https://g-cqd.github.io/al/fr/api/source/core-error-al#L71) |

        stats[0] = 0; stats[1] = 0

 |
| [72](https://g-cqd.github.io/al/fr/api/source/core-error-al#L72) |

        let div_err_code: i32 = do {

 |
| [73](https://g-cqd.github.io/al/fr/api/source/core-error-al#L73) |

            let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)

 |
| [74](https://g-cqd.github.io/al/fr/api/source/core-error-al#L74) |

            0

 |
| [75](https://g-cqd.github.io/al/fr/api/source/core-error-al#L75) |

        } catch err {

 |
| [76](https://g-cqd.github.io/al/fr/api/source/core-error-al#L76) |

            err.code()

 |
| [77](https://g-cqd.github.io/al/fr/api/source/core-error-al#L77) |

        }

 |
| [78](https://g-cqd.github.io/al/fr/api/source/core-error-al#L78) | |
| [79](https://g-cqd.github.io/al/fr/api/source/core-error-al#L79) |

        var xs: Span<u64> = StackBuf.alloc_u64(3)

 |
| [80](https://g-cqd.github.io/al/fr/api/source/core-error-al#L80) |

        xs[0] = 10; xs[1] = 20; xs[2] = 30

 |
| [81](https://g-cqd.github.io/al/fr/api/source/core-error-al#L81) |

        let bad_idx: usize = do {

 |
| [82](https://g-cqd.github.io/al/fr/api/source/core-error-al#L82) |

            let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)

 |
| [83](https://g-cqd.github.io/al/fr/api/source/core-error-al#L83) |

            0

 |
| [84](https://g-cqd.github.io/al/fr/api/source/core-error-al#L84) |

        } catch err {

 |
| [85](https://g-cqd.github.io/al/fr/api/source/core-error-al#L85) |

            switch err {

 |
| [86](https://g-cqd.github.io/al/fr/api/source/core-error-al#L86) |

                case .division_by_zero { 0 }

 |
| [87](https://g-cqd.github.io/al/fr/api/source/core-error-al#L87) |

                case .out_of_bounds(i) { i }

 |
| [88](https://g-cqd.github.io/al/fr/api/source/core-error-al#L88) |

            }

 |
| [89](https://g-cqd.github.io/al/fr/api/source/core-error-al#L89) |

        }

 |
| [90](https://g-cqd.github.io/al/fr/api/source/core-error-al#L90) |

        div_err_code == 1 && stats[0] == 1 && stats[1] == 1 && bad_idx == 99

 |
| [91](https://g-cqd.github.io/al/fr/api/source/core-error-al#L91) |

    }

 |
| [92](https://g-cqd.github.io/al/fr/api/source/core-error-al#L92) |

}

 |
| [93](https://g-cqd.github.io/al/fr/api/source/core-error-al#L93) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
