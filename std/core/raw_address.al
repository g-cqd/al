/// ```al
/// let nullAddr: RawAddress = unsafe { RawAddress(bits: 0) }
/// expect(nullAddr.isNull && nullAddr.bits == 0)
/// ```
proven mod al.std.core.raw_address

/// A raw machine address: an integer that stands for a place in memory.
///
/// Unlike a bare `u64`, a `RawAddress` is not `Sendable` (it reaches memory that may be shared), and making
/// one from an integer is `effects unsafe`. Reading its `bits` is safe. It is one `u64` field, so it is
/// passed and stored exactly like a `u64`.
///
/// Sendable protection ends at `bits`: the plain `u64` it returns can be sent to another task. A
/// `RawAddress` is copyable, so nothing stops freeing the same address twice.
pub struct RawAddress {
    private let raw: u64

    /// Treats the integer `bits` as a machine address (`effects unsafe`: nothing checks it points anywhere).
    pub init(bits: u64) spec { effects unsafe } { Self(raw: bits) }

    /// The address as an integer.
    pub var bits: u64 { self.raw }

    /// Whether this is the null address (`0`), as `UnsafeRawBuffer.alloc` returns on failure.
    pub var isNull: bool { self.raw == 0 }

    /// Allocates `bytes` of zero-initialized heap memory (`UnsafeRawBuffer.alloc`); null on failure.
    pub static fun allocate(bytes: u64) -> RawAddress spec { effects unsafe } {
        RawAddress(bits: UnsafeRawBuffer.alloc(bytes: bytes))
    }

    /// Frees memory from `allocate` (`UnsafeRawBuffer.free`).
    pub fun free() spec { effects unsafe } { UnsafeRawBuffer.free(self.raw) }

    /// Canonical `std/` teardown alias for `free()`.
    pub fun release() spec { effects unsafe } { self.free() }
}

suite "RawAddress Allocation & Null Predicate" {
    test "allocate returns non-null address, bits round-trips, and null address reports isNull" {
        let nullAddr: RawAddress = unsafe { RawAddress(bits: 0) }
        expect(nullAddr.isNull && nullAddr.bits == 0)
        let buf: RawAddress = unsafe { RawAddress.allocate(bytes: 64) }
        expect(!buf.isNull && buf.bits != 0)
        unsafe { buf.free() }
    }
}
