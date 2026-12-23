/// Capability allow fixture: `@export("al_allowed_fn")` explicitly granted in `al.toml` MUST pass.
proven mod caps_allow_ok

@export("al_allowed_fn")
pub fun allowedAdd(_ a: i64, _ b: i64) -> i64 {
    a +% b
}

pub fun main() -> i32 {
    allowedAdd(20, 22) == 42 ? 0 : 1
}
