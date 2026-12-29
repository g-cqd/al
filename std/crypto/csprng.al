/// Cryptographically secure OS randomness via POSIX/Darwin `getentropy(2)` (`proven`, `t883`/`t904`).
///
/// Supports arbitrary-length buffers via 256-byte chunked `getentropy(2)` syscalls, non-eliminable
/// volatile `ConstantTime.wipe` of all stack scratch buffers (zero LLVM `-O3` DSE leakage), atomic
/// output wipe on mid-stream error, fail-closed unbiased `nextBelow`, and constant-time lowercase hex tokens.
///
/// ```al
/// var buf = Span<u8>(stack: 32)
/// try CSPRNG.fill(&buf)
/// var sum: u64 = 0
/// for i in 0..32 { sum +%= buf[i] as u64 }
/// expect(sum > 0)
/// ```
proven mod al.std.crypto.csprng

use al.std.core.protocols
use al.std.crypto.constant_time
use al.std.text.string

/// OS kernel CSPRNG syscall (max 256 bytes per call per POSIX/Darwin/Linux contract).
@target(posix)
extern "C" {
    fun getentropy(buffer: inout Span<u8>, _ length: usize) -> i32
}

/// Error returned when the OS CSPRNG fails or output parameters are invalid.
pub enum RandomError: Error, Sendable {
    case entropyFailed

    /// Numeric `Error` code (`1`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } { 1 }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } { "CSPRNG entropy failed" }
}

/// Cryptographically secure random byte generator backed directly by `getentropy(2)`.
pub struct CSPRNG: RandomNumberGenerator, Sendable {
    /// Always `true` because `CSPRNG` draws directly from the OS kernel CSPRNG (`getentropy(2)`).
    pub static var isCryptographic: bool { true }

    /// Fills all bytes of `out` with CSPRNG entropy (arbitrary length, chunked in `<= 256`-byte `getentropy(2)` calls).
    /// Wipes all stack scratch via volatile `ConstantTime.wipe` and atomically wipes `out` on mid-stream failure.
    pub static fun fill(out: inout Span<u8>) throws(RandomError)
    spec { effects io.rng, no_alloc, no_recursion } {
        if out.count == 0 { return }
        if Target.arch == .wasm32 { throw .entropyFailed }
        if out.count <= 256 {
            var status: i32 = -1
            switch Target.os {
                case .macOS, .iOS, .linux { status = getentropy(&out, out.count) }
                default { status = -1 }
            }
            if status != 0 {
                ConstantTime.wipe(&out)
                throw .entropyFailed
            }
            return
        }
        var scratch = Span<u8>(stack: 256)
        var off: usize = 0
        while off < out.count limit (out.count >> 8) +% 2 {
            let rem: usize = out.count -% off
            let take: usize = rem > 256 ? 256 : rem
            var st: i32 = -1
            switch Target.os {
                case .macOS, .iOS, .linux { st = getentropy(&scratch, take) }
                default { st = -1 }
            }
            if st != 0 {
                ConstantTime.wipe(&scratch)
                ConstantTime.wipe(&out)
                throw .entropyFailed
            }
            for i in 0..take { out[off +% i] = scratch[i] }
            off +%= take
        }
        ConstantTime.wipe(&scratch)
    }

    /// Generates a cryptographically secure random `u64` (wipes 8-byte stack buffer via `ConstantTime.wipe`).
    pub static fun nextU64() throws(RandomError) -> u64
    spec { effects io.rng, no_alloc, no_recursion } {
        var bytes = Span<u8>(stack: 8)
        try CSPRNG.fill(&bytes)
        let val: u64 = (bytes[0] as u64) | ((bytes[1] as u64) << 8) | ((bytes[2] as u64) << 16)
            | ((bytes[3] as u64) << 24) | ((bytes[4] as u64) << 32) | ((bytes[5] as u64) << 40)
            | ((bytes[6] as u64) << 48) | ((bytes[7] as u64) << 56)
        ConstantTime.wipe(&bytes)
        val
    }

    /// `RandomNumberGenerator.nextU64`: draws one cryptographically secure `u64` (returns `0` on OS failure).
    pub mutating fun nextU64() -> u64
    spec { effects io.rng, no_alloc, no_recursion } {
        do {
            return try CSPRNG.nextU64()
        } catch _ {
            return 0
        }
    }

