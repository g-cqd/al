/// Static-dispatch cryptographic protocols (`CryptographicHash`, `ExtendableOutputHash`, `MessageAuthenticator`,
/// `AEADCipher`, `KeyEncapsulation`, `DigitalSignature`, `SecretSharing`).
///
/// Protocols are designed for compile-time generic monomorphization (`<H: CryptographicHash>`, `<C: AEADCipher>`)
/// so callers get a single uniform zero-alias API surface with zero vtable overhead and full `PostRaCtCert`
/// constant-time certification. Open-world dynamic `any Protocol` existentials are intentionally banned inside
/// `effects constant_time` by `al`'s CT-6 gate to eliminate indirect-branch BTB side channels; runtime suite
/// negotiation belongs at the outer non-CT framing layer via typed enums.
///
/// ```al
/// expect(true)
/// ```
proven mod al.std.crypto.protocols

use al.std.crypto.constant_time

/// Fixed-or-default-length cryptographic hash (`SHA256`, `SHA512`, `Blake2b`, `TurboSHAKE256`, `KT256`).
pub protocol CryptographicHash: CryptographicDigest {
    /// Computes a cryptographic digest of `message` into `out`.
    static fun digest(_ message: Span<u8>, out: inout Span<u8>)
}

/// Extendable-output cryptographic hash / sponge (`SHAKE256`, `TurboSHAKE256`, `KT256`).
pub protocol ExtendableOutputHash: CryptographicHash {
    /// Computes an arbitrary-length domain-separated output for `(message, custom)` into `out`.
    static fun xof(_ message: Span<u8>, custom: Span<u8>, out: inout Span<u8>)
}

/// Keyed message authentication code (`HopMAC256`, `HMACSHA256`).
pub protocol MessageAuthenticator {
    /// Recommended minimum key length in bytes.
    static var keyBytes: usize { get }
    /// Default authentication tag length in bytes.
    static var tagBytes: usize { get }
    /// Computes an authentication tag for `(key, message, custom)` into `out`.
    static fun mac(_ key: Span<u8>, _ message: Span<u8>, custom: Span<u8>, out: inout Span<u8>)
}

/// Authenticated Encryption with Associated Data (`AEGIS256`, `AEGIS256CMT4`, `AES128GCM`, `ChaCha20Poly1305`).
pub protocol AEADCipher {
    /// Secret key size in bytes.
    static var keyBytes: usize { get }
    /// Nonce size in bytes.
    static var nonceBytes: usize { get }
    /// Authentication tag overhead in bytes.
    static var tagBytes: usize { get }
    /// Encrypts and authenticates `plaintext` under `(key, nonce, ad)`, writing `ct || tag` to `out`.
    static fun seal(
        _ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ plaintext: Span<u8>, out: inout Span<u8>
    ) -> usize
    /// Authenticates and decrypts `sealed` under `(key, nonce, ad)`; wipes `out` and returns `false` on failure.
    static fun open(
        _ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ sealed: Span<u8>, out: inout Span<u8>
    ) -> bool
}

/// Post-quantum or hybrid Key Encapsulation Mechanism (`MLKEM1024`, `XWing`, `FrodoKEM1344`).
pub protocol KeyEncapsulation {
    /// Encoded public key size in bytes.
    static var publicKeyBytes: usize { get }
    /// Encoded secret key size in bytes.
    static var secretKeyBytes: usize { get }
    /// Encoded ciphertext size in bytes.
    static var ciphertextBytes: usize { get }
    /// Shared secret size in bytes.
    static var sharedSecretBytes: usize { get }
    /// Generates a deterministic key pair from `seed`.
    static fun keyGen(_ seed: Span<u8>, pkOut: inout Span<u8>, skOut: inout Span<u8>)
    /// Encapsulates a fresh shared secret to `pk` using randomness `rand`.
    static fun encapsulate(_ pk: Span<u8>, _ rand: Span<u8>, ctOut: inout Span<u8>, ssOut: inout Span<u8>)
    /// Decapsulates `ct` under `sk` with constant-time implicit rejection on invalid ciphertexts.
    static fun decapsulate(_ sk: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>)
}

/// Digital signature scheme (`MLDSA`, `Ed25519`, `SLHDSA`).
pub protocol DigitalSignature {
    /// Encoded public key size in bytes.
    static var publicKeyBytes: usize { get }
    /// Encoded secret key size in bytes.
    static var secretKeyBytes: usize { get }
    /// Encoded signature size in bytes.
    static var signatureBytes: usize { get }
    /// Generates a deterministic signing key pair from `seed`.
    static fun keyGen(_ seed: Span<u8>, pkOut: inout Span<u8>, skOut: inout Span<u8>)
    /// Signs `message` under `sk`, returning the written signature length.
    static fun sign(_ sk: Span<u8>, _ message: Span<u8>, sigOut: inout Span<u8>) -> usize
    /// Verifies `sig` over `message` under `pk`.
    static fun verify(_ pk: Span<u8>, _ message: Span<u8>, _ sig: Span<u8>) -> bool
}

/// Threshold `(t, n)` secret sharing scheme (`ShamirSecretSharing`).
pub protocol SecretSharing {
    /// Splits `secret` into `total` shares with reconstruction threshold `threshold` using caller `entropy`.
    static fun split(
        _ secret: Span<u8>, threshold: u8, total: u8, _ entropy: Span<u8>, sharesOut: inout Span<u8>
    ) -> bool
    /// Reconstructs `out` from `threshold` shares at 1-based `indices`; wipes `out` on invalid indices.
    static fun combine(
        _ shares: Span<u8>, _ indices: Span<u8>, threshold: u8, out: inout Span<u8>
    ) -> bool
}
