/// Claim fixture (cross-module visibility): calls `Vault.secretOp()` across modules — MUST be rejected by `al check` and `al verify`.
proven mod fixtures.verify.claims.crossmod.priv_b

use fixtures.verify.claims.crossmod.priv_a

pub fun steal() -> u64 {
    Vault.secretOp()
}
