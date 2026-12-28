/// Core value and resource protocols (`Equatable`, `Comparable`, `Hashable`, `Releasable`) and the
/// keyed streaming SipHash-1-3 `Hasher`.
///
/// Any struct or enum conforming to `Equatable` or `Comparable` automatically unlocks idiomatic infix
/// operators (`==`, `!=`, `<`, `<=`, `>`, `>=`) with zero dynamic dispatch overhead. Conforming to
/// `Hashable` via `hash(into hasher: inout Hasher)` feeds fields into `Dictionary<K, V>`'s
/// OS-keyed SipHash-1-3 stream for HashDoS-resistant O(1) lookups.
///
/// ```al
/// var h1 = Hasher(k0: 1, k1: 2)
/// h1.combineU64(42)
/// var h2 = Hasher(k0: 1, k1: 2)
/// h2.combineU64(42)
/// expect(h1.finalize() == h2.finalize())
/// ```
proven mod al.std.core.ops

use al.std.crypto.siphash

/// Keyed streaming SipHash-1-3 hasher (Swift `Hasher` / Rust `SipHasher13` model).
///
/// Buffers partial bytes into 64-bit little-endian words and absorbs them with 1 compression round
/// per word and 3 finalization rounds, matching `SipHash.hash13` bit-for-bit with zero heap allocation.
pub struct Hasher: Sendable, StreamingHasher {
    var v0: u64
    var v1: u64
    var v2: u64
    var v3: u64
    var pending: u64
    var pendingBytes: u32
    var totalBytes: u64

    /// Creates a `Hasher` keyed with the 128-bit key `(k0, k1)`.
    pub init(k0: u64, k1: u64)
    spec {
        effects no_alloc, no_recursion
        ensures result.pending == 0 && result.pendingBytes == 0 && result.totalBytes == 0
    } {
        Hasher(
            v0: k0 ^ 0x736f6d6570736575,
            v1: k1 ^ 0x646f72616e646f6d,
            v2: k0 ^ 0x6c7967656e657261,
            v3: k1 ^ 0x7465646279746573,
            pending: 0,
            pendingBytes: 0,
            totalBytes: 0
        )
    }

    private static fun rotl64(_ x: u64, _ n: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n < 64
    } {
        (x << n) | (x >> (64 - n))
    }

    private mutating fun sipRound()
    spec {
        effects no_alloc, no_recursion
    } {
        self.v0 +%= self.v1
        self.v1 = Hasher.rotl64(self.v1, 13)
        self.v1 ^= self.v0
        self.v0 = Hasher.rotl64(self.v0, 32)
        self.v2 +%= self.v3
        self.v3 = Hasher.rotl64(self.v3, 16)
        self.v3 ^= self.v2
        self.v0 +%= self.v3
        self.v3 = Hasher.rotl64(self.v3, 21)
        self.v3 ^= self.v0
        self.v2 +%= self.v1
        self.v1 = Hasher.rotl64(self.v1, 17)
        self.v1 ^= self.v2
        self.v2 = Hasher.rotl64(self.v2, 32)
    }

    private mutating fun absorbWord(_ word: u64)
    spec {
        effects no_alloc, no_recursion
    } {
        self.v3 ^= word
        self.sipRound()
        self.v0 ^= word
    }

    /// Feeds a single byte (`u8`) into the SipHash-1-3 stream.
    pub mutating fun combineU8(_ value: u8)
    spec {
        effects no_alloc, no_recursion
    } {
        let count: u32 = self.pendingBytes & 7
        let shift: u64 = (count as u64) * 8
        self.pending = self.pending | ((value as u64) << shift)
        let nextCount: u32 = count + 1
        self.totalBytes +%= 1
        if nextCount == 8 {
            let word: u64 = self.pending
            self.absorbWord(word)
            self.pending = 0
            self.pendingBytes = 0
        } else {
            self.pendingBytes = nextCount
        }
    }

