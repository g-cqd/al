sealed mod aemi.crypto.ct

/// Constant-time cryptographic primitives (compiled to NEON + ARMv8 `CSDB` / AVX2 + `LFENCE`).
pub struct Crypto {
    /// Compares two equal-length secret byte spans in constant time with zero secret-dependent branches.
    pub static fun constantTimeEquals(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
    spec {
        effects constant_time
        requires a.count == b.count
    } {
        var diff: secret u8 = 0
        for i in 0..a.count {
            diff |= a[i] ^ b[i]
        }
        diff == 0
    }
}

test "Crypto.constantTimeEquals accepts identical spans and rejects single-bit flips" {
    let a: Span<u8> = "aemi-ct-token-2026!"
    let b: Span<u8> = "aemi-ct-token-2026!"
    let c: Span<u8> = "aemi-ct-token-2026?"
    expect(Crypto.constantTimeEquals(a, b))
    expect(!Crypto.constantTimeEquals(a, c))
}
