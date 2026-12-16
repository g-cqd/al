/// Compile-time / runtime string obfuscation (`al.std.crypto.obfuscation`) —
/// primary type `ObfuscatedString` (wire-compatible with Swift `ObfuscationRuntime` / `SI.v`).
///
/// Uses SplitMix64 Fisher-Yates byte permutation (`key ^ 0xA5A5...`) combined with SplitMix64
/// keystream XOR (`key ^ 0x5A5A...`), supporting both single-key (`standard`) and multi-key
/// (`layered`) encodings plus linear `DecodedSecret` with mandatory constant-time zeroization.
mod al.std.crypto.obfuscation

use al.std.crypto.constant_time

/// SplitMix64 deterministic generator matching `ObfuscationRuntime._SIGen` bit-for-bit.
pub struct SplitMix64 {
    var state: u64

    /// Initializes a SplitMix64 stream from `seed`.
    pub init(seed: u64) { Self(state: seed) }

    /// Advances the generator and returns the next 64-bit pseudorandom word.
    pub mutating fun next() -> u64
    spec { effects no_alloc, no_recursion } {
        self.state = self.state +% 0x9E37_79B9_7F4A_7C15
        var z: u64 = self.state
        z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
        z ^ (z >> 31)
    }
}

/// Linear NUL-terminated decoded byte buffer that wipes every plaintext byte before freeing.
///
/// Linear ownership guarantees callers (`defer { secret.release() }`) cannot leak or forget to
/// zeroize decoded selectors, framework paths, or tokens.
pub linear struct DecodedSecret {
    let buffer: u64
    /// Plaintext secret length in bytes (excluding trailing NUL byte).
    pub let byteLength: u32

    /// Constructs a `DecodedSecret` from a single-layer obfuscated span and `key`.
    pub static fun decode(_ encoded: Span<u8>, key: u64) -> DecodedSecret {
        let count: usize = encoded.count
        if count == 0 || count > 65_536 { return DecodedSecret(buffer: 0, byteLength: 0) }
        var plain = Span<u8>(capacity: count)
        ObfuscatedString.decodeLayer(encoded, inout plain, key: key)
        let ptr: u64 = unsafe { DecodedSecret.copyAndWipeSpan(inout plain, count: count) }
        DecodedSecret(buffer: ptr, byteLength: ptr == 0 ? 0 : (count as u32))
    }

    /// Constructs a `DecodedSecret` from a 2-layer obfuscated span (`key1`, `key2` in encode order).
    pub static fun decodeLayered(_ encoded: Span<u8>, key1: u64, key2: u64) -> DecodedSecret {
        let count: usize = encoded.count
        if count == 0 || count > 65_536 { return DecodedSecret(buffer: 0, byteLength: 0) }
        var plain = Span<u8>(capacity: count)
        ObfuscatedString.decodeLayered(encoded, inout plain, key1: key1, key2: key2)
        let ptr: u64 = unsafe { DecodedSecret.copyAndWipeSpan(inout plain, count: count) }
        DecodedSecret(buffer: ptr, byteLength: ptr == 0 ? 0 : (count as u32))
    }

    private static fun copyAndWipeSpan(plain: inout Span<u8>, count: usize) -> u64 spec { effects unsafe } {
        let ptr: u64 = UnsafeRawBuffer.alloc(bytes: (count as u64) + 1)
        if ptr == 0 {
            ConstantTime.wipe(inout plain)
            return 0
        }
        for i in 0..count {
            UnsafeRawBuffer.store<u8>(ptr, at: i as u64, plain[i])
        }
        UnsafeRawBuffer.store<u8>(ptr, at: count as u64, 0)
        ConstantTime.wipe(inout plain)
        ptr
    }

    /// Returns `true` when decoding succeeded and holds a live NUL-terminated buffer.
    pub fun isValid() -> bool { self.buffer != 0 && self.byteLength > 0 }

    /// Returns the decoded byte at `index` (`0` if out of bounds).
    pub fun byteAt(_ index: u32) -> u8 {
        if self.buffer == 0 || index >= self.byteLength { return 0 }
        unsafe { UnsafeRawBuffer.load<u8>(self.buffer, at: index as u64) }
    }

    /// Raw NUL-terminated C-string address for FFI / ObjC runtime lookup (`effects unsafe`).
    pub fun cStringAddress() -> u64 spec { effects unsafe } { self.buffer }

    /// Scrubs all decoded plaintext bytes to zero with an optimization barrier and frees storage.
    pub consuming fun release() {
        if self.buffer != 0 {
            let total: u64 = (self.byteLength as u64) + 1
            var i: u64 = 0
            for i < total limit 65_537 {
                let zeroWord: u32 = ConstantTime.barrier(0 as u32)
                unsafe { UnsafeRawBuffer.store<u8>(self.buffer, at: i, (zeroWord & 255) as u8) }
                i += 1
            }
            unsafe { UnsafeRawBuffer.free(self.buffer) }
        }
    }
}