    /// Feeds an 8-byte little-endian `u64` word into the SipHash-1-3 stream.
    pub mutating fun combineU64(_ value: u64)
    spec {
        effects no_alloc, no_recursion
    } {
        let count: u32 = self.pendingBytes & 7
        if count == 0 {
            self.absorbWord(value)
            self.totalBytes +%= 8
            return
        }
        let shift: u64 = (count as u64) * 8
        let word: u64 = self.pending | (value << shift)
        self.absorbWord(word)
        self.pending = value >> (64 - shift)
        self.totalBytes +%= 8
    }

    /// Feeds a signed 64-bit integer into the hash stream.
    pub mutating fun combineI64(_ value: i64)
    spec {
        effects no_alloc, no_recursion
    } {
        self.combineU64(value as u64)
    }

    /// Feeds an unsigned 32-bit integer into the hash stream.
    pub mutating fun combineU32(_ value: u32)
    spec {
        effects no_alloc, no_recursion
    } {
        self.combineU64(value as u64)
    }

    /// Feeds a signed 32-bit integer into the hash stream.
    pub mutating fun combineI32(_ value: i32)
    spec {
        effects no_alloc, no_recursion
    } {
        self.combineU64((value as i64) as u64)
    }

    /// Feeds a `usize` integer into the hash stream.
    pub mutating fun combineUsize(_ value: usize)
    spec {
        effects no_alloc, no_recursion
    } {
        self.combineU64(value as u64)
    }

    /// Feeds a `bool` into the hash stream.
    pub mutating fun combineBool(_ value: bool)
    spec {
        effects no_alloc, no_recursion
    } {
        self.combineU8(value ? 1 : 0)
    }

    /// Feeds `bytes[0..bytes.count]` into the hash stream with a length prefix so adjacent spans
    /// (e.g. `("ab", "c")` vs `("a", "bc")`) produce distinct hashes.
    pub mutating fun combineBytes(_ bytes: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires bytes.count <= 1_000_000_000
    } {
        self.combineU64(bytes.count as u64)
        self.combineRawBytes(bytes)
    }

    /// Feeds raw bytes into the SipHash-1-3 stream without a length prefix.
    pub mutating fun combineRawBytes(_ bytes: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires bytes.count <= 1_000_000_000
    } {
        var off: usize = 0
        if (self.pendingBytes & 7) == 0 {
            while off + 8 <= bytes.count
            invariant off <= bytes.count
            limit bytes.count - off {
                self.absorbWord(SipHash.loadLE64(bytes, at: off))
                self.totalBytes +%= 8
                off += 8
            }
        }
        for i in off..bytes.count {
            self.combineU8(bytes[i])
        }
    }

    /// Finalizes the SipHash-1-3 stream (3 finalization rounds) and returns the 64-bit hash.
    pub mutating fun finalize() -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let last: u64 = self.pending | ((self.totalBytes & 0xFF) << 56)
        self.absorbWord(last)
        self.v2 ^= 0xff
        self.sipRound()
        self.sipRound()
        self.sipRound()
        self.v0 ^ self.v1 ^ self.v2 ^ self.v3
    }

    /// `StreamingHasher` conformance: finalizes this SipHash-1-3 stream and returns the 64-bit digest.
    @inline(always)
    pub mutating fun finish() -> u64 spec { effects no_alloc, no_recursion } { self.finalize() }
}

/// Swift SE-0206 pluggable streaming hasher protocol (`SipHasher`, `FnvHasher`, `Hasher` — zero heap allocs).
pub protocol StreamingHasher {
    mutating fun combineU8(_ value: u8) spec { effects no_alloc, no_recursion }
    mutating fun combineU64(_ value: u64) spec { effects no_alloc, no_recursion }
    mutating fun combineBytes(_ bytes: Span<u8>) spec { effects no_alloc, no_recursion }
    mutating fun finish() -> u64 spec { effects no_alloc, no_recursion }
}

/// Swift SE-0206 protocol-oriented hashable value (`hashInto(_ hasher: inout some StreamingHasher)`).
pub protocol StreamHashable: Equatable {
    fun hashInto(_ hasher: inout some StreamingHasher)
}

