/// E2E Regression Suite — Unified Lean Surface Grammar:
/// - Protocol synthesis (`CaseIterable`, `OptionSet`, `Equatable`, `Hashable`) + macro `@derive(Codable, Observable)` + `@ignored`
/// - Real `al` `@propertyWrapper` (`wrappedValue` + `$projectedValue`, local & struct fields)
/// - Unified `macro name(...) = expr` & `macro name(...) -> Code { ... }` invoked strictly via `#name(...)`
/// - Zero-cost compile-time `#assert(...)` & `reflect.{policy,effects,layout,typeName}`
/// - `@threadLocal var`, `@budget(maxTraps: 0)`, and canonical `effects io.stdio`
proven mod al.compiler.tests.t_unified_attributes_macros





pub fun scaleBy7(_ v: i64) -> i64 { v *% 7 }

pub struct AlTls_tlCounter {
    pub static fun get() -> i64 {
        var base: u64 = unsafe { UnsafeRawBuffer.tlsGet() }
        if base == 0 {
            base = unsafe { UnsafeRawBuffer.alloc(1024) }
            unsafe { UnsafeRawBuffer.tlsSet(base) }
        }
        var p: *u64 = base as *u64
        let mask: u64 = unsafe { p[64] }
        let bit: u64 = (1 as u64) << 0
        if (mask & bit) == 0 {
            let iv: i64 = (10)
            unsafe { p[0] = iv as u64 }
            unsafe { p[64] = mask | bit }
            return iv
        }
        let rawV: u64 = unsafe { p[0] }
        rawV as i64
    }
    pub static fun set(_ v: i64) {
        var base: u64 = unsafe { UnsafeRawBuffer.tlsGet() }
        if base == 0 {
            base = unsafe { UnsafeRawBuffer.alloc(1024) }
            unsafe { UnsafeRawBuffer.tlsSet(base) }
        }
        var p: *u64 = base as *u64
        let mask: u64 = unsafe { p[64] }
        let bit: u64 = (1 as u64) << 0
        unsafe { p[0] = v as u64 }
        unsafe { p[64] = mask | bit }
    }
}

pub enum Suit: CaseIterable {
    case clubs
    case diamonds
    case hearts
    case spades
}

pub struct Caps: OptionSet {
    pub let rawValue: u64
}

pub packed struct WireHeader {
    pub let tag: u8
    pub let payload: u64
}

pub struct Clamped {
    pub var storage: i64
    pub let lo: i64
    pub let hi: i64

    pub init(wrappedValue: i64, lo: i64, hi: i64) {
        let v: i64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        Clamped(storage: v, lo: lo, hi: hi)
    }

    pub var wrappedValue: i64 {
        get { self.storage }
        set {
            let v: i64 = newValue < self.lo ? self.lo : (newValue > self.hi ? self.hi : newValue)
            self.storage = v
        }
    }

    pub var projectedValue: bool {
        self.storage == self.lo || self.storage == self.hi
    }
}

@budget(maxTraps: 0)
pub fun pureKernel(_ a: i64) -> i64
spec {
    effects no_alloc, no_recursion
} {
    ((a) *% (a))
}












test "@propertyWrapper (wrappedValue + $projectedValue), #macro, @derive(6) & @threadLocal" {
    var _level = Clamped(wrappedValue: 50, lo: 0, hi: 100)
    expect(_level.wrappedValue == 50 && !_level.projectedValue)
    _level.wrappedValue = 250
    expect(_level.wrappedValue == 100 && _level.projectedValue)
    _level.wrappedValue = -10
    expect(_level.wrappedValue == 0 && _level.projectedValue)

    expect(pureKernel(6) == 36 && scaleBy7(6) == 42)
    expect(Suit.allCases.count == 4 && Suit.allCases[2] == .hearts)

    let r = Caps(rawValue: 1)
    let w = Caps(rawValue: 2)
    let rw: Caps = r.union(w)
    expect(!rw.isEmpty && rw.count == 2 && rw.contains(r) && rw.contains(w))

    AlTls_tlCounter.set(AlTls_tlCounter.get() +% (5))
    expect(AlTls_tlCounter.get() == 15)
}


