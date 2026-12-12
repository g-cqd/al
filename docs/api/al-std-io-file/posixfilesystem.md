# PosixFileSystem · al.std.io.file · al

> Live Darwin / POSIX FileSystem backed directly by open/write/read/close/unlink. — struct in al.std.io.file.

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

1. [is_in_memory](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#is-in-memory)
2. [default_mode](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#default-mode)

[API](https://g-cqd.github.io/al/api) / [al.std.io.file](https://g-cqd.github.io/al/api/al-std-io-file) / PosixFileSystem

STRUCT · al.std.io.file

## PosixFileSystem

[io/file.al:91](https://g-cqd.github.io/al/api/source/io-file-al#L91) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L91)

```al
pub struct PosixFileSystem: FileSystem
```

Live Darwin / POSIX [`FileSystem`](/api/al-std-io-file/filesystem) backed directly by `open`/`write`/`read`/`close`/`unlink`.

Methods (2)

[is_in_memory](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#is-in-memory)

Returns `false` because `PosixFileSystem` writes directly to the host OS filesystem.

[default_mode](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#default-mode)

Default safe POSIX file mode (`0644` = `420`).

## [is_in_memory](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#is-in-memory)

 FormalSAT VERIFIED

[L93](https://g-cqd.github.io/al/api/source/io-file-al#L93) [GitHub L93](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L93)

```al
pub fun is_in_memory() -> bool
```

Returns `false` because `PosixFileSystem` writes directly to the host OS filesystem.

## [default_mode](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#default-mode)

1 ensures FormalSAT PROVEN (2)

[L96](https://g-cqd.github.io/al/api/source/io-file-al#L96) [GitHub L96](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L96)

```al
pub fun default_mode() -> u32
```

Default safe POSIX file mode (`0644` = `420`).

[Previous in al.std.io.file File](https://g-cqd.github.io/al/api/al-std-io-file/file) [Next in al.std.io.file InMemoryFileSystem](https://g-cqd.github.io/al/api/al-std-io-file/inmemoryfilesystem)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [is_in_memory](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#is-in-memory)
2. [default_mode](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem#default-mode)
