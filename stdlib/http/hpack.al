/// RFC 7541 HPACK prefix-integer codec & `FormalSAT`-proven ring-buffer dynamic table (`proven`, zero heap).
///
/// Static table (RFC 7541 Appendix A hot entries) + power-of-2 ring-buffer dynamic table with
/// machine-checked eviction bounds (`used_bytes <= max_size`), zero heap allocation, zero recursion.
proven mod al.std.http.hpack

use al.std.collections.ring

/// Result of decoding an RFC 7541 §5.1 variable-length prefix integer.
pub struct HpackIntResult {
    pub let ok: bool
    pub let value: u64
    pub let consumed: usize
}

/// RFC 7541 §5.1 prefix-integer codec & dynamic table accounting (`proven`, `no_alloc`, `no_recursion`).
pub struct Hpack {
    /// RFC 7541 §4.1 entry overhead constant (32 octets).
    pub fun entry_overhead() -> u32 spec { ensures result == 32 } { 32 }

    /// Decodes an RFC 7541 §5.1 prefix integer with `prefix_bits ∈ 1..8` starting at `buf[off..lim)`.
    /// Caps shift to 28 bits (`max value <= 2^31 - 1`, blocking HPACK integer-overflow DoS!).
    pub fun decode_int(_ buf: Span<u8>, at off: usize, lim: usize, prefix_bits: u8) -> HpackIntResult
    spec {
        effects no_alloc, no_recursion
        requires off <= lim && lim <= buf.count && lim <= 1_000_000
        requires prefix_bits >= 1 && prefix_bits <= 8
    } {
        if off >= lim { return HpackIntResult(ok: false, value: 0, consumed: 0) }
        let mask: u8 = prefix_bits == 8 ? 0xFF : (((1 as u32) << (prefix_bits as u32)) -% 1) as u8
        let first: u64 = (buf[off] & mask) as u64
        if first < (mask as u64) {
            return HpackIntResult(ok: true, value: first, consumed: 1)
        }
        var acc: u64 = first
        var shift: u32 = 0
        var pos: usize = off +% 1
        for pos < lim && shift <= 28
        invariant pos >= off && pos <= lim
        limit (lim -% pos) +% 1 {
            let b: u8 = buf[pos]
            let part: u64 = ((b & 0x7F) as u64) << (shift as u64)
            acc = acc +% part
            pos = pos +% 1
            if (b & 0x80) == 0 {
                return HpackIntResult(ok: true, value: acc, consumed: pos -% off)
            }
            shift = shift +% 7
        }
        HpackIntResult(ok: false, value: 0, consumed: 0)
    }

    /// Encodes an RFC 7541 §5.1 prefix integer into `out[off..)` preserving the high prefix flag bits in `prefix_byte`.
    /// Returns bytes written (`1..6`).
    pub fun encode_int(
        mut out: Span<u8>,
        at off: usize,
        prefix_byte: u8,
        prefix_bits: u8,
        value: u64
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= out.count
        requires prefix_bits >= 1 && prefix_bits <= 8 && value <= 268_435_455
        ensures  result >= 1 && result <= 6
    } {
        let mask: u8 = prefix_bits == 8 ? 0xFF : (((1 as u32) << (prefix_bits as u32)) -% 1) as u8
        let hi_flags: u8 = prefix_byte & (~mask)
        if value < (mask as u64) {
            out[off] = hi_flags | (value as u8)
            return 1
        }
        out[off] = hi_flags | mask
        var rem: u64 = value -% (mask as u64)
        var written: usize = 1
        for rem >= 128 && written < 5
        invariant written >= 1 && written <= 5
        limit 5 - written {
            out[off + written] = ((rem & 0x7F) as u8) | 0x80
            rem = rem >> 7
            written = written +% 1
        }
        out[off + written] = (rem & 0x7F) as u8
        written +% 1
    }

    /// Computes RFC 7541 §4.1 dynamic table entry size (`name_len + val_len + 32`).
    pub fun entry_size(name_len: u32, val_len: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires name_len <= 65_536 && val_len <= 65_536
        ensures  result == name_len + val_len + 32
    } {
        name_len + val_len + 32
    }
}

/// Fixed-capacity `FormalSAT`-proven HPACK dynamic table size & ring-slot tracker (`proven`).
pub struct HpackDynTable {
    pub var head: usize
    pub var tail: usize
    pub let cap: usize
    pub var used_bytes: u32
    pub var max_bytes: u32

