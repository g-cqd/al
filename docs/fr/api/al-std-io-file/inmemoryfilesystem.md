# InMemoryFileSystem · al.std.io.file · al

> Zero-disk deterministic FileSystem test double with call counters and typed IoError fault injection. — struct in al.std.io.file.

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

1. [is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#is-in-memory)
2. [default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#default-mode)
3. [create](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#create)
4. [inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#inject-failure)
5. [record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#record-write)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.io.file](https://g-cqd.github.io/al/fr/api/al-std-io-file) / InMemoryFileSystem

STRUCT · al.std.io.file

## InMemoryFileSystem

[io/file.al:105](https://g-cqd.github.io/al/fr/api/source/io-file-al#L105) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L105)

```al
pub struct InMemoryFileSystem: FileSystem
```

Zero-disk deterministic [`FileSystem`](/fr/api/al-std-io-file/filesystem) test double with call counters and typed [`IoError`](/fr/api/al-std-io-file/ioerror) fault injection.

Fields

`var open_count: u32`

`var bytes_written: usize`

`var injected_errno: i32`

Methods (5)

[is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#is-in-memory)

Returns `true` because `InMemoryFileSystem` never touches host disk storage.

[default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#default-mode)

Default safe POSIX file mode (`0644` = `420`).

[create](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#create)

Creates a clean zero-disk `InMemoryFileSystem` test double.

[inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#inject-failure)

Arms a one-shot POSIX `errno` fault thrown by the next `InMemoryFileSystem.record_write`.

[record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#record-write)

Records a simulated write of `byte_len` bytes, or throws `IoError.permission_denied` if armed.

## [is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#is-in-memory)

 FormalSAT VERIFIED

[L111](https://g-cqd.github.io/al/fr/api/source/io-file-al#L111) [GitHub L111](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L111)

```al
pub fun is_in_memory() -> bool
```

Returns `true` because `InMemoryFileSystem` never touches host disk storage.

## [default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#default-mode)

1 ensures FormalSAT PROVEN (2)

[L114](https://g-cqd.github.io/al/fr/api/source/io-file-al#L114) [GitHub L114](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L114)

```al
pub fun default_mode() -> u32
```

Default safe POSIX file mode (`0644` = `420`).

## [create](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#create)

 FormalSAT VERIFIED

[L124](https://g-cqd.github.io/al/fr/api/source/io-file-al#L124) [GitHub L124](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L124)

```al
pub fun create() -> InMemoryFileSystem
```

Creates a clean zero-disk `InMemoryFileSystem` test double.

**Returns:** Empty test double with zero writes and no injected fault.

## [inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#inject-failure)

 FormalSAT VERIFIED

[L131](https://g-cqd.github.io/al/fr/api/source/io-file-al#L131) [GitHub L131](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L131)

```al
pub fun inject_failure(mut self, errno_code: i32)
```

Arms a one-shot POSIX `errno` fault thrown by the next [`record_write`](#record-write).

| Parameter | Description |
| --- | --- |
| `errno_code` |

POSIX `errno` integer to surface via `IoError.permission_denied`.

 |

## [record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#record-write)

 FormalSAT VERIFIED

[L139](https://g-cqd.github.io/al/fr/api/source/io-file-al#L139) [GitHub L139](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L139)

```al
pub fun record_write(mut self, byte_len: usize) throws(IoError)
```

Records a simulated write of `byte_len` bytes, or throws `IoError.permission_denied` if armed.

**Throws:**

- [`IoError`](/fr/api/al-std-io-file/ioerror) — `permission_denied(errno_code)` when a fault was injected.

| Parameter | Description |
| --- | --- |
| `byte_len` |

Simulated number of bytes written.

 |

[Previous in al.std.io.file PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file/posixfilesystem)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#is-in-memory)
2. [default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#default-mode)
3. [create](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#create)
4. [inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#inject-failure)
5. [record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem#record-write)
