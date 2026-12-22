/// W1 Red-TDD (Study 29 PCO-1+2+10): Proof-Gated Bounds Elision + `nuw`/`nsw` + `CT-6` Secret Firewall.
proven mod fixtures.verify.pco.w1_bounds_nuw_ct6

/// Verified bounded accumulator with formal struct invariant (`0 <= total <= 2000`).
pub struct BoundedSum {
    private var total: u64
    invariant { self.total <= 2000 }

    /// Initializes the accumulator to `0`.
    pub init() {
        BoundedSum(total: 0)
    }

    /// Adds a bounded delta (`<= 1000`) when capacity permits.
    pub mutating fun addSafe(_ delta: u64) {
        if delta > 1000 || self.total > 1000 {
            return
        }
        self.total +%= delta
    }

    /// Returns the accumulated sum (`<= 2000`).
    pub fun value() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result <= 2000
    } {
        self.total
    }
}

/// Public bounded addition: proven overflow-free (`a + b <= 2000`), eligible for `add nuw`.
pub fun pcoBoundedAdd(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires a <= 1000 && b <= 1000
    ensures result <= 2000
} {
    a + b
}

/// Constant-time secret addition: MUST NEVER receive UB-exploiting `nuw` / `nsw` flags (`CT-6`).
pub fun pcoSecretCtAdd(_ a: secret u64, _ b: secret u64) -> secret u64
spec {
    effects constant_time, no_alloc, no_recursion
} {
    a +% b
}

suite "W1 Red-TDD — Bounded nuw & CT-6 Secret Firewall" {
    test "bounded addition and invariant accumulator produce exact values" {
        expect(pcoBoundedAdd(400, 600) == 1000)
        var s = BoundedSum()
        s.addSafe(750)
        s.addSafe(250)
        expect(s.value() == 1000)
    }
}
