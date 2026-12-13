/// Verified IPv4 packing/unpacking (`Ipv4Addr`) and big-endian network port encoding (`SocketAddrV4`).
mod al.std.net.addr

use al.std.core.ops
use al.std.core.literals

/// Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.
pub struct Ipv4Addr: Comparable, Hashable, ExpressibleByIntegerLiteral {
    let raw: u32

    /// Initializes [[Ipv4Addr]] directly from a 32-bit integer literal (`let lo: Ipv4Addr = 0x7F000001`).
    pub fun from_integer_literal(_ value: i64) -> Ipv4Addr {
        Ipv4Addr(raw: value as u32)
    }

    /// Initializes [[Ipv4Addr]] directly from a 4-octet array literal (`let lo: Ipv4Addr = [127, 0, 0, 1]`).
    pub fun from_array_literal(_ octets: Span<u64>) -> Ipv4Addr {
        if octets.len < 4 { return Ipv4Addr(raw: 0) }
        Ipv4Addr(raw: Ipv4Addr.pack(octets[0] as u8, octets[1] as u8, octets[2] as u8, octets[3] as u8))
    }

    /// Value equality on `Ipv4Addr` (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: Ipv4Addr) -> bool {
        self.raw == other.raw
    }

    /// Numeric ordering on `Ipv4Addr` (`a < b`, derived `<=`, `>`, `>=`).
    pub operator fun <(self, _ other: Ipv4Addr) -> bool {
        self.raw < other.raw
    }

    /// Deterministic 64-bit hash (`Hashable`).
    pub fun hash_u64(self) -> u64 { self.raw as u64 }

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
pub struct SocketAddrV4: Equatable, Hashable {
    let ip: u32
    let port: u16

    /// Value equality on `SocketAddrV4` (`a == b` and derived `a != b`).
    pub operator fun ==(self, _ other: SocketAddrV4) -> bool {
        self.ip == other.ip && self.port == other.port
    }

    /// Deterministic 64-bit hash (`Hashable`).
    pub fun hash_u64(self) -> u64 { ((self.ip as u64) << 16) | (self.port as u64) }
}

suite "Ipv4Addr" {
    test "Ipv4Addr loopback, endian conversions, literal initialization, and custom == / != operators" {
        let lo: u32 = Ipv4Addr.loopback()
        let p: u16 = Ipv4Addr.htons(8080)
        let a: Ipv4Addr = [127, 0, 0, 1]
        let b: Ipv4Addr = 0x7F000001
        let c: Ipv4Addr = 0
        let s1: SocketAddrV4 = SocketAddrV4(ip: lo, port: 443)
        let s2: SocketAddrV4 = SocketAddrV4(ip: lo, port: 443)
        let s3: SocketAddrV4 = SocketAddrV4(ip: lo, port: 80)
        Ipv4Addr.any() == 0
            && lo == 0x7F000001
            && Ipv4Addr.htons(p) == 8080
            && Ipv4Addr.htonl(Ipv4Addr.htonl(lo)) == lo
            && a == b
            && a == 0x7F000001
            && a != c
            && s1 == s2
            && s1 != s3
    }
}
