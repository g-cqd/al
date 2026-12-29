/// Verified IPv4/IPv6 addresses (`IPv4Address`, `IPv6Address`, `SocketAddressV4`) with FormalSAT-proven
/// byte-order conversions, zero-allocation `TextOutputStreamable` formatting, and inline SSO `toString()`.
proven mod al.std.net.addr

use al.std.core.literals
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Network IPv4 address (`u32` host-order octets) & FormalSAT-proven byte-order conversions.
/// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized directly from protocol conformance.
pub struct IPv4Address: Equatable, Comparable, Hashable, ExpressibleByIntegerLiteral, TextOutputStreamable, Sendable {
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

    /// Numeric ordering on `IPv4Address` (`a < b`, derived `<=`, `>`, `>=`).
    pub operator fun <(self, _ other: IPv4Address) -> bool
    spec { effects no_alloc, no_recursion } {
        self.raw < other.raw
    }

    /// Packs 4 IPv4 octets `a.b.c.d` into host-order `u32`.
    ///
    /// ```al
    /// let lo: u32 = IPv4Address.pack(127, 0, 0, 1)
    /// lo == IPv4Address.loopback && IPv4Address.htons(IPv4Address.htons(8080)) == 8080
    /// ```
    pub static fun pack(_ a: u8, _ b: u8, _ c: u8, _ d: u8) -> u32
    spec {
        ensures ((result >> 24) & 0xFF) == (a as u32)
        ensures (result & 0xFF) == (d as u32)
    } {
        ((a as u32) << 24) | ((b as u32) << 16) | ((c as u32) << 8) | (d as u32)
    }

    /// Loopback IPv4 address `127.0.0.1` (`0x7F000001`).
    pub static var loopback: u32 spec {
        ensures result == 0x7F000001
    } {
        IPv4Address.pack(127, 0, 0, 1)
    }

    /// Unspecified wildcard address `0.0.0.0`.
    pub static var any: u32 spec {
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

    /// `TextOutputStreamable`: writes dotted-quad `"a.b.c.d"` straight into `out` with zero temp buffers.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        let r: u32 = self.raw
        TextStreamFmt.writeU64(to: &out, ((r >> 24) & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, ((r >> 16) & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, ((r >> 8) & 0xFF) as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, (r & 0xFF) as u64)
    }

    /// Formats `"a.b.c.d"` into a 24B inline SSO `String` (`<= 15 B` = **0 heap allocations!**).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// 128-bit IPv6 address (`hi`, `lo` host-order 64-bit halves) with RFC 5952 canonical `::` formatting.
pub struct IPv6Address: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Upper 64 bits (segments 0..3).
    pub let hi: u64
    /// Lower 64 bits (segments 4..7).
    pub let lo: u64

    /// Loopback IPv6 address `::1`.
    pub static var loopback: IPv6Address spec { effects no_alloc, no_recursion } {
        IPv6Address(hi: 0, lo: 1)
    }

    /// Unspecified wildcard IPv6 address `::`.
    pub static var any: IPv6Address spec { effects no_alloc, no_recursion } {
        IPv6Address(hi: 0, lo: 0)
    }

    /// Packs 8 big-endian 16-bit IPv6 segments into an `IPv6Address`.
    pub static fun fromSegments(
        _ s0: u16, _ s1: u16, _ s2: u16, _ s3: u16,
        _ s4: u16, _ s5: u16, _ s6: u16, _ s7: u16
    ) -> IPv6Address
    spec { effects no_alloc, no_recursion } {
        let h: u64 = ((s0 as u64) << 48) | ((s1 as u64) << 32) | ((s2 as u64) << 16) | (s3 as u64)
        let l: u64 = ((s4 as u64) << 48) | ((s5 as u64) << 32) | ((s6 as u64) << 16) | (s7 as u64)
        IPv6Address(hi: h, lo: l)
    }

    /// Returns the 16-bit segment at `index` (`0..7`).
    pub fun segment(at index: usize) -> u16
    spec { effects no_alloc, no_recursion; requires index < 8 } {
        let word: u64 = index < 4 ? self.hi : self.lo
        let sh = ((3 -% (index & 3)) *% 16) as u64
        ((word >> sh) & 0xFFFF) as u16
    }

    /// Computes RFC 5952 longest zero-run `(bestStart, bestLen)` into `runOut[0..2]` (`len < 2` -> no `::`).
    private fun longestZeroRun(runOut: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires runOut.count >= 2 } {
        var bestStart: usize = 8
        var bestLen: usize = 0
        var curStart: usize = 0
        var curLen: usize = 0
        for i in 0..8 {
            if self.segment(at: i) == 0 {
                if curLen == 0 { curStart = i }
                curLen +%= 1
                if curLen > bestLen {
                    bestStart = curStart
                    bestLen = curLen
                }
            } else {
                curLen = 0
            }
        }
        runOut[0] = bestLen >= 2 ? bestStart : 8
        runOut[1] = bestLen >= 2 ? bestLen : 0
    }

    /// `TextOutputStreamable`: writes RFC 5952 canonical lowercase hex IPv6 (`::1`, `2001:db8::1`) into `out`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        var run = Span<usize>(stack: 2)
        self.longestZeroRun(&run)
        let zStart: usize = run[0]
        let zEnd: usize = zStart +% run[1]
        var i: usize = 0
        while i < 8 limit 10 {
            if i == zStart {
                if !TextStreamFmt.writeByte(to: &out, ':') || !TextStreamFmt.writeByte(to: &out, ':') { return false }
                i = zEnd
                continue
            }
            if i > 0 && i != zEnd {
                if !TextStreamFmt.writeByte(to: &out, ':') { return false }
            }
            if !TextStreamFmt.writeHex(to: &out, self.segment(at: i) as u64) { return false }
            i +%= 1
        }
        true
    }

    /// Formats canonical RFC 5952 IPv6 text into an owned `String` (inline SSO for `<= 16 B` like `::1`, `2001:db8::1`).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// IPv4 socket endpoint (`addr:port`) with `TextOutputStreamable` & `toString()`.
/// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized directly from protocol conformance.
pub struct SocketAddressV4: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Host-order 32-bit IPv4 address.
    pub let ip: u32
    /// Host-order 16-bit TCP/UDP port number.
    pub let port: u16

    /// `TextOutputStreamable`: writes `"a.b.c.d:port"` directly into `out`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        let addr = IPv4Address(raw: self.ip)
        addr.write(to: &out)
            && TextStreamFmt.writeByte(to: &out, ':')
            && TextStreamFmt.writeU64(to: &out, self.port as u64)
    }

