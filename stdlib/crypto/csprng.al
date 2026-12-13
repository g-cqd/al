/// Cryptographically secure OS randomness via POSIX/Darwin `getentropy(2)` (`proven`).
proven mod al.std.crypto.csprng

/// OS kernel CSPRNG syscall (max 256 bytes per call per POSIX/Darwin/Linux contract).
native fun getentropy(mut buf: Span<u8>, _ len: usize) -> i32

/// Error returned when the OS CSPRNG fails.
pub enum RandomError {
    case entropy_failed
}

/// Cryptographically secure random byte generator backed directly by `getentropy(2)`.
pub struct Csprng {
    /// Fills `out[0..len)` with CSPRNG bytes (`len <= 256` per direct syscall).
    pub fun fill(mut out: Span<u8>, len n: usize) throws(RandomError)
    spec {
        effects no_alloc, no_recursion
        requires n <= out.len && n <= 256
    } {
        if n == 0 { return }
        if getentropy(mut out, n) != 0 {
            throw RandomError.entropy_failed
        }
    }

    /// Generates a cryptographically secure random `u64`.
    pub fun next_u64() throws(RandomError) -> u64
    spec { effects no_alloc, no_recursion } {
        var b: Span<u8> = StackBuf.alloc(8)
        try Csprng.fill(mut b, len: 8)
        (b[0] as u64) | ((b[1] as u64) << 8) | ((b[2] as u64) << 16) | ((b[3] as u64) << 24) |
            ((b[4] as u64) << 32) | ((b[5] as u64) << 40) | ((b[6] as u64) << 48) | ((b[7] as u64) << 56)
    }
}

test "Csprng.fill generates non-zero entropy bytes" {
    var buf: Span<u8> = StackBuf.alloc(32)
    var ok: bool = false
    do {
        try Csprng.fill(mut buf, len: 32)
        var acc: u8 = 0
        for i in 0..32 { acc = acc | buf[i] }
        let r1: u64 = try Csprng.next_u64()
        let r2: u64 = try Csprng.next_u64()
        ok = acc != 0 && r1 != r2
    } catch _ {
        ok = false
    }
    ok
}
