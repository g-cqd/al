/// Negative fixture: short-circuit `a != 0 && b != 0` on `secret u64` branches on `a`, leaking secret via timing.
proven mod fixtures.verify.reject.ifc_secret_short_circuit_and

pub fun secretShortCircuit(a: secret u64, b: secret u64) -> bool
spec { effects constant_time } {
    a != 0 && b != 0
}
