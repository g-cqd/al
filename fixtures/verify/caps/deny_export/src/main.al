/// Capability denial fixture: `@export("al_secret_fn")` missing from `ffi_symbols` MUST be rejected.
proven mod caps_deny_export

@export("al_secret_fn")
pub fun secretAdd(_ a: i64, _ b: i64) -> i64 {
    a +% b
}

pub fun main() -> i32 {
    secretAdd(20, 22) == 42 ? 0 : 1
}
