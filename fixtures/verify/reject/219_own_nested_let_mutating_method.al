// Reject (R6-P0-4 / 1A): invoking a `mutating` method on a nested field of an immutable `let` binding
// (`p.a.inc()`) MUST be rejected by `OwnershipCheck` via chained `receiverMethod` resolution.
mod fixtures.verify.reject.own_nested_let_mutating_method

pub struct Inner {
    pub var x: u32
    pub mutating fun inc() { self.x +%= 1 }
}

pub struct Outer {
    pub var a: Inner
    pub var b: u32
}

pub fun bad() -> u32 {
    let p = Outer(a: Inner(x: 1), b: 0)
    p.a.inc()
    p.a.x
}