/// Keyed DoS-resistant SipHash-1-3 conformer to `StreamingHasher` (Swift SE-0206 default).
pub struct SipHasher: Sendable, StreamingHasher {
    var inner: Hasher

    /// Creates a keyed `SipHasher` from 128-bit key `(k0, k1)`.
    pub init(k0: u64, k1: u64) spec { effects no_alloc, no_recursion } {
        SipHasher(inner: Hasher(k0: k0, k1: k1))
    }

    @inline(always) pub mutating fun combineU8(_ value: u8) spec { effects no_alloc, no_recursion } { self.inner.combineU8(value) }
    @inline(always) pub mutating fun combineU64(_ value: u64) spec { effects no_alloc, no_recursion } { self.inner.combineU64(value) }
    @inline(always) pub mutating fun combineBytes(_ bytes: Span<u8>) spec { effects no_alloc, no_recursion } { self.inner.combineBytes(bytes) }
    @inline(always) pub mutating fun finish() -> u64 spec { effects no_alloc, no_recursion } { self.inner.finalize() }
}

/// Fast non-cryptographic 64-bit FNV-1a conformer to `StreamingHasher` (for trusted internal tables, 0 heap allocs).
pub struct FnvHasher: Sendable, StreamingHasher {
    var state: u64

    /// Creates a 64-bit FNV-1a hasher using the standard RFC offset basis (`0xcbf29ce484222325`).
    pub init() spec { effects no_alloc, no_recursion } {
        FnvHasher(state: 0xcbf2_9ce4_8422_2325)
    }

    /// Creates a 64-bit FNV-1a hasher with an explicit custom `seed`.
    pub init(seed: u64) spec { effects no_alloc, no_recursion } {
        FnvHasher(state: seed)
    }

    @inline(always) pub mutating fun combineU8(_ value: u8) spec { effects no_alloc, no_recursion } {
        self.state = (self.state ^ (value as u64)) *% 0x0000_0100_0000_01B3
    }

    @inline(always) pub mutating fun combineU64(_ value: u64) spec { effects no_alloc, no_recursion } {
        for i in 0..8 {
            let b: u64 = (value >> ((i *% 8) as u64)) & 0xFF
            self.state = (self.state ^ b) *% 0x0000_0100_0000_01B3
        }
    }

    @inline(always) pub mutating fun combineBytes(_ bytes: Span<u8>) spec { effects no_alloc, no_recursion } {
        self.combineU64(bytes.count as u64)
        for i in 0..bytes.count {
            self.combineU8(bytes[i])
        }
    }

    @inline(always) pub mutating fun finish() -> u64 spec { effects no_alloc, no_recursion } { self.state }
}

/// Static-dispatch protocol-oriented hashing algorithms (`some StreamHashable` × `some StreamingHasher`, 0 heap allocs).
pub struct Hashing {
    /// Hashes any `StreamHashable` value into any `StreamingHasher` and returns the finalized 64-bit digest.
    @inline(always)
    pub static fun hashValue(_ value: some StreamHashable, using hasher: inout some StreamingHasher) -> u64 {
        value.hashInto(&hasher)
        hasher.finish()
    }

    /// Hashes a byte slice with length prefix into any `StreamingHasher` and returns the finalized 64-bit digest.
    @inline(always)
    pub static fun hashBytes(_ bytes: Span<u8>, using hasher: inout some StreamingHasher) -> u64
    spec { effects no_alloc, no_recursion } {
        hasher.combineBytes(bytes)
        hasher.finish()
    }

    /// Hashes a single `u64` word into any `StreamingHasher` and returns the finalized 64-bit digest.
    @inline(always)
    pub static fun hashU64(_ value: u64, using hasher: inout some StreamingHasher) -> u64
    spec { effects no_alloc, no_recursion } {
        hasher.combineU64(value)
        hasher.finish()
    }
}

