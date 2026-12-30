/// Semantic umbrella module for `al.std.crypto` — exposes static-dispatch protocols (`protocols`),
/// AEAD (`AES-GCM`, `AEGIS-256`, `AEGIS-256-CMT4`/SIV, `ChaCha20-Poly1305`, `XChaCha20-Poly1305`),
/// hashes (`SHA-256`, `SHA-384`, `SHA-512`, `BLAKE2b`, `BLAKE2s`, `Keccak`/`SHAKE`, `TurboSHAKE256`, `KT256`),
/// MAC/KDF (`HMAC`, `HopMAC256`, `HKDF`, `Argon2`), threshold secret sharing (`ShamirSecretSharing`, `PQVSS`),
/// key exchange (`X25519`, `ML-KEM-1024`, `XWing`), signatures (`Ed25519`, `ECDSA P-256/384`, `ML-DSA-44/65/87`,
/// `SLH-DSA-SHAKE-128s`, `DNSSEC`), `DmpSecretSlot`, `ReplayWindow`, `Tai64n`, `CSPRNG`, and `ConstantTime`.
proven mod al.std.crypto

use al.std.crypto.aegis256
use al.std.crypto.aes_gcm
use al.std.crypto.aes_gcm_neon
use al.std.crypto.argon2
use al.std.crypto.blake2b
use al.std.crypto.blake2s
use al.std.crypto.blake3
use al.std.crypto.blake3_simd
use al.std.crypto.chacha20
use al.std.crypto.constant_time
use al.std.crypto.csprng
use al.std.crypto.dmp_slot
use al.std.crypto.dnssec
use al.std.crypto.ecdsa_p256
use al.std.crypto.ecdsa_p384
use al.std.crypto.ed25519
use al.std.crypto.ed25519_curve
use al.std.crypto.ed25519_scalar
use al.std.crypto.ed25519_table
use al.std.crypto.hkdf
use al.std.crypto.hmac
use al.std.crypto.keccak
use al.std.crypto.ml_dsa
use al.std.crypto.ml_dsa_core
use al.std.crypto.ml_dsa_ntt
use al.std.crypto.ml_dsa_poly
use al.std.crypto.ml_dsa_sample
use al.std.crypto.ml_kem
use al.std.crypto.ml_kem_ntt16
use al.std.crypto.nist_ec
use al.std.crypto.nist_ec_field
use al.std.crypto.nist_ec_jac
use al.std.crypto.nist_ec_mont_mul
use al.std.crypto.nist_ec_mont_sqr
use al.std.crypto.nist_ec_table
use al.std.crypto.poly1305
use al.std.crypto.protocols
use al.std.crypto.replay
use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.crypto.shamir
use al.std.crypto.slh_dsa
use al.std.crypto.tai64n
use al.std.crypto.turboshake
use al.std.crypto.x25519
use al.std.crypto.xchacha20
use al.std.crypto.xwing
