# al.std.io.posix · API · al

> API documentation for al.std.io.posix (14 symbols) in io/posix.al.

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
2. [IoErr.from_errno](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr-from_errno)
3. [Posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix)
4. [Posix.o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_rdonly)
5. [Posix.o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_wronly)
6. [Posix.o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_rdwr)
7. [Posix.o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_creat)
8. [Posix.o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_trunc)
9. [Posix.o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_cloexec)
10. [Posix.fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd_stdin)
11. [Posix.fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd_stdout)
12. [Posix.fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd_stderr)
13. [Posix.bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-bounded_chunk)
14. [Posix.slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-slice_fits)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.io.posix

IO · safe · 14 SYMBOLS

## al.std.io.posix

Source: [`io/posix.al`](https://g-cqd.github.io/al/fr/api/source/io-posix-al) · [View io/posix.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al)

## IoErr {#ioerr}

`enum`

```al
enum IoErr { not_found, interrupted, io_failure, bad_fd, would_block, permission, already_exists, invalid_arg, broken_pipe, unknown }
```

**Definition:** [`io/posix.al:4`](/fr/api/source/io-posix-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L4)

Typed POSIX I/O error mapped from `errno`.

---

### IoErr.from_errno {#ioerr-from_errno}

`method` · **☑ FormalSAT VERIFIED**

```al
fun IoErr.from_errno(code: named(name: "i32", args: [])) -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:17`](/fr/api/source/io-posix-al#L17) · [GitHub `L17`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L17)

Maps a raw Darwin `errno` integer to a typed [`IoErr`](#ioerr) tag.

---

## Posix {#posix}

`struct`

```al
public struct Posix
```

**Definition:** [`io/posix.al:26`](/fr/api/source/io-posix-al#L26) · [GitHub `L26`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L26)

POSIX / Darwin file descriptor constants & verified slice/chunk bounds.

**Referenced by (5):**

- [`io/posix.al:59`](/fr/api/source/io-posix-al#L59) — `Posix.bounded_chunk(4096, max_chunk: 65536) == 4096`
- [`io/posix.al:60`](/fr/api/source/io-posix-al#L60) — `&& Posix.bounded_chunk(100000, max_chunk: 65536) == 65536`
- [`io/posix.al:64`](/fr/api/source/io-posix-al#L64) — `Posix.slice_fits(1024, offset: 512, count: 512)`
- [`io/posix.al:65`](/fr/api/source/io-posix-al#L65) — `&& !Posix.slice_fits(1024, offset: 512, count: 513)`
- [`io/posix.al:66`](/fr/api/source/io-posix-al#L66) — `&& !Posix.slice_fits(1024, offset: 2048, count: 0)`

---

### Posix.o_rdonly {#posix-o_rdonly}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.o_rdonly() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:27`](/fr/api/source/io-posix-al#L27) · [GitHub `L27`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L27)

---

### Posix.o_wronly {#posix-o_wronly}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.o_wronly() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:28`](/fr/api/source/io-posix-al#L28) · [GitHub `L28`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L28)

---

### Posix.o_rdwr {#posix-o_rdwr}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.o_rdwr() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:29`](/fr/api/source/io-posix-al#L29) · [GitHub `L29`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L29)

---

### Posix.o_creat {#posix-o_creat}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.o_creat() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:30`](/fr/api/source/io-posix-al#L30) · [GitHub `L30`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L30)

---

### Posix.o_trunc {#posix-o_trunc}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.o_trunc() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:31`](/fr/api/source/io-posix-al#L31) · [GitHub `L31`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L31)

---

### Posix.o_cloexec {#posix-o_cloexec}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.o_cloexec() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:32`](/fr/api/source/io-posix-al#L32) · [GitHub `L32`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L32)

---

### Posix.fd_stdin {#posix-fd_stdin}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.fd_stdin() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:34`](/fr/api/source/io-posix-al#L34) · [GitHub `L34`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L34)

---

### Posix.fd_stdout {#posix-fd_stdout}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.fd_stdout() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:35`](/fr/api/source/io-posix-al#L35) · [GitHub `L35`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L35)

---

### Posix.fd_stderr {#posix-fd_stderr}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Posix.fd_stderr() -> named(name: "i32", args: [])
```

**Definition:** [`io/posix.al:36`](/fr/api/source/io-posix-al#L36) · [GitHub `L36`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L36)

---

### Posix.bounded_chunk {#posix-bounded_chunk}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Posix.bounded_chunk(remaining: named(name: "usize", args: []), max_chunk: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`io/posix.al:39`](/fr/api/source/io-posix-al#L39) · [GitHub `L39`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L39)

Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.

**Referenced by (2):**

- [`io/posix.al:59`](/fr/api/source/io-posix-al#L59) — `Posix.bounded_chunk(4096, max_chunk: 65536) == 4096`
- [`io/posix.al:60`](/fr/api/source/io-posix-al#L60) — `&& Posix.bounded_chunk(100000, max_chunk: 65536) == 65536`

---

### Posix.slice_fits {#posix-slice_fits}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Posix.slice_fits(buf_len: named(name: "usize", args: []), offset: named(name: "usize", args: []), count: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`io/posix.al:49`](/fr/api/source/io-posix-al#L49) · [GitHub `L49`](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al#L49)

Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.

**Referenced by (3):**

- [`io/posix.al:64`](/fr/api/source/io-posix-al#L64) — `Posix.slice_fits(1024, offset: 512, count: 512)`
- [`io/posix.al:65`](/fr/api/source/io-posix-al#L65) — `&& !Posix.slice_fits(1024, offset: 512, count: 513)`
- [`io/posix.al:66`](/fr/api/source/io-posix-al#L66) — `&& !Posix.slice_fits(1024, offset: 2048, count: 0)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [IoErr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr)
2. [IoErr.from_errno](https://g-cqd.github.io/al/fr/api/al-std-io-posix#ioerr-from_errno)
3. [Posix](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix)
4. [Posix.o_rdonly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_rdonly)
5. [Posix.o_wronly](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_wronly)
6. [Posix.o_rdwr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_rdwr)
7. [Posix.o_creat](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_creat)
8. [Posix.o_trunc](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_trunc)
9. [Posix.o_cloexec](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-o_cloexec)
10. [Posix.fd_stdin](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd_stdin)
11. [Posix.fd_stdout](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd_stdout)
12. [Posix.fd_stderr](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-fd_stderr)
13. [Posix.bounded_chunk](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-bounded_chunk)
14. [Posix.slice_fits](https://g-cqd.github.io/al/fr/api/al-std-io-posix#posix-slice_fits)
