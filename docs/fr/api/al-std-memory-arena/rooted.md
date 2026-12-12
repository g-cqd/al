# Rooted · al.std.memory.arena · al

> Zero-copy arena-owned handle (Rooted<T>) preserving ownership invariants across transfers. — struct in al.std.memory.arena.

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

Sur cette page

1. [create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#create)
2. [get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#get)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) / Rooted

STRUCT · al.std.memory.arena

## Rooted

[memory/arena.al:84](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L84) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L84)

```al
pub struct Rooted<T>
```

Zero-copy arena-owned handle (`Rooted<T>`) preserving ownership invariants across transfers.

Fields

`let offset: usize`

`let value: T`

Methods (2)

[create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#create)

Wraps `value` located at word `offset` inside a `BumpArena` as a zero-copy handle.

[get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#get)

Reads the value carried by this `Rooted` handle.

## [create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#create)

 FormalSAT VERIFIED

[L93](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L93) [GitHub L93](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L93)

```al
pub fun create(offset: usize, _ value: T) -> Rooted<T>
```

Wraps `value` located at word `offset` inside a [`BumpArena`](/fr/api/al-std-memory-arena/bumparena) as a zero-copy handle.

**Returns:** Rooted handle carrying `value` and its arena `offset`.

| Parameter | Description |
| --- | --- |
| `offset` |

Starting word offset inside the owning arena.

 |
| `value` |

Value stored at `offset`.

 |

## [get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#get)

 FormalSAT VERIFIED

[L100](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L100) [GitHub L100](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L100)

```al
pub fun get(self) -> T
```

Reads the value carried by this `Rooted` handle.

**Returns:** Stored value `T`.

[Previous in al.std.memory.arena BumpArena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#create)
2. [get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted#get)
