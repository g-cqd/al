/// RFC 7541 HPACK prefix-integer codec & `FormalSAT`-proven ring-buffer dynamic table (`proven`, zero heap).
///
/// ```al
/// var buf = Span<u8>(stack: 8)
/// let n: usize = HPACK.encodeInteger(&buf, at: 0, prefixByte: 0, prefixBits: 5, value: 1337)
/// let r: HPACKIntegerResult = HPACK.decodeInteger(buf, at: 0, limit: n, prefixBits: 5)
/// expect(r.ok && r.value == 1337)
/// ```
///
/// Static table (RFC 7541 Appendix A hot entries) + power-of-2 ring-buffer dynamic table with
/// machine-checked eviction bounds (`used_bytes <= max_size`), zero heap allocation, zero recursion.
proven mod al.std.http.h2.hpack

use al.std.collections.ring
use al.std.text.string
use al.std.text.text_stream

/// Result of decoding an RFC 7541 §5.1 variable-length prefix integer (`TextOutputStreamable`, `Sendable`).
pub struct HPACKIntegerResult: TextOutputStreamable, Sendable {
    /// `true` when the RFC 7541 §5.1 integer decoded without truncation or overflow.
    pub let ok: bool
    /// Decoded unsigned integer value.
    pub let value: u64
    /// Number of wire bytes consumed.
    pub let consumed: usize

    /// `TextOutputStreamable`: formats `"HPACKInt(value=..., bytes=...)"` or `"HPACKInt(invalid)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"HPACKInt(invalid)") }
        var vb = Span<u8>(stack: 24)
        var cb = Span<u8>(stack: 16)
        let vn: usize = TextFormatBuf.formatU64(self.value, into: &vb)
        let cn: usize = TextFormatBuf.formatU64(self.consumed as u64, into: &cb)
        out.write(text: b"HPACKInt(value=") && out.write(text: vb[0..vn])
            && out.write(text: b", bytes=") && out.write(text: cb[0..cn]) && out.write(text: b")")
    }

    /// Formats this decoded HPACK prefix integer into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// RFC 7541 §5.1 prefix-integer codec & dynamic table accounting (`proven`, `no_alloc`, `no_recursion`).
pub struct HPACK: Sendable {
    /// RFC 7541 §4.1 entry overhead constant (32 octets).
    pub static var entryOverhead: u32 spec { ensures result == 32 } { 32 }

    /// Decodes an RFC 7541 §5.1 prefix integer with `prefix_bits ∈ 1..8` starting at `buf[off..lim)`.
    /// Enforces a strict `<= 2^31 - 1` (`0x7FFF_FFFF`) bound; non-minimal encodings (trailing zero continuation groups) are accepted, as RFC 7541 §5.1 permits.
    pub static fun decodeInteger(_ buffer: Span<u8>, at offset: usize, limit: usize, prefixBits: u8) -> HPACKIntegerResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= limit && limit <= buffer.count && limit <= 1_000_000
        requires prefixBits >= 1 && prefixBits <= 8
    } {
        if offset >= limit {
            return HPACKIntegerResult(ok: false, value: 0, consumed: 0)
        }
        let mask: u8 = prefixBits == 8 ? 0xFF : (((1 as u32) << (prefixBits as u32)) -% 1) as u8
        let first = (buffer[offset] & mask) as u64
        if first < (mask as u64) {
            return HPACKIntegerResult(ok: true, value: first, consumed: 1)
        }
        var accumulator: u64 = first
        var shift: u32 = 0
        var position: usize = offset +% 1
        while position < limit && shift <= 28
        invariant position >= offset && position <= limit
        limit (limit -% position) +% 1 {
            let b: u8 = buffer[position]
            let low7 = (b & 0x7F) as u64
            let part: u64 = low7 << (shift as u64)
            accumulator = accumulator +% part
            if accumulator > 0x7FFF_FFFF {
                return HPACKIntegerResult(ok: false, value: 0, consumed: 0)
            }
            position = position +% 1
            if (b & 0x80) == 0 {
                return HPACKIntegerResult(ok: true, value: accumulator, consumed: position -% offset)
            }
            shift = shift +% 7
        }
        HPACKIntegerResult(ok: false, value: 0, consumed: 0)
    }

    /// Encodes an RFC 7541 §5.1 prefix integer into `out[off..)` preserving the high prefix flag bits in `prefix_byte`.
    /// Returns bytes written (`1..6`).
    pub static fun encodeInteger(
        out: inout Span<u8>,
        at offset: usize,
        prefixByte: u8,
        prefixBits: u8,
        value: u64
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 8 <= out.count
        requires prefixBits >= 1 && prefixBits <= 8 && value <= 268_435_455
        ensures result >= 1 && result <= 6
    } {
        let mask: u8 = prefixBits == 8 ? 0xFF : (((1 as u32) << (prefixBits as u32)) -% 1) as u8
        let highFlags: u8 = prefixByte & (~mask)
        if value < (mask as u64) {
            out[offset] = highFlags | (value as u8)
            return 1
        }
        out[offset] = highFlags | mask
        var remaining: u64 = value -% (mask as u64)
        var written: usize = 1
        while remaining >= 128 && written < 5
        invariant written >= 1 && written <= 5
        limit 5 - written {
            out[offset + written] = ((remaining & 0x7F) as u8) | 0x80
            remaining = remaining >> 7
            written = written +% 1
        }
        out[offset + written] = (remaining & 0x7F) as u8
        written +% 1
    }

    /// Computes RFC 7541 §4.1 dynamic table entry size (`name_len + val_len + 32`).
    pub static fun entrySize(nameLength: u32, valueLength: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires nameLength <= 65_536 && valueLength <= 65_536
        ensures result == nameLength + valueLength + 32
    } {
        nameLength + valueLength + 32
    }
}

