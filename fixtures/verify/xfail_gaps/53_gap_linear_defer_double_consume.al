/// Adversarial Soundness Gap #53 (Linear Double-Consume via `defer`):
/// Linear `Handle` is consumed explicitly (`h.close()`) AND also consumed inside `defer { h.close() }`,
/// resulting in a double-free / double-consume at function exit.
/// Verifier currently accepts (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.linear_defer_double_consume

pub linear struct Handle {
    pub let fd: u32
    pub consuming fun close() {}
}

pub fun doubleConsumeDefer(consuming _ h: Handle) {
    defer { h.close() }
    h.close()
}
