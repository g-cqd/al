/// Swift-inspired value identity, error, string formatting, raw-value, option-set,
/// and serialization protocols (`Error`, `Identifiable`, `CustomStringConvertible`,
/// `LosslessStringConvertible`, `RawRepresentable`, `CaseIterable`, `OptionSet`,
/// `Encodable`, `Decodable`, `Codable`).
///
/// ```al
/// let rw = FilePermissions.read.union(FilePermissions.write)
/// expect(rw.contains(FilePermissions.read) && !rw.contains(FilePermissions.execute))
/// ```
proven mod al.std.core.protocols

use al.std.core.ops

/// Base protocol for typed error values thrown via `throws(E)`.
pub protocol Error: Sendable {
    fun errorCode() -> i32
    fun description() -> Str
}

/// A class of value types whose instances hold a stable identity (`id`).
pub protocol Identifiable {
    associatedtype ID: Hashable
    fun id() -> ID
}

/// A type with a customized textual representation.
pub protocol CustomStringConvertible {
    fun description() -> Str
}

/// A type that can be represented as a string in a lossless, unambiguous way.
pub protocol LosslessStringConvertible: CustomStringConvertible {
    static fun fromDescription(_ description: Str) -> Self?
}

/// A type that can be converted to and from an associated raw value (`rawValue`).
pub protocol RawRepresentable: Equatable {
    associatedtype RawValue: Equatable
    fun rawValue() -> RawValue
}

/// A type that provides a collection/count of all of its values (e.g., unit enums).
pub protocol CaseIterable {
    static fun allCasesCount() -> usize
}

/// A type that presents a mathematical set interface to a bit-set (`u64` / `u32` flags).
pub protocol OptionSet: RawRepresentable {
    static fun fromRawValue(_ rawValue: RawValue) -> Self
}

/// A type that can encode itself into a byte span buffer.
pub protocol Encodable {
    fun encodedByteCount() -> usize
    fun encode(into buffer: mut Span<u8>, at offset: usize) -> usize
}

/// A type that can decode itself from a byte span buffer.
pub protocol Decodable {
    static fun decode(from buffer: Span<u8>, at offset: usize) -> Self?
}

/// A type that can convert itself both into and out of an external representation.
pub protocol Codable: Encodable, Decodable {}

/// Bitwise set-algebra default operations for `OptionSet` types backed by `u64`.
pub struct OptionSetBits: Sendable {
    /// Returns `true` when every bit set in `member` is also set in `mask`.
    pub static fun contains(_ mask: u64, member: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (mask & member) == member
    }

    /// Returns the bitwise union (`lhs | rhs`) of two option masks.
    pub static fun union(_ lhs: u64, _ rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        lhs | rhs
    }

    /// Returns the bitwise intersection (`lhs & rhs`) of two option masks.
    pub static fun intersection(_ lhs: u64, _ rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        lhs & rhs
    }

    /// Returns the bits present in `lhs` but not in `rhs` (`lhs & ~rhs`).
    pub static fun subtracting(_ lhs: u64, _ rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        lhs & (~rhs)
    }

    /// Returns the bitwise symmetric difference (`lhs ^ rhs`) of two option masks.
    pub static fun symmetricDifference(_ lhs: u64, _ rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        lhs ^ rhs
    }
}

/// Concrete example `OptionSet` verifying zero-overhead bitmask composition.
pub struct FilePermissions: OptionSet, Hashable, Sendable {
    type RawValue = u64
    /// Underlying bitmask storage for this permission set.
    pub let bits: u64

    /// Read permission flag (`1 << 0`).
    pub static let read: FilePermissions = FilePermissions(bits: 1)
    /// Write permission flag (`1 << 1`).
    pub static let write: FilePermissions = FilePermissions(bits: 2)
    /// Execute permission flag (`1 << 2`).
    pub static let execute: FilePermissions = FilePermissions(bits: 4)

    /// Returns the raw `u64` permission bitmask.
    pub fun rawValue() -> u64
    spec { effects no_alloc, no_recursion } { self.bits }

    /// Constructs a `FilePermissions` set from a raw `u64` bitmask.
    pub static fun fromRawValue(_ rawValue: u64) -> FilePermissions
    spec { effects no_alloc, no_recursion } { FilePermissions(bits: rawValue) }

    /// Returns `true` when both permission sets hold identical flags.
    pub operator fun ==(self, _ other: FilePermissions) -> bool
    spec { effects no_alloc, no_recursion } { self.bits == other.bits }

    /// Feeds the permission bitmask into `hasher`.
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.bits) }

    /// Returns `true` when all flags in `member` are set in `self`.
    pub fun contains(_ member: FilePermissions) -> bool
    spec { effects no_alloc, no_recursion } {
        OptionSetBits.contains(self.bits, member: member.bits)
    }

    /// Returns the union of `self` and `other`.
    pub fun union(_ other: FilePermissions) -> FilePermissions
    spec { effects no_alloc, no_recursion } {
        FilePermissions(bits: OptionSetBits.union(self.bits, other.bits))
    }

    /// Returns the intersection of `self` and `other`.
    pub fun intersection(_ other: FilePermissions) -> FilePermissions
    spec { effects no_alloc, no_recursion } {
        FilePermissions(bits: OptionSetBits.intersection(self.bits, other.bits))
    }

    /// Returns the flags in `self` that are not set in `other`.
    pub fun subtracting(_ other: FilePermissions) -> FilePermissions
    spec { effects no_alloc, no_recursion } {
        FilePermissions(bits: OptionSetBits.subtracting(self.bits, other.bits))
    }
}

suite "Wave 3 Core Protocols (Error, Identifiable, RawRepresentable, OptionSet, Codable)" {
    test "OptionSet bitmask algebra (union, intersection, subtracting, contains, Equatable)" {
        let rw = FilePermissions.read.union(FilePermissions.write)
        let rwx: FilePermissions = rw.union(FilePermissions.execute)
        let rOnly: FilePermissions = rwx.subtracting(FilePermissions.write).subtracting(FilePermissions.execute)
        expect(rw.contains(FilePermissions.read))
        expect(rw.contains(FilePermissions.write))
        expect(!rw.contains(FilePermissions.execute))
        expect(rwx.intersection(FilePermissions.write) == FilePermissions.write)
        expect(rOnly == FilePermissions.read)
        expect(FilePermissions.fromRawValue(rwx.rawValue()) == rwx)
    }
}
