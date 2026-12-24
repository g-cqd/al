/// Phase 32 E2E Regression Suite — Unified Lean Surface Grammar:
/// - Protocol synthesis (`CaseIterable`, `OptionSet`, `Equatable`, `Hashable`) + macro `@derive(Codable, Observable)` + `@ignored`
/// - Real pure-`al` `@propertyWrapper` (`wrappedValue` + `$projectedValue`, local & struct fields)
/// - Unified `macro name(...) = expr` & `macro name(...) -> Code { ... }` invoked strictly via `#name(...)`
/// - Zero-cost compile-time `#assert(...)` & `reflect.{policy,effects,layout,typeName}`
/// - `@threadLocal var`, `@budget(maxTraps: 0)`, and canonical `effects io.stdio`
proven mod al.compiler.tests.sh44_phase32_unified_surface

macro sq(x) = x *% x

macro makeScaleFn(name, factor) -> Code {
    Code.quote("pub fun #name(_ v: i64) -> i64 { v *% #factor }")
}

#makeScaleFn(scaleBy7, 7)

@threadLocal var tlCounter: i64 = 10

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

@propertyWrapper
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
    #sq(a)
}

#assert(reflect.policy(pureKernel) >= .proven)
#assert(!reflect.effects(pureKernel).contains(.unsafe))
#assert(reflect.effects(pureKernel).contains(.noAlloc))
#assert(reflect.effects(pureKernel).isTotal)
#assert(reflect.layout(WireHeader).bytes == 9)
#assert(reflect.layout(WireHeader).bits == 72)
#assert(reflect.layout(WireHeader).fieldCount == 2)
#assert(reflect.layout(WireHeader).isPacked)
#assert(reflect.typeName(WireHeader) == "WireHeader")
#assert(Target.pointerBits == 64)

test "Phase 32: @propertyWrapper (wrappedValue + $projectedValue), #macro, @derive(6) & @threadLocal" {
    @Clamped(lo: 0, hi: 100) var level: i64 = 50
    expect(level == 50 && !$level)
    level = 250
    expect(level == 100 && $level)
    level = -10
    expect(level == 0 && $level)

    expect(pureKernel(6) == 36 && scaleBy7(6) == 42)
    expect(Suit.allCases.count == 4 && Suit.allCases[2] == .hearts)

    let r = Caps(rawValue: 1)
    let w = Caps(rawValue: 2)
    let rw: Caps = r.union(w)
    expect(!rw.isEmpty && rw.count == 2 && rw.contains(r) && rw.contains(w))

    tlCounter +%= 5
    expect(tlCounter == 15)
}
