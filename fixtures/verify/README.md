# Formal Verification Soundness & Completeness Fixtures (`fixtures/verify/`)

106 standalone, self-contained `.al` programs exercising every proving and static-analysis layer of `al`'s pure-`al` compiler (`al verify --auto` and `al build-obj --cert-ct`), executed by `scripts/test_verify_soundness.sh` (gated in `scripts/gate.sh` and `.github/workflows/ci.yml`).

## Directory Layout

- **`reject/` (`70` fixtures — MUST fail `al verify --auto` with non-zero exit):**
  - **SpecVerifier (`01`–`14`, `44`–`49`):** unsigned seeding, strict off-by-one, signed subtraction, unconstrained `i64`, `ensures false`, vacuous contradictory `requires`, false & chained `A ==> B` implications, partial conjunctions, single-branch violation, fixed-loop accumulation overflow, compound `*%=` overflow, `% 10` overclaim, `effects no_alloc` heap `Span(capacity:)`, `==` / `!=` range refutation, local reassignment override, early-return violation with valid dead tail, negative × negative signed multiplication, and checked subtraction underflow.
  - **InvariantVerifier (`15`–`23`, `50`–`59`):** broken `init`, early-return exit before restoration, LIFO `defer` ordering bug, off-by-one `<=` guard, relational `lo <= hi` inversion, `pub var` encapsulation bypass, wrong De Morgan `&&` vs `||` guard, unbounded loop mutation, `u8` `255 +%= 1` wrap to `0`, `extend` method bypass, `actor` invariant violation, `static` factory bypass, doubly-nested `if` arm violation, compound `*%=` violation, `inout &self.n` alias escape, signed negative `init`, relational sum `self.a + self.b <= 10` violation, `switch` arm violation, and compound bitwise `|=` violation.
  - **ProtocolAxiomVerifier (`24`–`29`, `68`):** broken 2-safety commutativity, broken 3-safety transitivity on reflexive+symmetric "within 1" relation, broken 2-safety hash-equality consistency, R1 vacuous `where` guard rejection, impure `try` rejection, enum conformance fail-closed, and `extend` broken axiom.
  - **OwnershipLinear (`30`–`36`, `60`–`65`):** leak, double-consume, branch mismatch, live shadowing, live overwrite, consuming a borrowed parameter, consuming an outer-scope linear value inside a loop, discarded temporary constructor statement, `let _ = Token(...)` wildcard bypass attempt, early-return leak, linear field inside non-linear struct, use-after-`let`-move, and `return` move conflicting with `defer { consume }`.
  - **SemIR IFC & ConstCheck (`37`–`43`, `66`–`67`, `69`–`70`):** `secret` branch, direct return declassification, implicit control-flow assignment, `secret` ternary to public, `secret` table-index cache side channel, `secret` loop trip-count bound, `secret` short-circuit `&&`, mutually recursive constants, forbidden `Span` constant, non-const function call in constant initializer, and duplicate constant definitions.
- **`accept/` (`5` fixtures — MUST certify with `rc=0`):**
  - Positive contrasts proving the verifier does not trivially over-reject: bounded `A ==> B` implication, De Morgan `||` dual-field invariant, valid 512-point reflexive/symmetric/transitive `Eq` + `Hash` axioms, both-branches linear consumption, and constant-time XOR `secret` arithmetic.
- **`xfail_gaps/` (`30` soundness challenge fixtures — genuine compiler verifier gaps, tracked as XFAILs):**
  - **Modular wrap-around & undefined ops (`01`–`03`, `13`–`16`, `18`–`19`):** `u8` `255 +% 1` wrap, `u64.max +% 1` wrap, `InvariantVerifier` unsigned `0 -%= 1` modeled as `-1 <= 10`, `i64.max +% 1` wrap to negative, `abs(i64.min)` overflow, `SpecVerifier` `u64` `0 -% 5` modeled as `-5 <= 10`, division-by-zero (`y == 0` allowed in `x / y`), narrowing `x as u8` truncation, and signed-to-unsigned `(-1 as u64)` wrap.
  - **Silent unknown-interval skips (`04`–`09`, `17`, `20`–`22`):** unverified callee return skipping `ensures`, `<<` / `&` / ternary / `switch` / `for 0..20` (>16 unroll cap) / unary `!` / `||` / non-constant relational RHS skipping `ensures`, plus **`17_gap_two_var_sum_inexact_skip.al`** where `bit 4` (`inexact`) suppresses refuting `a <= 10 && b <= 10; a +% b; ensures result <= 15`!
  - **Interprocedural, loop & effect gaps (`10`–`12`, `23`–`30`):** direct recursion under `no_recursion`, AST/SemIR `secret` division (caught at machine code by `--cert-ct`), `static let` `secret` constant, call-site `requires` unchecked (`needsSmall(x: 999)`), false `for ... invariant x == 999` unchecked, discarded linear **call return** (`make(); 0`), transitive `no_alloc` allocation through helper, helper-laundered `secret` declassification (`id(k)`), static constant out-of-bounds `Span(stack: 4)[10]`, bounded 512-point axiom grid blindspot (`v != 1337`), and `unsafe { p[0] }` inside `proven mod` without `effects unsafe`.
- **`xfail_completeness/` (`1` precision challenge fixture):**
  - `01_fp_defer_restores_temp_break.al` — valid method where `defer { self.n = 5 }` restores `self.n <= 10` after temporarily setting `99`, currently over-rejected (`rc=4`).

## Running

```bash
bash scripts/test_verify_soundness.sh
# To fail if any soundness gap in xfail_gaps/ remains open:
STRICT_GAPS=1 bash scripts/test_verify_soundness.sh
```
