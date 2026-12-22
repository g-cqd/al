/// Negative fixture #121 (Wave-2 Adversarial Attack): `defer { err in ... }` breaking struct `invariant` on `throw` (`rc=4`).
proven mod fixtures.verify.reject.inv_defer_err_breaks

pub enum ErrKind {
    case bad
}

pub struct Bounded10 {
    private var v: u64
    invariant { self.v <= 10 }
    pub init() { Bounded10(v: 0) }
    pub mutating fun badDeferOnThrow() throws(ErrKind) {
        defer { err in
            self.v = 999
        }
        throw ErrKind.bad
    }
}
