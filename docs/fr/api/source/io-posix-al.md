# io/posix.al · Source · al

> Syntax-highlighted source code for al.std.io.posix (io/posix.al) with line anchors and clickable API links.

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

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. io/posix.al

SOURCE · al.std.io.posix

## io/posix.al

Darwin/POSIX file descriptor constants (\`O_\*\`, standard streams), \`errno\` mapping, and \`FormalSAT\`-proven slice/chunk bounds.

[← Back to al.std.io.posix API](https://g-cqd.github.io/al/fr/api/al-std-io-posix)· [View io/posix.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al)

Jump to definition

[IoErr :5](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L5) [Posix :27](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L27)

```al
/// Darwin/POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping, and `FormalSAT`-proven slice/chunk bounds.
mod al.std.io.posix

/// Typed POSIX I/O error mapped from `errno`.
pub enum IoErr: i32 {
    case not_found      = 2
    case interrupted    = 4
    case io_failure     = 5
    case bad_fd         = 9
    case would_block    = 35
    case permission     = 13
    case already_exists = 17
    case invalid_arg    = 22
    case broken_pipe    = 32
    case unknown        = 255

    /// Maps a raw Darwin `errno` integer to a typed `IoErr` tag.
    pub fun from_errno(_ code: i32) -> i32 {
        switch code {
            case 2, 4, 5, 9, 13, 17, 22, 32, 35 { code }
            default { 255 }
        }
    }
}

/// POSIX / Darwin file descriptor constants & verified slice/chunk bounds.
pub struct Posix {
    /// Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.
    pub fun o_rdonly() -> i32  { 0x0000 }
    /// Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.
    pub fun o_wronly() -> i32  { 0x0001 }
    /// Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.
    pub fun o_rdwr() -> i32    { 0x0002 }
    /// Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.
    pub fun o_creat() -> i32   { 0x0200 }
    /// Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.
    pub fun o_trunc() -> i32   { 0x0400 }
    /// Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.
    pub fun o_cloexec() -> i32 { 0x01000000 }

    /// Standard input file descriptor (`STDIN_FILENO = 0`).
    pub fun fd_stdin() -> i32  { 0 }
    /// Standard output file descriptor (`STDOUT_FILENO = 1`).
    pub fun fd_stdout() -> i32 { 1 }
    /// Standard error file descriptor (`STDERR_FILENO = 2`).
    pub fun fd_stderr() -> i32 { 2 }

    /// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.
    pub fun bounded_chunk(_ remaining: usize, max_chunk: usize) -> usize
    spec {
        requires max_chunk > 0
        ensures  result <= remaining
        ensures  result <= max_chunk
    } {
        remaining < max_chunk ? remaining : max_chunk
    }

    /// Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.
    pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool
    spec {
        ensures result == (offset <= buf_len && count <= buf_len - offset)
    } {
        offset <= buf_len && count <= (buf_len - offset)
    }
}

suite "Posix I/O Bounds" {
    test "Posix.bounded_chunk clamps to remaining and max_chunk" {
        Posix.bounded_chunk(4096, max_chunk: 65536) == 4096
            && Posix.bounded_chunk(100000, max_chunk: 65536) == 65536
    }

    test "Posix.slice_fits rejects out-of-bounds and wraparound slices" {
        Posix.slice_fits(1024, offset: 512, count: 512)
            && !Posix.slice_fits(1024, offset: 512, count: 513)
            && !Posix.slice_fits(1024, offset: 2048, count: 0)
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
