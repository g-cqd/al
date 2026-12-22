/// Negative fixture: contradictory precondition (`x > 10 && x < 5`) is caught as vacuous/empty interval.
proven mod fixtures.verify.reject.spec_contradictory_requires

pub fun vacuousRequires(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x > 10 && x < 5
    ensures result == 999
} {
    0
}