    /// Generates an unbiased cryptographically secure uniform integer in `[0, bound)` (rejection sampling, zero modulo bias).
    /// Fails closed with `RandomError.entropyFailed` if rejection sampling exhausts 128 iterations (never returns biased value).
    pub static fun nextBelow(bound: u64) throws(RandomError) -> u64
    spec { effects io.rng, no_alloc, no_recursion; requires bound > 0; ensures result < bound } {
        if bound == 1 { return 0 }
        let threshold: u64 = (0 -% bound) % bound
        var draw: u64 = try CSPRNG.nextU64()
        while draw < threshold limit 128 {
            draw = try CSPRNG.nextU64()
        }
        if draw < threshold { throw .entropyFailed }
        draw % bound
    }

    @inline(always)
    private static fun hexNibble(_ v: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0x0F
        n < 10 ? ('0' +% n) : ('a' +% (n -% 10))
    }

    /// Fills `out` (must have even length) with lowercase hexadecimal CSPRNG token characters (`out.count / 2` bytes of entropy).
    /// Wipes stack entropy buffer via volatile `ConstantTime.wipe` on both normal return and error paths.
    pub static fun tokenHex(out: inout Span<u8>) throws(RandomError)
    spec { effects io.rng, no_alloc, no_recursion } {
        if (out.count & 1) != 0 { throw .entropyFailed }
        if out.count == 0 { return }
        var raw = Span<u8>(stack: 128)
        var pos: usize = 0
        while pos < out.count limit (out.count >> 8) +% 2 {
            let remBytes: usize = (out.count -% pos) >> 1
            let take: usize = remBytes > 128 ? 128 : remBytes
            var slice: Span<u8> = raw[0..take]
            do {
                try CSPRNG.fill(&slice)
            } catch err {
                ConstantTime.wipe(&raw)
                ConstantTime.wipe(&out)
                throw err
            }
            for i in 0..take {
                let b: u8 = slice[i]
                out[pos +% (i << 1)] = CSPRNG.hexNibble(b >> 4)
                out[pos +% (i << 1) +% 1] = CSPRNG.hexNibble(b)
            }
            pos +%= take << 1
        }
        ConstantTime.wipe(&raw)
    }

    /// Buffer-free CSPRNG hex token generator: returns an owned `String` containing `2 * byteCount` lowercase hex chars.
    /// Wipes internal stack entropy & hex buffers with volatile `ConstantTime.wipe` on both normal and error paths.
    pub static fun randomHex(byteCount: usize) throws(RandomError) -> String
    spec { effects io.rng } {
        if byteCount == 0 { return String() }
        if byteCount > 65_536 { throw .entropyFailed }
        var out = String(capacity: byteCount << 1)
        var raw = Span<u8>(stack: 128)
        var hex = Span<u8>(stack: 256)
        var rem: usize = byteCount
        while rem > 0 limit 513 {
            let take: usize = rem > 128 ? 128 : rem
            var slice: Span<u8> = raw[0..take]
            do {
                try CSPRNG.fill(&slice)
            } catch err {
                ConstantTime.wipe(&raw)
                ConstantTime.wipe(&hex)
                out.releaseZeroized()
                throw err
            }
            for i in 0..take {
                let b: u8 = slice[i]
                hex[i << 1] = CSPRNG.hexNibble(b >> 4)
                hex[(i << 1) +% 1] = CSPRNG.hexNibble(b)
            }
            out.appendBytes(hex[0..(take << 1)])
            rem -%= take
        }
        ConstantTime.wipe(&raw)
        ConstantTime.wipe(&hex)
        out
    }
}

test "CSPRNG.fill arbitrary length (1024B), nextU64, nextBelow & tokenHex" {
    var big = Span<u8>(stack: 1024)
    var hex = Span<u8>(stack: 64)
    var ok = false
    do {
        try CSPRNG.fill(&big)
        var acc0: u8 = 0
        var acc1: u8 = 0
        for i in 0..512 {
            acc0 |= big[i]
            acc1 |= big[512 +% i]
        }
        let r1: u64 = try CSPRNG.nextU64()
        let r2: u64 = try CSPRNG.nextU64()
        let b: u64 = try CSPRNG.nextBelow(bound: 97)
        try CSPRNG.tokenHex(&hex)
        var hexValid = true
        for i in 0..64 {
            let c: u8 = hex[i]
            if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) { hexValid = false }
        }
        ok = acc0 != 0 && acc1 != 0 && r1 != r2 && b < 97 && hexValid
    } catch _ {
        ok = false
    }
    expect(ok)
}
