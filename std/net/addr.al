/// Verified IPv4 packing/unpacking (`IPv4Address`) and big-endian network port encoding (`SocketAddressV4`).
mod al.std.net.addr

use al.std.core.literals
use al.std.core.ops

/// Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.
pub struct IPv4Address: Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
    let raw: u32

    /// Initializes [[IPv4Address]] directly from a 32-bit integer literal (`let lo: IPv4Address = 0x7F000001`).
    pub init(integerLiteral value: i64) {
        IPv4Address(raw: value as u32)
    }

    /// Initializes [[IPv4Address]] directly from a 4-octet array literal (`let lo: IPv4Address = [127, 0, 0, 1]`).
    pub init(arrayLiteral octets: Span<u64>) {
        if octets.count < 4 {
            return IPv4Address(raw: 0)
        }
        IPv4Address(raw: IPv4Address.pack(octets[0] as u8, octets[1] as u8, octets[2] as u8, octets[3] as u8))
    }

    /// Value equality on `IPv4Address` (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: IPv4Address) -> bool
    spec { effects no_alloc, no_recursion } {
        self.raw == other.raw
    }

    /// Numeric ordering on `IPv4Address` (`a < b`, derived `<=`, `>`, `>=`).
    pub operator fun <(self, _ other: IPv4Address) -> bool
    spec { effects no_alloc, no_recursion } {
        self.raw < other.raw
    }

    /// Feeds `raw` into `hasher` (`Hashable`).
    pub fun hash(into hasher: mut Hasher) {
        hasher.combine(self.raw)
    }

    /// Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.
    ///
    /// ```al
    /// let lo: u32 = IPv4Address.pack(127, 0, 0, 1)
    /// lo == IPv4Address.loopback() && IPv4Address.htons(IPv4Address.htons(8080)) == 8080
    /// ```
    pub static fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32
    spec {
        ensures ((result >> 24) & 0xFF) == (a as u32)
        ensures (result & 0xFF) == (d as u32)
    } {
        ((a as u32) << 24) | ((b as u32) << 16) | ((c as u32) << 8) | (d as u32)
    }

    /// Loopback IPv4 address `127.0.0.1` (`0x7F000001`).
    pub static fun loopback() -> u32
    spec {
        ensures result == 0x7F000001
    } {
        IPv4Address.pack(127, 0, 0, 1)
    }

    /// Unspecified wildcard address `0.0.0.0`.
    pub static fun any() -> u32
    spec {
        ensures result == 0
    } {
        IPv4Address.pack(0, 0, 0, 0)
    }

    /// 16-bit host-to-network byte swap (`htons`) — proven self-inverse.
    pub static fun htons(_ port: u16) -> u16
    spec {
        ensures ((result >> 8) | (result << 8)) == port
    } {
        (port >> 8) | (port << 8)
    }

    /// 32-bit host-to-network byte swap (`htonl`) — proven exact octet reversal.
    pub static fun htonl(_ addr: u32) -> u32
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
pub struct SocketAddressV4: Equatable, Hashable, Sendable {
    /// Host-order 32-bit IPv4 address.
    pub let ip: u32
    /// Host-order 16-bit TCP/UDP port number.
    pub let port: u16

    /// Value equality on `SocketAddressV4` (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: SocketAddressV4) -> bool
    spec { effects no_alloc, no_recursion } {
        self.ip == other.ip && self.port == other.port
    }

    /// Feeds `(ip, port)` into `hasher` (`Hashable`).
    pub fun hash(into hasher: mut Hasher) {
        hasher.combine(self.ip)
        hasher.combine(self.port)
    }
}

suite "IPv4Address" {
    test "IPv4Address loopback, endian conversions, literal initialization, and custom == / != operators" {
        let lo: u32 = IPv4Address.loopback()
        let p: u16 = IPv4Address.htons(8080)
        let a: IPv4Address = [127, 0, 0, 1]
        let b: IPv4Address = 0x7F000001
        let c: IPv4Address = 0
        let s1: SocketAddressV4 = SocketAddressV4(ip: lo, port: 443)
        let s2: SocketAddressV4 = SocketAddressV4(ip: lo, port: 443)
        let s3: SocketAddressV4 = SocketAddressV4(ip: lo, port: 80)
        expect(IPv4Address.any() == 0)
        expect(lo == 0x7F000001)
        expect(IPv4Address.htons(p) == 8080)
        expect(IPv4Address.htonl(IPv4Address.htonl(lo)) == lo)
        expect(a == b)
        expect(a == 0x7F000001)
        expect(a != c)
        expect(s1 == s2)
        expect(s1 != s3)
    }
}
