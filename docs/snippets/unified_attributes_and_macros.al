/// Executable Phase 32 showcase: unified @derive(6), @ignored, @threadLocal, real @propertyWrapper
/// (wrappedValue + $projectedValue), #macro(...), #assert(reflect.*), @budget, and effects io.stdio.
proven mod docs.snippets.unified_attributes_and_macros

// al:region property_wrapper_and_derives
use al.std.io.stdio
use al.std.ui.core.observation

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

@derive(Observable)
pub struct SessionModel {
    pub var activeCount: u64
    @ignored pub var cacheHint: u64
}

pub fun greetStdio()
spec {
    effects io.stdio
} {
    IO.println("phase 32 unified io.stdio")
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

test "Phase 32 @propertyWrapper, #macro, @derive & @threadLocal" {
    @Clamped(lo: 0, hi: 100) var level: i64 = 50
    expect(level == 50 && !$level)
    level = 250
    expect(level == 100 && $level)

    expect(#sq(6) == 36 && scaleBy7(6) == 42)
    expect(Suit.allCases.count == 4 && Suit.allCases[2] == .hearts)
    let rw: Caps = Caps(rawValue: 1).union(Caps(rawValue: 2))
    expect(!rw.isEmpty && rw.count == 2 && rw.contains(Caps(rawValue: 1)))

    tlCounter +%= 5
    expect(tlCounter == 15)
}
// al:endregion property_wrapper_and_derives