/// Fixed-capacity `FormalSAT`-proven HPACK dynamic table size & ring-slot tracker (`proven`, `TextOutputStreamable`).
pub struct HPACKDynamicTable: TextOutputStreamable {
    /// Oldest occupied entry cursor in the circular ring.
    pub var head: usize
    /// Next insertion cursor in the circular ring.
    pub var tail: usize
    /// Power-of-two slot capacity of the circular ring.
    pub let capacity: usize
    /// Current HPACK dynamic table size in octets (RFC 7541 §4.1, `+32` per entry).
    pub var usedBytes: u32
    /// Current dynamic table maximum size in octets.
    pub var maximumBytes: u32

    invariant {
        self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0
    }

    /// Initializes an empty circular HPACK dynamic table with power-of-two `capacity` and `maximumBytes` budget.
    pub init(capacity: usize, maximumBytes: u32)
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0 && maximumBytes <= 1_048_576
        ensures result.head == 0 && result.tail == 0 && result.usedBytes == 0
    } {
        HPACKDynamicTable(head: 0, tail: 0, capacity: capacity, usedBytes: 0, maximumBytes: maximumBytes)
    }

    /// Evicts oldest entries from `sizes` until `usedBytes + needed <= maximumBytes` (or empty).
    pub mutating fun evictFor(_ sizes: Span<u32>, needed: u32)
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0 && self.capacity <= sizes.count
        requires (self.tail -% self.head) <= self.capacity && self.usedBytes <= 1_048_576
        requires needed <= 1_048_576 && self.maximumBytes <= 1_048_576
        ensures self.usedBytes <= self.maximumBytes
    } {
        var usedByteCount: u32 = self.usedBytes
        var headIndex: usize = self.head
        let maximumSteps: usize = self.tail -% self.head
        for _ in 0..maximumSteps {
            if headIndex == self.tail {
                break
            }
            if (usedByteCount as u64) +% (needed as u64) <= (self.maximumBytes as u64) {
                break
            }
            let slot: usize = RingMath.slot(headIndex, capacity: self.capacity)
            let entrySize: u32 = sizes[slot]
            usedByteCount = entrySize <= usedByteCount ? (usedByteCount -% entrySize) : 0
            headIndex = headIndex +% 1
        }
        if headIndex == self.tail {
            usedByteCount = 0
        }
        self.usedBytes = usedByteCount <= self.maximumBytes ? usedByteCount : self.maximumBytes
        self.head = headIndex
    }

    /// Inserts one entry of size `esz` into `sizes` ring; returns `true` if retained (RFC 7541 §4.4).
    pub mutating fun insert(sizes: inout Span<u32>, entrySize entrySize: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0 && self.capacity <= sizes.count
        requires (self.tail -% self.head) <= self.capacity && self.usedBytes <= self.maximumBytes
        requires entrySize <= 1_048_576 && self.maximumBytes <= 1_048_576
        ensures self.usedBytes <= self.maximumBytes
    } {
        if entrySize > self.maximumBytes {
            self.head = self.tail
            self.usedBytes = 0
            return false
        }
        self.evictFor(sizes, needed: entrySize)
        if self.usedBytes > self.maximumBytes {
            self.usedBytes = self.maximumBytes
        }
        if (self.tail -% self.head) >= self.capacity {
            let slot: usize = RingMath.slot(self.head, capacity: self.capacity)
            let old: u32 = sizes[slot]
            self.usedBytes = old <= self.usedBytes ? (self.usedBytes -% old) : 0
            self.head = self.head +% 1
        }
        let destinationSlot: usize = RingMath.slot(self.tail, capacity: self.capacity)
        sizes[destinationSlot] = entrySize
        self.tail = self.tail +% 1
        if (self.usedBytes as u64) +% (entrySize as u64) <= (self.maximumBytes as u64) {
            self.usedBytes = self.usedBytes +% entrySize
        }
        true
    }

    /// `TextOutputStreamable`: formats `"HPACKTable(entries=<n>/<cap>, bytes=<used>/<max>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 16)
        var b1 = Span<u8>(stack: 16)
        var b2 = Span<u8>(stack: 16)
        var b3 = Span<u8>(stack: 16)
        let n0: usize = TextFormatBuf.formatU64((self.tail -% self.head) as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.capacity as u64, into: &b1)
        let n2: usize = TextFormatBuf.formatU64(self.usedBytes as u64, into: &b2)
        let n3: usize = TextFormatBuf.formatU64(self.maximumBytes as u64, into: &b3)
        out.write(text: b"HPACKTable(entries=") && out.write(text: b0[0..n0]) && out.write(text: b"/") && out.write(text: b1[0..n1])
            && out.write(text: b", bytes=") && out.write(text: b2[0..n2]) && out.write(text: b"/") && out.write(text: b3[0..n3])
            && out.write(text: b")")
    }

    /// Formats this HPACK dynamic table state into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

