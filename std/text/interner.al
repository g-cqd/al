/// `al.std.text.interner` — Zero-allocation open-addressed FNV-1a string interner (`proven`,
/// `no_alloc`, `no_recursion`) mapping UTF-8 byte spans into dense `u32` symbol IDs over
/// caller-owned arena/slot spans, providing `AemiInterner` parity.
///
/// ```al
/// let a: Span<u8> = "hello"
/// let b: Span<u8> = "world"
/// expect(StringInterner.hashBytes(a) != StringInterner.hashBytes(b))
/// ```
proven mod al.std.text.interner

use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Metadata for one interned string stored inside a caller-owned byte arena (`u64`-packed or struct).
pub struct InternedSpan: Sendable {
    /// Byte offset inside the interner's byte pool.
    pub let offset: u32
    /// Byte length of the interned string.
    pub let length: u32
    /// FNV-1a 64-bit hash of the interned bytes.
    pub let hash: u64
}

/// Zero-allocation open-addressed string interner (`proven`, `no_alloc`, `no_recursion`).
/// Caller provides:
/// - `pool: Span<u8>` (contiguous UTF-8 byte arena)
/// - `entries: Span<InternedSpan>` (dense symbol table indexed by `SymbolId`)
/// - `buckets: Span<u32>` (power-of-two hash table storing `SymbolId + 1`, `0 = empty`)
/// - `meta: Span<usize>` (`[0] = poolUsed`, `[1] = symbolCount`).
pub struct StringInterner: Sendable {
    /// Sentinel returned when the pool, symbol table, or hash table is exhausted.
    pub static let invalidId: u32 = 0xFFFF_FFFF

