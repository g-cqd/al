# al.std.net.addr · API · al

> API documentation for al.std.net.addr (7 symbols) in net/addr.al.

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

1. [Ipv4Addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr)
2. [Ipv4Addr.pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-pack)
3. [Ipv4Addr.loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-loopback)
4. [Ipv4Addr.any](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-any)
5. [Ipv4Addr.htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htons)
6. [Ipv4Addr.htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htonl)
7. [SocketAddrV4](https://g-cqd.github.io/al/fr/api/al-std-net-addr#socketaddrv4)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.net.addr

NET · safe · 7 SYMBOLS

## al.std.net.addr

Source: [`net/addr.al`](https://g-cqd.github.io/al/fr/api/source/net-addr-al) · [View net/addr.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al)

## Ipv4Addr {#ipv4addr}

`struct`

```al
public struct Ipv4Addr
```

**Definition:** [`net/addr.al:4`](/fr/api/source/net-addr-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L4)

Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.

**Referenced by (5):**

- [`net/addr.al:21`](/fr/api/source/net-addr-al#L21) — `Ipv4Addr.pack(127, 0, 0, 1)`
- [`net/addr.al:29`](/fr/api/source/net-addr-al#L29) — `Ipv4Addr.pack(0, 0, 0, 0)`
- [`net/addr.al:62`](/fr/api/source/net-addr-al#L62) — `let lo: u32 = Ipv4Addr.loopback()`
- [`net/addr.al:63`](/fr/api/source/net-addr-al#L63) — `let p: u16 = Ipv4Addr.htons(8080)`
- [`net/addr.al:64`](/fr/api/source/net-addr-al#L64) — `lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo`

---

### Ipv4Addr.pack {#ipv4addr-pack}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (5)**

```al
fun Ipv4Addr.pack(a: named(name: "u8", args: []), b: named(name: "u8", args: []), c: named(name: "u8", args: []), d: named(name: "u8", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`net/addr.al:8`](/fr/api/source/net-addr-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L8)

Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.

**Referenced by (2):**

- [`net/addr.al:21`](/fr/api/source/net-addr-al#L21) — `Ipv4Addr.pack(127, 0, 0, 1)`
- [`net/addr.al:29`](/fr/api/source/net-addr-al#L29) — `Ipv4Addr.pack(0, 0, 0, 0)`

---

### Ipv4Addr.loopback {#ipv4addr-loopback}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun Ipv4Addr.loopback() -> named(name: "u32", args: [])
```

**Definition:** [`net/addr.al:17`](/fr/api/source/net-addr-al#L17) · [GitHub `L17`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L17)

Loopback IPv4 address `127.0.0.1` (`0x7F000001`).

**Referenced by (1):**

- [`net/addr.al:62`](/fr/api/source/net-addr-al#L62) — `let lo: u32 = Ipv4Addr.loopback()`

---

### Ipv4Addr.any {#ipv4addr-any}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun Ipv4Addr.any() -> named(name: "u32", args: [])
```

**Definition:** [`net/addr.al:25`](/fr/api/source/net-addr-al#L25) · [GitHub `L25`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L25)

Unspecified wildcard address `0.0.0.0`.

---

### Ipv4Addr.htons {#ipv4addr-htons}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Ipv4Addr.htons(port: named(name: "u16", args: [])) -> named(name: "u16", args: [])
```

**Definition:** [`net/addr.al:33`](/fr/api/source/net-addr-al#L33) · [GitHub `L33`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L33)

16-bit host-to-network byte swap ([`htons`](#htons)) — proven self-inverse.

**Referenced by (2):**

- [`net/addr.al:63`](/fr/api/source/net-addr-al#L63) — `let p: u16 = Ipv4Addr.htons(8080)`
- [`net/addr.al:64`](/fr/api/source/net-addr-al#L64) — `lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo`

---

### Ipv4Addr.htonl {#ipv4addr-htonl}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (6)**

```al
fun Ipv4Addr.htonl(addr: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`net/addr.al:41`](/fr/api/source/net-addr-al#L41) · [GitHub `L41`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L41)

32-bit host-to-network byte swap ([`htonl`](#htonl)) — proven exact octet reversal.

**Referenced by (1):**

- [`net/addr.al:64`](/fr/api/source/net-addr-al#L64) — `lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo`

---

## SocketAddrV4 {#socketaddrv4}

`struct`

```al
public struct SocketAddrV4
```

**Definition:** [`net/addr.al:55`](/fr/api/source/net-addr-al#L55) · [GitHub `L55`](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al#L55)

IPv4 socket endpoint (`addr:port`).

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Ipv4Addr](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr)
2. [Ipv4Addr.pack](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-pack)
3. [Ipv4Addr.loopback](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-loopback)
4. [Ipv4Addr.any](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-any)
5. [Ipv4Addr.htons](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htons)
6. [Ipv4Addr.htonl](https://g-cqd.github.io/al/fr/api/al-std-net-addr#ipv4addr-htonl)
7. [SocketAddrV4](https://g-cqd.github.io/al/fr/api/al-std-net-addr#socketaddrv4)
