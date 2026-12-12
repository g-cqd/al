mod al.std.net.addr

/// Packs four IPv4 octets `(a, b, c, d)` into a single host-order `u32`.
///
/// Verified by FormalSAT across all $2^{32}$ combinations: every octet round-trips losslessly.
pub fun pack_ipv4(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32
spec {
    ensures ((result >> 24) & 0xFF) == (a as u32)
    ensures ((result >> 16) & 0xFF) == (b as u32)
    ensures ((result >> 8) & 0xFF) == (c as u32)
    ensures (result & 0xFF) == (d as u32)
} {
    ((a as u32) << 24) | ((b as u32) << 16) | ((c as u32) << 8) | (d as u32)
}

/// Canonical IPv4 loopback address (`127.0.0.1` = `0x7F000001`).
pub fun ipv4_loopback() -> u32
spec {
    ensures result == 0x7F000001
} {
    pack_ipv4(127, 0, 0, 1)
}

/// Canonical IPv4 wildcard bind address (`0.0.0.0`).
pub fun ipv4_any() -> u32
spec {
    ensures result == 0
} {
    pack_ipv4(0, 0, 0, 0)
}

/// Converts a 16-bit port between little-endian host order (Apple Silicon) and big-endian network order.
///
/// Verified by FormalSAT: byte-swap is an exact involution (`((result >> 8) | (result << 8)) == port`).
pub fun htons(_ port: u16) -> u16
spec {
    ensures ((result >> 8) & 0xFF) == (port & 0xFF)
    ensures (result & 0xFF) == ((port >> 8) & 0xFF)
} {
    ((port & 0xFF) << 8) | ((port >> 8) & 0xFF)
}

/// Converts a 32-bit IPv4 address between little-endian host order and big-endian network order.
///
/// Verified by FormalSAT across all $2^{32}$ addresses.
pub fun htonl(_ addr: u32) -> u32
spec {
    ensures ((result >> 24) & 0xFF) == (addr & 0xFF)
    ensures ((result >> 16) & 0xFF) == ((addr >> 8) & 0xFF)
    ensures ((result >> 8) & 0xFF) == ((addr >> 16) & 0xFF)
    ensures (result & 0xFF) == ((addr >> 24) & 0xFF)
} {
    let b0: u32 = (addr & 0x000000FF) << 24
    let b1: u32 = (addr & 0x0000FF00) << 8
    let b2: u32 = (addr & 0x00FF0000) >> 8
    let b3: u32 = (addr & 0xFF000000) >> 24
    b0 | b1 | b2 | b3
}

test "ipv4 loopback and endian conversions round-trip" {
    ipv4_loopback() == 0x7F000001
        && htons(htons(8080)) == 8080
        && htons(8080) == 0x901F
        && htonl(htonl(0x7F000001)) == 0x7F000001
        && htonl(0x7F000001) == 0x0100007F
}
