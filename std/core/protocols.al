/// Value identity, error, string formatting, raw-value, case-iteration,
/// Boolean-lattice `SetAlgebra` / `OptionSet`, and serialization protocols
/// (`Error`, `Identifiable`, `CustomStringConvertible`, `LosslessStringConvertible`,
/// `RawRepresentable`, `CaseIterable`, `SetAlgebra`, `OptionSet`, `Encodable`, `Decodable`, `Codable`).
///
/// ```al
/// let rw = FilePermissions.read.union(.write)
/// expect(rw.contains(.read) && !rw.contains(.execute) && rw.count == 2)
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

/// Swift-idiomatic raw-value conversion protocol (`var rawValue` + failable `init?(rawValue:)`).
/// Unit enums conforming to `RawRepresentable` automatically synthesize `var rawValue: u32`
/// (honoring explicit `case ok = 200` values) and fail-closed `init?(rawValue: u32)` returning `nil` on invalid values.
pub protocol RawRepresentable: Equatable {
    associatedtype RawValue: Equatable
    var rawValue: RawValue { get }
    init?(rawValue: RawValue)
}

/// Swift-idiomatic case iteration protocol (`static var allCases: AllCases { get }`).
/// Unit enums conforming to `CaseIterable` automatically synthesize a zero-allocation `EAllCases`
/// `BidirectionalCollection` supporting `.count`, `.isEmpty`, `[i]`, `.first()`, `.last()`, and `for c in E.allCases`.
pub protocol CaseIterable {
    associatedtype AllCases
    static var allCases: AllCases { get }
}

/// Boolean-Lattice `SetAlgebra` protocol with hardware-accelerated cardinality,
/// strict/non-strict lattice relations, in-place mutation, and formal algebraic laws.
pub protocol SetAlgebra: Equatable {
    associatedtype Element
    var isEmpty: bool { get }
    var count: usize { get }
    fun contains(_ member: Element) -> bool
    fun union(_ other: Self) -> Self
    fun intersection(_ other: Self) -> Self
    fun subtracting(_ other: Self) -> Self
    fun symmetricDifference(_ other: Self) -> Self
    fun isSubset(of other: Self) -> bool
    fun isStrictSubset(of other: Self) -> bool
    fun isSuperset(of other: Self) -> bool
    fun isStrictSuperset(of other: Self) -> bool
    fun isDisjointWith(_ other: Self) -> bool
    mutating fun insert(_ member: Element) -> bool
    mutating fun remove(_ member: Element) -> bool
    mutating fun formUnion(_ other: Self)
    mutating fun formIntersection(_ other: Self)
    mutating fun formSymmetricDifference(_ other: Self)
    mutating fun subtract(_ other: Self)
}

/// Hardware-accelerated, CT-6-capable bit-set protocol refining `SetAlgebra` & `RawRepresentable`.
/// Structs declaring `pub let rawValue: u64` and `: OptionSet` automatically synthesize all 28 properties
/// and methods (hardware `popcount`/`tzcnt`/BLSI/BLSR, full Boolean lattice, wire sanitization, CT-6 predicates).
pub protocol OptionSet: SetAlgebra, RawRepresentable {
    var isSingleton: bool { get }
    var lowestBit: Self { get }
    var lowestBitIndex: u32 { get }
    fun containsAny(_ other: Self) -> bool
    fun removingLowestBit() -> Self
    mutating fun popLowestBit() -> Self
    fun masked(to allowed: Self) -> Self
    fun hasUnknownBits(allowed: Self) -> bool
    fun ctContains(_ member: Self) -> u64
    fun ctIsSubset(of other: Self) -> u64
}

/// A type that can encode itself into a byte span buffer.
pub protocol Encodable {
    fun encodedByteCount() -> usize
    fun encode(into buffer: inout Span<u8>, at offset: usize) -> usize
}

/// A type that can decode itself from a byte span buffer.
pub protocol Decodable {
    static fun decode(from buffer: Span<u8>, at offset: usize) -> Self?
}

