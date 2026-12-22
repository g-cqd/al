/// Negative fixture #119 (Wave-2 Adversarial Attack): Phase 22 declarative `macro` mutating field past `invariant` (`rc=4`).
proven mod fixtures.verify.reject.inv_via_macro_mutation

macro bumpBad(x) = (x) +% 500

pub struct Cap100 {
    private var v: u64
    invariant { self.v <= 100 }
    pub init() { Cap100(v: 0) }
    pub mutating fun breakViaMacro() {
        self.v = bumpBad(self.v)
    }
}
