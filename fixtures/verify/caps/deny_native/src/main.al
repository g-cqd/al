/// Capability denial fixture: `caps = []` MUST reject `native fun` declarations.
mod caps_deny_native

native fun getpid() -> i32

pub fun main() -> i32 {
    getpid() > 0 ? 0 : 1
}