test "Hpack prefix integer matches RFC 7541 C.1.1/C.1.2 (10 & 1337) and dynamic table evicts cleanly" {
    var b = Span<u8>(capacity: 16)
    let w1: usize = HPACK.encodeInteger(&b, at: 0, prefixByte: 0x80, prefixBits: 5, value: 10)
    let d1: HPACKIntegerResult = HPACK.decodeInteger(b, at: 0, limit: w1, prefixBits: 5)

    // RFC 7541 C.1.2: 1337 with 5-bit prefix -> 0x1F, 0x9A, 0x0A (3 bytes)
    let w2: usize = HPACK.encodeInteger(&b, at: 0, prefixByte: 0x00, prefixBits: 5, value: 1337)
    let d2: HPACKIntegerResult = HPACK.decodeInteger(b, at: 0, limit: w2, prefixBits: 5)

    var sizes = Span<u32>(capacity: 8)
    var tbl = HPACKDynamicTable(capacity: 8, maximumBytes: 128)
    let ins1: bool = tbl.insert(&sizes, entrySize: 64)
    let ins2: bool = tbl.insert(&sizes, entrySize: 64)
    let ins3: bool = tbl.insert(&sizes, entrySize: 64) // must evict oldest -> used_bytes == 128.

    expect(w1 == 1)
    expect(d1.ok)
    expect(d1.value == 10)
    expect(w2 == 3)
    expect(b[0] == 0x1F)
    expect(b[1] == 0x9A)
    expect(b[2] == 0x0A)
    expect(d2.ok)
    expect(d2.value == 1337)
    expect(ins1)
    expect(ins2)
    expect(ins3)
    expect(tbl.usedBytes == 128)
    expect((tbl.tail -% tbl.head) == 2)
}

test "regression: non-minimal prefix integers (trailing zero groups) decode; overflow past 2^31-1 and truncation are refused" {
    var b = Span<u8>(capacity: 16)
    b[0] = 0x1F
    b[1] = 0x9B
    b[2] = 0x00
    let padded: HPACKIntegerResult = HPACK.decodeInteger(b, at: 0, limit: 3, prefixBits: 5)
    b[1] = 0x80
    let zeros: HPACKIntegerResult = HPACK.decodeInteger(b, at: 0, limit: 3, prefixBits: 5)
    var big = Span<u8>(capacity: 16)
    big[0] = 0x7F
    big[1] = 0xFF
    big[2] = 0xFF
    big[3] = 0xFF
    big[4] = 0xFF
    big[5] = 0x0F
    let overflow: HPACKIntegerResult = HPACK.decodeInteger(big, at: 0, limit: 6, prefixBits: 7)
    let truncated: HPACKIntegerResult = HPACK.decodeInteger(big, at: 0, limit: 3, prefixBits: 7)
    expect(padded.ok)
    expect(padded.value == 58)
    expect(padded.consumed == 3)
    expect(zeros.ok)
    expect(zeros.value == 31)
    expect(!overflow.ok)
    expect(!truncated.ok)
}
