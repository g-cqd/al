/// Negative fixture #120 (Wave-2 Adversarial Attack): struct `invariant` left broken on `throw` exit path (`rc=4`).
proven mod fixtures.verify.reject.inv_post_throw_broken

pub enum BadErr {
    case oops
}

pub struct Bounded50 {
    private var v: u64
    invariant { self.v <= 50 }
    pub init() { Bounded50(v: 0) }
    pub mutating fun breakThenThrow() throws(BadErr) {
        self.v = 999
        throw BadErr.oops
    }
}
