/// Phase 33 Soundness Fixture #146: calling an `effects io.net` callee without declaring `effects io.net`
/// on the caller MUST be rejected by transitive capability checking (`al verify` / `al check`).
proven mod fixtures.verify.reject.effect_io_net_transitive_undeclared

pub fun sendNet(_ x: u64) -> u64
spec {
    effects io.net
} {
    x +% 1
}

pub fun undeclaredCaller(_ x: u64) -> u64 {
    sendNet(x)
}
