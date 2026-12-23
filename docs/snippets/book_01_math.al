// al:region clamp_non_neg
proven mod app.math

/// Clamps `value` to `0...max`; verified against its `spec` contract at compile time.
pub fun clampNonNeg(_ value: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if value < 0 {
        0
    } else if value > max {
        max
    } else {
        value
    }
}

test "clampNonNeg enforces bounds" {
    expect(clampNonNeg(-5, max: 100) == 0)
    expect(clampNonNeg(42, max: 100) == 42)
    expect(clampNonNeg(150, max: 100) == 100)
}
// al:endregion clamp_non_neg