/// Value equality protocol (`==`, with automatic derived `!=`) and machine-checked equivalence axioms.
pub protocol Equatable {
    operator fun ==(self, _ other: Self) -> bool
    axiom reflexive(a: Self) { a == a }
    axiom symmetric(a: Self, b: Self) { (a == b) == (b == a) }
    axiom transitive(a: Self, b: Self, c: Self) where a == b && b == c { a == c }
}

/// Strict total ordering protocol (`<`, with automatic derived `<=`, `>`, `>=`) and verified strict-order axioms.
pub protocol Comparable: Equatable {
    operator fun <(self, _ other: Self) -> bool
    axiom irreflexive(a: Self) { !(a < a) }
    axiom asymmetric(a: Self, b: Self) where a < b { !(b < a) }
    axiom transitiveOrder(a: Self, b: Self, c: Self) where a < b && b < c { a < c }
}

/// Keyed value hashing protocol (`hash(into hasher: inout Hasher)`).
///
/// Any two values that compare equal (`a == b`) must feed identical bytes into `hasher`.
pub protocol Hashable: Equatable {
    fun hash(into hasher: inout Hasher)
}

/// Linear resource ownership protocol — automatically invoked at scope exit (`defer { r.release() }`)
/// unless ownership is explicitly returned, moved, or released earlier.
pub protocol Releasable {
    consuming fun release()
}

suite "Hasher streaming SipHash-1-3" {
    test "streaming Hasher matches SipHash-1-3 reference vectors across byte and word paths" {
        let k0: u64 = 0x0706050403020100
        let k1: u64 = 0x0f0e0d0c0b0a0908

        var h0 = Hasher(k0: k0, k1: k1)
        let d0: u64 = h0.finalize()

        var hWord = Hasher(k0: k0, k1: k1)
        hWord.combineU64(0x0706050403020100)
        let dWord: u64 = hWord.finalize()

        var msg = Span<u8>(stack: 15)
        for i in 0..15 {
            msg[i] = i as u8
        }
        var h15 = Hasher(k0: k0, k1: k1)
        h15.combineRawBytes(msg)
        let d15: u64 = h15.finalize()

        // Split across unaligned byte + word boundaries: 3 bytes + u64(3.10) + 4 bytes == 15 bytes.
        var hSplit = Hasher(k0: k0, k1: k1)
        hSplit.combineU8(0)
        hSplit.combineU8(1)
        hSplit.combineU8(2)
        hSplit.combineU64(0x0a09080706050403)
        hSplit.combineU8(11)
        hSplit.combineU8(12)
        hSplit.combineU8(13)
        hSplit.combineU8(14)
        let dSplit: u64 = hSplit.finalize()

        // Length-delimited combineBytes separates ("ab", "c") from ("a", "bc").
        var ha = Hasher(k0: k0, k1: k1)
        ha.combineBytes("ab")
        ha.combineBytes("c")
        var hb = Hasher(k0: k0, k1: k1)
        hb.combineBytes("a")
        hb.combineBytes("bc")

        expect(d0 == 0xabac0158050fc4dc)
        expect(dWord == 0x369095118d299a8e)
        expect(d15 == 0xd320d86d2a519956)
        expect(dSplit == 0xd320d86d2a519956)
        expect(ha.finalize() != hb.finalize())

        // SE-0206 StreamingHasher conformers (Hasher, SipHasher, FnvHasher) via static Hashing.* dispatch
        var hRef = Hasher(k0: k0, k1: k1)
        var sRef = SipHasher(k0: k0, k1: k1)
        var fRef = FnvHasher()
        var sBytes = SipHasher(k0: k0, k1: k1)
        var fBytes = FnvHasher()
        expect(Hashing.hashU64(k0, using: &hRef) == dWord)
        expect(Hashing.hashU64(k0, using: &sRef) == dWord)
        expect(Hashing.hashU64(k0, using: &fRef) != 0)
        expect(Hashing.hashBytes(b"hello", using: &sBytes) != Hashing.hashBytes(b"hello", using: &fBytes))
    }
}
