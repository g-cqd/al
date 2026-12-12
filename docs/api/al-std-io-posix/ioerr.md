# IoErr · al.std.io.posix · al

> Typed POSIX I/O error mapped from errno. — enum in al.std.io.posix.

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

1. [from_errno](https://g-cqd.github.io/al/api/al-std-io-posix/ioerr#from-errno)

[API](https://g-cqd.github.io/al/api) / [al.std.io.posix](https://g-cqd.github.io/al/api/al-std-io-posix) / IoErr

ENUM · al.std.io.posix

## IoErr

[io/posix.al:5](https://g-cqd.github.io/al/api/source/io-posix-al#L5) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L5)

```al
pub enum IoErr: i32
```

Typed POSIX I/O error mapped from `errno`.

Cases

`case not_found`

`case interrupted`

`case io_failure`

`case bad_fd`

`case would_block`

`case permission`

`case already_exists`

`case invalid_arg`

`case broken_pipe`

`case unknown`

Methods (1)

[from_errno](https://g-cqd.github.io/al/api/al-std-io-posix/ioerr#from-errno)

Maps a raw Darwin `errno` integer to a typed `IoErr` tag.

## [from_errno](https://g-cqd.github.io/al/api/al-std-io-posix/ioerr#from-errno)

 FormalSAT VERIFIED

[L18](https://g-cqd.github.io/al/api/source/io-posix-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L18)

```al
pub fun from_errno(_ code: i32) -> i32
```

Maps a raw Darwin `errno` integer to a typed `IoErr` tag.

[Back to Module al.std.io.posix](https://g-cqd.github.io/al/api/al-std-io-posix) [Next in al.std.io.posix Posix](https://g-cqd.github.io/al/api/al-std-io-posix/posix)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [from_errno](https://g-cqd.github.io/al/api/al-std-io-posix/ioerr#from-errno)
