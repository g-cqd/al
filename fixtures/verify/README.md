# Formal Verification Soundness Fixtures (`fixtures/verify/`)

Standalone, self-contained `.al` programs exercising every proving and static-analysis layer of `al`'s pure-`al` compiler (`al verify --auto` and `al build-obj --cert-ct`), executed by `scripts/test_verify_soundness.sh`.

## Directory Layout

- **`reject/` (`43` fixtures — MUST fail `al verify --auto` with non-zero exit):**
  - `01`–`14`: `SpecVerifier` postcondition refutations (unsigned seeding, strict off-by-one, signed subtraction, unconstrained `i64`, `ensures false`, vacuous contradictory `requires`, false & chained `A ==> B` implications, partial conjunctions, single-branch violation, fixed-loop accumulation overflow, compound `*%=` overflow, modulo overclaim, `effects no_alloc` heap `Span(capacity:)` violation).
  - `15`–`23`: `InvariantVerifier` representation-invariant violations (broken `init`, early-return exit before restoration, LIFO `defer` ordering bug, off-by-one `<=` guard, relational `lo <= hi` inversion, `pub var` encapsulation bypass, wrong De Morgan `&&` vs `||` guard, unbounded loop mutation, `u8` `255 +%= 1` wrap to `0`).
  - `24`–`29`: `ProtocolAxiomVerifier` refutations (broken 2-safety commutativity, broken 3-safety transitivity on a reflexive+symmetric "within 1" relation, broken 2-safety hash-equality consistency, R1 vacuous `where` guard rejection, impure `try` rejection, enum conformance fail-closed).
  - `30`–`36`: `OwnershipLinear` linear-type discipline (leak, double-consume, branch mismatch, live shadowing, live overwrite, consuming a borrowed parameter, consuming an outer-scope linear value inside a loop).
  - `37`–`43`: `SemIR` Information-Flow Control (`secret` branch, direct return declassification, implicit control-flow assignment, `secret` ternary to public, `secret` table-index cache side channel) & `ConstCheck` (mutually recursive constants, forbidden `Span` constant).
- **`accept/` (`5` fixtures — MUST certify with `rc=0`):**
  - Non-trivial positive contrasts proving the verifier does not simply reject everything: bounded `A ==> B` implication, De Morgan `||` dual-field invariant, valid commutative axiom, both-branches linear consumption, and constant-time XOR secret arithmetic.
- **`xfail_gaps/` (`12` challenge fixtures — genuine soundness gaps discovered by adversarial testing):**
  - Niche / non-intuitive edge cases where an invalid contract currently returns `rc=0` in `al verify --auto` (tracked transparently by `scripts/test_verify_soundness.sh`; as soon as the compiler closes a gap, the runner prints `[XPASS-FIXED]` so the fixture can be promoted into `reject/`):
    1. `01_gap_u8_wraparound_in_spec.al` — `u8` `255 +% 1 == 0 < 255` not narrowed to 8-bit wrap in `SpecVerifier`.
    2. `02_gap_u64_max_wraparound_in_spec.al` — `u64.max +% 1 == 0 < 100` wrap-around with `ub=2` (`requires x >= 100`).
    3. `03_gap_u64_underflow_in_invariant.al` — `self.n -%= 1` at `0` wraps to `u64.max > 10` in `InvariantVerifier` (modeled as signed `0 - 1 = -1 <= 10`).
    4. `04_gap_unverified_callee_return.al` — unverified callee return yields `evalBodyReturn == 2` and skips `ensures` instead of failing closed in `proven mod`.
    5. `05_gap_shift_left_overclaim.al` — `x << 2` interval unmodeled (`ub=7`) skips `ensures`.
    6. `06_gap_bitwise_and_overclaim.al` — `x & 7` interval unmodeled (`ub=7`) skips `ensures`.
    7. `07_gap_ternary_false_arm.al` — ternary `c ? a : b` arm join unmodeled in `SpecEval`.
    8. `08_gap_disjunction_both_false.al` — `||` in `ensures` unmodeled.
    9. `09_gap_relational_result_vs_param.al` — relational `ensures result > x` (non-constant RHS parameter) skipped.
    10. `10_gap_no_recursion_direct.al` — direct self-recursion under `effects no_recursion` not yet rejected.
    11. `11_gap_ifc_secret_division.al` — `k / (d | 1)` on `secret u64` passes AST/SemIR `al verify` (caught at machine-code level by `al build-obj --cert-ct`, which is separately verified as `[PASS-REJECT]`!).
    12. `12_gap_const_secret_static_let.al` — `static let badKey: secret u64 = 42` not yet rejected by `ConstCheck`.

## Running

```bash
bash scripts/test_verify_soundness.sh
# To fail CI if any soundness gap in xfail_gaps/ remains open:
STRICT_GAPS=1 bash scripts/test_verify_soundness.sh
```
