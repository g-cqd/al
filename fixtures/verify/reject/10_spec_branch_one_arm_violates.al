/// Negative fixture: `flag == true` arm satisfies `<= 15`, fallthrough arm returns `x +% 20` (`<= 30`).
proven mod fixtures.verify.reject.spec_branch_one_arm_violates

pub fun badBranch(x: u64, flag: bool) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 15
} {
    if flag {
        return x +% 1
    }
    x +% 20
}
