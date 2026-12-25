# Wave 4+ Deep Factorization & Performance/Efficiency Blueprint (`835` `.al` Modules)

- **Baseline:** `5509efac` (`500` `std/` + `308` `compiler/` + `27` `examples/` = `835` `.al` modules, `117` `@inline(always)`, `119` `@budget`).
- **Completed in Waves 1–3:** `ProofVerdict`, `CheckedI64`/`CheckedU64`, `CheckedU32Writer`, `CheckedByteWriter`, `AsciiNum`, `FarkasKernel`, `OctagonWitness`, `ModelEvalKernel`, `Endian` consolidation across 20 modules, byte-writer consolidation across 9 modules, ASCII/hex consolidation across 4+ modules, and `scripts/test_formal_diff.sh`.
- **Principle:** Every Wave 4+ factorization MUST **preserve or improve** runtime speed, memory efficiency, binary size, and zero-trap/SIMD guarantees (`@inline(always)`, `@budget(0, 0)`, zero heap churn, zero bounds-check regressions).

---

## 1. Quantified Codebase Duplication & Efficiency Map

Automated static clone & allocation telemetry across all `835` `.al` files identified **six highest-leverage factorization clusters**:

| Priority | Cluster | Exact Footprint | Duplicated LOC / Waste | Performance & Efficiency Impact |
| :--- | :--- | :--- | :--- | :--- |
| **P1 (Wave 4A — `std/formal/`)** | **Shared CSR+SPFA Engine (`DiffSpfa`)** | `std/formal/{diff_graph,octagon}.al` | `~115` LOC duplicated SPFA/unwind; `DiffGraph.proveUpperBound` still dense `O(V·E)` Bellman-Ford | **10–50× faster** `DiffGraph.proveUpperBound` on sparse SSA graphs (`<= 512` edges) with zero heap allocs (`@budget(0,0)`) and 100% shared witness replay |
| **P1 (Wave 4A — `std/formal/`)** | **Reusable `SmtWorkspace` Scratch Arena** | `std/formal/smt_solver.al` (`10` heap/capacity spans/call = `~13.5 MiB` `calloc`/`free` per query!) | `2,097,152 * 4` (`8 MiB` CNF) + `524,288 * 4` (`2 MiB` bitPool) + `524,288 * 4` (`2 MiB` RUP) + `65,536 * 4` (`256 KiB` nodes) reallocated every query | **Eliminates `13.5 MiB` `calloc`/`munmap` + zero-page fault overhead per SMT query** in batch verification (`al verify`, `al cert-llvm`, `al cert-arm64`, fuzzers) |
| **P2 (Wave 4B — `compiler/emit/`)** | **Unify 7 Legacy Synthesizers onto `SynthCore`** | `compiler/emit/{dynamic_synth,ffi_export_synth,keypath_tls_synth,proc_macro_synth,result_builder_synth,tls_synth,bindgen_emit}.al` | **`63` duplicate helper definitions** (`pushByte`, `pushBytes`, `pushSlice`, `matchAt`, `skipWs`, `scanIdentEnd`, `isIdentByte`, `isIdentStart`, `findByte`, `trimEnd`) = **`~360` LOC** | Smaller `al` compiler binary (`-360` LOC duplicated codegen), hoisted single bounds check in `SynthCore.pushBytes`/`pushSlice` (`2–3×` fewer bounds branches per emitted synth byte), `@inline(always)` on `isIdentByte`/`skipWs` |
| **P2 (Wave 4C — `compiler/driver/`)** | **Shared LLVM C-API Dispatch Core (`DriverCapiCore`)** | `compiler/driver/al_capi_{neon,objc,simd,simd2}.al` + `al_capi_synth.al` <-> `compiler/emit/llvm_rt_hdr.al` | `23` duplicate `c1..c6` FFI trampolines + `4` duplicate `defFn` + `emitBoundsTrap` + `21` shared 8-line windows (`~240` LOC) | Smaller `al` compiler binary, unified `alwaysinline`/`nounwind` attribute propagation across all NEON/SIMD/ObjC intrinsics (fixing inconsistent `ct[36]` `alwaysinline` attachment) |
| **P3 (Wave 4D — `compiler/verify/`)** | **Retire Split-Brain `compiler/verify/` TCB Duplicates** | `compiler/verify/{diff_graph,rup_checker,sat_rup,cert_tv,cert_arm64}.al` (`1,802` LOC total) | Duplicates `std/formal/{diff_graph,rup,cdcl,llvm_ir_lift,arm64_lift}.al` (`1,802` LOC -> thin adapters `< 250` LOC = **`-1,550` LOC**) | Single verified TCB across compiler & stdlib; eliminates split-brain bugs (e.g., `CertArm64` hand-rolled decoder vs `Arm64Lift` bit-exact BV semantics; `compiler/verify/rup_checker.al` `O(N²)` rescan vs `std/formal/rup.al` `10×` faster 4-word indexed trail unwind) |
| **P3 (Wave 4E — `compiler/verify/`)** | **Unified `AstExprWalk` Lattice Visitor** | `20` compiler verifier files (`invariant_scan`, `ownership`, `ownership_stmts`, `ownership_stack`, `axiom_verify`, `spec_verify`, `spec_verify_eval`, `sendable_check`, `sendable_scan`, `const_check`, `protocol_axioms`) | `430+` scattered `AstKind` switches across `20` files | Structural prevention of Rounds 3–5 per-AST-node bypasses (`switch`, `do/catch`, `member`, `while`, `structLiteral`, `tupleLiteral`) via one exhaustive fail-closed visitor |
| **P4 (Wave 4F — `std/encoding/` & `std/http/`)** | **Config Codec Kernel + Reusable H2/HPACK Scratch** | `std/encoding/{toml_codec,yaml_codec}.al` (`66` shared 8-line windows!); `std/http/h2/{hpack_codec,h2_exchange}.al` (`31` `Span(capacity:)` sites) | `~140` LOC shared scalar field encode/decode boilerplate across `TOML`/`YAML`; per-exchange heap churn in `h2_exchange.al` | Smaller codec footprint, zero-alloc `@inline(always)` shared scalar field writers/decoders, reusable per-connection `H2Scratch` eliminating per-request `4–17 KiB` heap allocs |

