/// Negative fixture #122 (Wave-2 Adversarial Attack): declarative `macro` smuggling secret branch inside `effects constant_time` (`rc=4`).
proven mod fixtures.verify.reject.ifc_secret_via_macro

macro branchOn(c) = (c == 0) ? 1 : 2

pub fun leakViaMacro(_ s: secret u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    branchOn(s)
}
