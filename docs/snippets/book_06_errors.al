proven mod docs.snippets.book_06_errors

// al:region math_error
pub enum MathError {
    case divisionByZero
    case outOfBounds(usize)

    pub fun code() -> i32 {
        switch self {
            case .divisionByZero { 1 }
            case .outOfBounds(_) { 2 }
        }
    }
}
// al:endregion math_error

// al:region divide_throws
pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {
    if b == 0 {
        throw .divisionByZero
    }
    a / b
}

pub fun divideTwice(_ a: u64, by b: u64, then c: u64) throws(MathError) -> u64 {
    let q1: u64 = try divide(a, by: b)
    try divide(q1, by: c)
}
// al:endregion divide_throws

// al:region safe_ratio
pub fun safeRatio(_ a: u64, _ b: u64) -> u64 {
    do {
        try divide(a, by: b)
    } catch e {
        let _code: i32 = e.code()
        0
    }
}
// al:endregion safe_ratio

// al:region tracked_divide
pub fun trackedDivide(_ a: u64, by b: u64, counters: inout Span<u64>) throws(MathError) -> u64
spec {
    requires counters.count >= 2
} {
    defer { counters[0] = counters[0] +% 1 }          // Runs on every exit
    defer(on_error) { counters[1] = counters[1] +% 1 } // Runs ONLY on throw
    try divide(a, by: b)
}
// al:endregion tracked_divide

// al:region error_suite
suite "typed error propagation" {
    throws test "divide succeeds on non-zero divisor" {
        let q: u64 = try divide(42, by: 6)
        expect(q == 7)
    }

    test "divide catches divisionByZero cleanly" {
        let code: i32 = do {
            let _q: u64 = try divide(42, by: 0)
            0
        } catch e {
            e.code()
        }
        expect(code == 1)
    }
}
// al:endregion error_suite

test "safeRatio and trackedDivide behave accurately" {
    expect(safeRatio(42, 6) == 7)
    expect(safeRatio(42, 0) == 0)
    var counters = Span<u64>(stack: 2)
    let failed: bool = do {
        let _ = try trackedDivide(10, by: 0, &counters)
        false
    } catch _ {
        true
    }
    expect(failed && counters[0] == 1 && counters[1] == 1)
}
