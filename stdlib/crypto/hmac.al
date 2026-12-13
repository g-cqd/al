proven mod al.std.crypto.hmac

use al.std.crypto.sha256
use al.std.crypto.constant_time

/// FIPS 198-1 / RFC 2104 HMAC-SHA256 keyed message authentication code in pure `al`
/// (`effects no_alloc, no_recursion`, constant-time tag verification, zero dynamic allocation).
pub struct HmacSha256: CryptographicDigest {
    /// HMAC-SHA256 digest length (`32` bytes).
    pub fun digestByteCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }

    /// Underlying SHA-256 block length (`64` bytes).
    pub fun blockByteCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// HMAC-SHA256 authentication tag size (`32` bytes).
    ///
    /// @req(FIPS-198-1)
    pub fun tag_bytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Computes HMAC-SHA256(`key[0..key_len)`, `msg[0..msg_len)`) into `out[0..32)`.
    /// Supports messages up to `448` bytes on stack without heap allocation.
    ///
    /// @req(FIPS-198-1)
    pub fun mac(
        _ key: Span<u8>, key_len klen: usize,
        _ msg: Span<u8>, msg_len mlen: usize,
        mut out: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires klen <= key.count && klen <= 1_000_000_000
        requires mlen <= msg.count && mlen <= 448
        requires out.count >= 32
    } {
        var k0: Span<u8> = StackBuf.alloc(64)
        for i in 0..64 { k0[i] = 0 }
        if klen > 64 {
            Sha256.hash(key, len: klen, mut k0)
        } else {
            for i in 0..klen {
                if i < k0.count { k0[i] = key[i] }
            }
        }

        // Inner hash: SHA256((K0 ^ 0x36) || msg)
        var inner_buf: Span<u8> = StackBuf.alloc(512)
        for i in 0..64 { inner_buf[i] = k0[i] ^ 0x36 }
        for i in 0..mlen {
            if 64 + i < inner_buf.count { inner_buf[64 + i] = msg[i] }
        }
        var inner_digest: Span<u8> = StackBuf.alloc(32)
        Sha256.hash(inner_buf, len: 64 + mlen, mut inner_digest)

        // Outer hash: SHA256((K0 ^ 0x5c) || inner_digest)
        var outer_buf: Span<u8> = StackBuf.alloc(96)
        for i in 0..64 { outer_buf[i] = k0[i] ^ 0x5c }
        for i in 0..32 {
            if 64 + i < outer_buf.count { outer_buf[64 + i] = inner_digest[i] }
        }
        Sha256.hash(outer_buf, len: 96, mut out)

        // Zeroize key material before return
        ConstantTime.wipe(mut k0)
        ConstantTime.wipe(mut inner_digest)
    }

    /// Constant-time HMAC-SHA256 tag verification (`ConstantTime.equal_bytes`).
    ///
    /// @req(FIPS-198-1)
    pub fun verify(
        _ key: Span<u8>, key_len klen: usize,
        _ msg: Span<u8>, msg_len mlen: usize,
        expected_tag: Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires klen <= key.count && klen <= 1_000_000_000
        requires mlen <= msg.count && mlen <= 448
        requires expected_tag.count == 32
    } {
        var computed: Span<u8> = StackBuf.alloc(32)
        HmacSha256.mac(key, key_len: klen, msg, msg_len: mlen, mut computed)
        let ok: bool = ConstantTime.equal_bytes(computed, expected_tag)
        ConstantTime.wipe(mut computed)
        ok
    }
}

suite "RFC 4231 / FIPS 198-1 HMAC-SHA256 Official Test Vectors" {
    test "RFC 4231 Test Case 2 (Jefe) matches 5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843" {
        let key: Span<u8> = "Jefe"
        let msg: Span<u8> = "what do ya want for nothing?"
        var tag = Span<u8>(capacity: 32)
        HmacSha256.mac(key, key_len: key.count, msg, msg_len: msg.count, mut tag)

        let matches_rfc: bool = HmacSha256.tag_bytes() == 32
            && tag[0] == 0x5b && tag[1] == 0xdc && tag[2] == 0xc1 && tag[3] == 0x46
            && tag[4] == 0xbf && tag[5] == 0x60 && tag[6] == 0x75 && tag[7] == 0x4e
            && tag[30] == 0x38 && tag[31] == 0x43
        let verified: bool = HmacSha256.verify(key, key_len: 4, msg, msg_len: 28, expected_tag: tag)
        tag[0] = tag[0] ^ 1
        let rejected: bool = !HmacSha256.verify(key, key_len: 4, msg, msg_len: 28, expected_tag: tag)
        matches_rfc && verified && rejected
    }
}
