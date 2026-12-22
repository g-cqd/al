/// Negative fixture: `switch` default arm assigns `self.n = 99`, violating `self.n <= 10`.
proven mod fixtures.verify.reject.inv_switch_branch_breaks

pub struct S {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        S(n: 0)
    }

    pub mutating fun viaSwitch(k: u64) {
        switch k {
            case 0 { self.n = 1 }
            default { self.n = 99 }
        }
    }
}
