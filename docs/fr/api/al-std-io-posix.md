# al.std.io.posix · API · al

> Darwin/POSIX file descriptor constants (O_*, standard streams), errno mapping, and FormalSAT-proven slice/chunk bounds. (14 symbols in io/posix.al).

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

1. [IoErr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr)
2. [IoErr.from_errno](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr-from-errno)
3. [Posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix)
4. [Posix.o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-rdonly)
5. [Posix.o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-wronly)
6. [Posix.o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-rdwr)
7. [Posix.o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-creat)
8. [Posix.o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-trunc)
9. [Posix.o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-cloexec)
10. [Posix.fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stdin)
11. [Posix.fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stdout)
12. [Posix.fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stderr)
13. [Posix.bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-bounded-chunk)
14. [Posix.slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-slice-fits)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.io.posix

I/O · safe · 14 SYMBOLS · 12 VERIFIED

## al.std.io.posix

Darwin/POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping, and `FormalSAT`-proven slice/chunk bounds.

Source [io/posix.al](https://g-cqd.github.io/al/fr/api/source/io-posix-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al)

Topics

Structures

[Posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix)

POSIX / Darwin file descriptor constants & verified slice/chunk bounds.

Enumerations

[IoErr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr)

Typed POSIX I/O error mapped from `errno`.

## [IoErr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr)

enum

[io/posix.al:5](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L5) [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L5)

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

Methods

### [IoErr.from_errno](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr-from-errno)

method FormalSAT VERIFIED

[io/posix.al:18](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L18)

```al
pub fun from_errno(_ code: i32) -> i32
```

Maps a raw Darwin `errno` integer to a typed [`IoErr`](#ioerr) tag.

## [Posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix)

struct

[io/posix.al:27](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L27) [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L27)

```al
pub struct Posix
```

POSIX / Darwin file descriptor constants & verified slice/chunk bounds.

Methods

### [Posix.o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-rdonly)

method FormalSAT VERIFIED

[io/posix.al:29](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L29) [GitHub L29](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L29)

```al
pub fun o_rdonly() -> i32
```

Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.

### [Posix.o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-wronly)

method FormalSAT VERIFIED

[io/posix.al:31](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L31)

```al
pub fun o_wronly() -> i32
```

Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.

### [Posix.o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-rdwr)

method FormalSAT VERIFIED

[io/posix.al:33](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L33) [GitHub L33](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L33)

```al
pub fun o_rdwr() -> i32
```

Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.

### [Posix.o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-creat)

method FormalSAT VERIFIED

[io/posix.al:35](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L35) [GitHub L35](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L35)

```al
pub fun o_creat() -> i32
```

Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.

### [Posix.o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-trunc)

method FormalSAT VERIFIED

[io/posix.al:37](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L37) [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L37)

```al
pub fun o_trunc() -> i32
```

Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.

### [Posix.o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-cloexec)

method FormalSAT VERIFIED

[io/posix.al:39](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L39)

```al
pub fun o_cloexec() -> i32
```

Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.

### [Posix.fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stdin)

method FormalSAT VERIFIED

[io/posix.al:42](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L42) [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L42)

```al
pub fun fd_stdin() -> i32
```

Standard input file descriptor (`STDIN_FILENO = 0`).

### [Posix.fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stdout)

method FormalSAT VERIFIED

[io/posix.al:44](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L44) [GitHub L44](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L44)

```al
pub fun fd_stdout() -> i32
```

Standard output file descriptor (`STDOUT_FILENO = 1`).

### [Posix.fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stderr)

method FormalSAT VERIFIED

[io/posix.al:46](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L46) [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L46)

```al
pub fun fd_stderr() -> i32
```

Standard error file descriptor (`STDERR_FILENO = 2`).

### [Posix.bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-bounded-chunk)

method 1 requires · 2 ensures FormalSAT PROVEN (2)

[io/posix.al:49](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L49) [GitHub L49](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L49)

```al
pub fun bounded_chunk(_ remaining: usize, max_chunk: usize) -> usize
```

Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.

### [Posix.slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-slice-fits)

method 1 ensures FormalSAT PROVEN (2)

[io/posix.al:59](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L59) [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L59)

```al
pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool
```

Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.

[Previous Module al.std.io.file](https://g-cqd.github.io/al/fr/api/al-std-io-file) [Next Module al.std.net.addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [IoErr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr)
2. [IoErr.from_errno](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr-from-errno)
3. [Posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix)
4. [Posix.o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-rdonly)
5. [Posix.o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-wronly)
6. [Posix.o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-rdwr)
7. [Posix.o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-creat)
8. [Posix.o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-trunc)
9. [Posix.o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o-cloexec)
10. [Posix.fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stdin)
11. [Posix.fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stdout)
12. [Posix.fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd-stderr)
13. [Posix.bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-bounded-chunk)
14. [Posix.slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-slice-fits)
