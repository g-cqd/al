/// Negative fixture: external free function directly invoking `SecretCap(n: 999)` violates invariant encapsulation (SR-15).
proven mod fixtures.verify.reject.inv_external_ctor_bypass

pub struct SecretCap {
    private var n: u64
    invariant { self.n <= 10 }

    pub init() {
        SecretCap(n: 0)
    }
}

pub fun bypass() -> SecretCap {
    SecretCap(n: 999)
}
