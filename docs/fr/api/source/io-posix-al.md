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

Darwin/POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping, and `FormalSAT`-proven slice/chunk bounds.

[← Back to al.std.io.posix API](https://g-cqd.github.io/al/fr/api/al-std-io-posix) [View io/posix.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al)

Jump to definition

[IoErr :5](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L5) [Posix :27](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L27)

1.

/// Darwin/POSIX file descriptor constants (`O_*`, standard streams), `errno` mapping, and `FormalSAT`-proven slice/chunk bounds.

2.

mod al.std.io.posix

3.
4.

/// Typed POSIX I/O error mapped from `errno`.

5.

pub enum IoErr: i32 {

6.

    case not_found = 2

7.

    case interrupted = 4

8.

    case io_failure = 5

9.

    case bad_fd = 9

10.

    case would_block = 35

11.

    case permission = 13

12.

    case already_exists = 17

13.

    case invalid_arg = 22

14.

    case broken_pipe = 32

15.

    case unknown = 255

16.
17.

    /// Maps a raw Darwin `errno` integer to a typed `IoErr` tag.

18.

    pub fun from_errno(_ code: i32) -> i32 {

19.

        switch code {

20.

            case 2, 4, 5, 9, 13, 17, 22, 32, 35 { code }

21.

            default { 255 }

22.

        }

23.

    }

24.

}

25.
26.

/// POSIX / Darwin file descriptor constants & verified slice/chunk bounds.

27.

pub struct Posix {

28.

    /// Darwin `open(2)` flag `O_RDONLY` (`0x0000`) — open for reading only.

29.

    pub fun o_rdonly() -> i32 { 0x0000 }

30.

    /// Darwin `open(2)` flag `O_WRONLY` (`0x0001`) — open for writing only.

31.

    pub fun o_wronly() -> i32 { 0x0001 }

32.

    /// Darwin `open(2)` flag `O_RDWR` (`0x0002`) — open for reading and writing.

33.

    pub fun o_rdwr() -> i32 { 0x0002 }

34.

    /// Darwin `open(2)` flag `O_CREAT` (`0x0200`) — create file if it does not exist.

35.

    pub fun o_creat() -> i32 { 0x0200 }

36.

    /// Darwin `open(2)` flag `O_TRUNC` (`0x0400`) — truncate file length to `0`.

37.

    pub fun o_trunc() -> i32 { 0x0400 }

38.

    /// Darwin `open(2)` flag `O_CLOEXEC` (`0x01000000`) — atomically close descriptor across `exec`.

39.

    pub fun o_cloexec() -> i32 { 0x01000000 }

40.
41.

    /// Standard input file descriptor (`STDIN_FILENO = 0`).

42.

    pub fun fd_stdin() -> i32 { 0 }

43.

    /// Standard output file descriptor (`STDOUT_FILENO = 1`).

44.

    pub fun fd_stdout() -> i32 { 1 }

45.

    /// Standard error file descriptor (`STDERR_FILENO = 2`).

46.

    pub fun fd_stderr() -> i32 { 2 }

47.
48.

    /// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.

49.

    pub fun bounded_chunk(_ remaining: usize, max_chunk: usize) -> usize

50.

    spec {

51.

        requires max_chunk > 0

52.

        ensures result <= remaining

53.

        ensures result <= max_chunk

54.

    } {

55.

        remaining < max_chunk ? remaining : max_chunk

56.

    }

57.
58.

    /// Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.

59.

    pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool

60.

    spec {

61.

        ensures result == (offset <= buf_len && count <= buf_len - offset)

62.

    } {

63.

        offset <= buf_len && count <= (buf_len - offset)

64.

    }

65.

}

66.
67.

suite "Posix I/O Bounds" {

68.

    test "Posix.bounded_chunk clamps to remaining and max_chunk" {

69.

        Posix.bounded_chunk(4096, max_chunk: 65536) == 4096

70.

            && Posix.bounded_chunk(100000, max_chunk: 65536) == 65536

71.

    }

72.
73.

    test "Posix.slice_fits rejects out-of-bounds and wraparound slices" {

74.

        Posix.slice_fits(1024, offset: 512, count: 512)

75.

            && !Posix.slice_fits(1024, offset: 512, count: 513)

76.

            && !Posix.slice_fits(1024, offset: 2048, count: 0)

77.

    }

78.

}

79.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