/// A type that can convert itself both into and out of an external representation.
pub protocol Codable: Encodable, Decodable {}

/// Canonical 64-bit random number generator protocol (`FastRandom`, `CSPRNG`).
///
/// Conforming types expose `static var isCryptographic: bool` so callers can enforce
/// cryptographic vs deterministic simulation generators at zero runtime cost.
pub protocol RandomNumberGenerator {
    /// Returns `true` iff this generator is cryptographically secure (`CSPRNG`).
    static var isCryptographic: bool { get }
    /// Advances generator state and returns the next uniform 64-bit unsigned integer.
    mutating fun nextU64() -> u64
}

/// Hardware-accelerated & CT-6 constant-time bit-set primitives for `u64` `OptionSet`s.
pub struct OptionSetBits: Sendable {
    /// Hardware single-instruction cardinality (`Bits.popcount64` -> ARM64 `cnt` / x86 `popcnt`).
    pub static fun popcount(_ mask: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        Bits.popcount64(mask) as usize
    }

    /// Isolates the lowest set bit (`BLSI`: `mask & (0 -% mask)`), or `0` if empty.
    pub static fun lowestBit(_ mask: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        mask & (0 -% mask)
    }

    /// Clears the lowest set bit (`BLSR`: `mask & (mask -% 1)`).
    pub static fun clearLowestBit(_ mask: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        mask & (mask -% 1)
    }

    /// Hardware lowest set bit index (`Bits.trailingZeros64`), or `64` when `mask == 0`.
    pub static fun lowestBitIndex(_ mask: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        mask == 0 ? 64 : (Bits.trailingZeros64(mask) as u32)
    }

    /// Returns `true` iff `mask` has exactly 1 bit set (power of two).
    pub static fun isSingleton(_ mask: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        mask != 0 && (mask & (mask -% 1)) == 0
    }

    /// Returns `true` when every bit set in `member` is also set in `mask`.
    pub static fun contains(_ mask: u64, member: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (mask & member) == member
    }

    /// Returns `true` when `lhs` and `rhs` share at least one bit.
    pub static fun containsAny(_ lhs: u64, _ rhs: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (lhs & rhs) != 0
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
        lhs & (0xFFFF_FFFF_FFFF_FFFF ^ rhs)
    }

    /// Returns the bitwise symmetric difference (`lhs ^ rhs`) of two option masks.
    pub static fun symmetricDifference(_ lhs: u64, _ rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        lhs ^ rhs
    }

    /// Returns `true` iff `lhs` is a subset of `rhs` (`(lhs & rhs) == lhs`).
    pub static fun isSubset(_ lhs: u64, of rhs: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (lhs & rhs) == lhs
    }

    /// Returns `true` iff `lhs` is a strict subset of `rhs` (`lhs != rhs && (lhs & rhs) == lhs`).
    pub static fun isStrictSubset(_ lhs: u64, of rhs: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        lhs != rhs && (lhs & rhs) == lhs
    }

    /// Returns `true` iff `lhs` and `rhs` share no bits (`(lhs & rhs) == 0`).
    pub static fun isDisjoint(_ lhs: u64, _ rhs: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (lhs & rhs) == 0
    }

    /// Sanitizes untrusted wire bits against `allowedMask` (`raw & allowedMask`).
    pub static fun masked(_ raw: u64, allowedMask: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        raw & allowedMask
    }

    /// Returns `true` iff `raw` carries any undefined/reserved bit outside `allowedMask`.
    pub static fun hasUnknownBits(_ raw: u64, allowedMask: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (raw & (0xFFFF_FFFF_FFFF_FFFF ^ allowedMask)) != 0
    }

    /// Constant-time (CT-6 branchless) equality predicate returning `1` if `lhs == rhs`, else `0`.
    pub static fun ctEquals(_ lhs: u64, _ rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let diff: u64 = lhs ^ rhs
        1 -% (((diff | (0 -% diff)) >> 63) & 1)
    }

