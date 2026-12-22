/// Negative fixture #118 (Wave-2 Adversarial Attack): indirect mutual recursion `mutA -> mutB -> mutA` under `effects no_recursion` (`rc=4`).
proven mod fixtures.verify.reject.effect_mutual_recursion

private fun mutB(_ n: u64) -> u64
spec { effects no_alloc, no_recursion } {
    n == 0 ? 0 : mutA(n -% 1)
}

pub fun mutA(_ n: u64) -> u64
spec { effects no_alloc, no_recursion } {
    n == 0 ? 0 : mutB(n -% 1)
}
