# al.std.io.file · API · al

> Linear POSIX file handles (File) with typed throws(IoError), production PosixFileSystem, and zero-disk InMemoryFileSystem. (21 symbols in io/file.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/fr/api/al-std-io-file#protocols)
2. [Structures](https://g-cqd.github.io/al/fr/api/al-std-io-file#structures)
3. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-io-file#enumerations)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.io.file

I/O · safe · 5 TYPES · 21 SYMBOLS

## al.std.io.file

Linear POSIX file handles ([`File`](/fr/api/al-std-io-file/file)) with typed `throws(IoError)`, production [`PosixFileSystem`](/fr/api/al-std-io-file/posixfilesystem), and zero-disk [`InMemoryFileSystem`](/fr/api/al-std-io-file/inmemoryfilesystem).

Source [io/file.al](https://g-cqd.github.io/al/fr/api/source/io-file-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

## Protocols & Sessions

[FileSystemprotocol](https://g-cqd.github.io/al/fr/api/al-std-io-file/filesystem)

Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.

## Structures

[Filelinear struct 9](https://g-cqd.github.io/al/fr/api/al-std-io-file/file)

Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).

[PosixFileSystemstruct 2](https://g-cqd.github.io/al/fr/api/al-std-io-file/posixfilesystem)

Live Darwin / POSIX `FileSystem` backed directly by `open`/`write`/`read`/`close`/`unlink`.

[InMemoryFileSystemstruct 5](https://g-cqd.github.io/al/fr/api/al-std-io-file/inmemoryfilesystem)

Zero-disk deterministic `FileSystem` test double with call counters and typed `IoError` fault injection.

## Enumerations

[IoErrorenum](https://g-cqd.github.io/al/fr/api/al-std-io-file/ioerror)

Typed error enum for POSIX & in-memory file system operations.

[Previous Module al.std.gpu.metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal) [Next Module al.std.io.posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Protocols & Sessions](https://g-cqd.github.io/al/fr/api/al-std-io-file#protocols)
2. [Structures](https://g-cqd.github.io/al/fr/api/al-std-io-file#structures)
3. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-io-file#enumerations)
