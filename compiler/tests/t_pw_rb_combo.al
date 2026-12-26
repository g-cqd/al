/// E2E Regression Suite — `BS13-C1` (SE-0373): `@propertyWrapper` + `@resultBuilder` + `@derive(Observable)` (`t715`).
///
/// Verifies that running `PropertyWrapperSynth` BEFORE `ResultBuilderSynth` in `DriverDerive` allows:
/// 1. `@Clamped var` local variables (and `$projectedValue`) inside `@SumBuilder` functions without
///    corrupting `buildBlock(...)` statement splitting,
/// 2. `@Clamped` stored fields inside `@derive(Observable)` structs alongside tracked reactive fields.
proven mod compiler.tests.t_pw_rb_combo

use al.std.ui.core.observation

/// Clamps an `i64` into `0...maxVal` and exposes whether clamping occurred via `projectedValue`.
@propertyWrapper
pub struct Clamped {
    pub var wrappedValue: i64
    pub var projectedValue: i64

    pub init(wrappedValue: i64, maxVal: i64) {
        let clamped: i64 = wrappedValue < 0 ? 0 : (wrappedValue > maxVal ? maxVal : wrappedValue)
        Clamped(wrappedValue: clamped, projectedValue: clamped != wrappedValue ? 1 : 0)
    }
}

/// Result builder summing `i64` components, supporting `if`/`else` and optional branches.
@resultBuilder
pub struct SumBuilder {
    pub static fun buildBlock(_ a: i64, _ b: i64) -> i64 { a +% b }
    pub static fun buildBlock(_ a: i64, _ b: i64, _ c: i64) -> i64 { (a +% b) +% c }
    pub static fun buildOptional(_ x: i64?) -> i64 { x ?? 0 }
    pub static fun buildEither(first: i64) -> i64 { first }
    pub static fun buildEither(second: i64) -> i64 { second }
}

/// Observable model combining a `@Clamped` wrapped field with tracked reactive fields.
@derive(Observable)
pub struct ScoreBoard {
    @Clamped(maxVal: 100)
    pub var score: i64
    pub var level: i64
}

/// `@SumBuilder` function declaring a `@Clamped` local variable (exact SE-0373 interaction test).
@SumBuilder
pub fun computeReward(_ rawBonus: i64, includeExtra: bool) -> i64 {
    @Clamped(maxVal: 50)
    var bonus: i64 = rawBonus
    bonus
    $bonus
    if includeExtra { 10 }
}

test "t715: @propertyWrapper before @resultBuilder lowers wrapped locals inside @Builder and @derive(Observable)" {
    // 1. Inside @SumBuilder: rawBonus=120 clamps to 50, $bonus == 1, optional +10 -> 61
    expect(computeReward(120, includeExtra: true) == 61)
    // 2. Unclamped rawBonus=20: bonus=20, $bonus == 0, optional skipped -> 20
    expect(computeReward(20, includeExtra: false) == 20)
    // 3. Negative rawBonus=-9 clamps to 0, $bonus == 1, optional +10 -> 11
    expect(computeReward(-9, includeExtra: true) == 11)

    // 4. @Clamped field + @derive(Observable) composition: backing _score is @ignored; level is tracked
    var reg = ObservationRegistrar()
    var board = ScoreBoard(_score: Clamped(wrappedValue: 175, maxVal: 100), level: 1)
    expect(board.score == 100 && board.$score == 1 && board.level == 1)
    expect(ScoreBoard.trackedFieldCount() == 1)
    reg.beginTracking()
    let lv0: i64 = board.getLevel(&reg)
    let maskLv: u64 = reg.endTracking()
    expect(lv0 == 1 && maskLv == ScoreBoard.keyPathLevel())
    board.setLevel(2, &reg)
    expect(board.level == 2 && reg.needsInvalidation(observedMask: maskLv))
}
