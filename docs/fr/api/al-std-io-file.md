# al.std.io.file · API · al

> API documentation for al.std.io.file (26 symbols) in io/file.al.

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

1. [open](https://g-cqd.github.io/al/fr/api/al-std-io-file#open)
2. [write](https://g-cqd.github.io/al/fr/api/al-std-io-file#write)
3. [read](https://g-cqd.github.io/al/fr/api/al-std-io-file#read)
4. [close](https://g-cqd.github.io/al/fr/api/al-std-io-file#close)
5. [unlink](https://g-cqd.github.io/al/fr/api/al-std-io-file#unlink)
6. [IoError](https://g-cqd.github.io/al/fr/api/al-std-io-file#ioerror)
7. [FileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#filesystem)
8. [File](https://g-cqd.github.io/al/fr/api/al-std-io-file#file)
9. [File.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-raw_fd)
10. [File.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-default_mode)
11. [File.write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write_create_flags)
12. [File.read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read_only_flags)
13. [File.create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-create_write)
14. [File.open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-open_read)
15. [File.write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write_str)
16. [File.read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read_into)
17. [File.release](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-release)
18. [PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem)
19. [PosixFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-is_in_memory)
20. [PosixFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-default_mode)
21. [InMemoryFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem)
22. [InMemoryFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-is_in_memory)
23. [InMemoryFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-default_mode)
24. [InMemoryFileSystem.create](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-create)
25. [InMemoryFileSystem.inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-inject_failure)
26. [InMemoryFileSystem.record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-record_write)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.io.file

IO · safe · 26 SYMBOLS

## al.std.io.file

Source: [`io/file.al`](https://g-cqd.github.io/al/fr/api/source/io-file-al) · [View io/file.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al)

## open {#open}

`function` · **☑ FormalSAT VERIFIED**

```al
fun open(path: named(name: "Str", args: []), flags: named(name: "i32", args: []), mode: named(name: "u32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`io/file.al:4`](/fr/api/source/io-file-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L4)

Direct POSIX / Darwin `libSystem.B.dylib` file I/O syscalls (zero Swift runtime!).

**Referenced by (6):**

- [`concurrency/session.al:8`](/fr/api/source/concurrency-session-al#L8) — `state idle -> open | closed`
- [`concurrency/session.al:9`](/fr/api/source/concurrency-session-al#L9) — `state open -> authed | closed`
- [`io/file.al:54`](/fr/api/source/io-file-al#L54) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`
- [`io/file.al:61`](/fr/api/source/io-file-al#L61) — `let fd: i32 = open(path, File.read_only_flags(), 0)`
- [`testing/probe.al:63`](/fr/api/source/testing-probe-al#L63) — `pub fun open(_ currently_open: bool) -> bool`
- [`testing/probe.al:122`](/fr/api/source/testing-probe-al#L122) — `AsyncGate.open(false)`

---

## write {#write}

`function` · **☑ FormalSAT VERIFIED**

```al
fun write(fd: named(name: "i32", args: []), buf: named(name: "Str", args: []), len: named(name: "usize", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`io/file.al:5`](/fr/api/source/io-file-al#L5) · [GitHub `L5`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L5)

**Referenced by (1):**

- [`io/file.al:68`](/fr/api/source/io-file-al#L68) — `let n: i64 = write(self.fd, data, len)`

---

## read {#read}

`function` · **☑ FormalSAT VERIFIED**

```al
fun read(fd: named(name: "i32", args: []), mut buf: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), len: named(name: "usize", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`io/file.al:6`](/fr/api/source/io-file-al#L6) · [GitHub `L6`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L6)

**Referenced by (1):**

- [`io/file.al:75`](/fr/api/source/io-file-al#L75) — `let n: i64 = read(self.fd, mut buf, len)`

---

## close {#close}

`function` · **☑ FormalSAT VERIFIED**

```al
fun close(fd: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`io/file.al:7`](/fr/api/source/io-file-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L7)

**Referenced by (4):**

- [`io/file.al:82`](/fr/api/source/io-file-al#L82) — `let _c: i32 = close(self.fd)`
- [`net/tcp.al:22`](/fr/api/source/net-tcp-al#L22) — `native fun close(_ fd: i32) -> i32`
- [`net/tcp.al:84`](/fr/api/source/net-tcp-al#L84) — `close(fd)`
- [`net/tcp.al:129`](/fr/api/source/net-tcp-al#L129) — `let _ = close(kq)`

---

## unlink {#unlink}

`function` · **☑ FormalSAT VERIFIED**

```al
fun unlink(path: named(name: "Str", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`io/file.al:8`](/fr/api/source/io-file-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L8)

**Referenced by (1):**

- [`io/file.al:151`](/fr/api/source/io-file-al#L151) — `defer { let _u: i32 = unlink(path) }`

---

## IoError {#ioerror}

`enum`

```al
enum IoError { open_failed, write_failed, read_failed, permission_denied }
```

**Definition:** [`io/file.al:11`](/fr/api/source/io-file-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L11)

Typed error enum for POSIX & in-memory file system operations.

**Referenced by (10):**

- [`io/file.al:53`](/fr/api/source/io-file-al#L53) — `pub fun create_write(path: Str) throws(IoError) -> File {`
- [`io/file.al:55`](/fr/api/source/io-file-al#L55) — `if fd < 0 { throw IoError.open_failed }`
- [`io/file.al:60`](/fr/api/source/io-file-al#L60) — `pub fun open_read(path: Str) throws(IoError) -> File {`
- [`io/file.al:62`](/fr/api/source/io-file-al#L62) — `if fd < 0 { throw IoError.open_failed }`
- [`io/file.al:67`](/fr/api/source/io-file-al#L67) — `pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64 {`
- [`io/file.al:69`](/fr/api/source/io-file-al#L69) — `if n != (len as i64) { throw IoError.write_failed }`
- [`io/file.al:74`](/fr/api/source/io-file-al#L74) — `pub fun read_into(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64 {`
- [`io/file.al:76`](/fr/api/source/io-file-al#L76) — `if n < 0 { throw IoError.read_failed }`
- [`io/file.al:120`](/fr/api/source/io-file-al#L120) — `pub fun record_write(mut self, byte_len: usize) throws(IoError) {`
- [`io/file.al:124`](/fr/api/source/io-file-al#L124) — `throw IoError.permission_denied(err)`

---

## FileSystem {#filesystem}

`protocol`

```al
protocol FileSystem
```

**Definition:** [`io/file.al:20`](/fr/api/source/io-file-al#L20) · [GitHub `L20`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L20)

Protocol seam abstracting file I/O so code defaults to [`PosixFileSystem`](#posixfilesystem) in production and injects [`InMemoryFileSystem`](#inmemoryfilesystem) (zero-disk + fault injection!) in tests.

**Referenced by (2):**

- [`io/file.al:87`](/fr/api/source/io-file-al#L87) — `pub struct PosixFileSystem: FileSystem {`
- [`io/file.al:98`](/fr/api/source/io-file-al#L98) — `pub struct InMemoryFileSystem: FileSystem {`

---

## File {#file}

`linear struct`

```al
public linear struct File
```

**Definition:** [`io/file.al:29`](/fr/api/source/io-file-al#L29) · [GitHub `L29`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L29)

Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.close() }`).

**Referenced by (11):**

- [`io/file.al:53`](/fr/api/source/io-file-al#L53) — `pub fun create_write(path: Str) throws(IoError) -> File {`
- [`io/file.al:54`](/fr/api/source/io-file-al#L54) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`
- [`io/file.al:56`](/fr/api/source/io-file-al#L56) — `File(fd: fd)`
- [`io/file.al:60`](/fr/api/source/io-file-al#L60) — `pub fun open_read(path: Str) throws(IoError) -> File {`
- [`io/file.al:61`](/fr/api/source/io-file-al#L61) — `let fd: i32 = open(path, File.read_only_flags(), 0)`
- [`io/file.al:63`](/fr/api/source/io-file-al#L63) — `File(fd: fd)`
- [`io/file.al:93`](/fr/api/source/io-file-al#L93) — `File.default_mode()`
- [`io/file.al:109`](/fr/api/source/io-file-al#L109) — `File.default_mode()`
- [`io/file.al:153`](/fr/api/source/io-file-al#L153) — `let wf: File = try File.create_write(path: path)`
- [`io/file.al:157`](/fr/api/source/io-file-al#L157) — `let rf: File = try File.open_read(path: path)`
- [`io/file.al:163`](/fr/api/source/io-file-al#L163) — `let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")`

---

### File.raw_fd {#file-raw_fd}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.raw_fd(self) -> named(name: "i32", args: [])
```

**Definition:** [`io/file.al:32`](/fr/api/source/io-file-al#L32) · [GitHub `L32`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L32)

---

### File.default_mode {#file-default_mode}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun File.default_mode() -> named(name: "u32", args: [])
```

**Definition:** [`io/file.al:22`](/fr/api/source/io-file-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L22)

**Referenced by (3):**

- [`io/file.al:54`](/fr/api/source/io-file-al#L54) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`
- [`io/file.al:93`](/fr/api/source/io-file-al#L93) — `File.default_mode()`
- [`io/file.al:109`](/fr/api/source/io-file-al#L109) — `File.default_mode()`

---

### File.write_create_flags {#file-write_create_flags}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.write_create_flags() -> named(name: "i32", args: [])
```

**Definition:** [`io/file.al:43`](/fr/api/source/io-file-al#L43) · [GitHub `L43`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L43)

Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).

**Referenced by (1):**

- [`io/file.al:54`](/fr/api/source/io-file-al#L54) — `let fd: i32 = open(path, File.write_create_flags(), File.default_mode())`

---

### File.read_only_flags {#file-read_only_flags}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.read_only_flags() -> named(name: "i32", args: [])
```

**Definition:** [`io/file.al:48`](/fr/api/source/io-file-al#L48) · [GitHub `L48`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L48)

Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).

**Referenced by (1):**

- [`io/file.al:61`](/fr/api/source/io-file-al#L61) — `let fd: i32 = open(path, File.read_only_flags(), 0)`

---

### File.create_write {#file-create_write}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.create_write(path: named(name: "Str", args: [])) throws(named(name: "IoError", args: [])) -> named(name: "File", args: [])
```

**Definition:** [`io/file.al:53`](/fr/api/source/io-file-al#L53) · [GitHub `L53`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L53)

Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

**Referenced by (1):**

- [`io/file.al:153`](/fr/api/source/io-file-al#L153) — `let wf: File = try File.create_write(path: path)`

---

### File.open_read {#file-open_read}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.open_read(path: named(name: "Str", args: [])) throws(named(name: "IoError", args: [])) -> named(name: "File", args: [])
```

**Definition:** [`io/file.al:60`](/fr/api/source/io-file-al#L60) · [GitHub `L60`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L60)

Opens an existing file read-only, throwing `IoError.open_failed` on error.

**Referenced by (2):**

- [`io/file.al:157`](/fr/api/source/io-file-al#L157) — `let rf: File = try File.open_read(path: path)`
- [`io/file.al:163`](/fr/api/source/io-file-al#L163) — `let bad: File = try File.open_read(path: "/nonexistent/al-path-should-fail")`

---

### File.write_str {#file-write_str}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.write_str(self, data: named(name: "Str", args: []), len: named(name: "usize", args: [])) throws(named(name: "IoError", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`io/file.al:67`](/fr/api/source/io-file-al#L67) · [GitHub `L67`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L67)

Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.

---

### File.read_into {#file-read_into}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.read_into(self, mut buf: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), len: named(name: "usize", args: [])) throws(named(name: "IoError", args: [])) -> named(name: "i64", args: [])
```

**Definition:** [`io/file.al:74`](/fr/api/source/io-file-al#L74) · [GitHub `L74`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L74)

Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.

---

### File.release {#file-release}

`method` · **☑ FormalSAT VERIFIED**

```al
fun File.release(move self)
```

**Definition:** [`io/file.al:81`](/fr/api/source/io-file-al#L81) · [GitHub `L81`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L81)

Consumes this linear [`File`](#file) handle and closes the POSIX file descriptor.

---

## PosixFileSystem {#posixfilesystem}

`struct`

```al
public struct PosixFileSystem: named(name: "FileSystem", args: [])
```

**Definition:** [`io/file.al:87`](/fr/api/source/io-file-al#L87) · [GitHub `L87`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L87)

Live Darwin / POSIX [`FileSystem`](#filesystem) backed directly by [`open`](#open)/[`write`](#write)/[`read`](#read)/[`close`](#close)/[`unlink`](#unlink).

---

### PosixFileSystem.is_in_memory {#posixfilesystem-is_in_memory}

`method` · **☑ FormalSAT VERIFIED**

```al
fun PosixFileSystem.is_in_memory() -> named(name: "bool", args: [])
```

**Definition:** [`io/file.al:21`](/fr/api/source/io-file-al#L21) · [GitHub `L21`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L21)

---

### PosixFileSystem.default_mode {#posixfilesystem-default_mode}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun PosixFileSystem.default_mode() -> named(name: "u32", args: [])
```

**Definition:** [`io/file.al:22`](/fr/api/source/io-file-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L22)

---

## InMemoryFileSystem {#inmemoryfilesystem}

`struct`

```al
public struct InMemoryFileSystem: named(name: "FileSystem", args: [])
```

**Definition:** [`io/file.al:98`](/fr/api/source/io-file-al#L98) · [GitHub `L98`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L98)

Zero-disk deterministic [`FileSystem`](#filesystem) test double with call counters and typed [`IoError`](#ioerror) fault injection.

**Referenced by (3):**

- [`io/file.al:112`](/fr/api/source/io-file-al#L112) — `pub fun create() -> InMemoryFileSystem {`
- [`io/file.al:113`](/fr/api/source/io-file-al#L113) — `InMemoryFileSystem(open_count: 0, bytes_written: 0, injected_errno: 0)`
- [`io/file.al:133`](/fr/api/source/io-file-al#L133) — `var fs: InMemoryFileSystem = InMemoryFileSystem.create()`

---

### InMemoryFileSystem.is_in_memory {#inmemoryfilesystem-is_in_memory}

`method` · **☑ FormalSAT VERIFIED**

```al
fun InMemoryFileSystem.is_in_memory() -> named(name: "bool", args: [])
```

**Definition:** [`io/file.al:21`](/fr/api/source/io-file-al#L21) · [GitHub `L21`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L21)

---

### InMemoryFileSystem.default_mode {#inmemoryfilesystem-default_mode}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun InMemoryFileSystem.default_mode() -> named(name: "u32", args: [])
```

**Definition:** [`io/file.al:22`](/fr/api/source/io-file-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L22)

---

### InMemoryFileSystem.create {#inmemoryfilesystem-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun InMemoryFileSystem.create() -> named(name: "InMemoryFileSystem", args: [])
```

**Definition:** [`io/file.al:53`](/fr/api/source/io-file-al#L53) · [GitHub `L53`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L53)

Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

**Referenced by (1):**

- [`io/file.al:133`](/fr/api/source/io-file-al#L133) — `var fs: InMemoryFileSystem = InMemoryFileSystem.create()`

---

### InMemoryFileSystem.inject_failure {#inmemoryfilesystem-inject_failure}

`method` · **☑ FormalSAT VERIFIED**

```al
fun InMemoryFileSystem.inject_failure(mut self, errno_code: named(name: "i32", args: []))
```

**Definition:** [`io/file.al:116`](/fr/api/source/io-file-al#L116) · [GitHub `L116`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L116)

---

### InMemoryFileSystem.record_write {#inmemoryfilesystem-record_write}

`method` · **☑ FormalSAT VERIFIED**

```al
fun InMemoryFileSystem.record_write(mut self, byte_len: named(name: "usize", args: [])) throws(named(name: "IoError", args: []))
```

**Definition:** [`io/file.al:120`](/fr/api/source/io-file-al#L120) · [GitHub `L120`](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L120)

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [open](https://g-cqd.github.io/al/fr/api/al-std-io-file#open)
2. [write](https://g-cqd.github.io/al/fr/api/al-std-io-file#write)
3. [read](https://g-cqd.github.io/al/fr/api/al-std-io-file#read)
4. [close](https://g-cqd.github.io/al/fr/api/al-std-io-file#close)
5. [unlink](https://g-cqd.github.io/al/fr/api/al-std-io-file#unlink)
6. [IoError](https://g-cqd.github.io/al/fr/api/al-std-io-file#ioerror)
7. [FileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#filesystem)
8. [File](https://g-cqd.github.io/al/fr/api/al-std-io-file#file)
9. [File.raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-raw_fd)
10. [File.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-default_mode)
11. [File.write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write_create_flags)
12. [File.read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read_only_flags)
13. [File.create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-create_write)
14. [File.open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-open_read)
15. [File.write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-write_str)
16. [File.read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-read_into)
17. [File.release](https://g-cqd.github.io/al/fr/api/al-std-io-file#file-release)
18. [PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem)
19. [PosixFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-is_in_memory)
20. [PosixFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#posixfilesystem-default_mode)
21. [InMemoryFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem)
22. [InMemoryFileSystem.is_in_memory](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-is_in_memory)
23. [InMemoryFileSystem.default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-default_mode)
24. [InMemoryFileSystem.create](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-create)
25. [InMemoryFileSystem.inject_failure](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-inject_failure)
26. [InMemoryFileSystem.record_write](https://g-cqd.github.io/al/fr/api/al-std-io-file#inmemoryfilesystem-record_write)
