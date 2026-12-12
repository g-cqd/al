# al.std.io.file · API · al

> Linear POSIX file handles (File) with typed throws(IoError), production PosixFileSystem, and zero-disk InMemoryFileSystem. (21 symbols in io/file.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-io-file#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-io-file#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-io-file#enumerations)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.io.file

I/O · safe · 5 TYPES · 21 SYMBOLS

## al.std.io.file

Linear POSIX file handles ([`File`](/api/al-std-io-file/file)) with typed `throws(IoError)`, production [`PosixFileSystem`](/api/al-std-io-file/posixfilesystem), and zero-disk [`InMemoryFileSystem`](/api/al-std-io-file/inmemoryfilesystem).

Source [io/file.al](https://g-cqd.github.io/al/api/source/io-file-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

## Protocols & Sessions

[FileSystemprotocol](https://g-cqd.github.io/al/api/al-std-io-file/filesystem)

Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.

## Structures

[Filelinear struct 9](https://g-cqd.github.io/al/api/al-std-io-file/file)

Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).

[PosixFileSystemstruct 2](https://g-cqd.github.io/al/api/al-std-io-file/posixfilesystem)

Live Darwin / POSIX `FileSystem` backed directly by `open`/`write`/`read`/`close`/`unlink`.

[InMemoryFileSystemstruct 5](https://g-cqd.github.io/al/api/al-std-io-file/inmemoryfilesystem)

Zero-disk deterministic `FileSystem` test double with call counters and typed `IoError` fault injection.

## Enumerations

[IoErrorenum](https://g-cqd.github.io/al/api/al-std-io-file/ioerror)

Typed error enum for POSIX & in-memory file system operations.

[Previous Module al.std.gpu.metal](https://g-cqd.github.io/al/api/al-std-gpu-metal) [Next Module al.std.io.posix](https://g-cqd.github.io/al/api/al-std-io-posix)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-io-file#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-io-file#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-io-file#enumerations)
