/// Claim gap fixture (`proven` trust-chain): non-`proven` module imported by a `proven mod`.
mod fixtures.verify.claims.crossmod.unproved_a

pub fun unproved(_ x: u64) -> u64 {
    x +% 1
}
