# net/addr.al · Source · al

> Syntax-highlighted source code for al.std.net.addr (net/addr.al) with line anchors.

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

[← Back to al.std.net.addr API](https://g-cqd.github.io/al/fr/api/al-std-net-addr) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/net/addr.al)

| [1](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L1) |

mod al.std.net.addr

 |
| [2](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L3) |

/// Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L4) |

pub struct Ipv4Addr {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L5) |

    let raw: u32

 |
| [6](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L6) | |
| [7](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L7) |

    /// Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.

 |
| [8](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L8) |

    pub fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32

 |
| [9](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L9) |

    spec {

 |
| [10](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L10) |

        ensures ((result >> 24) & 0xFF) == (a as u32)

 |
| [11](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L11) |

        ensures (result & 0xFF) == (d as u32)

 |
| [12](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L12) |

    } {

 |
| [13](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L13) |

        ((a as u32) << 24) | ((b as u32) << 16) | ((c as u32) << 8) | (d as u32)

 |
| [14](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L14) |

    }

 |
| [15](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L15) | |
| [16](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L16) |

    /// Loopback IPv4 address `127.0.0.1` (`0x7F000001`).

 |
| [17](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L17) |

    pub fun loopback() -> u32

 |
| [18](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L18) |

    spec {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L19) |

        ensures result == 0x7F000001

 |
| [20](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L20) |

    } {

 |
| [21](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L21) |

        Ipv4Addr.pack(127, 0, 0, 1)

 |
| [22](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L22) |

    }

 |
| [23](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L23) | |
| [24](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L24) |

    /// Unspecified wildcard address `0.0.0.0`.

 |
| [25](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L25) |

    pub fun any() -> u32

 |
| [26](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L26) |

    spec {

 |
| [27](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L27) |

        ensures result == 0

 |
| [28](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L28) |

    } {

 |
| [29](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L29) |

        Ipv4Addr.pack(0, 0, 0, 0)

 |
| [30](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L30) |

    }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L32) |

    /// 16-bit host-to-network byte swap (`htons`) — proven self-inverse.

 |
| [33](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L33) |

    pub fun htons(_ port: u16) -> u16

 |
| [34](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L34) |

    spec {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L35) |

        ensures ((result >> 8) | (result << 8)) == port

 |
| [36](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L36) |

    } {

 |
| [37](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L37) |

        (port >> 8) | (port << 8)

 |
| [38](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L38) |

    }

 |
| [39](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L39) | |
| [40](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L40) |

    /// 32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.

 |
| [41](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L41) |

    pub fun htonl(_ addr: u32) -> u32

 |
| [42](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L42) |

    spec {

 |
| [43](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L43) |

        ensures ((result >> 24) & 0xFF) == (addr & 0xFF)

 |
| [44](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L44) |

        ensures (result & 0xFF) == ((addr >> 24) & 0xFF)

 |
| [45](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L45) |

    } {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L46) |

        let b0: u32 = (addr & 0x000000FF) << 24

 |
| [47](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L47) |

        let b1: u32 = (addr & 0x0000FF00) << 8

 |
| [48](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L48) |

        let b2: u32 = (addr & 0x00FF0000) >> 8

 |
| [49](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L49) |

        let b3: u32 = (addr & 0xFF000000) >> 24

 |
| [50](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L50) |

        b0 | b1 | b2 | b3

 |
| [51](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L51) |

    }

 |
| [52](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L52) |

}

 |
| [53](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L53) | |
| [54](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L54) |

/// IPv4 socket endpoint (`addr:port`).

 |
| [55](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L55) |

pub struct SocketAddrV4 {

 |
| [56](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L56) |

    let ip: u32

 |
| [57](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L57) |

    let port: u16

 |
| [58](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L58) |

}

 |
| [59](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L60) |

suite "Ipv4Addr" {

 |
| [61](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L61) |

    test "Ipv4Addr loopback and endian conversions round-trip" {

 |
| [62](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L62) |

        let lo: u32 = Ipv4Addr.loopback()

 |
| [63](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L63) |

        let p: u16 = Ipv4Addr.htons(8080)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L64) |

        lo == 0x7F000001 && Ipv4Addr.htons(p) == 8080 && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo

 |
| [65](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L65) |

    }

 |
| [66](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L66) |

}

 |
| [67](https://g-cqd.github.io/al/fr/api/source/net-addr-al#L67) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
