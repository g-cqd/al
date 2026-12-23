/// VeriGate Chapter 1: First `proven mod` contract.
// al:region clamp_budget
proven mod verigate.budget

/// Clamps `bytes` to `0...max`; verified against its `spec` contract at compile time.
pub fun clampBudget(_ bytes: i64, max: i64) -> i64
spec {
    requires max >= 0
    ensures  result >= 0 && result <= max
} {
    if bytes < 0 {
        0
    } else if bytes > max {
        max
    } else {
        bytes
    }
}

test "VeriGate clampBudget enforces bounds" {
    expect(clampBudget(-16, max: 1500) == 0)
    expect(clampBudget(512, max: 1500) == 512)
    expect(clampBudget(9000, max: 1500) == 1500)
}
// al:endregion clamp_budget