    /// Constant-time (CT-6 branchless) membership predicate returning `1` if `member ⊆ mask`, else `0`.
    pub static fun ctContains(_ mask: u64, member: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        OptionSetBits.ctEquals(mask & member, member)
    }

    /// Constant-time (CT-6 branchless) subset predicate returning `1` if `lhs ⊆ rhs`, else `0`.
    pub static fun ctIsSubset(_ lhs: u64, of rhs: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        OptionSetBits.ctEquals(lhs & rhs, lhs)
    }

    /// Constant-time (CT-6 branchless) conditional select: returns `whenTrue` if `condBit == 1`, else `whenFalse`.
    pub static fun ctSelect(_ condBit: u64, whenTrue: u64, whenFalse: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let m: u64 = 0 -% (condBit & 1)
        (whenTrue & m) | (whenFalse & (0xFFFF_FFFF_FFFF_FFFF ^ m))
    }
}

/// Canonical `OptionSet` demonstrating bit-set synthesis
/// (hardware `count`/`lowestBit`/BLSR `popLowestBit`, full Boolean lattice, CT-6 predicates, and 0-call POD `Equatable`/`Hashable`).
pub struct FilePermissions: OptionSet, Equatable, Hashable, Sendable {
    type RawValue = u64
    /// Underlying bitmask storage for this permission set.
    pub let rawValue: u64

    /// Empty permission set (`0`).
    pub static let empty: FilePermissions = FilePermissions(rawValue: 0)
    /// Read permission flag (`1 << 0`).
    pub static let read: FilePermissions = FilePermissions(rawValue: 1)
    /// Write permission flag (`1 << 1`).
    pub static let write: FilePermissions = FilePermissions(rawValue: 2)
    /// Execute permission flag (`1 << 2`).
    pub static let execute: FilePermissions = FilePermissions(rawValue: 4)
    /// All defined permission flags (`read | write | execute`).
    pub static let allKnown: FilePermissions = FilePermissions(rawValue: 7)
}

test "FilePermissions & OptionSetBits satisfy SetAlgebra, hardware ops, and CT-6 laws" {
    let rw: FilePermissions = FilePermissions.read.union(.write)
    let rwx: FilePermissions = rw.union(.execute)
    expect(FilePermissions.empty.isEmpty && rw.count == 2 && rwx.count == 3)
    expect(FilePermissions.execute.isSingleton && FilePermissions.execute.lowestBitIndex == 2)
    expect(rw.contains(.read) && rw.contains(.write) && !rw.contains(.execute))
    expect(rw.isSubset(of: rwx) && rw.isStrictSubset(of: rwx) && rwx.isSuperset(of: rw))
    expect(rw.isDisjointWith(.execute) && rw.containsAny(.write))
    expect(rwx.intersection(.execute) == .execute)
    expect(rwx.subtracting(.write) == FilePermissions.read.union(.execute))
    expect(rw.symmetricDifference(FilePermissions.write.union(.execute)) == FilePermissions.read.union(.execute))

    let badWire = FilePermissions(rawValue: 1 | 4 | 0x80)
    expect(badWire.hasUnknownBits(allowed: .allKnown))
    expect(badWire.masked(to: .allKnown) == FilePermissions.read.union(.execute))
    expect(rwx.ctContains(.write) == 1 && rw.ctContains(.execute) == 0)
    expect(rw.ctIsSubset(of: rwx) == 1 && rwx.ctIsSubset(of: rw) == 0)
    expect(OptionSetBits.ctSelect(1, whenTrue: 42, whenFalse: 99) == 42)
    expect(OptionSetBits.ctSelect(0, whenTrue: 42, whenFalse: 99) == 99)

    var h1 = Hasher(k0: 1, k1: 2)
    var h2 = Hasher(k0: 1, k1: 2)
    rwx.hash(into: &h1)
    FilePermissions(rawValue: 7).hash(into: &h2)
    expect(h1.finalize() == h2.finalize())
}
