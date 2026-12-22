/// Negative fixture: loop trip count `0..(k & 15)` depends on `secret u64`, leaking secret bits via timing.
proven mod fixtures.verify.reject.ifc_secret_loop_bound

pub fun secretLoop(k: secret u64) -> u64
spec { effects constant_time } {
    var s: u64 = 0
    for i in 0..(k & 15) {
        s +%= i
    }
    s
}