---

## 2. Zero-Cost & Performance Preservation Invariants

Every refactor in Wave 4+ enforces five measurable invariants:
1. **Zero call overhead on hot primitives:** Leaf helpers (`Endian.*`, `SynthCore.isIdentByte`, `DiffSpfa.relaxCsrNode`, `CheckedByteWriter.putByte`) carry `@inline(always)` and `@budget(maxTraps: 0, maxHeapAllocs: 0)` where statically checkable.
2. **Hoisted batch bounds checks:** Never replace a bulk copy/format with a per-byte bounds-checked wrapper unless the wrapper hoists a single range check (`count <= out.count -% self.len`) before the inner loop (as `CheckedByteWriter.putRange` and `SynthCore.pushSlice` do).
3. **Zero heap churn in tight loops:** Reusable scratch structs (`SmtWorkspace`, `H2Scratch`, per-worker compiler scratch) allocate once and reset metadata cursors in `O(1)` (`0` `calloc`/`free` on subsequent calls).
4. **Preserve NEON/SIMD & CT-6:** Never abstract across SIMD vector lanes (`Simd4<u32>`, `Simd2<u64>`, `Simd16<u8>`) or secret-dependent branches; keep `effects constant_time, no_alloc, no_recursion` on all shared crypto/endian leaf ops.
5. **Strict module hygiene:** Every file `<= 500` lines, cyclomatic complexity `<= 12` (`al lint` = `0`), `al verify --auto` = `0` errors, `al test --auto` + `al doc --verify` = 100% pass.

---

## 3. Execution Sequence

- **Wave 4A (Immediate, strictly disjoint `std/formal/`):**
  - Extract `std/formal/diff_spfa.al` (shared CSR+SPFA engine) and wire into `std/formal/diff_graph.al` + `std/formal/octagon.al`.
  - Add `std/formal/smt_workspace.al` (`SmtWorkspace` reusable scratch arena) and wire `SmtSolver.checkScriptWithWorkspace` in `std/formal/smt_solver.al`.
  - Benchmark & verify `DiffGraph` speedup + `SmtWorkspace` batch reuse in `al_tests/formal_soundness_test.al` and `scripts/test_formal_diff.sh`.
- **Wave 4B (Next, `compiler/emit/` once coordinated with `main`):**
  - Upgrade `SynthCore` with hoisted bounds-checked `pushBytes`/`pushSlice` + `@inline(always)` predicates and migrate all `7` legacy synthesizers (`-360` LOC).
- **Wave 4C–4F (Coordinated with `main`):**
  - `DriverCapiCore` (`al_capi_{neon,objc,simd,simd2}`), `compiler/verify/` TCB retirement onto `std/formal/`, `AstExprWalk` lattice visitor, and `TOML`/`YAML` + `H2` scratch consolidation.
