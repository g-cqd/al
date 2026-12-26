/// `al.std.text.interner` — Zero-allocation open-addressed FNV-1a string interner (`proven`,
/// `no_alloc`, `no_recursion`) mapping UTF-8 byte spans into dense `u32` symbol IDs over
/// caller-owned arena/slot spans, providing `AemiInterner` parity.
///
/// ```al
/// let a: Span<u8> = "hello"
/// let b: Span<u8> = "world"
/// expect(StringInterner.hashBytes(a, length: a.count) != StringInterner.hashBytes(b, length: b.count))
/// ```
proven mod al.std.text.interner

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

    /// Computes FNV-1a 64-bit hash of all bytes in `src` (slice-first convenience).
    pub static fun hashSpan(_ src: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000 } {
        StringInterner.hashBytes(src, length: src.count)
    }

    /// Computes FNV-1a 64-bit hash of `src[0..length)`.
    pub static fun hashBytes(_ src: Span<u8>, length: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
    } {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..length {
            h = (h ^ (src[i] as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Returns `true` iff `pool[entry.offset .. entry.offset + entry.length)` equals `src[0..length)`.
    private static fun equalsEntry(_ pool: Span<u8>, _ entry: InternedSpan, _ src: Span<u8>, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
    } {
        let eOff = entry.offset as usize
        let eLen = entry.length as usize
        if eLen != length || eOff +% eLen > pool.count {
            return false
        }
        for i in 0..length {
            if pool[eOff +% i] != src[i] {
                return false
            }
        }
        true
    }

    /// Looks up `src[0..length)` without mutating the interner, returning its `u32` `SymbolId` or `invalidId`.
    pub static fun lookup(
        _ pool: Span<u8>,
        _ entries: Span<InternedSpan>,
        _ buckets: Span<u32>,
        _ src: Span<u8>,
        length: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000 && buckets.count <= 1_000_000
    } {
        if buckets.count == 0 {
            return StringInterner.invalidId
        }
        let h: u64 = StringInterner.hashBytes(src, length: length)
        let cap: usize = buckets.count
        var slot: usize = (h as usize) % cap
        for _ in 0..cap invariant slot < cap {
            let stored: u32 = buckets[slot]
            if stored == 0 {
                return StringInterner.invalidId
            }
            let id = (stored -% 1) as usize
            if id < entries.count && entries[id].hash == h && StringInterner.equalsEntry(pool, entries[id], src, length: length) {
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
        length: usize,
        hash: u64
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000 && meta.count >= 2
    } {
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

    /// Interns `src[0..length)`, returning its existing `SymbolId` if already present or inserting it
    /// into `pool`, `entries`, and `buckets`. Fails closed with `invalidId` on capacity exhaustion.
    pub static fun intern(
        pool: inout Span<u8>,
        entries: inout Span<InternedSpan>,
        buckets: inout Span<u32>,
        meta: inout Span<usize>,
        _ src: Span<u8>,
        length: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000 && buckets.count <= 1_000_000 && meta.count >= 2
    } {
        if buckets.count == 0 {
            return StringInterner.invalidId
        }
        let h: u64 = StringInterner.hashBytes(src, length: length)
        let cap: usize = buckets.count
        var slot: usize = (h as usize) % cap
        for _ in 0..cap invariant slot < cap {
            let stored: u32 = buckets[slot]
            if stored == 0 {
                let newId: u32 = StringInterner.insertAtSlot(&pool, &entries, &meta, src, length: length, hash: h)
                if newId != StringInterner.invalidId {
                    buckets[slot] = newId +% 1
                }
                return newId
            }
            let id = (stored -% 1) as usize
            if id < entries.count && entries[id].hash == h && StringInterner.equalsEntry(pool, entries[id], src, length: length) {
                return id as u32
            }
            slot = (slot +% 1) % cap
        }
        StringInterner.invalidId
    }
    /// Slice-first lookup for all bytes in `src`, returning its `u32` `SymbolId` or `invalidId`.
    pub static fun lookupSpan(
        _ pool: Span<u8>, _ entries: Span<InternedSpan>, _ buckets: Span<u32>, _ src: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000 && buckets.count <= 1_000_000 } {
        StringInterner.lookup(pool, entries, buckets, src, length: src.count)
    }

    /// Slice-first intern for all bytes in `src`, deduplicating or inserting into `pool`/`entries`/`buckets`.
    pub static fun internSpan(
        pool: inout Span<u8>, entries: inout Span<InternedSpan>, buckets: inout Span<u32>,
        meta: inout Span<usize>, _ src: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000 && buckets.count <= 1_000_000 && meta.count >= 2 } {
        StringInterner.intern(&pool, &entries, &buckets, &meta, src, length: src.count)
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
        let idA1: u32 = StringInterner.internSpan(&pool, &entries, &buckets, &meta, sA)
        let idB: u32 = StringInterner.internSpan(&pool, &entries, &buckets, &meta, sB)
        let idA2: u32 = StringInterner.internSpan(&pool, &entries, &buckets, &meta, sA)
        expect(idA1 == 0 && idB == 1 && idA2 == 0)
        expect(meta[1] == 2 && meta[0] == 9)
        expect(StringInterner.lookupSpan(pool, entries, buckets, sB) == 1)
        expect(StringInterner.lookupSpan(pool, entries, buckets, sMissing) == StringInterner.invalidId)
        expect(StringInterner.hashSpan(sA) != StringInterner.hashSpan(sB))
    }
}
