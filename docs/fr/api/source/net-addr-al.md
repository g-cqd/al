# net/addr.al · Source · al

> Syntax-highlighted source code for al.std.net.addr (net/addr.al) with line anchors and clickable API links.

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
3. net/addr.al

SOURCE · al.std.net.addr

## net/addr.al

Verified IPv4 packing/unpacking ([`Ipv4Addr`](/fr/api/al-std-net-addr/ipv4addr)) and big-endian network port encoding ([`SocketAddrV4`](/fr/api/al-std-net-addr/socketaddrv4)).

[← Back to al.std.net.addr API](https://g-cqd.github.io/al/fr/api/al-std-net-addr) [View net/addr.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al)

Jump to definition

[Ipv4Addr :5](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L5) [SocketAddrV4 :56](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L56)

1.

/// Verified IPv4 packing/unpacking (`Ipv4Addr`) and big-endian network port encoding (`SocketAddrV4`).

2.

mod al.std.net.addr

3.
4.

/// Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.

5.

pub struct Ipv4Addr {

6.

    let raw: u32

7.
8.

    /// Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.

9.

    pub fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32

10.

    spec {

11.

        ensures ((result >> 24) & 0xFF) == (a as u32)

12.

        ensures (result & 0xFF) == (d as u32)

13.

    } {

14.

        ((a as u32) << 24) | ((b as u32) << 16) | ((c as u32) << 8) | (d as u32)

15.

    }

16.
17.

    /// Loopback IPv4 address `127.0.0.1` (`0x7F000001`).

18.

    pub fun loopback() -> u32

19.

    spec {

20.

        ensures result == 0x7F000001

21.

    } {

22.

        Ipv4Addr.pack(127, 0, 0, 1)

23.

    }

24.
25.

    /// Unspecified wildcard address `0.0.0.0`.

26.

    pub fun any() -> u32

27.

    spec {

28.

        ensures result == 0

29.

    } {

30.

        Ipv4Addr.pack(0, 0, 0, 0)

31.

    }

32.
33.

    /// 16-bit host-to-network byte swap (`htons`) — proven self-inverse.

34.

    pub fun htons(_ port: u16) -> u16

35.

    spec {

36.

        ensures ((result >> 8) | (result << 8)) == port

37.

    } {

38.

        (port >> 8) | (port << 8)

39.

    }

40.
41.

    /// 32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.

42.

    pub fun htonl(_ addr: u32) -> u32

43.

    spec {

44.

        ensures ((result >> 24) & 0xFF) == (addr & 0xFF)

45.

        ensures (result & 0xFF) == ((addr >> 24) & 0xFF)

46.

    } {

47.

        let b0: u32 = (addr & 0x000000FF) << 24

48.

        let b1: u32 = (addr & 0x0000FF00) << 8

49.

        let b2: u32 = (addr & 0x00FF0000) >> 8

50.

        let b3: u32 = (addr & 0xFF000000) >> 24

51.

        b0 | b1 | b2 | b3

52.

    }

53.

}

54.
55.

/// IPv4 socket endpoint (`addr:port`).

56.

pub struct SocketAddrV4 {

57.

    let ip: u32

58.

    let port: u16

59.

}

60.
61.

suite "Ipv4Addr" {

62.

    test "Ipv4Addr loopback and endian conversions round-trip" {

63.

        let lo: u32 = Ipv4Addr.loopback()

64.

        let p: u16 = Ipv4Addr.htons(8080)

65.

        lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo

66.

    }

67.

}

68.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
