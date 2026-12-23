# Optimizer & Miscompilation Soundness Audit (`n11` — Phase 38)

Prompted by real-world Rust debug-vs-release silent miscompilations (e.g., slice/iterator `skip(1)` skipping the *last* element under `--release` due to LLVM alias/UB assumptions), we audited every LLVM attribute, pointer-aliasing annotation, GEP/slicing lowering, and Proof-Carrying Optimization (PCO) pass in `al`.

## What We Audited
1. **Slice & `Span<T>` Lowering (`al_pure_capi_ops.al`, `llvm_obj_render.al`):**
   - Verified `op 46` (`spanSlice`) checks `lo <= baseLen && newLen <= baseLen - lo` before `LLVMBuildInBoundsGEP2`, guaranteeing `inbounds` GEP never computes an out-of-bounds pointer even for empty tail slices (`xs[n..n]`).
   - Verified `al` does **not** emit `noalias` on user function parameters (`noalias` is emitted solely on `calloc` return value), eliminating Rust's mutable-reference `noalias` aliasing hazard across `&mut` / raw-pointer boundaries.
   - Differential `-O0` vs `-O3` tests for slice `skip(1)`, chained re-slicing (`arr[1..4][1..3]`), post-slice backing mutation, and overlapping `inout Span` shift-left all pass identically (`-O0 == -O3`).

2. **Two REAL Silent `-O3` Miscompilation Bugs Found & Fixed in `al`!**
   Our adversarial `-O0` vs `-O3` multi-shard differential audit uncovered **two genuine debug-vs-release silent miscompilations** in `al`'s LLVM C-API backend (`PureCapiRtCore` & `PureCapiOps`):

   - **Bug #1 — Bogus `captures(none)` on `ptr` Parameters Returning Aliased Pointers (`compiler/driver/al_pure_capi_rt_core.al`):**
     - *Root Cause:* `attachOneParamAttr` unconditionally attached LLVM's `captures(none)` (`nocapture`) to every `ptr` (`Str` / `*T`) parameter whenever `memCls != 0` (`memory(none)` or `memory(argmem: read)`), even when the function **returned** a pointer (`Str`, `*T`, `Span<T>`, `u64`, or struct)!
     - *Live Miscompilation Reproduced:* Calling a cross-shard `PtrBox.idStr(buf.rawPtr as Str)` followed by `buf[0] = 99; q[0]` returned `99` at **`-O0` (`rc=0`)** and **garbage (`rc=240`) at `-O3`** because LLVM 23 Dead Store Elimination saw `captures(none)` and **deleted the `buf[0] = 99` store**!
     - *Fix:* Guard `captures(none)` with `!retMayCapture` (only attach `captures(none)` when the function's return type cannot carry a pointer or pointer-derived integer/struct/Span back to the caller).

   - **Bug #2 — Calling-Convention Mismatch (`ccc` vs `preserve_mostcc`) Silently Deleting Explicit `UnsafeRawBuffer.trap()` Calls at `-O3` (`compiler/driver/al_pure_capi_ops.al`, `compiler/emit/llvm_render_names.al`):**
     - *Root Cause:* `UnsafeRawBuffer__trap` is defined with `preserve_mostcc` (LLVM CC `14`), and synthetic bounds-check traps (`0xFFFF_FFDF` / `0xFFFF_FF95`) emitted `call preserve_mostcc`. However, **user-written** `unsafe { UnsafeRawBuffer.trap() }` calls emitted a regular `call` (`ccc`), violating LLVM IR's calling-convention match rule. Under `-O3`, LLVM InstCombine treated the mismatched call as **immediate Undefined Behavior**, replacing `Guard.mustFail` with a single `ret` instruction!
     - *Live Miscompilation Reproduced:* Calling `Guard.mustFail(0)` trapped with `SIGTRAP` (`rc=133`) at **`-O0`** and **silently exited `0` (trap completely deleted!) at `-O3`**!
     - *Fix:* Mark ALL direct calls to `UnsafeRawBuffer__trap` (both synthetic and user-written) with `preserve_mostcc` in both the C-API (`PureCapiOps.maybeMarkTrapCc`) and text-IR (`LlvmRenderNames.isColdTrapCall`) backends.

## Permanent Regression Guard (`scripts/test_opt_diff.sh` + DevTools E2E `#36`)
Both live miscompilation reproducers plus the Rust-class slice/aliasing/shift-left suite are permanently locked in `scripts/test_opt_diff.sh` and wired into `scripts/test_devtools_e2e.sh` (`#36`) so every future `scripts/gate.sh` run verifies `-O0 == -O3` parity across multi-shard builds.
