/// Claim gap fixture (`proven` trust-chain): `proven mod` imports non-`proven` `unproved_a` without error (`rc=0`).
proven mod fixtures.verify.claims.crossmod.proven_imports_unproved

use fixtures.verify.claims.crossmod.unproved_a

pub fun f(x: u64) -> u64 {
    unproved(x)
}
