/// Negative fixture: relational invariant `self.lo <= self.hi` violated by `self.lo = self.hi +% 1`.
proven mod fixtures.verify.reject.inv_relational_lo_gt_hi

pub struct Interval {
    private var lo: u64
    private var hi: u64
    invariant { self.lo <= self.hi }

    pub init() {
        Interval(lo: 0, hi: 10)
    }

    pub mutating fun invert() {
        self.lo = self.hi +% 1
    }
}
