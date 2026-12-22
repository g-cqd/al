/// Adversarial Soundness Gap #54 (Linear Resource Leak on `throw` Path):
/// Linear `Fd` is only closed on the normal return path and leaked when `throw IoErr.fail` executes.
/// Verifier currently accepts (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.linear_throw_leak

pub enum IoErr {
    case fail
}

pub linear struct Fd {
    pub let id: u32
    pub consuming fun close() {}
}

pub fun leakOnThrow(consuming _ f: Fd, _ bad: bool) throws(IoErr) {
    if bad {
        throw IoErr.fail
    }
    f.close()
}
