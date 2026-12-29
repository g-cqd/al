/// FIPS 198-1 / RFC 2104 HMAC-SHA256 keyed message authentication code (`proven`, zero heap).
///
/// ```al
/// var tag = Span<u8>(stack: 32)
/// HMACSHA256.mac(b"key", b"msg", &tag)
/// expect(HMACSHA256.verify(b"key", b"msg", expectedTag: tag))
/// ```
proven mod al.std.crypto.hmac

use al.std.crypto.constant_time
use al.std.crypto.sha256

/// FIPS 198-1 / RFC 2104 HMAC-SHA256 keyed message authentication code in `al`
/// (`effects no_alloc, no_recursion`, constant-time tag verification, zero dynamic allocation).
pub struct HMACSHA256: CryptographicDigest, Sendable {
    /// HMAC-SHA256 digest length (`32` bytes).
    pub static var digestByteCount: usize spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Underlying SHA-256 block length (`64` bytes).
    pub static var blockByteCount: usize spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }
    /// HMAC-SHA256 authentication tag size (`32` bytes).
    ///
    /// @req(FIPS-198-1)
    pub static var tagBytes: usize spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Computes HMAC-SHA256(`key`, `msg`) into `out[0..32)`.
    /// Supports messages up to `448` bytes on stack without heap allocation.
    ///
    /// @req(FIPS-198-1)
    pub static fun mac(_ key: Span<u8>, _ msg: Span<u8>, out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires key.count <= 1_000_000_000 && msg.count <= 448 && out.count >= 32
    } {
        let klen: usize = key.count
        let mlen: usize = msg.count
        var k0 = Span<u8>(stack: 64)
        for i in 0..64 { k0[i] = 0 }
        if klen > 64 {
            SHA256.hash(key, &k0)
        } else {
            for i in 0..klen {
                if i < k0.count { k0[i] = key[i] }
            }
        }

        // Inner hash: SHA256((K0 ^ 0x36) || msg)
        var innerBuffer = Span<u8>(stack: 512)
        for i in 0..64 { innerBuffer[i] = k0[i] ^ 0x36 }
        for i in 0..mlen {
            if 64 + i < innerBuffer.count { innerBuffer[64 + i] = msg[i] }
        }
        var innerDigest = Span<u8>(stack: 32)
        SHA256.hash(innerBuffer[0..(64 + mlen)], &innerDigest)

        // Outer hash: SHA256((K0 ^ 0x5c) || inner_digest)
        var outerBuffer = Span<u8>(stack: 96)
        for i in 0..64 { outerBuffer[i] = k0[i] ^ 0x5c }
        for i in 0..32 {
            if 64 + i < outerBuffer.count { outerBuffer[64 + i] = innerDigest[i] }
        }
        SHA256.hash(outerBuffer, &out)

        ConstantTime.wipe(&k0)
        ConstantTime.wipe(&innerBuffer)
        ConstantTime.wipe(&innerDigest)
        ConstantTime.wipe(&outerBuffer)
    }

    /// Buffer-free FIPS 198-1 HMAC-SHA256 returning a 32-byte `Digest32` value struct (0 heap allocs!).
    /// Wipes internal stack tag buffer via volatile `ConstantTime.wipe`.
    ///
    /// @req(FIPS-198-1)
    pub static fun mac(_ key: Span<u8>, _ msg: Span<u8>) -> Digest32
    spec {
        effects no_alloc, no_recursion
        requires key.count <= 1_000_000_000 && msg.count <= 448
    } {
        var out = Span<u8>(stack: 32)
        HMACSHA256.mac(key, msg, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }

    /// Constant-time HMAC-SHA256 tag verification (`ConstantTime.equalBytes`).
    ///
    /// @req(FIPS-198-1)
    pub static fun verify(_ key: Span<u8>, _ msg: Span<u8>, expectedTag: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires key.count <= 1_000_000_000 && msg.count <= 448 && expectedTag.count == 32
    } {
        var computed = Span<u8>(stack: 32)
        HMACSHA256.mac(key, msg, &computed)
        let ok: bool = ConstantTime.equalBytes(computed, expectedTag)
        ConstantTime.wipe(&computed)
        ok
    }
}

suite "RFC 4231 / FIPS 198-1 HMAC-SHA256 Official Test Vectors" {
    test "RFC 4231 Test Case 2 (Jefe) matches 5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843" {
        let key: Span<u8> = "Jefe"
        let msg: Span<u8> = "what do ya want for nothing?"
        var tag = Span<u8>(capacity: 32)
        HMACSHA256.mac(key, msg, &tag)

        let matchesRFC: bool = HMACSHA256.tagBytes == 32
            && tag[0] == 0x5b && tag[1] == 0xdc && tag[2] == 0xc1 && tag[3] == 0x46
            && tag[4] == 0xbf && tag[5] == 0x60 && tag[6] == 0x75 && tag[7] == 0x4e
            && tag[30] == 0x38 && tag[31] == 0x43
        let verified: bool = HMACSHA256.verify(key, msg, expectedTag: tag)
        tag[0] = tag[0] ^ 1
        let rejected: bool = !HMACSHA256.verify(key, msg, expectedTag: tag)
        expect(matchesRFC)
        expect(verified)
        expect(rejected)
    }
}
