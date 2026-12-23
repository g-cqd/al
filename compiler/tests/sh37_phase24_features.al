/// Phase 24 End-to-End Parity Suite:
/// - `@resultBuilder` (`buildBlock`, `buildPartialBlock`, `buildEither`, `buildOptional`)
/// - Runnable `///` fenced ```` ```al ```` doc tests (`al test --doc`) & ```` ```al no-run ````
/// - KeyPath literals (`\Type.field`, `\.field`, `obj[keyPath: kp]`, writable `obj[keyPath: kp] = v`)
/// - `threadlocal var` (per-thread lazy-initialized TLS isolation across concurrent `TaskGroup` workers)
/// - `@dynamicMemberLookup` & `@dynamicCallable` lowering
///
/// ```al
/// expect(buildWeightedSum(useHigh: true, includeBonus: true) == 37)
/// expect(buildDigits() == 1234)
/// ```
/// ```al no-run
/// let checkedOnly: i64 = buildWeightedSum(useHigh: false, includeBonus: false)
/// ```
mod compiler.tests.sh37_phase24_features

threadlocal var tlScore: i64 = 100
threadlocal var tlReady: bool = false

pub fun cstrLen(_ s: Str) -> i64 {
    var n: u64 = 0
    for unsafe { UnsafeRawBuffer.stringByte(s, at: n) } != 0 limit 64 {
        n +%= 1
    }
    n as i64
}

/// Struct for KeyPath read/write verification.
pub struct Vec2 {
    pub var x: i64
    pub var y: i64
}

@resultBuilder
pub struct WeightedSumBuilder {
    pub static fun buildBlock(_ a: i64, _ b: i64, _ c: i64) -> i64 { a +% b +% c }
    pub static fun buildEither(first v: i64) -> i64 { v }
    pub static fun buildEither(second v: i64) -> i64 { v }
    pub static fun buildOptional(_ v: i64?) -> i64 { v ?? 0 }
}

@resultBuilder
pub struct DigitFoldBuilder {
    pub static fun buildPartialBlock(first: i64) -> i64 { first }
    pub static fun buildPartialBlock(accumulated: i64, next: i64) -> i64 { accumulated *% 10 +% next }
}

@WeightedSumBuilder
pub fun buildWeightedSum(useHigh: bool, includeBonus: bool) -> i64 {
    let base: i64 = 10
    base
    if useHigh { 20 } else { 5 }
    if includeBonus { 7 }
}

@DigitFoldBuilder
pub fun buildDigits() -> i64 {
    1
    2
    3
    4
}

@dynamicMemberLookup
pub struct DynamicConfig {
    pub let base: i64

    pub fun dynamicMember(_ key: Str) -> i64 {
        self.base +% cstrLen(key)
    }
}

@dynamicCallable
pub struct BiasAccumulator {
    pub let bias: i64

    pub fun dynamicallyCall(withArguments args: Span<i64>) -> i64 {
        var total: i64 = self.bias
        for i in 0..args.count {
            total +%= args[i]
        }
        total
    }
}

@dynamicCallable
pub struct PairMultiplier {
    pub let scale: i64

    pub fun dynamicallyCall(_ a: i64, _ b: i64) -> i64 {
        (a +% b) *% self.scale
    }
}

test "Phase 24: @resultBuilder lowers buildBlock, buildEither, buildOptional, and buildPartialBlock" {
    expect(buildWeightedSum(useHigh: true, includeBonus: true) == 37)
    expect(buildWeightedSum(useHigh: true, includeBonus: false) == 30)
    expect(buildWeightedSum(useHigh: false, includeBonus: true) == 22)
    expect(buildWeightedSum(useHigh: false, includeBonus: false) == 15)
    expect(buildDigits() == 1234)
}

test "Phase 24: KeyPath literals (\\Type.field and \\.field) support typed get and write" {
    let kpX = \Vec2.x
    let kpY = \Vec2.y
    var v = Vec2(x: 11, y: 22)
    expect(v[keyPath: kpX] == 11 && v[keyPath: kpY] == 22)
    v[keyPath: kpX] = 77
    v[keyPath: \.y] = 88
    expect(v.x == 77 && v.y == 88 && v[keyPath: \.x] == 77)
}

test "Phase 24: threadlocal var initializes lazily and isolates per-thread mutations" {
    expect(tlScore == 100 && !tlReady)
    tlScore +%= 25
    tlReady = true
    expect(tlScore == 125 && tlReady)
    var workerSeen = Span<i64>(stack: 4)
    TaskGroup.run(4) { wid in
        let initial: i64 = tlScore
        tlScore = initial +% ((wid as i64) *% 10)
        workerSeen[wid] = tlScore
    }
    expect(tlScore == 125)
    expect(workerSeen[0] == 100 && workerSeen[1] == 110 && workerSeen[2] == 120 && workerSeen[3] == 130)
}

test "Phase 24: @dynamicMemberLookup and @dynamicCallable lower cleanly while preserving real fields" {
    let cfg = DynamicConfig(base: 100)
    expect(cfg.base == 100)
    expect(cfg.port == 104)
    expect(cfg.timeout == 107)

    let acc = BiasAccumulator(bias: 10)
    expect(acc(1, 2, 3, 4) == 20)

    let mul = PairMultiplier(scale: 3)
    expect(mul(4, 6) == 30)
}
