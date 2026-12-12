# Posix · al.std.io.posix · al

> POSIX / Darwin file descriptor constants & verified slice/chunk bounds. — struct in al.std.io.posix.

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

1. [o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdonly)
2. [o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-wronly)
3. [o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdwr)
4. [o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-creat)
5. [o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-trunc)
6. [o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-cloexec)
7. [fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdin)
8. [fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdout)
9. [fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stderr)
10. [bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#bounded-chunk)
11. [slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#slice-fits)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.io.posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix) / Posix

STRUCT · al.std.io.posix

## Posix

[io/posix.al:27](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L27) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L27)

```al
pub struct Posix
```

POSIX / Darwin file descriptor constants & verified slice/chunk bounds.

Methods (11)

[o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdonly)

Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.

[o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-wronly)

Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.

[o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdwr)

Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.

[o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-creat)

Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.

[o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-trunc)

Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.

[o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-cloexec)

Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.

[fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdin)

Standard input file descriptor (`STDIN_FILENO = 0`).

[fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdout)

Standard output file descriptor (`STDOUT_FILENO = 1`).

[fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stderr)

Standard error file descriptor (`STDERR_FILENO = 2`).

[bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#bounded-chunk)

Computes a bounded POSIX read chunk size guaranteed `\<= remaining` and `\<= max_chunk`.

[slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#slice-fits)

Validates that `\[offset, offset + count)` fits inside `buf_len` without wraparound.

## [o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdonly)

 FormalSAT VERIFIED

[L29](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L29) [GitHub L29](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L29)

```al
pub fun o_rdonly() -> i32
```

Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.

## [o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-wronly)

 FormalSAT VERIFIED

[L31](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L31)

```al
pub fun o_wronly() -> i32
```

Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.

## [o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdwr)

 FormalSAT VERIFIED

[L33](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L33) [GitHub L33](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L33)

```al
pub fun o_rdwr() -> i32
```

Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.

## [o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-creat)

 FormalSAT VERIFIED

[L35](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L35) [GitHub L35](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L35)

```al
pub fun o_creat() -> i32
```

Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.

## [o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-trunc)

 FormalSAT VERIFIED

[L37](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L37) [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L37)

```al
pub fun o_trunc() -> i32
```

Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.

## [o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-cloexec)

 FormalSAT VERIFIED

[L39](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L39)

```al
pub fun o_cloexec() -> i32
```

Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.

## [fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdin)

 FormalSAT VERIFIED

[L42](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L42) [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L42)

```al
pub fun fd_stdin() -> i32
```

Standard input file descriptor (`STDIN_FILENO = 0`).

## [fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdout)

 FormalSAT VERIFIED

[L44](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L44) [GitHub L44](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L44)

```al
pub fun fd_stdout() -> i32
```

Standard output file descriptor (`STDOUT_FILENO = 1`).

## [fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stderr)

 FormalSAT VERIFIED

[L46](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L46) [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L46)

```al
pub fun fd_stderr() -> i32
```

Standard error file descriptor (`STDERR_FILENO = 2`).

## [bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#bounded-chunk)

1 requires · 2 ensures FormalSAT PROVEN (2)

[L49](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L49) [GitHub L49](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L49)

```al
pub fun bounded_chunk(_ remaining: usize, max_chunk: usize) -> usize
```

Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.

## [slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#slice-fits)

1 ensures FormalSAT PROVEN (2)

[L59](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L59) [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L59)

```al
pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool
```

Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.

[Previous in al.std.io.posix IoErr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/ioerr)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdonly)
2. [o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-wronly)
3. [o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-rdwr)
4. [o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-creat)
5. [o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-trunc)
6. [o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#o-cloexec)
7. [fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdin)
8. [fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stdout)
9. [fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#fd-stderr)
10. [bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#bounded-chunk)
11. [slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix/posix#slice-fits)