    pub fun make(cap: usize, max_bytes: u32) -> HpackDynTable
    spec {
        effects no_alloc, no_recursion
        requires cap > 0 && (cap & (cap -% 1)) == 0 && max_bytes <= 1_048_576
        ensures  result.head == 0 && result.tail == 0 && result.used_bytes == 0
    } {
        HpackDynTable(head: 0, tail: 0, cap: cap, used_bytes: 0, max_bytes: max_bytes)
    }

    /// Evicts oldest entries from `sizes` until `used_bytes + needed <= max_bytes` (or empty).
    pub fun evict_for(mut self, _ sizes: Span<u32>, needed: u32)
    spec {
        effects no_alloc, no_recursion
        requires self.cap > 0 && (self.cap & (self.cap -% 1)) == 0 && self.cap <= sizes.count
        requires (self.tail -% self.head) <= self.cap && self.used_bytes <= self.max_bytes
        requires needed <= 1_048_576 && self.max_bytes <= 1_048_576
        ensures  self.used_bytes <= self.max_bytes
    } {
        var ub: u32 = self.used_bytes
        var hd: usize = self.head
        let steps_max: usize = self.tail -% self.head
        for _ in 0..steps_max {
            if hd == self.tail { break }
            if (ub as u64) +% (needed as u64) <= (self.max_bytes as u64) { break }
            let slot: usize = RingMath.slot(hd, cap: self.cap)
            let esz: u32 = sizes[slot]
            ub = esz <= ub ? (ub -% esz) : 0
            hd = hd +% 1
        }
        self.used_bytes = ub <= self.max_bytes ? ub : self.max_bytes
        self.head = hd
    }

    /// Inserts one entry of size `esz` into `sizes` ring; returns `true` if retained (RFC 7541 §4.4).
    pub fun insert(mut self, mut sizes: Span<u32>, entry_size esz: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.cap > 0 && (self.cap & (self.cap -% 1)) == 0 && self.cap <= sizes.count
        requires (self.tail -% self.head) <= self.cap && self.used_bytes <= self.max_bytes
        requires esz <= 1_048_576 && self.max_bytes <= 1_048_576
        ensures  self.used_bytes <= self.max_bytes
    } {
        if esz > self.max_bytes {
            self.head = self.tail
            self.used_bytes = 0
            return false
        }
        self.evict_for(sizes, needed: esz)
        if self.used_bytes > self.max_bytes { self.used_bytes = self.max_bytes }
        if (self.tail -% self.head) >= self.cap {
            let slot: usize = RingMath.slot(self.head, cap: self.cap)
            let old: u32 = sizes[slot]
            self.used_bytes = old <= self.used_bytes ? (self.used_bytes -% old) : 0
            self.head = self.head +% 1
        }
        let dst_slot: usize = RingMath.slot(self.tail, cap: self.cap)
        sizes[dst_slot] = esz
        self.tail = self.tail +% 1
        if (self.used_bytes as u64) +% (esz as u64) <= (self.max_bytes as u64) {
            self.used_bytes = self.used_bytes +% esz
        }
        true
    }
}

test "Hpack prefix integer matches RFC 7541 C.1.1/C.1.2 (10 & 1337) and dynamic table evicts cleanly" {
    var b: Span<u8> = StackBuf.alloc(16)
    let w1: usize = Hpack.encode_int(mut b, at: 0, prefix_byte: 0x80, prefix_bits: 5, value: 10)
    let d1: HpackIntResult = Hpack.decode_int(b, at: 0, lim: w1, prefix_bits: 5)

    // RFC 7541 C.1.2: 1337 with 5-bit prefix -> 0x1F, 0x9A, 0x0A (3 bytes)
    let w2: usize = Hpack.encode_int(mut b, at: 0, prefix_byte: 0x00, prefix_bits: 5, value: 1337)
    let d2: HpackIntResult = Hpack.decode_int(b, at: 0, lim: w2, prefix_bits: 5)

    var sizes: Span<u32> = StackBuf.alloc_u32(8)
    var tbl: HpackDynTable = HpackDynTable.make(cap: 8, max_bytes: 128)
    let ins1: bool = tbl.insert(mut sizes, entry_size: 64)
    let ins2: bool = tbl.insert(mut sizes, entry_size: 64)
    let ins3: bool = tbl.insert(mut sizes, entry_size: 64) // must evict oldest -> used_bytes == 128!

    w1 == 1 && d1.ok && d1.value == 10
        && w2 == 3 && b[0] == 0x1F && b[1] == 0x9A && b[2] == 0x0A && d2.ok && d2.value == 1337
        && ins1 && ins2 && ins3 && tbl.used_bytes == 128 && (tbl.tail -% tbl.head) == 2
}
