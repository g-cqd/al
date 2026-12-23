// al:region clamp_score
proven mod app.score

/// Keeps `value` within `0...max`, checked against its `spec` contract at compile time.
pub fun clampScore(_ value: i64, max: i64) -> i64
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

test "clampScore enforces bounds" {
    expect(clampScore(-5, max: 100) == 0)
    expect(clampScore(42, max: 100) == 42)
    expect(clampScore(150, max: 100) == 100)
}
// al:endregion clamp_score
