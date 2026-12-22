/// Claim fixture (cross-module visibility): defines a `private static fun` that external modules must not call.
proven mod fixtures.verify.claims.crossmod.priv_a

pub struct Vault {
    private static fun secretOp() -> u64 {
        42
    }
}
