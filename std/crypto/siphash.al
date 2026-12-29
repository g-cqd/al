/// SipHash keyed hashing (Aumasson & Bernstein, INDOCRYPT 2012): SipHash-1-3 for hash tables, SipHash-2-4 as a PRF.
///
/// ```al
/// let h1: u64 = SipHash.hash24(k0: 0x0706_0504_0302_0100, k1: 0x0F0E_0D0C_0B0A_0908, b"", len: 0)
/// expect(h1 == 0x726F_DB47_DD0E_0E31)
/// ```
proven mod al.std.crypto.siphash

use al.std.core.endian

/// The four 64-bit SipHash lanes.
pub struct SipState {
    var v0: u64
    var v1: u64
    var v2: u64
    var v3: u64

    /// Initial lanes for the 128-bit key `(k0, k1)` (little-endian halves of the key bytes).
    pub init(k0: u64, k1: u64)
    spec {
        effects no_alloc, no_recursion
        ensures result.v0 == (k0 ^ 0x736f6d6570736575)
        ensures result.v1 == (k1 ^ 0x646f72616e646f6d)
        ensures result.v2 == (k0 ^ 0x6c7967656e657261)
        ensures result.v3 == (k1 ^ 0x7465646279746573)
    } {
        SipState(
            v0: k0 ^ 0x736f6d6570736575,
            v1: k1 ^ 0x646f72616e646f6d,
            v2: k0 ^ 0x6c7967656e657261,
            v3: k1 ^ 0x7465646279746573
        )
    }

    /// One SipRound: add, rotate, xor (branch-free).
    pub mutating fun round()
    spec {
        effects constant_time, no_alloc, no_recursion
    } {
        self.v0 = self.v0 +% self.v1
        self.v1 = SipHash.rotl(self.v1, 13)
        self.v1 = self.v1 ^ self.v0
        self.v0 = SipHash.rotl(self.v0, 32)
        self.v2 = self.v2 +% self.v3
        self.v3 = SipHash.rotl(self.v3, 16)
        self.v3 = self.v3 ^ self.v2
        self.v0 = self.v0 +% self.v3
        self.v3 = SipHash.rotl(self.v3, 21)
        self.v3 = self.v3 ^ self.v0
        self.v2 = self.v2 +% self.v1
        self.v1 = SipHash.rotl(self.v1, 17)
        self.v1 = self.v1 ^ self.v2
        self.v2 = SipHash.rotl(self.v2, 32)
    }

    /// Absorbs one 64-bit message word with `c` compression rounds.
    pub mutating fun absorb(_ m: u64, rounds c: u32)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires c >= 1 && c <= 8
    } {
        self.v3 = self.v3 ^ m
        for r in 0..(c as usize) {
            self.round()
        }
        self.v0 = self.v0 ^ m
    }

    /// Runs the `d` finalization rounds and returns the 64-bit tag.
    pub mutating fun finish(rounds d: u32) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires d >= 1 && d <= 8
    } {
        self.v2 = self.v2 ^ 0xff
        for r in 0..(d as usize) {
            self.round()
        }
        self.v0 ^ self.v1 ^ self.v2 ^ self.v3
    }
}

/// SipHash-c-d over byte spans and single 64-bit words.
pub struct SipHash: Sendable {
    /// 64-bit left rotation by `n` in `[1, 63]`.
    pub static fun rotl(_ x: u64, _ n: u64) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n >= 1 && n < 64
    } {
        (x << n) | (x >> (64 - n))
    }

    /// Little-endian 64-bit load of `buf[off..off + 8]`, backed by [[Endian.loadLE64]].
    pub static fun loadLE64(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 8 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadLE64(buf, at: off)
    }

    /// SipHash-c-d of `msg[0..count]` under key `(k0, k1)`.
    pub static fun hash(k0: u64, k1: u64, _ msg: Span<u8>, len count: usize, cRounds: u32, dRounds: u32) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires cRounds >= 1 && cRounds <= 8 && dRounds >= 1 && dRounds <= 8
    } {
        var st = SipState(k0: k0, k1: k1)
        var off: usize = 0
        while off + 8 <= count
        invariant off <= count
        limit count - off {
            st.absorb(SipHash.loadLE64(msg, at: off), rounds: cRounds)
            off += 8
        }
        var last: u64 = (count as u64) << 56
        let rem: usize = count - off
        for j in 0..rem {
            if j < 8 {
                last = last | ((msg[off + j] as u64) << ((8 * j) as u64))
            }
        }
        st.absorb(last, rounds: cRounds)
        st.finish(rounds: dRounds)
    }

    /// SipHash-1-3 of `msg[0..count]` (the hash-table variant used by Rust and Swift).
    pub static fun hash13(k0: u64, k1: u64, _ msg: Span<u8>, len count: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
    } {
        SipHash.hash(k0: k0, k1: k1, msg, len: count, cRounds: 1, dRounds: 3)
    }

    /// SipHash-2-4 of `msg[0..count]` (the conservative PRF variant).
    pub static fun hash24(k0: u64, k1: u64, _ msg: Span<u8>, len count: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
    } {
        SipHash.hash(k0: k0, k1: k1, msg, len: count, cRounds: 2, dRounds: 4)
    }

    /// SipHash-1-3 of the 8 little-endian bytes of `x` (hash-table keys that are integers).
    pub static fun hash13U64(k0: u64, k1: u64, _ x: u64) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
    } {
        var st = SipState(k0: k0, k1: k1)
        st.absorb(x, rounds: 1)
        st.absorb(0x0800000000000000, rounds: 1)
        st.finish(rounds: 3)
    }

    /// Slice-ergonomic SipHash-2-4 taking a 16-byte key slice & full `data` slice (fails closed returning `nil` if `keyBytes.count < 16`).
    pub static fun hash24KeyBytes(keyBytes: Span<u8>, data: Span<u8>) -> u64?
    spec {
        effects constant_time, no_alloc, no_recursion
        requires data.count <= 1_000_000_000
    } {
        guard keyBytes.count >= 16 else { return nil }
        let k0: u64 = Endian.loadLE64(keyBytes, at: 0)
        let k1: u64 = Endian.loadLE64(keyBytes, at: 8)
        SipHash.hash24(k0: k0, k1: k1, data, len: data.count)
    }

    /// Slice-ergonomic SipHash-1-3 taking a 16-byte key slice & full `data` slice (fails closed returning `nil` if `keyBytes.count < 16`).
    pub static fun hash13KeyBytes(keyBytes: Span<u8>, data: Span<u8>) -> u64?
    spec {
        effects constant_time, no_alloc, no_recursion
        requires data.count <= 1_000_000_000
    } {
        guard keyBytes.count >= 16 else { return nil }
        let k0: u64 = Endian.loadLE64(keyBytes, at: 0)
        let k1: u64 = Endian.loadLE64(keyBytes, at: 8)
        SipHash.hash13(k0: k0, k1: k1, data, len: data.count)
    }
}

