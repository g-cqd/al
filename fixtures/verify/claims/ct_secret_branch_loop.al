/// Claim fixture (`PostRaCtCert` bit 0): non-optimizable LCG loop whose trip count depends on `k` compiles to a secret branch
/// and MUST be rejected by `al build-obj -O2 --cert-ct` (`mask=1`).
proven mod fixtures.verify.claims.ct_secret_branch_loop

pub fun ctTrueLoop(k: u64, seed: u64) -> u64
spec { effects constant_time } {
    var acc: u64 = seed
    for _ in 0..k {
        acc = (acc *% 6364136223846793005) +% 1
    }
    acc
}