    /// Formats `"a.b.c.d:port"` into an owned `String`.
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

suite "IPv4Address, IPv6Address & SocketAddressV4" {
    test "IPv4Address loopback, endian conversions, literal init, operators & zero-alloc SSO formatting" {
        let lo: u32 = IPv4Address.loopback
        let p: u16 = IPv4Address.htons(8080)
        let a: IPv4Address = [127, 0, 0, 1]
        let b: IPv4Address = 0x7F000001
        let c: IPv4Address = 0
        let s1 = SocketAddressV4(ip: lo, port: 443)
        let s2 = SocketAddressV4(ip: lo, port: 443)
        let s3 = SocketAddressV4(ip: lo, port: 80)
        expect(IPv4Address.any == 0 && lo == 0x7F000001 && IPv4Address.htons(p) == 8080)
        expect(IPv4Address.htonl(IPv4Address.htonl(lo)) == lo && a == b && a == 0x7F000001 && a != c)
        expect(s1 == s2 && s1 != s3)

        let ipStr: String = a.toString()
        let maxIp: IPv4Address = [255, 255, 255, 255]
        let maxStr: String = maxIp.toString()
        let epStr: String = s1.toString()
        expect(ipStr.equalsString("127.0.0.1", count: 9) && ipStr.capacity == 16)
        expect(maxStr.equalsString("255.255.255.255", count: 15) && maxStr.capacity == 16)
        expect(epStr.equalsString("127.0.0.1:443", count: 13) && epStr.capacity == 16)

        let v6Lo: String = IPv6Address.loopback.toString()
        let v6Any: String = IPv6Address.any.toString()
        let v6Doc: String = IPv6Address.fromSegments(0x2001, 0x0db8, 0, 0, 0, 0, 0, 1).toString()
        expect(v6Lo.equalsString("::1", count: 3) && v6Lo.capacity == 16)
        expect(v6Any.equalsString("::", count: 2) && v6Any.capacity == 16)
        expect(v6Doc.equalsString("2001:db8::1", count: 11) && v6Doc.capacity == 16)
    }
}