/// Concise SipHash-2-4 PRF facade with slice-ergonomic 16-byte key unpacking (`effects constant_time, no_alloc, no_recursion`).
pub struct SipHash24: Sendable {
    /// SipHash-2-4 of `data` under 16-byte key `keyBytes` (fails closed returning `0` if `keyBytes.count < 16`).
    pub static fun hash(keyBytes: Span<u8>, data: Span<u8>) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires data.count <= 1_000_000_000
    } {
        guard keyBytes.count >= 16 else { return 0 }
        SipHash.hash24(k0: Endian.loadLE64(keyBytes, at: 0), k1: Endian.loadLE64(keyBytes, at: 8), data, len: data.count)
    }

    /// SipHash-2-4 of `data` under 16-byte key `keyBytes` returning `nil` if `keyBytes.count < 16`.
    pub static fun hashChecked(keyBytes: Span<u8>, data: Span<u8>) -> u64?
    spec {
        effects constant_time, no_alloc, no_recursion
        requires data.count <= 1_000_000_000
    } {
        SipHash.hash24KeyBytes(keyBytes: keyBytes, data: data)
    }

    /// SipHash-2-4 of `data` under explicit `(k0, k1)` without redundant `len:`.
    pub static fun hashWords(k0: u64, k1: u64, _ data: Span<u8>) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires data.count <= 1_000_000_000
    } {
        SipHash.hash24(k0: k0, k1: k1, data, len: data.count)
    }
}

suite "SipHash reference vectors" {
    test "SipHash-2-4 matches the paper and reference vectors" {
        var msg = Span<u8>(capacity: 16)
        for i in 0..16 {
            msg[i] = i as u8
        }
        let k0: u64 = 0x0706050403020100
        let k1: u64 = 0x0f0e0d0c0b0a0908
        expect(SipHash.hash24(k0: k0, k1: k1, msg, len: 0) == 0x726fdb47dd0e0e31)
        expect(SipHash.hash24(k0: k0, k1: k1, msg, len: 15) == 0xa129ca6149be45e5)
    }

    test "SipHash-1-3 matches the reference implementation" {
        var msg = Span<u8>(capacity: 16)
        for i in 0..16 {
            msg[i] = i as u8
        }
        let k0: u64 = 0x0706050403020100
        let k1: u64 = 0x0f0e0d0c0b0a0908
        expect(SipHash.hash13(k0: k0, k1: k1, msg, len: 0) == 0xabac0158050fc4dc)
        expect(SipHash.hash13(k0: k0, k1: k1, msg, len: 8) == 0x369095118d299a8e)
        expect(SipHash.hash13(k0: k0, k1: k1, msg, len: 15) == 0xd320d86d2a519956)
    }

    test "word hashing equals hashing the word's 8 little-endian bytes" {
        let k0: u64 = 0x0706050403020100
        let k1: u64 = 0x0f0e0d0c0b0a0908
        expect(SipHash.hash13U64(k0: k0, k1: k1, 0x0706050403020100) == 0x369095118d299a8e)
        expect(SipHash.hash13U64(k0: k0, k1: k1, 42) == 0x2d9b012a807294cb)
        expect(SipHash.hash13U64(k0: 0, k1: 0, 0) == 0xbd60acb658c79e45)
    }
}
