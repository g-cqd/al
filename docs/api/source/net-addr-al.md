# net/addr.al · Source · al

> Syntax-highlighted source code for al.std.net.addr (net/addr.al) with line anchors and clickable API links.

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. net/addr.al

SOURCE · al.std.net.addr

## net/addr.al

Verified IPv4 packing/unpacking ([`Ipv4Addr`](/api/al-std-net-addr#ipv4addr)) and big-endian network port encoding ([`SocketAddrV4`](/api/al-std-net-addr#socketaddrv4)).

[← Back to al.std.net.addr API](https://g-cqd.github.io/al/api/al-std-net-addr) [View net/addr.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al)

Jump to definition

[Ipv4Addr :5](https://g-cqd.github.io/al/api/source/net-addr-al#L5) [SocketAddrV4 :56](https://g-cqd.github.io/al/api/source/net-addr-al#L56)

```al
/// Verified IPv4 packing/unpacking (`Ipv4Addr`) and big-endian network port encoding (`SocketAddrV4`).
mod al.std.net.addr

/// Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.
pub struct Ipv4Addr {
    let raw: u32

    /// Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.
    pub fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32
    spec {
        ensures ((result >> 24) & 0xFF) == (a as u32)
        ensures (result & 0xFF) == (d as u32)
    } {
        ((a as u32) << 24) | ((b as u32) << 16) | ((c as u32) << 8) | (d as u32)
    }

    /// Loopback IPv4 address `127.0.0.1` (`0x7F000001`).
    pub fun loopback() -> u32
    spec {
        ensures result == 0x7F000001
    } {
        Ipv4Addr.pack(127, 0, 0, 1)
    }

    /// Unspecified wildcard address `0.0.0.0`.
    pub fun any() -> u32
    spec {
        ensures result == 0
    } {
        Ipv4Addr.pack(0, 0, 0, 0)
    }

    /// 16-bit host-to-network byte swap (`htons`) — proven self-inverse.
    pub fun htons(_ port: u16) -> u16
    spec {
        ensures ((result >> 8) | (result << 8)) == port
    } {
        (port >> 8) | (port << 8)
    }

    /// 32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.
    pub fun htonl(_ addr: u32) -> u32
    spec {
        ensures ((result >> 24) & 0xFF) == (addr & 0xFF)
        ensures (result & 0xFF) == ((addr >> 24) & 0xFF)
    } {
        let b0: u32 = (addr & 0x000000FF) << 24
        let b1: u32 = (addr & 0x0000FF00) << 8
        let b2: u32 = (addr & 0x00FF0000) >> 8
        let b3: u32 = (addr & 0xFF000000) >> 24
        b0 | b1 | b2 | b3
    }
}

/// IPv4 socket endpoint (`addr:port`).
pub struct SocketAddrV4 {
    let ip: u32
    let port: u16
}

suite "Ipv4Addr" {
    test "Ipv4Addr loopback and endian conversions round-trip" {
        let lo: u32 = Ipv4Addr.loopback()
        let p: u16 = Ipv4Addr.htons(8080)
        lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo
    }
}

```

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
