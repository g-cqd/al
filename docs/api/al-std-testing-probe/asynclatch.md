# AsyncLatch · al.std.testing.probe · al

> Countdown synchronization latch (AsyncLatch): releases once remaining reaches 0. — struct in al.std.testing.probe.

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

1. [count_down](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#count-down)
2. [is_released](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#is-released)
3. [create](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#create)
4. [arrive](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#arrive)
5. [done](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#done)

[API](https://g-cqd.github.io/al/api) / [al.std.testing.probe](https://g-cqd.github.io/al/api/al-std-testing-probe) / AsyncLatch

STRUCT · al.std.testing.probe

## AsyncLatch

[testing/probe.al:73](https://g-cqd.github.io/al/api/source/testing-probe-al#L73) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L73)

```al
pub struct AsyncLatch
```

Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.

Fields

`var remaining: u32`

Methods (5)

[count_down](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#count-down)

Decrements remaining count without underflow.

[is_released](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#is-released)

Returns `true` once all expected arrivals have counted down.

[create](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#create)

Constructs a stateful countdown latch with `count` initial arrivals.

[arrive](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#arrive)

Instance method: decrements `self.remaining` in place without underflow.

[done](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#done)

Instance method: returns `true` when `self.remaining == 0`.

## [count_down](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#count-down)

2 ensures FormalSAT PROVEN (3)

[L77](https://g-cqd.github.io/al/api/source/testing-probe-al#L77) [GitHub L77](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L77)

```al
pub fun count_down(_ remaining: u32) -> u32
```

Decrements remaining count without underflow.

## [is_released](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#is-released)

1 ensures FormalSAT PROVEN (1)

[L86](https://g-cqd.github.io/al/api/source/testing-probe-al#L86) [GitHub L86](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L86)

```al
pub fun is_released(_ remaining: u32) -> bool
```

Returns `true` once all expected arrivals have counted down.

## [create](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#create)

 FormalSAT VERIFIED

[L94](https://g-cqd.github.io/al/api/source/testing-probe-al#L94) [GitHub L94](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L94)

```al
pub fun create(_ count: u32) -> AsyncLatch
```

Constructs a stateful countdown latch with `count` initial arrivals.

## [arrive](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#arrive)

 FormalSAT VERIFIED

[L99](https://g-cqd.github.io/al/api/source/testing-probe-al#L99) [GitHub L99](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L99)

```al
pub fun arrive(mut self) -> u32
```

Instance method: decrements `self.remaining` in place without underflow.

## [done](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#done)

 FormalSAT VERIFIED

[L105](https://g-cqd.github.io/al/api/source/testing-probe-al#L105) [GitHub L105](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L105)

```al
pub fun done(self) -> bool
```

Instance method: returns `true` when `self.remaining == 0`.

[Previous in al.std.testing.probe AsyncGate](https://g-cqd.github.io/al/api/al-std-testing-probe/asyncgate)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [count_down](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#count-down)
2. [is_released](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#is-released)
3. [create](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#create)
4. [arrive](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#arrive)
5. [done](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch#done)