pub struct SuitAllCases: Sendable {
    pub let _tag: u8
    pub var count: usize { 4 }
    pub var isEmpty: bool { false }
    pub var startIndex: usize { 0 }
    pub var endIndex: usize { 4 }
    pub subscript(self, _ index: usize) -> Suit {
        switch index {
            case 0 { Suit.clubs }
            case 1 { Suit.diamonds }
            case 2 { Suit.hearts }
            case 3 { Suit.spades }
            default {
                unsafe { UnsafeRawBuffer.trap() }
                Suit.clubs }
        }
    }
    pub fun first() -> Suit? { Suit.clubs }
    pub fun last() -> Suit? { Suit.spades }
}
extend Suit {
    pub static var allCases: SuitAllCases { SuitAllCases(_tag: 0) }
}

extend Caps {
    pub var isEmpty: bool { self.rawValue == 0 }
    pub var count: usize { Bits.popcount64(self.rawValue) as usize }
    pub var isSingleton: bool { self.rawValue != 0 && (self.rawValue & (self.rawValue -% 1)) == 0 }
    pub var lowestBit: Caps { Caps(rawValue: self.rawValue & (0 -% self.rawValue)) }
    pub var lowestBitIndex: u32 { self.rawValue == 0 ? 64 : (Bits.trailingZeros64(self.rawValue) as u32) }
    pub fun contains(_ member: Caps) -> bool { (self.rawValue & member.rawValue) == member.rawValue }
    pub fun containsAny(_ other: Caps) -> bool { (self.rawValue & other.rawValue) != 0 }
    pub fun union(_ other: Caps) -> Caps { Caps(rawValue: self.rawValue | other.rawValue) }
    pub fun intersection(_ other: Caps) -> Caps { Caps(rawValue: self.rawValue & other.rawValue) }
    pub fun symmetricDifference(_ other: Caps) -> Caps { Caps(rawValue: self.rawValue ^ other.rawValue) }
    pub fun subtracting(_ other: Caps) -> Caps { Caps(rawValue: self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ other.rawValue)) }
    pub fun removingLowestBit() -> Caps { Caps(rawValue: self.rawValue & (self.rawValue -% 1)) }
    pub fun isSubset(of other: Caps) -> bool { (self.rawValue & other.rawValue) == self.rawValue }
    pub fun isStrictSubset(of other: Caps) -> bool { self.rawValue != other.rawValue && (self.rawValue & other.rawValue) == self.rawValue }
    pub fun isSuperset(of other: Caps) -> bool { (self.rawValue & other.rawValue) == other.rawValue }
    pub fun isStrictSuperset(of other: Caps) -> bool { self.rawValue != other.rawValue && (self.rawValue & other.rawValue) == other.rawValue }
    pub fun isDisjointWith(_ other: Caps) -> bool { (self.rawValue & other.rawValue) == 0 }
    pub mutating fun insert(_ member: Caps) -> bool {
        let added: bool = (self.rawValue & member.rawValue) != member.rawValue
        self = Caps(rawValue: self.rawValue | member.rawValue)
        added
    }
    pub mutating fun remove(_ member: Caps) -> bool {
        let had: bool = (self.rawValue & member.rawValue) != 0
        self = Caps(rawValue: self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ member.rawValue))
        had
    }
    pub mutating fun formUnion(_ other: Caps) { self = Caps(rawValue: self.rawValue | other.rawValue) }
    pub mutating fun formIntersection(_ other: Caps) { self = Caps(rawValue: self.rawValue & other.rawValue) }
    pub mutating fun formSymmetricDifference(_ other: Caps) { self = Caps(rawValue: self.rawValue ^ other.rawValue) }
    pub mutating fun subtract(_ other: Caps) { self = Caps(rawValue: self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ other.rawValue)) }
    pub mutating fun popLowestBit() -> Caps {
        let low: u64 = self.rawValue & (0 -% self.rawValue)
        self = Caps(rawValue: self.rawValue & (self.rawValue -% 1))
        Caps(rawValue: low)
    }
    pub fun masked(to allowed: Caps) -> Caps { Caps(rawValue: self.rawValue & allowed.rawValue) }
    pub fun hasUnknownBits(allowed: Caps) -> bool { (self.rawValue & (0xFFFF_FFFF_FFFF_FFFF ^ allowed.rawValue)) != 0 }
    pub fun ctContains(_ member: Caps) -> u64 {
        let diff: u64 = (self.rawValue & member.rawValue) ^ member.rawValue
        1 -% (((diff | (0 -% diff)) >> 63) & 1)
    }
    pub fun ctIsSubset(of other: Caps) -> u64 {
        let diff: u64 = (self.rawValue & other.rawValue) ^ self.rawValue
        1 -% (((diff | (0 -% diff)) >> 63) & 1)
    }
}
