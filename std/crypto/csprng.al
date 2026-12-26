/// Cryptographically secure OS randomness via POSIX/Darwin `getentropy(2)` (`proven`).
///
/// ```al
/// var buf = Span<u8>(stack: 16)
/// try CSPRNG.fill(&buf, length: 16)
/// var sum: u64 = 0
/// for i in 0..16 {
///     sum +%= buf[i] as u64
/// }
/// expect(sum > 0)
/// ```
proven mod al.std.crypto.csprng

use al.std.core.protocols

/// OS kernel CSPRNG syscall (max 256 bytes per call per POSIX/Darwin/Linux contract).
@target(posix)
extern "C" {
    fun getentropy(buffer: inout Span<u8>, _ length: usize) -> i32
}

/// Error returned when the OS CSPRNG fails.
pub enum RandomError: Error, Sendable {
    case entropyFailed

    /// Numeric `Error` code (`1`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } { 1 }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } { "CSPRNG entropy failed" }
}

/// Semantic alias for `CSPRNG` (Apple/Swift naming alongside backwards-compatible `CSPRNG`).
pub type SecureRandom = CSPRNG

/// Cryptographically secure random byte generator backed directly by `getentropy(2)`.
pub struct CSPRNG: Sendable {
    /// Fills `output[0..length)` with CSPRNG bytes (`length <= 256` per direct syscall).
    pub static fun fill(output: inout Span<u8>, length: usize) throws(RandomError)
    spec {
        effects io.rng, no_alloc, no_recursion
    } {
        if length > output.count || length > 256 {
            throw .entropyFailed
        }
        if length == 0 {
            return
        }
        if Target.arch == .wasm32 {
            throw .entropyFailed
        }
        let status: i32 = switch Target.os {
            case .macOS, .iOS, .linux { getentropy(&output, length) }
        }
        if status != 0 {
            throw .entropyFailed
        }
    }

    /// Generates a cryptographically secure random `u64`.
    pub static fun nextU64() throws(RandomError) -> u64
    spec { effects io.rng, no_alloc, no_recursion } {
        var bytes = Span<u8>(stack: 8)
        try CSPRNG.fill(&bytes, length: 8)
        (bytes[0] as u64) | ((bytes[1] as u64) << 8) | ((bytes[2] as u64) << 16) | ((bytes[3] as u64) << 24) |
        ((bytes[4] as u64) << 32) | ((bytes[5] as u64) << 40) | ((bytes[6] as u64) << 48) | ((bytes[7] as u64) << 56)
    }
}

test "CSPRNG.fill generates non-zero entropy bytes" {
    var buffer = Span<u8>(capacity: 32)
    var succeeded = false
    do {
        try CSPRNG.fill(&buffer, length: 32)
        var accumulator: u8 = 0
        for index in 0..32 {
            accumulator = accumulator | buffer[index]
        }
        let firstRandom: u64 = try CSPRNG.nextU64()
        let secondRandom: u64 = try CSPRNG.nextU64()
        succeeded = accumulator != 0 && firstRandom != secondRandom
    } catch _ {
        succeeded = false
    }
    expect(succeeded)
}