    /// Computes FNV-1a 64-bit hash of `src`.
    pub static fun hashBytes(_ src: Span<u8>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000
    } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..src.count {
            h = (h ^ (src[i] as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Returns `true` iff `pool[entry.offset .. entry.offset + entry.length)` equals `src`.
    private static fun equalsEntry(_ pool: Span<u8>, _ entry: InternedSpan, _ src: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000
    } {
        let eOff = entry.offset as usize
        let eLen = entry.length as usize
        if eLen != src.count || eOff +% eLen > pool.count {
            return false
        }
        for i in 0..src.count {
            if pool[eOff +% i] != src[i] {
                return false
            }
        }
        true
    }

    /// Looks up `src` without mutating the interner, returning its `u32` `SymbolId` or `invalidId`.
    pub static fun lookup(
        _ pool: Span<u8>,
        _ entries: Span<InternedSpan>,
        _ buckets: Span<u32>,
        _ src: Span<u8>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000 && buckets.count <= 1_000_000
    } {
        if buckets.count == 0 {
            return StringInterner.invalidId
        }
        let h: u64 = StringInterner.hashBytes(src)
        let cap: usize = buckets.count
        var slot: usize = (h as usize) % cap
        for _ in 0..cap invariant slot < cap {
            let stored: u32 = buckets[slot]
            if stored == 0 {
                return StringInterner.invalidId
            }
            let id = (stored -% 1) as usize
            if id < entries.count && entries[id].hash == h && StringInterner.equalsEntry(pool, entries[id], src) {
                return id as u32
            }
            slot = (slot +% 1) % cap
        }
        StringInterner.invalidId
    }

    /// Inserts a new interned string at empty hash slot `slot`, returning its `SymbolId` or `invalidId`.
    private static fun insertAtSlot(
        pool: inout Span<u8>,
        entries: inout Span<InternedSpan>,
        meta: inout Span<usize>,
        _ src: Span<u8>,
        hash: u64
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000 && meta.count >= 2
    } {
        let length: usize = src.count
        let poolUsed: usize = meta[0]
        let symCount: usize = meta[1]
        if symCount >= entries.count || poolUsed +% length > pool.count {
            return StringInterner.invalidId
        }
        for i in 0..length {
            pool[poolUsed +% i] = src[i]
        }
        entries[symCount] = InternedSpan(offset: poolUsed as u32, length: length as u32, hash: hash)
        meta[0] = poolUsed +% length
        meta[1] = symCount +% 1
        symCount as u32
    }

    /// Interns `src`, returning its existing `SymbolId` if already present or inserting it
    /// into `pool`, `entries`, and `buckets`. Fails closed with `invalidId` on capacity exhaustion.
    pub static fun intern(
        pool: inout Span<u8>,
        entries: inout Span<InternedSpan>,
        buckets: inout Span<u32>,
        meta: inout Span<usize>,
        _ src: Span<u8>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000 && buckets.count <= 1_000_000 && meta.count >= 2
    } {
        if buckets.count == 0 {
            return StringInterner.invalidId
        }
        let h: u64 = StringInterner.hashBytes(src)
        let cap: usize = buckets.count
        var slot: usize = (h as usize) % cap
        for _ in 0..cap invariant slot < cap {
            let stored: u32 = buckets[slot]
            if stored == 0 {
                let newId: u32 = StringInterner.insertAtSlot(&pool, &entries, &meta, src, hash: h)
                if newId != StringInterner.invalidId {
                    buckets[slot] = newId +% 1
                }
                return newId
            }
            let id = (stored -% 1) as usize
            if id < entries.count && entries[id].hash == h && StringInterner.equalsEntry(pool, entries[id], src) {
                return id as u32
            }
            slot = (slot +% 1) % cap
        }
        StringInterner.invalidId
    }

    /// Zero-copy `Substring` resolution of interned `id` inside `(pool, entries)` (`.empty` on invalid ID).
    pub static fun slice(_ pool: Span<u8>, _ entries: Span<InternedSpan>, _ id: u32) -> Substring
    spec { effects no_alloc, no_recursion } {
        let idx = id as usize
        if id == StringInterner.invalidId || idx >= entries.count { return Substring.empty }
        let e: InternedSpan = entries[idx]
        let off = e.offset as usize
        let len = e.length as usize
        if off > pool.count || len > pool.count -% off { return Substring.empty }
        Substring.fromRange(pool, from: off, to: off +% len)
    }

    /// Streams `"StringInterner(count=<n>, bytes=<b>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub static fun writeSummary(to stream: inout some TextOutputStream, _ meta: Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires meta.count >= 2 } {
        TextStreamFmt.writeText(to: &stream, b"StringInterner(count=")
            && TextStreamFmt.writeU64(to: &stream, meta[1] as u64)
            && TextStreamFmt.writeText(to: &stream, b", bytes=")
            && TextStreamFmt.writeU64(to: &stream, meta[0] as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"StringInterner(count=<n>, bytes=<b>)"` into an owned `String` (`0` leaks).
    pub static fun summaryString(_ meta: Span<usize>) -> String
    spec { requires meta.count >= 2 } {
        var s = String(capacity: 44)
        _ = StringInterner.writeSummary(to: &s, meta)
        s
    }
}

suite "al.std.text.interner — Zero-Alloc Open-Addressed StringInterner" {
    test "deduplicates repeated strings, assigns dense SymbolIds & resolves back to pool slices" {
        var pool = Span<u8>(stack: 128)
        var entries = Span<InternedSpan>(stack: 16)
        var buckets = Span<u32>(stack: 32)
        for i in 0..32 {
            buckets[i] = 0
        }
        var meta = Span<usize>(stack: 2)
        meta[0] = 0
        meta[1] = 0

        let sA: Span<u8> = "alpha"
        let sB: Span<u8> = "beta"
        let sMissing: Span<u8> = "gamma"
        let idA1: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, sA)
        let idB: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, sB)
        let idA2: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, sA)
        expect(idA1 == 0 && idB == 1 && idA2 == 0)
        expect(meta[1] == 2 && meta[0] == 9)
        expect(StringInterner.lookup(pool, entries, buckets, sB) == 1)
        expect(StringInterner.lookup(pool, entries, buckets, sMissing) == StringInterner.invalidId)
        expect(StringInterner.hashBytes(sA) != StringInterner.hashBytes(sB))
    }
}
