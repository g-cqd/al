/// Pure-`al` Dual-Stack IPv4 & IPv6 Longest-Prefix-Match Cryptokey Router (`proven`, zero heap).
///
/// ```al
/// expect(CryptoKeyRouter.ipv4Mask(prefixLen: 24) == 0xFFFF_FF00)
/// ```
proven mod al.std.net.lpm

use al.std.core.endian
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Zero-allocation longest-prefix-match IPv4 & IPv6 Cryptokey Routing kernel.
///
/// IPv4 route table entry layout (2 `u64` words per entry):
/// - `word0`: `(networkU32 << 32) | maskU32`
/// - `word1`: `(prefixLenU8 << 32) | peerIdU32`
pub struct CryptoKeyRouter: Sendable {
    /// Computes the network mask for an IPv4 CIDR prefix length `0..=32`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun ipv4Mask(prefixLen: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires prefixLen <= 32
    } {
        if prefixLen == 0 {
            return 0
        }
        0xFFFF_FFFF << (32 - prefixLen)
    }

    /// Returns the matching peer ID with the longest IPv4 prefix, or `-1` if unroutable.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun routeIPv4(_ table: Span<u64>, entryCount: usize, address: u32) -> i32
    spec {
        effects no_alloc, no_recursion
        requires entryCount <= 256 && entryCount * 2 <= table.count
        ensures result >= -1
    } {
        var bestPrefix: i32 = -1
        var bestPeer: i32 = -1
        for i in 0..entryCount {
            let w0: u64 = table[i * 2]
            let w1: u64 = table[i * 2 + 1]
            let net = ((w0 >> 32) & 0xFFFF_FFFF) as u32
            let mask = (w0 & 0xFFFF_FFFF) as u32
            let pLen = ((w1 >> 32) & 0xFF) as i32
            let peer = (w1 & 0x7FFF_FFFF) as i32
            if pLen <= 32 && (address & mask) == net && pLen > bestPrefix {
                bestPrefix = pLen
                bestPeer = peer
            }
        }
        bestPeer
    }

    /// Loads big-endian IPv4 source (`isIngress=true`) or destination (`isIngress=false`) from raw packet.
    /// Returns `0` when the packet header is not IPv4 (`version != 4`) or has an invalid IHL (`< 5`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun extractIPv4Address(_ packet: Span<u8>, packetLen: usize, isIngress: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires packetLen <= packet.count && packetLen >= 20
    } {
        if (packet[0] >> 4) != 4 || (packet[0] & 0x0F) < 5 { return 0 }
        let off: usize = if isIngress { 12 } else { 16 }
        Endian.loadBE32(packet, at: off)
    }

    /// Returns the matching peer ID with the longest IPv6 prefix, or `-1` if unroutable.
    /// IPv6 entry layout (5 `u64` words): `[netHi, netLo, maskHi, maskLo, (prefixLen << 32) | peerId]`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun routeIPv6(_ table: Span<u64>, entryCount: usize, hi: u64, lo: u64) -> i32
    spec {
        effects no_alloc, no_recursion
        requires entryCount <= 256 && entryCount * 5 <= table.count
        ensures result >= -1
    } {
        var bestPrefix: i32 = -1
        var bestPeer: i32 = -1
        for i in 0..entryCount {
            let base: usize = i * 5
            let netHi: u64 = table[base]
            let netLo: u64 = table[base + 1]
            let maskHi: u64 = table[base + 2]
            let maskLo: u64 = table[base + 3]
            let meta: u64 = table[base + 4]
            let pLen = ((meta >> 32) & 0xFF) as i32
            let peer = (meta & 0x7FFF_FFFF) as i32
            if pLen <= 128 && (hi & maskHi) == netHi && (lo & maskLo) == netLo && pLen > bestPrefix {
                bestPrefix = pLen
                bestPeer = peer
            }
        }
        bestPeer
    }
}

/// IPv4 CIDR prefix (`a.b.c.d/len`) with `Equatable`, `Hashable`, `TextOutputStreamable`, and SSO `toString()`.
pub struct IPv4Prefix: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Host-order 32-bit IPv4 address.
    pub let addr: u32
    /// Prefix length in bits (`0..=32`).
    pub let prefixLen: u8

    /// Returns the masked canonical network address (`addr & ipv4Mask(prefixLen)`).
    pub fun networkAddress() -> u32
    spec { effects no_alloc, no_recursion } {
        let len: u32 = self.prefixLen <= 32 ? (self.prefixLen as u32) : 32
        self.addr & CryptoKeyRouter.ipv4Mask(prefixLen: len)
    }

    /// Returns `true` iff `ip` lies within this CIDR prefix (`false` if `prefixLen > 32`).
    pub fun contains(_ ip: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.prefixLen > 32 { return false }
        let mask: u32 = CryptoKeyRouter.ipv4Mask(prefixLen: self.prefixLen as u32)
        (ip & mask) == (self.addr & mask)
    }

    /// `TextOutputStreamable`: writes `"a.b.c.d/len"` straight into `stream` (`0` heap allocs on `TextSpanSink`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let r: u32 = self.addr
        TextStreamFmt.writeU64(to: &stream, ((r >> 24) & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &stream, '.')
            && TextStreamFmt.writeU64(to: &stream, ((r >> 16) & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &stream, '.')
            && TextStreamFmt.writeU64(to: &stream, ((r >> 8) & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &stream, '.')
            && TextStreamFmt.writeU64(to: &stream, (r & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.prefixLen as u64)
    }

    /// Formats `"a.b.c.d/len"` into an owned `String` (inline SSO for `<= 16 B` such as `"10.0.0.0/8"`, `"192.168.1.0/24"`).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

suite "Dual-Stack Longest-Prefix-Match Cryptokey Router" {
    test "Longest IPv4 & IPv6 prefix strictly wins regardless of insertion order" {
        var v4 = Span<u64>(stack: 6)
        v4[0] = 0
        v4[1] = (0 << 32) | 1
        v4[2] = (0x0A00_0000 << 32) | 0xFF00_0000
        v4[3] = (8 << 32) | 2
        v4[4] = (0x0A01_0203 << 32) | 0xFFFF_FFFF
        v4[5] = (32 << 32) | 3

        expect(CryptoKeyRouter.routeIPv4(v4, entryCount: 3, address: 0x0101_0101) == 1)
        expect(CryptoKeyRouter.routeIPv4(v4, entryCount: 3, address: 0x0A09_0909) == 2)
        expect(CryptoKeyRouter.routeIPv4(v4, entryCount: 3, address: 0x0A01_0203) == 3)

        var v6 = Span<u64>(stack: 10)
        v6[0] = 0
        v6[1] = 0
        v6[2] = 0
        v6[3] = 0
        v6[4] = (0 << 32) | 10
        v6[5] = 0x2606_4700_0000_0000
        v6[6] = 0
        v6[7] = 0xFFFF_FFFF_0000_0000
        v6[8] = 0
        v6[9] = (32 << 32) | 20
        expect(CryptoKeyRouter.routeIPv6(v6, entryCount: 2, hi: 0x2606_4700_4700_0000, lo: 0x1111) == 20)
        expect(CryptoKeyRouter.routeIPv6(v6, entryCount: 2, hi: 0x2a07_a8c0_0000_0000, lo: 0x00a9_ed5a) == 10)
    }
}
