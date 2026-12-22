/// Negative fixture #115 (Wave-2 Adversarial Attack): `secret u32` used as `switch` scrutinee leaks via jump table/branch (`rc=4`).
proven mod fixtures.verify.reject.ifc_secret_in_switch

pub fun secretSwitch(_ k: secret u32) -> u32
spec {
    effects constant_time, no_alloc, no_recursion
} {
    switch k {
        case 0 { 10 }
        case 1 { 20 }
        default { 30 }
    }
}
