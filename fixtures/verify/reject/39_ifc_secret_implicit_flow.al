/// Negative fixture: implicit control-flow leak assigning a public variable inside a secret-conditioned branch.
proven mod fixtures.verify.reject.ifc_secret_implicit_flow

pub fun implicitFlow(k: secret u64) -> u64
spec { effects constant_time } {
    var pubOut: u64 = 0
    if k != 0 {
        pubOut = 1
    }
    pubOut
}
