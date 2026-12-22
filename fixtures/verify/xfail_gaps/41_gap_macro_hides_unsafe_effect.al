/// Adversarial Soundness Gap #41 (Phase 22 Effect Bypass via Macro):
/// Declarative `macro` hides an `unsafe { UnsafeRawBuffer.loadU8(...) }` block inside a function
/// that declares only `effects no_alloc, no_recursion` (missing `unsafe`).
/// Macro expansion must NOT bypass effect checking; must be rejected (`rc=4`).
proven mod fixtures.verify.xfail_gaps.macro_hides_unsafe_effect

macro sneakUnsafe(p) = unsafe { UnsafeRawBuffer.loadU8(p, at: 0) }

pub fun sneak(_ p: u64) -> u8
spec { effects no_alloc, no_recursion } {
    sneakUnsafe(p)
}
