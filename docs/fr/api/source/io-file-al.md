# io/file.al · Source · al

> Syntax-highlighted source code for al.std.io.file (io/file.al) with line anchors.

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
3. io/file.al

SOURCE · al.std.io.file

## io/file.al

[← Back to al.std.io.file API](https://g-cqd.github.io/al/fr/api/al-std-io-file) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

| [1](https://g-cqd.github.io/al/fr/api/source/io-file-al#L1) |

mod al.std.io.file

 |
| [2](https://g-cqd.github.io/al/fr/api/source/io-file-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/io-file-al#L3) |

/// Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime!).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/io-file-al#L4) |

native fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32

 |
| [5](https://g-cqd.github.io/al/fr/api/source/io-file-al#L5) |

native fun write(_ fd: i32, _ buf: Str, _ len: usize) -> i64

 |
| [6](https://g-cqd.github.io/al/fr/api/source/io-file-al#L6) |

native fun read(_ fd: i32, mut buf: Span<u8>, _ len: usize) -> i64

 |
| [7](https://g-cqd.github.io/al/fr/api/source/io-file-al#L7) |

native fun close(_ fd: i32) -> i32

 |
| [8](https://g-cqd.github.io/al/fr/api/source/io-file-al#L8) |

native fun unlink(_ path: Str) -> i32

 |
| [9](https://g-cqd.github.io/al/fr/api/source/io-file-al#L9) | |
| [10](https://g-cqd.github.io/al/fr/api/source/io-file-al#L10) |

/// Typed error enum for POSIX & in-memory file system operations.

 |
| [11](https://g-cqd.github.io/al/fr/api/source/io-file-al#L11) |

pub enum IoError {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/io-file-al#L12) |

    case open_failed

 |
| [13](https://g-cqd.github.io/al/fr/api/source/io-file-al#L13) |

    case write_failed

 |
| [14](https://g-cqd.github.io/al/fr/api/source/io-file-al#L14) |

    case read_failed

 |
| [15](https://g-cqd.github.io/al/fr/api/source/io-file-al#L15) |

    case permission_denied(i32)

 |
| [16](https://g-cqd.github.io/al/fr/api/source/io-file-al#L16) |

}

 |
| [17](https://g-cqd.github.io/al/fr/api/source/io-file-al#L17) | |
| [18](https://g-cqd.github.io/al/fr/api/source/io-file-al#L18) |

/// Protocol seam abstracting file I/O so code defaults to `PosixFileSystem` in production

 |
| [19](https://g-cqd.github.io/al/fr/api/source/io-file-al#L19) |

/// and injects `InMemoryFileSystem` (zero-disk + fault injection!) in tests.

 |
| [20](https://g-cqd.github.io/al/fr/api/source/io-file-al#L20) |

pub protocol FileSystem {

 |
| [21](https://g-cqd.github.io/al/fr/api/source/io-file-al#L21) |

    fun is_in_memory() -> bool

 |
| [22](https://g-cqd.github.io/al/fr/api/source/io-file-al#L22) |

    fun default_mode() -> u32

 |
| [23](https://g-cqd.github.io/al/fr/api/source/io-file-al#L23) |

    spec {

 |
| [24](https://g-cqd.github.io/al/fr/api/source/io-file-al#L24) |

        ensures result == 420

 |
| [25](https://g-cqd.github.io/al/fr/api/source/io-file-al#L25) |

    }

 |
| [26](https://g-cqd.github.io/al/fr/api/source/io-file-al#L26) |

}

 |
| [27](https://g-cqd.github.io/al/fr/api/source/io-file-al#L27) | |
| [28](https://g-cqd.github.io/al/fr/api/source/io-file-al#L28) |

/// Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.close() }`).

 |
| [29](https://g-cqd.github.io/al/fr/api/source/io-file-al#L29) |

pub linear struct File {

 |
| [30](https://g-cqd.github.io/al/fr/api/source/io-file-al#L30) |

    let fd: i32

 |
| [31](https://g-cqd.github.io/al/fr/api/source/io-file-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/io-file-al#L32) |

    pub fun raw_fd(self) -> i32 { self.fd }

 |
| [33](https://g-cqd.github.io/al/fr/api/source/io-file-al#L33) | |
| [34](https://g-cqd.github.io/al/fr/api/source/io-file-al#L34) |

    /// Default safe POSIX file creation mode (`0644` = `rw-r--r--`).

 |
| [35](https://g-cqd.github.io/al/fr/api/source/io-file-al#L35) |

    pub fun default_mode() -> u32

 |
| [36](https://g-cqd.github.io/al/fr/api/source/io-file-al#L36) |

    spec {

 |
| [37](https://g-cqd.github.io/al/fr/api/source/io-file-al#L37) |

        ensures result == 420

 |
| [38](https://g-cqd.github.io/al/fr/api/source/io-file-al#L38) |

    } {

 |
| [39](https://g-cqd.github.io/al/fr/api/source/io-file-al#L39) |

        420

 |
| [40](https://g-cqd.github.io/al/fr/api/source/io-file-al#L40) |

    }

 |
| [41](https://g-cqd.github.io/al/fr/api/source/io-file-al#L41) | |
| [42](https://g-cqd.github.io/al/fr/api/source/io-file-al#L42) |

    /// Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).

 |
| [43](https://g-cqd.github.io/al/fr/api/source/io-file-al#L43) |

    pub fun write_create_flags() -> i32 {

 |
| [44](https://g-cqd.github.io/al/fr/api/source/io-file-al#L44) |

        0x0001 | 0x0200 | 0x0400 | 0x01000000

 |
| [45](https://g-cqd.github.io/al/fr/api/source/io-file-al#L45) |

    }

 |
| [46](https://g-cqd.github.io/al/fr/api/source/io-file-al#L46) | |
| [47](https://g-cqd.github.io/al/fr/api/source/io-file-al#L47) |

    /// Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).

 |
| [48](https://g-cqd.github.io/al/fr/api/source/io-file-al#L48) |

    pub fun read_only_flags() -> i32 {

 |
| [49](https://g-cqd.github.io/al/fr/api/source/io-file-al#L49) |

        0x0000 | 0x01000000

 |
| [50](https://g-cqd.github.io/al/fr/api/source/io-file-al#L50) |

    }

 |
| [51](https://g-cqd.github.io/al/fr/api/source/io-file-al#L51) | |
| [52](https://g-cqd.github.io/al/fr/api/source/io-file-al#L52) |

    /// Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

 |
| [53](https://g-cqd.github.io/al/fr/api/source/io-file-al#L53) |

    pub fun create_write(path: Str) throws(IoError) -> File {

 |
| [54](https://g-cqd.github.io/al/fr/api/source/io-file-al#L54) |

        let fd: i32 = open(path, File.write_create_flags(), File.default_mode())

 |
| [55](https://g-cqd.github.io/al/fr/api/source/io-file-al#L55) |

        if fd < 0 { throw IoError.open_failed }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/io-file-al#L56) |

        File(fd: fd)

 |
| [57](https://g-cqd.github.io/al/fr/api/source/io-file-al#L57) |

    }

 |
| [58](https://g-cqd.github.io/al/fr/api/source/io-file-al#L58) | |
| [59](https://g-cqd.github.io/al/fr/api/source/io-file-al#L59) |

    /// Opens an existing file read-only, throwing `IoError.open_failed` on error.

 |
| [60](https://g-cqd.github.io/al/fr/api/source/io-file-al#L60) |

    pub fun open_read(path: Str) throws(IoError) -> File {

 |
| [61](https://g-cqd.github.io/al/fr/api/source/io-file-al#L61) |

        let fd: i32 = open(path, File.read_only_flags(), 0)

 |
| [62](https://g-cqd.github.io/al/fr/api/source/io-file-al#L62) |

        if fd < 0 { throw IoError.open_failed }

 |
| [63](https://g-cqd.github.io/al/fr/api/source/io-file-al#L63) |

        File(fd: fd)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/io-file-al#L64) |

    }

 |
| [65](https://g-cqd.github.io/al/fr/api/source/io-file-al#L65) | |
| [66](https://g-cqd.github.io/al/fr/api/source/io-file-al#L66) |

    /// Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.

 |
| [67](https://g-cqd.github.io/al/fr/api/source/io-file-al#L67) |

    pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64 {

 |
| [68](https://g-cqd.github.io/al/fr/api/source/io-file-al#L68) |

        let n: i64 = write(self.fd, data, len)

 |
| [69](https://g-cqd.github.io/al/fr/api/source/io-file-al#L69) |

        if n != (len as i64) { throw IoError.write_failed }

 |
| [70](https://g-cqd.github.io/al/fr/api/source/io-file-al#L70) |

        n

 |
| [71](https://g-cqd.github.io/al/fr/api/source/io-file-al#L71) |

    }

 |
| [72](https://g-cqd.github.io/al/fr/api/source/io-file-al#L72) | |
| [73](https://g-cqd.github.io/al/fr/api/source/io-file-al#L73) |

    /// Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.

 |
| [74](https://g-cqd.github.io/al/fr/api/source/io-file-al#L74) |

    pub fun read_into(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64 {

 |
| [75](https://g-cqd.github.io/al/fr/api/source/io-file-al#L75) |

        let n: i64 = read(self.fd, mut buf, len)

 |
| [76](https://g-cqd.github.io/al/fr/api/source/io-file-al#L76) |

        if n < 0 { throw IoError.read_failed }

 |
| [77](https://g-cqd.github.io/al/fr/api/source/io-file-al#L77) |

        n

 |
| [78](https://g-cqd.github.io/al/fr/api/source/io-file-al#L78) |

    }

 |
| [79](https://g-cqd.github.io/al/fr/api/source/io-file-al#L79) | |
| [80](https://g-cqd.github.io/al/fr/api/source/io-file-al#L80) |

    /// Consumes this linear `File` handle and closes the POSIX file descriptor.

 |
| [81](https://g-cqd.github.io/al/fr/api/source/io-file-al#L81) |

    pub fun release(move self) {

 |
| [82](https://g-cqd.github.io/al/fr/api/source/io-file-al#L82) |

        let _c: i32 = close(self.fd)

 |
| [83](https://g-cqd.github.io/al/fr/api/source/io-file-al#L83) |

    }

 |
| [84](https://g-cqd.github.io/al/fr/api/source/io-file-al#L84) |

}

 |
| [85](https://g-cqd.github.io/al/fr/api/source/io-file-al#L85) | |
| [86](https://g-cqd.github.io/al/fr/api/source/io-file-al#L86) |

/// Live Darwin / POSIX `FileSystem` backed directly by `open`/`write`/`read`/`close`/`unlink`.

 |
| [87](https://g-cqd.github.io/al/fr/api/source/io-file-al#L87) |

pub struct PosixFileSystem: FileSystem {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/io-file-al#L88) |

    pub fun is_in_memory() -> bool { false }

 |
| [89](https://g-cqd.github.io/al/fr/api/source/io-file-al#L89) |

    pub fun default_mode() -> u32

 |
| [90](https://g-cqd.github.io/al/fr/api/source/io-file-al#L90) |

    spec {

 |
| [91](https://g-cqd.github.io/al/fr/api/source/io-file-al#L91) |

        ensures result == 420

 |
| [92](https://g-cqd.github.io/al/fr/api/source/io-file-al#L92) |

    } {

 |
| [93](https://g-cqd.github.io/al/fr/api/source/io-file-al#L93) |

        File.default_mode()

 |
| [94](https://g-cqd.github.io/al/fr/api/source/io-file-al#L94) |

    }

 |
| [95](https://g-cqd.github.io/al/fr/api/source/io-file-al#L95) |

}

 |
| [96](https://g-cqd.github.io/al/fr/api/source/io-file-al#L96) | |
| [97](https://g-cqd.github.io/al/fr/api/source/io-file-al#L97) |

/// Zero-disk deterministic `FileSystem` test double with call counters and typed `IoError` fault injection.

 |
| [98](https://g-cqd.github.io/al/fr/api/source/io-file-al#L98) |

pub struct InMemoryFileSystem: FileSystem {

 |
| [99](https://g-cqd.github.io/al/fr/api/source/io-file-al#L99) |

    var open_count: u32

 |
| [100](https://g-cqd.github.io/al/fr/api/source/io-file-al#L100) |

    var bytes_written: usize

 |
| [101](https://g-cqd.github.io/al/fr/api/source/io-file-al#L101) |

    var injected_errno: i32

 |
| [102](https://g-cqd.github.io/al/fr/api/source/io-file-al#L102) | |
| [103](https://g-cqd.github.io/al/fr/api/source/io-file-al#L103) |

    pub fun is_in_memory() -> bool { true }

 |
| [104](https://g-cqd.github.io/al/fr/api/source/io-file-al#L104) | |
| [105](https://g-cqd.github.io/al/fr/api/source/io-file-al#L105) |

    pub fun default_mode() -> u32

 |
| [106](https://g-cqd.github.io/al/fr/api/source/io-file-al#L106) |

    spec {

 |
| [107](https://g-cqd.github.io/al/fr/api/source/io-file-al#L107) |

        ensures result == 420

 |
| [108](https://g-cqd.github.io/al/fr/api/source/io-file-al#L108) |

    } {

 |
| [109](https://g-cqd.github.io/al/fr/api/source/io-file-al#L109) |

        File.default_mode()

 |
| [110](https://g-cqd.github.io/al/fr/api/source/io-file-al#L110) |

    }

 |
| [111](https://g-cqd.github.io/al/fr/api/source/io-file-al#L111) | |
| [112](https://g-cqd.github.io/al/fr/api/source/io-file-al#L112) |

    pub fun create() -> InMemoryFileSystem {

 |
| [113](https://g-cqd.github.io/al/fr/api/source/io-file-al#L113) |

        InMemoryFileSystem(open_count: 0, bytes_written: 0, injected_errno: 0)

 |
| [114](https://g-cqd.github.io/al/fr/api/source/io-file-al#L114) |

    }

 |
| [115](https://g-cqd.github.io/al/fr/api/source/io-file-al#L115) | |
| [116](https://g-cqd.github.io/al/fr/api/source/io-file-al#L116) |

    pub fun inject_failure(mut self, errno_code: i32) {

 |
| [117](https://g-cqd.github.io/al/fr/api/source/io-file-al#L117) |

        self.injected_errno = errno_code

 |
| [118](https://g-cqd.github.io/al/fr/api/source/io-file-al#L118) |

    }

 |
| [119](https://g-cqd.github.io/al/fr/api/source/io-file-al#L119) | |
| [120](https://g-cqd.github.io/al/fr/api/source/io-file-al#L120) |

    pub fun record_write(mut self, byte_len: usize) throws(IoError) {

 |
| [121](https://g-cqd.github.io/al/fr/api/source/io-file-al#L121) |

        if self.injected_errno != 0 {

 |
| [122](https://g-cqd.github.io/al/fr/api/source/io-file-al#L122) |

            let err: i32 = self.injected_errno

 |
| [123](https://g-cqd.github.io/al/fr/api/source/io-file-al#L123) |

            self.injected_errno = 0

 |
| [124](https://g-cqd.github.io/al/fr/api/source/io-file-al#L124) |

            throw IoError.permission_denied(err)

 |
| [125](https://g-cqd.github.io/al/fr/api/source/io-file-al#L125) |

        }

 |
| [126](https://g-cqd.github.io/al/fr/api/source/io-file-al#L126) |

        self.open_count += 1

 |
| [127](https://g-cqd.github.io/al/fr/api/source/io-file-al#L127) |

        self.bytes_written += byte_len

 |
| [128](https://g-cqd.github.io/al/fr/api/source/io-file-al#L128) |

    }

 |
| [129](https://g-cqd.github.io/al/fr/api/source/io-file-al#L129) |

}

 |
| [130](https://g-cqd.github.io/al/fr/api/source/io-file-al#L130) | |
| [131](https://g-cqd.github.io/al/fr/api/source/io-file-al#L131) |

suite "FileSystem Protocol (Linear File + Typed throws(IoError) & InMemoryFileSystem)" {

 |
| [132](https://g-cqd.github.io/al/fr/api/source/io-file-al#L132) |

    throws test "InMemoryFileSystem records writes and throws deterministic typed IoError without touching disk" {

 |
| [133](https://g-cqd.github.io/al/fr/api/source/io-file-al#L133) |

        var fs: InMemoryFileSystem = InMemoryFileSystem.create()

 |
| [134](https://g-cqd.github.io/al/fr/api/source/io-file-al#L134) |

        try fs.record_write(64)

 |
| [135](https://g-cqd.github.io/al/fr/api/source/io-file-al#L135) |

        fs.inject_failure(errno_code: 13) // EACCES

 |
| [136](https://g-cqd.github.io/al/fr/api/source/io-file-al#L136) |

        let caught_errno: i32 = do {

 |
| [137](https://g-cqd.github.io/al/fr/api/source/io-file-al#L137) |

            try fs.record_write(32)

 |
| [138](https://g-cqd.github.io/al/fr/api/source/io-file-al#L138) |

            0

 |
| [139](https://g-cqd.github.io/al/fr/api/source/io-file-al#L139) |

        } catch err {

 |
| [140](https://g-cqd.github.io/al/fr/api/source/io-file-al#L140) |

            switch err {

 |
| [141](https://g-cqd.github.io/al/fr/api/source/io-file-al#L141) |

                case .permission_denied(code) { code }

 |
| [142](https://g-cqd.github.io/al/fr/api/source/io-file-al#L142) |

                default { -1 }

 |
| [143](https://g-cqd.github.io/al/fr/api/source/io-file-al#L143) |

            }

 |
| [144](https://g-cqd.github.io/al/fr/api/source/io-file-al#L144) |

        }

 |
| [145](https://g-cqd.github.io/al/fr/api/source/io-file-al#L145) |

        try fs.record_write(16)

 |
| [146](https://g-cqd.github.io/al/fr/api/source/io-file-al#L146) |

        fs.open_count == 2 && fs.bytes_written == 80 && caught_errno == 13

 |
| [147](https://g-cqd.github.io/al/fr/api/source/io-file-al#L147) |

    }

 |
| [148](https://g-cqd.github.io/al/fr/api/source/io-file-al#L148) | |
| [149](https://g-cqd.github.io/al/fr/api/source/io-file-al#L149) |

    serialized throws test "Linear File writes & reads a real file via throws(IoError) + defer { f.release() }" {

 |
| [150](https://g-cqd.github.io/al/fr/api/source/io-file-al#L150) |

        let path: Str = "/tmp/al-pure-posix-io-test.txt"

 |
| [151](https://g-cqd.github.io/al/fr/api/source/io-file-al#L151) |

        defer { let _u: i32 = unlink(path) }

 |
| [152](https://g-cqd.github.io/al/fr/api/source/io-file-al#L152) | |
| [153](https://g-cqd.github.io/al/fr/api/source/io-file-al#L153) |

        let wf: File = try File.create_write(path: path)

 |
| [154](https://g-cqd.github.io/al/fr/api/source/io-file-al#L154) |

        defer { wf.release() }

 |
| [155](https://g-cqd.github.io/al/fr/api/source/io-file-al#L155) |

        let wrote: i64 = try wf.write_str("al-pure-posix", len: 13)

 |
| [156](https://g-cqd.github.io/al/fr/api/source/io-file-al#L156) | |
| [157](https://g-cqd.github.io/al/fr/api/source/io-file-al#L157) |

        let rf: File = try File.open_read(path: path)

 |
| [158](https://g-cqd.github.io/al/fr/api/source/io-file-al#L158) |

        defer { rf.release() }

 |
| [159](https://g-cqd.github.io/al/fr/api/source/io-file-al#L159) |

        var buf: Span<u8> = StackBuf.alloc(32)

 |
| [160](https://g-cqd.github.io/al/fr/api/source/io-file-al#L160) |

        let nread: i64 = try rf.read_into(mut buf, len: 13)

 |
| [161](https://g-cqd.github.io/al/fr/api/source/io-file-al#L161) | |
| [162](https://g-cqd.github.io/al/fr/api/source/io-file-al#L162) |

        let missing_caught: bool = do {

 |
| [163](https://g-cqd.github.io/al/fr/api/source/io-file-al#L163) |

            let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")

 |
| [164](https://g-cqd.github.io/al/fr/api/source/io-file-al#L164) |

            defer { bad.release() }

 |
| [165](https://g-cqd.github.io/al/fr/api/source/io-file-al#L165) |

            false

 |
| [166](https://g-cqd.github.io/al/fr/api/source/io-file-al#L166) |

        } catch err {

 |
| [167](https://g-cqd.github.io/al/fr/api/source/io-file-al#L167) |

            switch err {

 |
| [168](https://g-cqd.github.io/al/fr/api/source/io-file-al#L168) |

                case .open_failed { true }

 |
| [169](https://g-cqd.github.io/al/fr/api/source/io-file-al#L169) |

                default { false }

 |
| [170](https://g-cqd.github.io/al/fr/api/source/io-file-al#L170) |

            }

 |
| [171](https://g-cqd.github.io/al/fr/api/source/io-file-al#L171) |

        }

 |
| [172](https://g-cqd.github.io/al/fr/api/source/io-file-al#L172) | |
| [173](https://g-cqd.github.io/al/fr/api/source/io-file-al#L173) |

        wrote == 13 && nread == 13 && buf[0] == 97 && buf[1] == 108 && buf[12] == 120 && missing_caught

 |
| [174](https://g-cqd.github.io/al/fr/api/source/io-file-al#L174) |

    }

 |
| [175](https://g-cqd.github.io/al/fr/api/source/io-file-al#L175) |

}

 |
| [176](https://g-cqd.github.io/al/fr/api/source/io-file-al#L176) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
