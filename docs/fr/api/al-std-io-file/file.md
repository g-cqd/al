# File · al.std.io.file · al

> Linear POSIX file descriptor handle — must be explicitly closed (defer { file.release() }). — linear struct in al.std.io.file.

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

1. [raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#raw-fd)
2. [default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#default-mode)
3. [write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-create-flags)
4. [read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-only-flags)
5. [create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#create-write)
6. [open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#open-read)
7. [write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-str)
8. [read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-into)
9. [release](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.io.file](https://g-cqd.github.io/al/fr/api/al-std-io-file) / File

LINEAR STRUCT · al.std.io.file

## File

[io/file.al:30](https://g-cqd.github.io/al/fr/api/source/io-file-al#L30) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L30)

```al
pub linear struct File
```

Linear POSIX file descriptor handle — must be explicitly closed (`defer { file.release() }`).

Fields

`let fd: i32`

Methods (9)

[raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#raw-fd)

Returns the underlying open POSIX file descriptor integer.

[default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#default-mode)

Default safe POSIX file creation mode (`0644` = `rw-r--r--`).

[write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-create-flags)

Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).

[read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-only-flags)

Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).

[create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#create-write)

Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

[open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#open-read)

Opens an existing file read-only, throwing `IoError.open_failed` on error.

[write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-str)

Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.

[read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-into)

Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.

[release](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#release)

Consumes this linear `File` handle and closes the POSIX file descriptor.

## [raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#raw-fd)

 FormalSAT VERIFIED

[L36](https://g-cqd.github.io/al/fr/api/source/io-file-al#L36) [GitHub L36](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L36)

```al
pub fun raw_fd(self) -> i32
```

Returns the underlying open POSIX file descriptor integer.

**Returns:** Host OS file descriptor (`>= 0`).

## [default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#default-mode)

1 ensures FormalSAT PROVEN (1)

[L39](https://g-cqd.github.io/al/fr/api/source/io-file-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L39)

```al
pub fun default_mode() -> u32
```

Default safe POSIX file creation mode (`0644` = `rw-r--r--`).

## [write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-create-flags)

 FormalSAT VERIFIED

[L47](https://g-cqd.github.io/al/fr/api/source/io-file-al#L47) [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L47)

```al
pub fun write_create_flags() -> i32
```

Combined Darwin `open(2)` flags for atomic overwrite (`O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC`).

## [read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-only-flags)

 FormalSAT VERIFIED

[L52](https://g-cqd.github.io/al/fr/api/source/io-file-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L52)

```al
pub fun read_only_flags() -> i32
```

Combined Darwin `open(2)` flags for safe read-only (`O_RDONLY | O_CLOEXEC`).

## [create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#create-write)

 FormalSAT VERIFIED

[L57](https://g-cqd.github.io/al/fr/api/source/io-file-al#L57) [GitHub L57](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L57)

```al
pub fun create_write(path: Str) throws(IoError) -> File
```

Opens a file for atomic write/create, throwing `IoError.open_failed` on error.

## [open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#open-read)

 FormalSAT VERIFIED

[L64](https://g-cqd.github.io/al/fr/api/source/io-file-al#L64) [GitHub L64](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L64)

```al
pub fun open_read(path: Str) throws(IoError) -> File
```

Opens an existing file read-only, throwing `IoError.open_failed` on error.

## [write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-str)

 FormalSAT VERIFIED

[L71](https://g-cqd.github.io/al/fr/api/source/io-file-al#L71) [GitHub L71](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L71)

```al
pub fun write_str(self, _ data: Str, len: usize) throws(IoError) -> i64
```

Writes `len` bytes from `data`, throwing `IoError.write_failed` on short/failed write.

## [read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-into)

 FormalSAT VERIFIED

[L78](https://g-cqd.github.io/al/fr/api/source/io-file-al#L78) [GitHub L78](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L78)

```al
pub fun read_into(self, mut buf: Span<u8>, len: usize) throws(IoError) -> i64
```

Reads up to `len` bytes into `buf`, throwing `IoError.read_failed` on syscall error.

## [release](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#release)

 FormalSAT VERIFIED

[L85](https://g-cqd.github.io/al/fr/api/source/io-file-al#L85) [GitHub L85](https://github.com/g-cqd/al/blob/main/stdlib/io/file.al#L85)

```al
pub fun release(move self)
```

Consumes this linear `File` handle and closes the POSIX file descriptor.

[Previous in al.std.io.file FileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file/filesystem) [Next in al.std.io.file PosixFileSystem](https://g-cqd.github.io/al/fr/api/al-std-io-file/posixfilesystem)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [raw_fd](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#raw-fd)
2. [default_mode](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#default-mode)
3. [write_create_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-create-flags)
4. [read_only_flags](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-only-flags)
5. [create_write](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#create-write)
6. [open_read](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#open-read)
7. [write_str](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#write-str)
8. [read_into](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#read-into)
9. [release](https://g-cqd.github.io/al/fr/api/al-std-io-file/file#release)
