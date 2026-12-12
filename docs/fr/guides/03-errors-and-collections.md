# Collections & Errors · al

> Work with Arrays, Maps, zero-copy Spans, exclusive yield accessors, typed errors, ?, catch, and defer on_err cleanup.

[Retour](https://g-cqd.github.io/al/fr/guides)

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

1. [Arrays, Maps & Zero-Copy Spans](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#arrays-maps-zero-copy-spans)
2. [Safe Mutable Indexing With yield mut](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#safe-mutable-indexing-with-yield-mut)
3. [Typed Error Handling (throws, ?, catch)](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#typed-error-handling-throws-catch)
4. [Guaranteed Cleanup (defer & defer on_err)](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#guaranteed-cleanup-defer-defer-on-err)
5. [Zero-Cost Typed throws(E), throw, try & do { ... } catch](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#zero-cost-typed-throws-e-throw-try-do-catch)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Collections & Errors

Basics · 4 min de lecture

## Collections & Errors

Work with Arrays, Maps, zero-copy Spans, exclusive yield accessors, typed errors, ?, catch, and defer on_err cleanup.

Real programs store lists of items, look up values by key, slice raw bytes without copying, and recover cleanly from invalid input.

## Arrays, Maps & Zero-Copy Spans

- `Array<T>`: growable list of elements (`[1, 2, 3]`).
- `Map<K, V>`: hash table mapping keys to values.
- `Span<T>`: a non-escaping read-only window `(ptr, len)` into existing memory — slicing copies **zero bytes**.

```al
mod app.collections

pub fun first_line(_ text: Span<u8>) -> Span<u8>
spec { effects total } {
    for i in 0..text.len {
        if text[i] == '\n' { return text[0..i] }
    }
    text
}
```

### Safe Mutable Indexing With `yield mut`

Collections expose mutable element access using `yield mut` instead of returning raw pointers. Under Tree Borrows, `yield mut` holds an exclusive `mut self` borrow for the duration of the access expression — so nothing can reallocate `self.items` underneath it, with **zero `<'a>` lifetime annotations**:

```al
pub struct RingBuf<T> {
    var items: Array<T>
    var head: usize
    var count: usize

    pub fun at(mut self, _ idx: usize) -> yield mut T
    spec {
        effects  total
        requires idx < self.count
        requires self.items.len > 0
    } {
        yield mut self.items[(self.head +% idx) % self.items.len]
    }
}
```

## Typed Error Handling (`throws`, `?`, `catch`)

Errors in `al` are plain `enum` values declared in `effects throws(E)`. They compile to unboxed register results (zero stack unwinding, 100% WebAssembly-native):

- **`?`** propagates an error to the caller immediately.
- **`catch`** handles an error inline at the call site.
- **`??`** supplies a fallback value.

```al
pub enum ConfigErr {
    case empty_line
    case missing_equals(line: u32)
    case invalid_utf8
    case invalid_port
}

pub struct Entry {
    let key: Str
    let value: Str
}

pub fun parse_u16(_ text: Str) -> u16
spec { effects throws(ConfigErr) } {
    let bytes = text.as_bytes()
    if bytes.len == 0 { return .err(.invalid_port) }
    var value: u32 = 0
    for b in bytes {
        if b < '0' || b > '9' { return .err(.invalid_port) }
        value = value * 10 + ((b - '0') as u32)
        if value > 65_535 { return .err(.invalid_port) }
    }
    value as u16
}

pub fun parse_entry(_ line: Span<u8>, at num: u32) -> Entry
spec { effects throws(ConfigErr), alloc } {
    if line.len == 0 { return .err(.empty_line) }

    var eq: usize? = .none
    for i in 0..line.len {
        if line[i] == '=' {
            eq = .some(i)
            break
        }
    }

    let pos = eq ?? return .err(.missing_equals(line: num))
    let key = Str.from_utf8(line[0..pos]) catch _ { return .err(.invalid_utf8) }
    let val = Str.from_utf8(line[(pos + 1)..line.len]) catch _ { return .err(.invalid_utf8) }
    .(key: key, value: val)
}

pub fun load_port(_ line: Span<u8>) -> u16
spec { effects alloc } {
    let entry = parse_entry(line, at: 1) catch err {
        switch err {
            case .empty_line | .missing_equals | .invalid_utf8 | .invalid_port {
                return 8080
            }
        }
    }
    parse_u16(entry.value) ?? 8080
}
```

## Guaranteed Cleanup (`defer` & `defer on_err`)

`defer { ... }` runs on every function exit. `defer on_err { ... }` runs **only** when exiting with an error — pairing cleanly with `linear` resources that must never leak:

```al
pub enum ConnErr {
    case refused
    case handshake_failed
}

pub struct SocketAddr {
    let host: Str
    let port: u16
}

pub linear struct Socket {
    let fd: i32
    pub fun close(move self) spec { effects io<NetCap> } { ... }
}

pub linear ghost struct HandshakeProof {}

pub linear struct VerifiedStream {
    let socket: Socket
    let proof: HandshakeProof
}

pub fun open_stream(
    _ addr: SocketAddr,
    cap: NetCap,
) -> VerifiedStream
spec { effects io<NetCap>, throws(ConnErr) } {
    var sock = Socket.connect(addr, cap: cap)?
    defer on_err { sock.close() } // statically proves `sock` is closed on error!

    let proof = perform_tls_handshake(mut sock)?
    .(socket: move sock, proof: move proof)
}
```

## Zero-Cost Typed `throws(E)`, `throw`, `try` & `do { ... } catch`

`al` implements zero-cost typed error handling directly in the compiler (`AlParse`, `AlCheck`, `AlVerify`, and `LLVMEmitter+Throws.swift`) — lowering `throws(ErrorEnum)` functions to register-returned tagged aggregates `{ i8, T, ErrorEnum }` with **zero C++ stack-unwinding tables** and **zero heap allocation**:

```al
pub enum IoError {
    case open_failed
    case write_failed
    case read_failed
    case permission_denied(i32)
}

pub fun write_greeting(path: Str) throws(IoError) -> i64 {
    let f: File = try File.create_write(path: path)
    defer { f.release() }            // runs on normal return AND on throw (LIFO)
    defer(on_error) { cleanup() }    // runs only when exiting via throw
    try f.write_str("hello from al", len: 13)
}

pub fun safe_caller(path: Str) -> bool {
    do {
        let _n: i64 = try write_greeting(path: path)
        true
    } catch err {
        switch err {
            case .open_failed { false }
            default { false }
        }
    }
}
```

- **Path-sensitive `FormalSAT` proofs:** early-exit guards like `if b == 0 { throw MathError.division_by_zero }` automatically discharge `div_by_zero` on the fall-through path.
- **Pure-`al` collections:** `stdlib/collections/vec.al` (`VecU64`), `stdlib/collections/map.al` (`HashMapU64` open-addressing Fibonacci hash table), and `stdlib/text/utf8.al` (`Simd16<u8>` RFC 3629 UTF-8 validator) run natively with `FormalSAT`-proven capacity and probe bounds.

[← Précédent Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums) [Suivant → Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Arrays, Maps & Zero-Copy Spans](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#arrays-maps-zero-copy-spans)
2. [Safe Mutable Indexing With yield mut](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#safe-mutable-indexing-with-yield-mut)
3. [Typed Error Handling (throws, ?, catch)](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#typed-error-handling-throws-catch)
4. [Guaranteed Cleanup (defer & defer on_err)](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#guaranteed-cleanup-defer-defer-on-err)
5. [Zero-Cost Typed throws(E), throw, try & do { ... } catch](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections#zero-cost-typed-throws-e-throw-try-do-catch)
