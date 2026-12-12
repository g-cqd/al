# al.std.io.file · API · al

> Linear POSIX file handles (`File`) with typed `throws(IoError)`, production `PosixFileSystem`, and zero-disk `InMemoryFileSystem`. (21 symbols in io/file.al).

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

1. [IoError](https://g-cqd.github.io/al/fr/api/al-std-io-file#ioerror)
2. [FileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#filesystem)
3. [File](https://g-cqd.github.io/al/fr/api/al-std-io-file#file)
4. [File.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-raw-fd)
5. [File.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-default-mode)
6. [File.write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write-create-flags)
7. [File.read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read-only-flags)
8. [File.create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-create-write)
9. [File.open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-open-read)
10. [File.write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write-str)
11. [File.read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read-into)
12. [File.release](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-release)
13. [PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem)
14. [PosixFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-is-in-memory)
15. [PosixFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-default-mode)
16. [InMemoryFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem)
17. [InMemoryFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-is-in-memory)
18. [InMemoryFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-default-mode)
19. [InMemoryFileSystem.create](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-create)
20. [InMemoryFileSystem.inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-inject-failure)
21. [InMemoryFileSystem.record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-record-write)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.io.file

I/O · safe · 21 SYMBOLS · ☑ 16 VERIFIED

## al.std.io.file

Linear POSIX file handles (\`File\`) with typed \`throws(IoError)\`, production \`PosixFileSystem\`, and zero-disk \`InMemoryFileSystem\`.

Source: [`io/file.al`](https://g-cqd.github.io/al/fr/api/source/io-file-al)· [View io/file.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

Symbols in al.std.io.file

[IoError (enum)](https://g-cqd.github.io/al/fr/api/al-std-io-file#ioerror) [FileSystem (protocol)](https://g-cqd.github.io/al/fr/api/al-std-io-file#filesystem) [File (linear struct)](https://g-cqd.github.io/al/fr/api/al-std-io-file#file) [PosixFileSystem (struct)](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem) [InMemoryFileSystem (struct)](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem)

## [IoError](https://g-cqd.github.io/al/fr/api/al-std-io-file#ioerror)

enum

```al
pub enum IoError
```

Definition: [io/file.al:12](https://g-cqd.github.io/al/fr/api/source/io-file-al#L12)· [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L12)

Typed error enum for POSIX & in-memory file system operations.

Cases

`case open_failed`

`case write_failed`

`case read_failed`

`case permission_denied(i32)`

Referenced by (10)

- [io/file.al:57](https://g-cqd.github.io/al/fr/api/source/io-file-al#L57) — `pub fun create_write(path: Str) throws(IoError) -> File {`
- [io/file.al:59](https://g-cqd.github.io/al/fr/api/source/io-file-al#L59) — `if fd \< 0 { throw IoError.open_failed }`
- [io/file.al:64](https://g-cqd.github.io/al/fr/api/source/io-file-al#L64) — `pub fun open_read(path: Str) throws(IoError) -> File {`
- [io/file.al:66](https://g-cqd.github.io/al/fr/api/source/io-file-al#L66) — `if fd \< 0 { throw IoError.open_failed }`
- [io/file.al:71](https://g-cqd.github.io/al/fr/api/source/io-file-al#L71) — `pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64 {`
- [io/file.al:73](https://g-cqd.github.io/al/fr/api/source/io-file-al#L73) — `if n != (len as i64) { throw IoError.write_failed }`
- [io/file.al:78](https://g-cqd.github.io/al/fr/api/source/io-file-al#L78) — `pub fun read_into(self, mut buf: Span\<u8>, len: usize) throws(IoError) -> i64 {`
- [io/file.al:80](https://g-cqd.github.io/al/fr/api/source/io-file-al#L80) — `if n \< 0 { throw IoError.read_failed }`
- [io/file.al:139](https://g-cqd.github.io/al/fr/api/source/io-file-al#L139) — `pub fun record_write(mut self, byte_len: usize) throws(IoError) {`
- [io/file.al:143](https://g-cqd.github.io/al/fr/api/source/io-file-al#L143) — `throw IoError.permission_denied(err)`

## [FileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#filesystem)

protocol

```al
pub protocol FileSystem
```

Definition: [io/file.al:21](https://g-cqd.github.io/al/fr/api/source/io-file-al#L21)· [GitHub L21](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L21)

Protocol seam abstracting file I/O so code defaults to [`PosixFileSystem`](#posixfilesystem) in production and injects [`InMemoryFileSystem`](#inmemoryfilesystem) (zero-disk + fault injection!) in tests.

Protocol Requirements

`pub fun is_in_memory() -> bool`

`pub fun default_mode() -> u32`

Referenced by (2)

- [io/file.al:91](https://g-cqd.github.io/al/fr/api/source/io-file-al#L91) — `pub struct PosixFileSystem: FileSystem {`
- [io/file.al:105](https://g-cqd.github.io/al/fr/api/source/io-file-al#L105) — `pub struct InMemoryFileSystem: FileSystem {`

## [File](https://g-cqd.github.io/al/fr/api/al-std-io-file#file)

linear struct

```al
pub linear struct File
```

Definition: [io/file.al:30](https://g-cqd.github.io/al/fr/api/source/io-file-al#L30)· [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L30)

Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).

Fields

`let fd: i32`

Referenced by (11)

- [io/file.al:57](https://g-cqd.github.io/al/fr/api/source/io-file-al#L57) — `pub fun create_write(path: Str) throws(IoError) -> File {`
- [io/file.al:58](https://g-cqd.github.io/al/fr/api/source/io-file-al#L58) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`
- [io/file.al:60](https://g-cqd.github.io/al/fr/api/source/io-file-al#L60) — `File(fd: fd)`
- [io/file.al:64](https://g-cqd.github.io/al/fr/api/source/io-file-al#L64) — `pub fun open_read(path: Str) throws(IoError) -> File {`
- [io/file.al:65](https://g-cqd.github.io/al/fr/api/source/io-file-al#L65) — `let fd: i32 = open(path, File.read_only_flags(), 0)`
- [io/file.al:67](https://g-cqd.github.io/al/fr/api/source/io-file-al#L67) — `File(fd: fd)`
- [io/file.al:100](https://g-cqd.github.io/al/fr/api/source/io-file-al#L100) — `File.default_mode()`
- [io/file.al:118](https://g-cqd.github.io/al/fr/api/source/io-file-al#L118) — `File.default_mode()`
- [io/file.al:172](https://g-cqd.github.io/al/fr/api/source/io-file-al#L172) — `let wf: File = try File.create_write(path: path)`
- [io/file.al:176](https://g-cqd.github.io/al/fr/api/source/io-file-al#L176) — `let rf: File = try File.open_read(path: path)`
- [io/file.al:182](https://g-cqd.github.io/al/fr/api/source/io-file-al#L182) — `let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")`

### [File.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-raw-fd)

method ☑ FormalSAT VERIFIED

```al
pub fun raw_fd(self) -> i32
```

Definition: [io/file.al:36](https://g-cqd.github.io/al/fr/api/source/io-file-al#L36)· [GitHub L36](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L36)

Returns the underlying open POSIX file descriptor integer.

**Returns:** Host OS file descriptor (`>= 0`).

### [File.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-default-mode)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun default_mode() -> u32
```

Definition: [io/file.al:39](https://g-cqd.github.io/al/fr/api/source/io-file-al#L39)· [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L39)

Default safe POSIX file creation mode (`0644` = `rw-r--r--`).

Referenced by (3)

- [io/file.al:58](https://g-cqd.github.io/al/fr/api/source/io-file-al#L58) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`
- [io/file.al:100](https://g-cqd.github.io/al/fr/api/source/io-file-al#L100) — `File.default_mode()`
- [io/file.al:118](https://g-cqd.github.io/al/fr/api/source/io-file-al#L118) — `File.default_mode()`

### [File.write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write-create-flags)

method ☑ FormalSAT VERIFIED

```al
pub fun write_create_flags() -> i32
```

Definition: [io/file.al:47](https://g-cqd.github.io/al/fr/api/source/io-file-al#L47)· [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L47)

Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).

Referenced by (1)

- [io/file.al:58](https://g-cqd.github.io/al/fr/api/source/io-file-al#L58) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`

### [File.read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read-only-flags)

method ☑ FormalSAT VERIFIED

```al
pub fun read_only_flags() -> i32
```

Definition: [io/file.al:52](https://g-cqd.github.io/al/fr/api/source/io-file-al#L52)· [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L52)

Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).

Referenced by (1)

- [io/file.al:65](https://g-cqd.github.io/al/fr/api/source/io-file-al#L65) — `let fd: i32 = open(path, File.read_only_flags(), 0)`

### [File.create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-create-write)

method ☑ FormalSAT VERIFIED

```al
pub fun create_write(path: Str) throws(IoError) -> File
```

Definition: [io/file.al:57](https://g-cqd.github.io/al/fr/api/source/io-file-al#L57)· [GitHub L57](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L57)

Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

Referenced by (1)

- [io/file.al:172](https://g-cqd.github.io/al/fr/api/source/io-file-al#L172) — `let wf: File = try File.create_write(path: path)`

### [File.open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-open-read)

method ☑ FormalSAT VERIFIED

```al
pub fun open_read(path: Str) throws(IoError) -> File
```

Definition: [io/file.al:64](https://g-cqd.github.io/al/fr/api/source/io-file-al#L64)· [GitHub L64](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L64)

Opens an existing file read-only, throwing `IoError.open_failed` on error.

Referenced by (2)

- [io/file.al:176](https://g-cqd.github.io/al/fr/api/source/io-file-al#L176) — `let rf: File = try File.open_read(path: path)`
- [io/file.al:182](https://g-cqd.github.io/al/fr/api/source/io-file-al#L182) — `let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")`

### [File.write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write-str)

method ☑ FormalSAT VERIFIED

```al
pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64
```

Definition: [io/file.al:71](https://g-cqd.github.io/al/fr/api/source/io-file-al#L71)· [GitHub L71](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L71)

Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.

### [File.read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read-into)

method ☑ FormalSAT VERIFIED

```al
pub fun read_into(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64
```

Definition: [io/file.al:78](https://g-cqd.github.io/al/fr/api/source/io-file-al#L78)· [GitHub L78](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L78)

Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.

### [File.release](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-release)

method ☑ FormalSAT VERIFIED

```al
pub fun release(move self)
```

Definition: [io/file.al:85](https://g-cqd.github.io/al/fr/api/source/io-file-al#L85)· [GitHub L85](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L85)

Consumes this linear [`File`](#file) handle and closes the POSIX file descriptor.

## [PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem)

struct

```al
pub struct PosixFileSystem: FileSystem
```

Definition: [io/file.al:91](https://g-cqd.github.io/al/fr/api/source/io-file-al#L91)· [GitHub L91](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L91)

Live Darwin / POSIX [`FileSystem`](#filesystem) backed directly by `open`/`write`/`read`/`close`/`unlink`.

### [PosixFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-is-in-memory)

method ☑ FormalSAT VERIFIED

```al
pub fun is_in_memory() -> bool
```

Definition: [io/file.al:93](https://g-cqd.github.io/al/fr/api/source/io-file-al#L93)· [GitHub L93](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L93)

Returns `false` because [`PosixFileSystem`](#posixfilesystem) writes directly to the host OS filesystem.

### [PosixFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-default-mode)

method 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun default_mode() -> u32
```

Definition: [io/file.al:96](https://g-cqd.github.io/al/fr/api/source/io-file-al#L96)· [GitHub L96](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L96)

Default safe POSIX file mode (`0644` = `420`).

## [InMemoryFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem)

struct

```al
pub struct InMemoryFileSystem: FileSystem
```

Definition: [io/file.al:105](https://g-cqd.github.io/al/fr/api/source/io-file-al#L105)· [GitHub L105](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L105)

Zero-disk deterministic [`FileSystem`](#filesystem) test double with call counters and typed [`IoError`](#ioerror) fault injection.

Fields

`var open_count: u32`

`var bytes_written: usize`

`var injected_errno: i32`

Referenced by (3)

- [io/file.al:124](https://g-cqd.github.io/al/fr/api/source/io-file-al#L124) — `pub fun create() -> InMemoryFileSystem {`
- [io/file.al:125](https://g-cqd.github.io/al/fr/api/source/io-file-al#L125) — `InMemoryFileSystem(open_count: 0, bytes_written: 0, injected_errno: 0)`
- [io/file.al:152](https://g-cqd.github.io/al/fr/api/source/io-file-al#L152) — `var fs: InMemoryFileSystem = InMemoryFileSystem.create()`

### [InMemoryFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-is-in-memory)

method ☑ FormalSAT VERIFIED

```al
pub fun is_in_memory() -> bool
```

Definition: [io/file.al:111](https://g-cqd.github.io/al/fr/api/source/io-file-al#L111)· [GitHub L111](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L111)

Returns `true` because [`InMemoryFileSystem`](#inmemoryfilesystem) never touches host disk storage.

### [InMemoryFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-default-mode)

method 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun default_mode() -> u32
```

Definition: [io/file.al:114](https://g-cqd.github.io/al/fr/api/source/io-file-al#L114)· [GitHub L114](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L114)

Default safe POSIX file mode (`0644` = `420`).

### [InMemoryFileSystem.create](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create() -> InMemoryFileSystem
```

Definition: [io/file.al:124](https://g-cqd.github.io/al/fr/api/source/io-file-al#L124)· [GitHub L124](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L124)

Creates a clean zero-disk [`InMemoryFileSystem`](#inmemoryfilesystem) test double.

**Returns:** Empty test double with zero writes and no injected fault.

Referenced by (1)

- [io/file.al:152](https://g-cqd.github.io/al/fr/api/source/io-file-al#L152) — `var fs: InMemoryFileSystem = InMemoryFileSystem.create()`

### [InMemoryFileSystem.inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-inject-failure)

method ☑ FormalSAT VERIFIED

```al
pub fun inject_failure(mut self, errno_code: i32)
```

Definition: [io/file.al:131](https://g-cqd.github.io/al/fr/api/source/io-file-al#L131)· [GitHub L131](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L131)

Arms a one-shot POSIX `errno` fault thrown by the next [`InMemoryFileSystem.record_write`](#inmemoryfilesystem-record-write).

| Parameter | Description |
| --- | --- |
| `errno_code` |

POSIX `errno` integer to surface via `IoError.permission_denied`.

 |

### [InMemoryFileSystem.record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-record-write)

method ☑ FormalSAT VERIFIED

```al
pub fun record_write(mut self, byte_len: usize) throws(IoError)
```

Definition: [io/file.al:139](https://g-cqd.github.io/al/fr/api/source/io-file-al#L139)· [GitHub L139](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L139)

Records a simulated write of `byte_len` bytes, or throws `IoError.permission_denied` if armed.

**Throws:**

- [`IoError`](#ioerror) — `permission_denied(errno_code)` when a fault was injected.

| Parameter | Description |
| --- | --- |
| `byte_len` |

Simulated number of bytes written.

 |

[Previous Module al.std.gpu.metal](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal) [Next Module al.std.io.posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [IoError](https://g-cqd.github.io/al/fr/api/al-std-io-file#ioerror)
2. [FileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#filesystem)
3. [File](https://g-cqd.github.io/al/fr/api/al-std-io-file#file)
4. [File.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-raw-fd)
5. [File.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-default-mode)
6. [File.write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write-create-flags)
7. [File.read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read-only-flags)
8. [File.create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-create-write)
9. [File.open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-open-read)
10. [File.write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write-str)
11. [File.read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read-into)
12. [File.release](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-release)
13. [PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem)
14. [PosixFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-is-in-memory)
15. [PosixFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-default-mode)
16. [InMemoryFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem)
17. [InMemoryFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-is-in-memory)
18. [InMemoryFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-default-mode)
19. [InMemoryFileSystem.create](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-create)
20. [InMemoryFileSystem.inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-inject-failure)
21. [InMemoryFileSystem.record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-record-write)
