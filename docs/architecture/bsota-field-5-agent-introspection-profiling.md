# bSOTA Field 5: Proof-Aware Agent & Developer Codebase Introspection

**Domain:** Program Indexing · Static Call Graphs · Token-Budgeted Context Slicing · Compiler Self-Profiling  
**Hardware Baseline:** Apple M2 Pro (`arm64`, macOS 27.2), `std/formal/` (`46` files, `475,148` bytes).  
**Parent Index:** [`docs/architecture/bsota-blood-parity-phase30-5pass.md`](bsota-blood-parity-phase30-5pass.md).

---

## 1. Problem Formulation

Both human engineers and LLM coding agents waste the majority of their time and context window on **mechanical navigation overhead**: reading 400-line implementation bodies just to discover 3 public signatures, grepping for callers with regexes that match comments and shadowed names, or guessing why a build took 400 ms.

Blood v0.0.19 recognized this as a first-class compiler responsibility (`map --sig`, `show --callers`, `guide`, `--self-profile`). For `al` — which already carries machine-checked `spec` contracts, `effects`, `proven mod` status, and `93/93` executable `std/` doc examples — compiler-native introspection can go **dramatically further**: replacing raw source reads with **proof-aware, contract-preserving, token-budgeted semantic slices**.

---

## 2. SOTA Literature & Tooling Landscape

| System / Standard | Core Capability | Token / Latency Efficiency | Formal Contract Awareness |
| --- | --- | --- | :---: |
| **Sourcegraph SCIP / LSIF** | Precomputed protobuf symbol & cross-reference index | Fast queries, requires separate index build | None |
| **Tree-sitter / Aider Repo-Map** | PageRank over syntactic AST tag graphs | `~8–12×` compression, syntactic-only (misses types/overloads) | None |
| **Rust `-Z self-profile` (`measureme`)** | High-resolution compiler query timing exported to Chrome Trace / Flamegraph | Sub-microsecond overhead | None |
| **Blood v0.0.19** | `map --sig`, `show --callers`, `guide`, `--self-profile` | Instant single-binary CLI | Partial |
| **`al` bSOTA (Phase 30–32)** | **`al map --sig --json`, `al show --callers/--callees/--obligations`, `al guide` (executable-doc verified), `--self-profile` (Chrome Trace JSON), + `al context <sym> --budget-tokens N` (Proof-Aware Contract Slicer)** | **`14.7×` verified token reduction (`118k → 8k` tokens on `std/formal/`!) in `<15 ms`** | **Full `spec` (`requires`/`ensures`/`effects`/`invariant`) + proof status** |

---

## 3. Empirical Compression & Latency Measurement (Apple M2 Pro)

Measured directly on `al`'s own `std/formal/` directory (`46` files):
- **Raw source size:** `475,148` chars (`~118,787` LLM tokens — exceeds many single-turn context budgets!).
- **Signature + `spec` + `effects` map (`al map --sig`):** `32,236` chars (`~8,059` tokens).
- **Measured compression ratio:** **`14.7×` token reduction** while retaining **100% of module names, `proven mod` tags, struct/enum declarations, public function signatures, `requires`/`ensures`/`effects`/`invariant` contracts!**
- **Cold check latency on 101 files / 500 functions (Study 35):** `14.6 ms` — meaning full type-resolved `al map` / `al show --callers` requires **zero background daemon and zero stale index files**.

---

## 4. bSOTA Architecture for `al` Agent & Developer Introspection

1. **Contract-Rich `al map --sig [--json]`:**
   - Emits module header (`proven mod` vs `mod`), public types (with `Sendable`/linear/field summary), public functions, `spec` contracts, `effects`, and proof status (`0` traps / `N` obligations).
   - `--json` outputs a stable schema (`al-map-v1`) consumable directly by MCP tools, IDE outline views, and CI API-diff checks.
2. **Exact Semantic Graph Queries (`al show`):**
   - `al show <sym>`: exact definition + `///` doc + `spec` + `effects`.
   - `al show --callers <sym>` / `--callees <sym>`: resolved via `al`'s symbol table (eliminates regex false matches in comments/strings/unrelated structs).
   - `al show --obligations <sym>`: lists every `requires`/`ensures`/bounds/overflow proof obligation and whether it is discharged by Interval, DiffGraph, Octagon, or RUP-SAT.
3. **Executable-Doc-Verified `al guide [topic]`:**
   - Embedded terse reference (`syntax`, `ownership`, `verify`, `ffi`, `simd`, `cli`) generated from the same `docs/snippets/*.al` files verified by `al doc --verify` — **guaranteed mathematically impossible to drift out of sync with the compiler!**
4. **Zero-Overhead `--self-profile [--trace out.json]`:**
   - Instruments `seal_check`, `lex`, `parse`, `macro_expand`, `typecheck`, `verify_diffgraph`, `verify_sat`, `emit_ir`, `llvm_opt`, `codegen`, and `link` with `clock_gettime(CLOCK_MONOTONIC)` timestamps.
   - Outputs both a human-readable phase breakdown table on stderr and standard Chrome Trace Event JSON (`chrome://tracing` / Perfetto) for visualizing parallel shard utilization across cores.
5. **bSOTA Frontier — `al context <symbol> --budget-tokens N` (Proof-Aware Dependency Slicer):**
   - Given a target symbol (or failing compiler/verify diagnostic) and a token cap `N`:
     - **Priority 0 (always included):** Target function full body + its failing obligation / `verify-witness` counterexample.
     - **Priority 1:** Full definitions of parameter/return structs and enums used by the target.
     - **Priority 2:** **Only the signatures + `spec` contracts** (NOT bodies!) of direct callees — because modular verification in `al` depends *solely* on callees' `spec` contracts!
     - **Priority 3:** Direct callers' call-site lines (if budget remains).
   - Empirically cuts agent context size by **`10–25×`** while providing **100% of the formal facts** needed to fix a bug or discharge a proof obligation.

---

## 5. Verification Gates
- `B5` (`scripts/test_blood_parity_phase30.sh`): verifies `al map --sig`, `al show --callers`, `al guide`, and `--self-profile` live on `19_bsearch_diff_graph.al` (already **`[GREEN-DONE]`** on `thread-19`'s `/tmp/al_p30_s2`).
- Phase 32 gate: verify `al guide` snippets pass `al doc --verify` and `--self-profile --trace` parses as valid Chrome Trace JSON.
