/// Negative fixture #123 (Wave-2 Adversarial Attack): recursive call hidden inside `defer` violating `effects no_recursion` (`rc=4`).
proven mod fixtures.verify.reject.effect_defer_recursion

pub fun recViaDefer(_ n: u64) -> u64
spec { effects no_alloc, no_recursion } {
    if n == 0 {
        return 0
    }
    defer {
        let _r: u64 = recViaDefer(n -% 1)
    }
    1
}
