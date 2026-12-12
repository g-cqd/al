# MathError · al.std.core.error · al

> Domain error enum demonstrating zero-cost typed throws(MathError) propagation in pure al. — enum in al.std.core.error.

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [code](https://g-cqd.github.io/al/api/al-std-core-error/matherror#code)

[API](https://g-cqd.github.io/al/api) / [al.std.core.error](https://g-cqd.github.io/al/api/al-std-core-error) / MathError

ENUM · al.std.core.error

## MathError

[core/error.al:5](https://g-cqd.github.io/al/api/source/core-error-al#L5) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L5)

```al
pub enum MathError
```

Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in pure `al`.

Cases

`case division_by_zero`

`case out_of_bounds(usize)`

Methods (1)

[code](https://g-cqd.github.io/al/api/al-std-core-error/matherror#code)

Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).

## [code](https://g-cqd.github.io/al/api/al-std-core-error/matherror#code)

 FormalSAT VERIFIED

[L10](https://g-cqd.github.io/al/api/source/core-error-al#L10) [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L10)

```al
pub fun code(self) -> i32
```

Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).

[Back to Module al.std.core.error](https://g-cqd.github.io/al/api/al-std-core-error) [Next in al.std.core.error CheckedMath](https://g-cqd.github.io/al/api/al-std-core-error/checkedmath)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [code](https://g-cqd.github.io/al/api/al-std-core-error/matherror#code)