/// Wire-compatible SplitMix64 Fisher-Yates + XOR string obfuscation encoder & decoder.
pub struct ObfuscatedString: Sendable {
    private static fun buildPermutation(perm: inout Span<u32>, count: usize, key: u64)
    spec { requires perm.count == count && count <= 65_536 } {
        for i in 0..count { perm[i] = i as u32 }
        if count <= 1 { return }
        var gen: SplitMix64 = SplitMix64(seed: key ^ 0xA5A5_A5A5_A5A5_A5A5)
        var i: usize = count - 1
        for i >= 1 limit 65_536 {
            let modulus: u64 = ((i as u64) & 0xFFFF) + 1
            let j: usize = (gen.next() % modulus) as usize
            if i < perm.count && j < perm.count {
                let tmp: u32 = perm[i]
                perm[i] = perm[j]
                perm[j] = tmp
            }
            if i == 1 { return }
            i -= 1
        }
    }

    /// Encodes `plain` into `dst` using one SplitMix64 Fisher-Yates + XOR layer (matches `ObfuscationGenerator`).
    pub static fun encodeLayer(_ plain: Span<u8>, dst: inout Span<u8>, key: u64)
    spec { requires plain.count == dst.count && plain.count <= 65_536 } {
        let count: usize = plain.count
        if count == 0 { return }
        var perm = Span<u32>(capacity: count)
        ObfuscatedString.buildPermutation(inout perm, count: count, key: key)
        var stream: SplitMix64 = SplitMix64(seed: key ^ 0x5A5A_5A5A_5A5A_5A5A)
        for i in 0..count {
            let srcIdx: usize = (perm[i] as usize) < count ? (perm[i] as usize) : 0
            dst[i] = plain[srcIdx] ^ ((stream.next() & 255) as u8)
        }
    }

    /// Decodes one SplitMix64 Fisher-Yates + XOR layer from `encoded` into `dst` (matches `SI.v`).
    pub static fun decodeLayer(_ encoded: Span<u8>, dst: inout Span<u8>, key: u64)
    spec { requires encoded.count == dst.count && encoded.count <= 65_536 } {
        let count: usize = encoded.count
        if count == 0 { return }
        var perm = Span<u32>(capacity: count)
        ObfuscatedString.buildPermutation(inout perm, count: count, key: key)
        var stream: SplitMix64 = SplitMix64(seed: key ^ 0x5A5A_5A5A_5A5A_5A5A)
        for i in 0..count {
            let outIdx: usize = (perm[i] as usize) < count ? (perm[i] as usize) : 0
            dst[outIdx] = encoded[i] ^ ((stream.next() & 255) as u8)
        }
    }

    /// Encodes `plain` with two independent keys (`key1` then `key2`, matching `.layered` strategy).
    pub static fun encodeLayered(_ plain: Span<u8>, dst: inout Span<u8>, key1: u64, key2: u64)
    spec { requires plain.count == dst.count && plain.count <= 65_536 } {
        let count: usize = plain.count
        if count == 0 { return }
        var mid = Span<u8>(capacity: count)
        ObfuscatedString.encodeLayer(plain, inout mid, key: key1)
        ObfuscatedString.encodeLayer(mid, inout dst, key: key2)
        ConstantTime.wipe(inout mid)
    }

    /// Decodes a 2-layer payload (`key2` then `key1`, matching `SI.v(bytes, [key1, key2])`).
    pub static fun decodeLayered(_ encoded: Span<u8>, dst: inout Span<u8>, key1: u64, key2: u64)
    spec { requires encoded.count == dst.count && encoded.count <= 65_536 } {
        let count: usize = encoded.count
        if count == 0 { return }
        var mid = Span<u8>(capacity: count)
        ObfuscatedString.decodeLayer(encoded, inout mid, key: key2)
        ObfuscatedString.decodeLayer(mid, inout dst, key: key1)
        ConstantTime.wipe(inout mid)
    }
}

suite "al.std.crypto.obfuscation wire-compatible SplitMix64 + linear DecodedSecret" {
    test "standard and layered round-trip, key sensitivity, and linear DecodedSecret" {
        var plain = Span<u8>(capacity: 8)
        // "NSWindow"
        plain[0] = 78
        plain[1] = 83
        plain[2] = 87
        plain[3] = 105
        plain[4] = 110
        plain[5] = 100
        plain[6] = 111
        plain[7] = 119

        let k1: u64 = 0x1234_5678_9ABC_DEF0
        let k2: u64 = 0xFEDC_BA98_7654_3210
        var enc1 = Span<u8>(capacity: 8)
        var dec1 = Span<u8>(capacity: 8)
        ObfuscatedString.encodeLayer(plain, inout enc1, key: k1)
        ObfuscatedString.decodeLayer(enc1, inout dec1, key: k1)

        var enc2 = Span<u8>(capacity: 8)
        var dec2 = Span<u8>(capacity: 8)
        ObfuscatedString.encodeLayered(plain, inout enc2, key1: k1, key2: k2)
        ObfuscatedString.decodeLayered(enc2, inout dec2, key1: k1, key2: k2)

        let sec: DecodedSecret = DecodedSecret.decodeLayered(enc2, key1: k1, key2: k2)
        let secOk: bool = sec.isValid() && sec.byteLength == 8 && sec.byteAt(0) == 78 && sec.byteAt(7) == 119
        sec.release()

        let eq1: bool = ConstantTime.equalBytes(plain, dec1)
        let eq2: bool = ConstantTime.equalBytes(plain, dec2)
        let notPlain: bool = !ConstantTime.equalBytes(plain, enc1)
        let diffLayer: bool = !ConstantTime.equalBytes(enc1, enc2)
        eq1 && eq2 && notPlain && diffLayer && secOk
    }
}
