/// Fixed-width little- and big-endian loads and stores over byte spans (wire formats: protobuf fixed32/64, HTTP/2 and HTTP/3
/// frame headers, TLS, QUIC). Every access is bounds-contracted, so callers prove their offsets rather than re-checking.
///
/// ```al
/// let buf: Span<u8> = [0x34, 0x12, 0x78, 0x56]
/// expect(Endian.loadLE16(buf, at: 0) == 0x1234)
/// expect(Endian.loadBE16(buf, at: 0) == 0x3412)
/// ```
proven mod al.std.core.endian

/// Endianness-explicit integer codecs; no host-order dependence.
pub struct Endian: Sendable {
    /// Reads a little-endian `u16` at `buf[at..at+2)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadLE16(_ buf: Span<u8>, at position: usize) -> u16
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 2 <= buf.count && buf.count <= 1_000_000_000
    } {
        (buf[position] as u16) | ((buf[position + 1] as u16) << 8)
    }

    /// Reads a little-endian `u32` at `buf[at..at+4)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadLE32(_ buf: Span<u8>, at position: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= buf.count && buf.count <= 1_000_000_000
    } {
        (buf[position] as u32) | ((buf[position + 1] as u32) << 8) | ((buf[position + 2] as u32) << 16) | ((buf[position + 3] as u32) << 24)
    }

    /// Reads a little-endian `u64` at `buf[at..at+8)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadLE64(_ buf: Span<u8>, at position: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 8 <= buf.count && buf.count <= 1_000_000_000
    } {
        (Endian.loadLE32(buf, at: position) as u64) | ((Endian.loadLE32(buf, at: position + 4) as u64) << 32)
    }

    /// Reads a big-endian `u16` at `buf[at..at+2)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadBE16(_ buf: Span<u8>, at position: usize) -> u16
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 2 <= buf.count && buf.count <= 1_000_000_000
    } {
        ((buf[position] as u16) << 8) | (buf[position + 1] as u16)
    }

    /// Reads a big-endian `u32` at `buf[at..at+4)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadBE32(_ buf: Span<u8>, at position: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= buf.count && buf.count <= 1_000_000_000
    } {
        ((buf[position] as u32) << 24) | ((buf[position + 1] as u32) << 16) | ((buf[position + 2] as u32) << 8) | (buf[position + 3] as u32)
    }

    /// Reads a big-endian `u64` at `buf[at..at+8)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadBE64(_ buf: Span<u8>, at position: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 8 <= buf.count && buf.count <= 1_000_000_000
    } {
        ((Endian.loadBE32(buf, at: position) as u64) << 32) | (Endian.loadBE32(buf, at: position + 4) as u64)
    }

    /// Writes `value` little-endian at `out[at..at+2)`; returns `at + 2`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeLE16(out: inout Span<u8>, at position: usize, _ value: u16) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 2 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 2
    } {
        out[position] = (value & 0xFF) as u8
        out[position + 1] = ((value >> 8) & 0xFF) as u8
        position + 2
    }

    /// Writes `value` little-endian at `out[at..at+4)`; returns `at + 4`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeLE32(out: inout Span<u8>, at position: usize, _ value: u32) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 4
    } {
        out[position] = (value & 0xFF) as u8
        out[position + 1] = ((value >> 8) & 0xFF) as u8
        out[position + 2] = ((value >> 16) & 0xFF) as u8
        out[position + 3] = ((value >> 24) & 0xFF) as u8
        position + 4
    }

    /// Writes `value` little-endian at `out[at..at+8)`; returns `at + 8`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeLE64(out: inout Span<u8>, at position: usize, _ value: u64) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 8 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 8
    } {
        let _a: usize = Endian.storeLE32(&out, at: position, (value & 0xFFFF_FFFF) as u32)
        let _b: usize = Endian.storeLE32(&out, at: position + 4, (value >> 32) as u32)
        position + 8
    }

    /// Writes `value` big-endian at `out[at..at+2)`; returns `at + 2`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeBE16(out: inout Span<u8>, at position: usize, _ value: u16) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 2 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 2
    } {
        out[position] = (value >> 8) as u8
        out[position + 1] = (value & 0xFF) as u8
        position + 2
    }

    /// Writes `value` big-endian at `out[at..at+4)`; returns `at + 4`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeBE32(out: inout Span<u8>, at position: usize, _ value: u32) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 4
    } {
        out[position] = (value >> 24) as u8
        out[position + 1] = ((value >> 16) & 0xFF) as u8
        out[position + 2] = ((value >> 8) & 0xFF) as u8
        out[position + 3] = (value & 0xFF) as u8
        position + 4
    }
    /// Reads a big-endian 24-bit unsigned integer at `buf[at..at+3)` (HTTP/2 frame length, TLS 1.3 handshake length).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadBE24(_ buf: Span<u8>, at position: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 3 <= buf.count && buf.count <= 1_000_000_000
    } {
        ((buf[position] as u32) << 16) | ((buf[position + 1] as u32) << 8) | (buf[position + 2] as u32)
    }

    /// Reads a big-endian 31-bit unsigned integer at `buf[at..at+4)` (clears reserved MSB per RFC 9113 HTTP/2).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun loadBE31(_ buf: Span<u8>, at position: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadBE32(buf, at: position) & 0x7FFF_FFFF
    }

    /// Writes the low 24 bits of `value` big-endian at `out[at..at+3)`; returns `at + 3`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeBE24(out: inout Span<u8>, at position: usize, _ value: u32) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 3 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 3
    } {
        out[position] = ((value >> 16) & 0xFF) as u8
        out[position + 1] = ((value >> 8) & 0xFF) as u8
        out[position + 2] = (value & 0xFF) as u8
        position + 3
    }

    /// Writes `value` big-endian at `out[at..at+8)`; returns `at + 8`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun storeBE64(out: inout Span<u8>, at position: usize, _ value: u64) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 8 <= out.count && out.count <= 1_000_000_000
        ensures result == position + 8
    } {
        let _hi: usize = Endian.storeBE32(&out, at: position, (value >> 32) as u32)
        let _lo: usize = Endian.storeBE32(&out, at: position + 4, (value & 0xFFFF_FFFF) as u32)
        position + 8
    }
}

test "Endian load/store round-trip in both byte orders" {
    var b = Span<u8>(stack: 16)
    let end: usize = Endian.storeLE64(&b, at: 0, 0x0102_0304_0506_0708)
    let le: bool = end == 8 && b[0] == 8 && b[7] == 1 && Endian.loadLE64(b, at: 0) == 0x0102_0304_0506_0708 && Endian.loadLE32(b, at: 0) == 0x0506_0708 && Endian.loadLE16(b, at: 6) == 0x0102
    let _e: usize = Endian.storeBE32(&b, at: 8, 0xDEAD_BEEF)
    let be: bool = b[8] == 0xDE && b[11] == 0xEF && Endian.loadBE32(b, at: 8) == 0xDEAD_BEEF && Endian.loadBE16(b, at: 8) == 0xDEAD && Endian.loadBE64(b, at: 4) == 0x0403_0201_DEAD_BEEF
    let _be64: usize = Endian.storeBE64(&b, at: 0, 0x0123_4567_89AB_CDEF)
    expect(_be64 == 8 && b[0] == 0x01 && b[7] == 0xEF && Endian.loadBE64(b, at: 0) == 0x0123_4567_89AB_CDEF)
    let _f: usize = Endian.storeBE16(&b, at: 0, 0x1234)
    expect(le)
    expect(be)
    expect(b[0] == 0x12)
    expect(b[1] == 0x34)
}
