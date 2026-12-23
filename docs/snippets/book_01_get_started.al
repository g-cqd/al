// al:region hello
mod app.hello

/// Returns the larger of two integers.
pub fun larger(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

pub fun main() -> i32 {
    let answer: i32 = larger(12, 42)
    answer == 42 ? 0 : 1
}
// al:endregion hello

// al:region hello_test
/// Returns the larger of two integers.
pub fun pickLarger(_ a: i32, _ b: i32) -> i32 {
    a >= b ? a : b
}

test "pickLarger picks the greater value" {
    expect(pickLarger(3, 9) == 9)
    expect(pickLarger(42, 12) == 42)
}
// al:endregion hello_test
