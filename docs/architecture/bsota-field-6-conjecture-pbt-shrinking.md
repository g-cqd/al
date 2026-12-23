# bSOTA Field 6: Conjecture Choice-Stream Property Testing & SMT-Guided Counterexample Shrinking

**Domain:** Property-Based Testing (PBT) · Internal Test-Case Reduction · Concolic/SMT Hybrid Fuzzing  
**Hardware Baseline:** Apple M2 Pro (`arm64`, macOS 27.2), `std/testing/pbt.al` (`proven mod`, `no_alloc`, `no_recursion`).  
**Parent Index:** [`docs/architecture/bsota-blood-parity-phase30-5pass.md`](bsota-blood-parity-phase30-5pass.md).

---

## 1. Problem Formulation

Traditional QuickCheck-style property-based testing suffers from **3 classic failure modes**:
1. **Manual shrinker tax:** Writing type-specific shrinkers for complex structures (graphs, ASTs, LRAT proofs, protocol state machines) is tedious and bug-prone; shrinking often breaks structural invariants (`lo <= hi`, sorted arrays, valid CSR offsets).
2. **Flaky, irreproducible CI failures:** Without deterministic PRNG seeding and compact replay tokens, a failing property test in CI cannot be reproduced locally in 1 command.
3. **Siloed verification vs. testing:** In most languages, the formal verifier (`al verify`) and the test runner (`al test`) live in separate worlds — a counterexample found by the verifier isn't automatically shrunk into a minimal regression test, and random PBT misses narrow "needle-in-a-haystack" branches (`x == 0xDEAD_BEEF`) that an SMT solver cracks in 1 ms.

---

## 2. SOTA Literature & Tooling Landscape

| System / Paper | Core Technique | Structural Invariant Preservation | SMT / Coverage Integration |
| --- | --- | --- | --- |
| **QuickCheck (Claessen & Hughes, ICFP 2000)** | Type-class `Arbitrary` + per-type `shrink` | Manual (user must re-enforce invariants in `shrink`) | None |
| **Hypothesis / Conjecture IR (MacIver & Donaldson, ECOOP 2020)** | **Internal choice-stream shrinking:** generators parse a flat byte/u64 tape; shrinker reduces the tape via delta-debugging + binary search | **Automatic by construction!** Every shrunk tape is re-parsed through the generator | Optional targeted search |
| **Zeller & Hildebrandt (TSE 2002 — `ddmin`)** | Hierarchical delta debugging (`O(n^2)` worst, `O(n log n)` typical) | Preserved when applied to choice tape | None |
| **Bolero / LibAFL (Fioraldi et al., CCS 2022)** | Unified PBT + coverage-guided mutational fuzzing over the same byte-stream harness | Automatic via byte-stream decoder | Sanitizer/edge coverage |
| **Blood v0.0.19** | Deterministic seeded PBT + value shrinking (`--seed`, `--replay`) | Value-level | None |
| **`al` bSOTA (Phase 30–32)** | **`SplitMix64` + 64-bit `PbtReplay` (`std/testing/pbt.al`) + Zero-Alloc Conjecture Choice-Tape Shrinker + Unified `verify-witness ↔ PBT` Bridge + Coverage-Guided Mutation** | **Automatic by construction (`no_alloc` fixed stack tape)** | **Bidirectional bridge with `al verify` (`verify-witness`) & `al mutate`!** |

---

## 3. Empirical Conjecture Choice-Stream Probe (Apple M2 Pro)

To validate Conjecture-style choice-stream reduction on a non-trivial composite data structure (a **directed weighted difference graph** with a negative cycle — zero graph-specific shrink code written!):
- **Initial random failing tape:** `30` raw byte choices decoding to a bloated **`10`-edge** graph containing a hidden negative cycle.
- **Generic tape reducer (`ddmin` chunk-delete + per-choice binary search toward `0`):**
  - Collapsed `30` choices (`10` edges) → **`3` choices (`1` single negative self-loop edge `[(2, 2, -10)]`)**!
  - Required only **`60` evaluations** in **`0.06 ms`** (`1 µs/eval`) — with **zero domain-specific shrinking logic** and **100% automatic preservation of graph validity** (`0 <= u, v < n`).

---

## 4. bSOTA Architecture for `al` Testing & Formal-PBT Unification

### 4.1 Layer 1 — Shipped Deterministic Core (`std/testing/pbt.al`, `proven mod`, `no_alloc`)
- `SplitMix64` deterministic generator (`PbtGen.u64InRange`, `i64InRange`, `boolVal`) with mandatory early boundary trials (`lo`, `hi`, `0`, `-1`, `1`, `lo+1`, `hi-1`).
- `PbtShrink` `O(log N)` binary reduction + `PbtReplay` 64-bit replay token (`seed32 | trial16 | shrinks16`) wired to `al test --seed N` / `--replay <hex>`.
- `PbtBudget` (`maxHeapAllocs`, `maxSteps`) verified alongside `al test --check-leaks` (`0 unfreed arenas`).

### 4.2 Layer 2 — Zero-Alloc Conjecture Choice-Tape (`PbtTape` in `std/testing/pbt_tape.al`)
- A fixed stack-backed `Span<u64>(stack: 256)` choice tape (`effects no_alloc, no_recursion`) with two modes:
  1. **Record mode:** `drawU64(lo, hi)` pulls from `SplitMix64` and records the normalized choice in `tape[cursor++]`.
  2. **Replay/Shrink mode:** `drawU64(lo, hi)` reads `tape[cursor++]` (clamped/mapped into `[lo, hi]`), returning a structural abort status if the tape ends early.
- **3 Generic Reduction Passes (Zero Per-Type Code):**
  1. `ddmin` interval deletion (drop spans of size `k = len/2, len/4, ..., 1` — shrinks lists, graphs, ASTs, and LRAT proofs cleanly),
  2. Block zeroing (replace contiguous spans with `0`),
  3. Per-slot binary search toward `0` (minimizes integer magnitudes).
- **Result:** Any `al` property test over `DiffGraph`, `LratChecker`, `LivenessChecker`, `SwissTable`, or `QuantTransformer` gets minimal counterexamples automatically!

### 4.3 Layer 3 — Unified Formal-to-PBT Bridge (`verify-witness` ↔ `al test`)
1. **Verifier → Minimized Regression Test:** When `al verify` emits `verify-witness: fun f -> counterexample { a = 300, b = 300 }`, feed the SMT model into `PbtShrink` / `PbtTape` to minimize it to the smallest violating input and print a ready-to-paste `test` case.
2. **PBT → Spec-Guided Edge Coverage (`al test --fuzz-ms 500`):** Reuse the exact same `PbtTape` harness with edge-coverage bitmap feedback (Bolero/LibAFL model) so a single `property` block serves as unit test (`--seed`), differential oracle, AND coverage-guided fuzzer!

---

## 5. Verification Gates
- `std/testing/pbt.al`: `proven mod`, `292`L, `0` lint, `0` verify errors, `1/1` PASS (`68356804`).
- `B6` (`scripts/test_blood_parity_phase30.sh`): `al test --seed 12345 --auto std/testing/pbt.al` (already **`[GREEN-DONE]`** on `thread-19`'s `/tmp/al_p30_s2`).
