/// Positive contrast fixture: valid dual-field invariant using De Morgan `||` early return + `+%= 1` + LIFO `defer`.
proven mod fixtures.verify.accept.valid_demorgan_dual_invariant

pub struct DualQuota {
    private var used: u64
    private var reserved: u64
    invariant { self.used <= 32 && self.reserved <= 16 }

    pub init() {
        DualQuota(used: 0, reserved: 0)
    }

    pub mutating fun take() {
        if self.used >= 32 || self.reserved >= 16 {
            return
        }
        self.used +%= 1
        self.reserved +%= 1
    }
}
