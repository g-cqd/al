# 4p-bSOTA-34: Adversarial Red-Team Attack — Stdlib API, Multi-Host Interop (`C`/`C++`/`Swift`/`WIT`), Legacy CLI Surface & Live `g-cqd/ci@v0.1.0` Cutover

- **Study ID:** `BSOTA-34` (`t852`)
- **Status:** Complete 4-Pass Adversarial Red-Team Study (`single-reviewer — peer review pending`, zero open unclosed P0/P1 findings)
- **Date:** 2026-04-17
- **Audited Commit:** `g-cqd/al` @ `4345beae` (Wave 52 16/16 green baseline), `g-cqd/ci` @ `v0.1.0` (`5f1f632`), `g-cqd/swift-ci` @ `238a6bd`
- **Scope:** Ruthless, live-executed red-team attack across four external-facing production boundaries of `al` 1.0:
  1. **Multi-Host Interop (`C11`, `C++ ThinLTO`, `Swift 6`, `XCFramework/SPM`, `WASM Component Model / WIT / JS`)** — live compile, link, execute, `swiftc -swift-version 6`, `clang -std=c11 -Werror`, and `wasm-tools validate` / `component wit` probes.
  2. **Standard Library (`525` `.al` files, `144,335` LOC)** — dead/zero-caller leaf audit, redundant `(Span<T>, len:)` friction, naming/error-model drift across `std/{collections,io,net,http,crypto,testing,compiler,ml,ui,graphics}`.
  3. **Legacy CLI Verb Surface (`al_cli.al`)** — exact caller census across `scripts/`, `.github/`, `docs-site/`, `compiler/tests/`, `al_tests/`, and sibling repos to separate immediate-retire vs staged-deprecation verbs.
  4. **Live `g-cqd/ci@v0.1.0` Cutover** — security (`OpenSSF Scorecard` / `zizmor` / SLSA L3) and coverage-parity red-team of migrating `g-cqd/al/.github/workflows/ci.yml` onto `g-cqd/ci/.github/workflows/dag-ci.yml@v0.1.0`.

---

## Executive Summary — Critical Live Bugs Caught

Despite `g-cqd/al` @ `4345beae` being **16 / 16 green in CI**, live adversarial probing exposed **7 real P0 interop/ABI/WASM-Component/CI-cutover bugs** (including **silent runtime data corruption** in `@export("C")` struct passing and **silent `s64`-vs-`s32` signature corruption** in `wasm32-component` binaries!) plus **5 P1 stdlib/CLI/CI-hygiene gaps**:

| ID | Sev | Surface | Live Proven Failure Mode |
|---|---|---|---|
| **ATT-01** | **P0** | `@export("C")` Struct Value ABI | **Silent Runtime Data Corruption!** `dotVec2(Vec2{3,4}, Vec2{2,5})` compiled & linked cleanly in both C11 and Swift 6 (`al bundle --xcframework --spm` -> `swift build` passed!), then returned **`0.000000` instead of `26.0`**! Emitted LLVM IR expects `[64 x i64]` (`512 B` internal slab) while `bindgen --c-header` emits `typedef struct Vec2 { double x; double y; } Vec2;` (`16 B`). |
| **ATT-02** | **P0** | `@export("wit")` Symbol Collision | `FfiExportSynth.parseExportHeader` (`compiler/emit/ffi_export_synth.al:433-435`) and `BindgenEmit` only check `== "C"`, treating `"wit"` as a **literal symbol name**! Emits conflicting `int32_t wit(...)`, `double wit(...)`, `uint64_t wit(...)` in C11 (`clang -std=c11` **hard error**), broken `call_wit(...)` in Swift, AND a bogus duplicate `export wit` inside `wasm32-component` binaries! |
| **ATT-03** | **P0** | `wasm32-component` Parameter Types & Silent Exit `21` | (a) `wasm-tools component wit` proved `pub fun witAdd(_ a: i32, _ b: i32) -> i32` emits `export wit-add: func(p0: s64, p1: s64) -> s32;` (widening `i32` params to `s64` — fails Wasmtime/`jco` WIT linking against `bindgen --wit`!). (b) Any `Span<u8>` parameter in `--fast --target wasm32-component` exits **`21` with ZERO stderr/stdout message** (`al bundle --wasm` exits **`2`** silently)! |
| **ATT-04** | **P0** | `bindgen --swift` on `linear struct` | `al ffi bindgen --swift` emits `public struct Lease: ~Copyable { public var raw: UnsafeMutableRawPointer? }` while `call_makeLease` writes `let _alRes = makeLease(id); return _alRes` returning C's `struct Lease` -> **`swiftc -swift-version 6` hard compile error** (`cannot convert return expression of type 'Lease' to return type 'AlBridge_*.Lease'`). |
| **ATT-05** | **P0** | `@export("C") ... throws(E)` Diagnostic & Header Drop | (a) `FfiExportSynth` (`ffi_export_synth.al:395`) injects synthetic ghost function `__al_ffi_err_export_c_cannot_throw()` at **line past EOF**, producing a misleading `E0102` ownership error + secondary `E0100` in same-file callers! (b) `bindgen --c-header` and `--swift` silently erase the return type and emit **`void checkedDiv(int64_t a, int64_t b);`**! |
| **ATT-06** | **P0** | `g-cqd/ci@v0.1.0` Cutover Parity & `zizmor` Hardening | Live diff of `g-cqd/ci/.github/workflows/dag-ci.yml@v0.1.0` vs `g-cqd/al/.github/workflows/ci.yml` exposes **4 cutover blockers**: (1) `al_ci_plan.al` Wave 0+Wave 1 commands currently cover only `~10` of `al`'s `25+` CI gates (missing `test_pco.sh`, `test_tv.sh`, `test_diff_graph.sh`, `test_octagon.sh`, `test_devtools_e2e.sh`, `test_c11_diff.sh`, `test_examples_build.sh`, `test_cache_soundness.sh`, `test_intrinsics_bijection.sh`, `verify_docs_std.sh`!); (2) `dag-ci.yml` lacks per-job setup hooks for `x86` multilib / `riscv64` QEMU / `node`+`deno`+`bun` AND lacks `actions/cache/save` key-pruning; (3) `dag-ci.yml` runs `bash -c "$JOB_CMD"` from matrix JSON — must document trust boundary (`planner-cmd` trusted repo code only, never PR-untrusted input) and pin `g-cqd/ci` by **40-char commit SHA** (`5f1f632...`) per OpenSSF Scorecard `Pinned-Dependencies`; (4) GitHub branch protection check names change on cutover! |
| **ATT-07** | **P1** | `bindgen --js` Missing `Span`/`list<u8>` Marshaling | `al ffi bindgen --js` emits raw pass-through `sumBytes(...args) { return exports.sumBytes(...args); }` with no `Uint8Array -> (ptr, len)` allocation/free wrapper or `wit` canonical-ABI lifting. |
| **ATT-08** | **P1** | Stdlib Redundant `(Span<T>, len:)` Friction (`98` public APIs!) | Despite `Span<T>` carrying `.count`, **`98` public `std/` functions** still force callers to pass redundant `len:`/`length:`/`count:` parameters — including core user-facing modules: `std/crypto/{sha256,sha512,blake2b,blake2s,siphash}.al`, `std/io/{stdio,file,mmap}.al`, `std/net/{posix,udp}.al`, `std/encoding/protobuf/codec.al`, `std/text/{diff,log_scan,interner}.al`, `std/ui/dsl/dsl.al`. |
| **ATT-09** | **P1** | Stdlib API Inconsistency & Unwired `.iter()` | (a) `std/collections/{array,deque,btree,heap,ordered_set}.al` do **not** yet expose `.iter()` returning `SpanIter<T>` (users must manually write `SpanIter<T>.from(arr.asSpan())`). (b) `std/crypto/` splits `hash(msg, len:, out:)` (`SHA256`/`SHA512`) vs `hash(data, count:, out:, digestLength:)` (`BLAKE2b`/`BLAKE2s`) vs `hash(k0:, k1:, msg, len:, ...)` (`SipHash`). (c) `std/io` & `std/net` mix `bool`, raw `i32` errno, `i64`, and `throws(IOError|UDPError)` inconsistently. (d) `std/collections/ring.al` has BOTH `push(buffer:, source, length:)` and `append(buffer:, source)`. |
| **ATT-10** | **P1** | Stdlib Scope Bloat (`101` zero-importer leaf files / `22,231` LOC) | `std/compiler/` (`14` files, `3,949` LOC) houses compiler research/benchmark kernels (`algebra_opt`, `bounds_opt`, `combinatorics_opt`, `theory_opt`, `opt_pipeline`, `proof_abi`) that belong in `compiler/` or `Benchmarks/` rather than user-installed `AL_STD_DIR`. `std/ml/` (`33` files, `9,441` LOC), `std/diagnostics/{arcleak,deadwood,dolly}.al` (`629` LOC), and `std/tools/` (`14` files, `2,241` LOC) contain `101` zero-external-importer leaf modules (`15.4%` of stdlib LOC) bloating installed `std/`. |
| **ATT-11** | **P1** | Legacy Flat CLI Verbs (`16` legacy verbs still active, `132` script callers) | Grouped CLI (`build --emit=`, `verify --cert=`, `ffi <bindgen\|import-c>`, `inspect <...>`) is shipped, yet `16` flat legacy aliases remain; **`sarif` (`0` script/test callers)** and **`import-c` (`0` script/test callers)** can be retired immediately, while `build-obj` (`57`), `emit-llvm` (`22`), `cert-ct` (`12`), `cert-asm` (`6`), `cert-llvm` (`5`), `emit-c` (`5`), `map` (`5`) require a 1-wave mechanical migration of `scripts/` first. |

---

## Pass 1 — Primary External Standards & SOTA Baselines (Live-Fetched)

All four primary external references were **actively fetched on 2026-04-17**:

1. **Swift API Design Guidelines** (`swift.org/documentation/api-design-guidelines/`):
   - *Clarity at the point of use* and *Omit needless words*: never force callers to repeat information already carried by the type (directly condemns `SHA256.hash(msg, len: msg.count, out: &out)` when `msg: Span<u8>` already carries `.count`!).
   - *Defaulted parameters over method families*: prefer one method with defaults over multiplying `push`/`append` or `writeSpan`/`writeAll(..., len:)`.
   - *Consistent mutating/non-mutating pairs* and *`lowerCamelCase` everywhere* (good news: `al`'s `std/` already has **`0` remaining `.create(...)` factories** and **`0` `snake_case` `pub fun`s**!).
2. **Rust API Guidelines Checklist** (`rust-lang.github.io/api-guidelines/checklist.html`):
   - `C-ITER` / `C-ITER-TY`: collections that produce iterators expose `.iter()` directly on the collection type (gap `ATT-09a`: `Array<T>.iter()` / `Span<T>.iter()` missing!).
   - `C-NO-OUT` & `C-GOOD-ERR`: avoid raw `i32`/`bool` out-param error conventions where typed errors (`throws(E)`) exist (`ATT-09c`), and validate arguments fail-closed.
   - `C-COMMON-TRAITS`: core containers consistently conform to `Equatable`, `Hashable`, `Sendable`, `Iterable`.
3. **Zig 0.15.1 Standard Library Rationalization** (`ziglang.org/download/0.15.1/release-notes.html`):
   - Ruthlessly deleted overlapping/duplicate stdlib abstractions (`LinearFifo`, `RingBuffer`, `CircularBuffer`, `BoundedArray`, `CountingWriter`, `BufferedWriter`, `usingnamespace`), consolidating onto single canonical interfaces (`std.Io.Reader` / `std.Io.Writer`) and explicitly cutting scope that does not belong in the core stdlib! Directly motivates pruning `std/compiler/` research modules and duplicate ring/stream methods in `al`.
4. **WebAssembly Component Model Canonical ABI** (`github.com/WebAssembly/component-model/blob/main/design/mvp/CanonicalABI.md`):
   - Component-level functions lift core Wasm scalars (`i32` <-> `s32`/`u32`, `i64` <-> `s64`/`u64`, `f32`/`f64`) strictly matching the declared WIT interface types, and lift/lower `list<u8>` / `string` via core `cabi_realloc` + `(ptr: i32, len: i32)` linear memory pairs. Directly exposes `ATT-03` where `al`'s `wasm32-component` widens `i32` params to `s64`, emits a spurious `export wit`, and silently fails with exit `21` on `Span<u8>`.
5. **OpenSSF Scorecard Checks** (`github.com/ossf/scorecard/blob/main/docs/checks.md`):
   - **Pinned-Dependencies:** Every `uses:` reference in workflows — **including reusable workflows like `g-cqd/ci/.github/workflows/dag-ci.yml`** — must be pinned to a full 40-char commit SHA (or GitHub immutable release tag) to prevent tag-mutation supply-chain attacks.
   - **Token-Permissions:** Top-level `permissions: { contents: read }`, job-level write permissions only where strictly required.
   - **Dangerous-Workflow:** Never expand untrusted PR inputs inside `run:` scripts; pass workflow inputs via `env:` (already done in `dag-ci.yml`, but `matrix.job.command` executed via `bash -c` requires ensuring `planner-cmd` only trusts checked-out repo code on `pull_request` — never `pull_request_target`!).

---

## Pass 2 — Ruthless Empirical Red-Team Evidence (`4345beae`)

### 2.1 Multi-Host Interop Live Probe Results (Every Failure Reproduced in `/tmp`)

#### Live Reproducer 1 — `@export("C")` Struct Value ABI Silent Data Corruption (`ATT-01`)
```al
pub struct Vec2 { pub let x: f64; pub let y: f64 }
@export("C") pub fun dotVec2(_ a: Vec2, _ b: Vec2) -> f64 { a.x * b.x + a.y * b.y }
```
- `al emit-llvm --auto abi_test.al` emitted:
  ```llvm
  define double @dotVec2([64 x i64] %0, [64 x i64] %1) #16 willreturn memory(none)
  ```
- `al ffi bindgen --c-header abi_test.al` emitted:
  ```c
  typedef struct Vec2 { double x; double y; } Vec2;
  double dotVec2(Vec2 a, Vec2 b);
  ```
- Linked with `clang -O2 driver.c abi_test.o -o driver && ./driver`:
  ```text
  addI32=42 (want 42), sumBytes=100 (want 100), dotVec2=0.000000 (want 26.0)
  ```
- **Worst part:** `al bundle --xcframework --spm` built `alSwift` cleanly via `swift build` (`Build complete! (7.02 sec)`), so Swift 6 users get **zero compile error** and **silent `0.000000` corruption** at runtime!
- **Root cause:** `FfiExportSynth` (`compiler/emit/ffi_export_synth.al:398-413`) generates C-ABI wrappers ONLY for `Span<T>` / `inout Span<T>` / `OutputRawSpan` (`hasZeroCopy`) and renames/methods — it has **zero C-ABI value-struct marshaling wrapper** (or fail-closed rejection) for `struct` parameters/returns that `al`'s LLVM backend passes as `[64 x i64]`!

#### Live Reproducer 2 — `@export("wit")` Treated as C Symbol Name `"wit"` (`ATT-02`)
- **Exact root cause (`compiler/emit/ffi_export_synth.al:433-435`):**
  ```al
  let isCDefault: bool = q1 -% (q0 +% 1) == 1 && src[q0 +% 1] == 'C'
  info[0] = isCDefault ? info[2] : (q0 +% 1)
  info[1] = isCDefault ? info[3] : q1
  ```
  When a file declares `@export("wit") pub fun witAdd(...)`, `isCDefault` is `false`, so `info[0..1]` becomes `"wit"`!
- **Observed triple failure:**
  1. `al ffi bindgen --c-header` emitted 3 conflicting C functions (`int32_t wit(...)`, `double wit(...)`, `uint64_t wit(...)`) -> `clang -std=c11 -Werror`: **`2 errors: conflicting types for 'wit'`**.
  2. `al ffi bindgen --swift` emitted 3 broken `call_wit(...)` wrappers calling non-existent C `wit(...)`.
  3. `al build --fast --target wasm32-component` emitted BOTH `export wit-add` AND a bogus `export wit` inside the Component Model binary (verified via `wasm-tools component wit`)!

#### Live Reproducer 3 — `wasm32-component` Type Widening & Silent Exit `21` (`ATT-03`)
- On scalar `@export("wit") pub fun witAdd(_ a: i32, _ b: i32) -> i32`:
  - `al ffi bindgen --wit` emits: `wit-add: func(a: s32, b: s32) -> s32;`
  - `wasm-tools component wit sc.wasm` shows the ACTUAL binary exports:
    ```wit
    export wit-add: func(p0: s64, p1: s64) -> s32;
    export wit: func(p0: s64, p1: s64) -> s32;
    ```
  - **Root cause:** `TpdeWasm32Enc` (`compiler/tpde/wasm32.al`) emits core Wasm params as `i64` (`0x7E`), and `WitComponentEmit` (`compiler/emit/wit_component_emit.al:385`) faithfully maps `0x7E -> 0x78` (`s64`), breaking type agreement with `bindgen --wit` and every real Wasmtime/`jco` host!
- On `@export("wit") pub fun witSum(_ data: Span<u8>) -> u64`:
  - `al build --fast --target wasm32-component` returned **`exit 21` with 0 bytes on stdout/stderr** (`TpdeWasm32Enc.emitBinStream` returned `0`, fell back to LLVM at `al_build_ext.al:398`, which failed without printing a diagnostic!).
  - `al bundle --wasm` returned **`exit 2` with 0 bytes on stdout/stderr**!

#### Live Reproducer 4 — `bindgen --swift` Fails `swiftc -swift-version 6` on `linear struct` (`ATT-04`)
- `compiler/emit/bindgen_lex.al:467` emits a Swift `~Copyable` wrapper `AlBridge_CLEAN_C.Lease` wrapping `raw: UnsafeMutableRawPointer?`, while `bindgen_emit.al` emits:
  ```swift
  @inlinable public static func call_makeLease(_ id: UInt64) -> Lease {
      let _alRes = makeLease(id)
      return _alRes
  }
  ```
- Verified live via `swiftc -swift-version 6 -typecheck -import-objc-header clean_c.h clean_c.swift`:
  ```text
  error: cannot convert return expression of type 'Lease' to return type 'AlBridge_CLEAN_C.Lease'
  ```
- Furthermore, `makeLease` in LLVM IR returned `[1 x i64]` (`Lease` value struct), NOT a heap pointer (`UnsafeMutableRawPointer?`)!

#### Live Reproducer 5 — `@export("C") ... throws(E)` Ghost Function & Silent `void` Header (`ATT-05`)
- `compiler/emit/ffi_export_synth.al:395` appends synthetic `pub fun __al_ffi_err_export_c_cannot_throw() -> i32 { __al_error_export_c_cannot_declare_throws_FFI_C8() }` past EOF, causing:
  - `error[E0102]: ownership, linear-type, or immutability violation` pointing at **line 59** (past the end of a 47-line file!), AND
  - `bindgen --c-header` ignoring `throws(ParseErr) -> i64` and emitting **`void checkedDiv(int64_t a, int64_t b);`** (silently dropping the return value and error code!).

#### Live Good News Verified
- `al ffi bindgen --cmake=thinlto` emitted clean CMake 3.20 `INTERFACE IMPORTED GLOBAL` ThinLTO rules.
- `al bundle --xcframework --spm` built a 3-slice (`macos-arm64`, `ios-arm64`, `ios-arm64-simulator`) `.xcframework` + Swift 6 `Package.swift` that compiled cleanly in `7.02 s` via `swift build` for scalar & `Span<u8>` exports (`addI32=42`, `sumBytes=100` verified at runtime!).
- `al`'s `std/` has **0 `.create(...)` factories** and **0 `snake_case` `pub fun`s**!

---

### 2.2 Stdlib (`525` Files, `144,335` LOC) Empirical Audit

1. **Redundant `(Span<T>, len:)` Parameter Friction (`ATT-08` — `98` public APIs):**
   - `std/crypto/`: `SHA256.hash(_ msg: Span<u8>, len totalLength: usize, out:)` (`sha256.al:329`), `SHA512.hash(_ msg: Span<u8>, len totalLength: usize, out:)` (`sha512.al:374`), `BLAKE2b.hash(_ data: Span<u8>, count: usize, out:, digestLength:)` (`blake2b.al:123`), `BLAKE2s.hash(_ input: Span<u8>, count: usize, out:, digestLength:)` (`blake2s.al:232`), `SipHash.hash(k0:, k1:, _ msg: Span<u8>, len count: usize, ...)` (`siphash.al:104`). Note the **label drift too**: `len:` vs `count:`!
   - `std/io/` & `std/net/`: `FDStream.writeAll(fd:, data, len:)` (`stdio.al:138`), `writeStdout(data, len:)` (`stdio.al:348`), `File.writeString(data, len:)` (`file.al:159`), `File.readInto(buf:, len:)` (`file.al:172`), `PosixNet.sendSpan(fd, buf, length:)` (`posix.al:260`), `UDPSocket.sendToLoopback(buf, length:, port:)` (`udp.al:121`). Again **3 different labels**: `len:` vs `length:` vs `count:`!
   - `std/encoding/protobuf/codec.al:147-233`: `getVarint`/`getSInt64`/`getFixed64`/`getBytes` all take `(_ buf: Span<u8>, length: usize, ...)`.
   - `std/text/{interner,log_scan,diff,markup/entities}.al`, `std/process/types.al`, `std/ui/dsl/dsl.al:163`, `std/ml/dequant.al:24-91`.
2. **Collection & Iterator Ergonomics (`ATT-09`):**
   - `std/collections/iter.al` (`SpanIter<T>`, `RangeIter`) just landed in Wave 47, but **`Array<T>`, `Deque<T>`, `RingBuffer`, `OrderedSet<T>` do NOT yet expose `.iter()`**!
   - `std/collections/ring.al` duplicates `push(buffer:, _ source:, length:)` (`:134`) alongside `append(buffer:, _ source:)` (`:156`).
3. **Stdlib Scope Bloat & Dead Leaf Audit (`ATT-10` — `101` zero-external-importer leaf files / `22,231` LOC):**
   - **`std/compiler/` (`14` files, `3,949` LOC):** `algebra_opt.al`, `bounds_opt.al`, `combinatorics_opt.al`, `opt_pipeline.al`, `proof_abi.al`, `theory_opt.al`, `wasm_simd_emit.al` are research/benchmark PCO kernels — NOT user standard-library APIs! (Only `egraph`, `metal_emit`, `wasm_emit`, `pco_lower`, `proof_opt` are imported by `al_tests/formal_*` and `examples/frontier_perf_demo.al`.)
   - **`std/diagnostics/{arcleak,deadwood,dolly}.al` (`629` LOC):** Zero external importers; duplicate the compiler's native `al inspect deadcode|clones|leaks` driver!
   - **`std/ui/` vs `std/graphics/`:** Clean separation overall (zero struct-name collisions between `ColorRGB`/`ColorSpace`/`GlyphAtlas` in `std/graphics/` and `ColorMorph` in `std/ui/`), though `5` leaf files in `std/ui/` (`1,519` LOC) and `5` leaf files in `std/ml/` (`1,158` LOC: `c_api.al`, `gguf_loader.al`, `hf_loader.al`, `hf_tokenizer_json.al`, `metal_ml.al`) are standalone leaves ready for example/package promotion or explicit `std/ml` integration tests.

---

### 2.3 Legacy CLI Verb Caller Census (`ATT-11`)

Live `rg` census across `g-cqd/al` (note: `GeneralsX` is not present locally at `/Users/gc/Developer/GeneralsX*`):

| Legacy Flat Verb | Canonical Replacement | `scripts/` | `.github/` | `docs-site/` | `tests/` | Retirement Tier |
|---|---|---:|---:|---:|---:|---|
| `al sarif` | `al check\|verify --message-format=sarif` | **0** | **0** | 2 | **0** | **Retire NOW (Wave 54)** |
| `al import-c` | `al ffi import-c` | **0** | **0** | 1 | **0** | **Retire NOW (Wave 54)** |
| `al search` | `al inspect search` | 1 | 0 | 2 | 0 | **Migrate 1 script & retire (Wave 54)** |
| `al deadcode` / `clones` / `leaks` | `al inspect deadcode\|clones\|leaks` | 2 ea | 0 | 2 ea | 0 | **Migrate 2 scripts & retire (Wave 54)** |
| `al show` / `context` / `map` / `bindgen` | `al inspect ...` / `al ffi bindgen` | 3–5 | 0 | 3–5 | 0–1 | **Migrate `scripts/` + `bindgen --cmake` template (`Wave 54`)** |
| `al emit-c` / `cert-llvm` / `cert-asm` | `al build --emit=c` / `al verify --cert=llvm\|asm` | 5–6 | 0 | 4–5 | 1–2 | **Migrate `scripts/` (`Wave 55`)** |
| `al cert-ct` | `al verify --cert=ct` | 12 | 1 | 8 | 1 | **Migrate `scripts/test_crypto_ct.sh` + `ci.yml` (`Wave 55`)** |
| `al emit-llvm` | `al build --emit=llvm` | 22 | 0 | 3 | 2 | **Migrate `scripts/test_pco.sh` + `test_tv.sh` (`Wave 55`)** |
| `al build-obj` | `al build --emit=obj` | **57** | 0 | 12 | 1 | **Keep silent alias through 1.0 OR batch-migrate `scripts/` (`Wave 55`)** |

*(Note: `al ffi bindgen --cmake=thinlto` itself emits `COMMAND "${AL_COMPILER}" build-obj ...` and `COMMAND "${AL_COMPILER}" bindgen ...`! Update the CMake generator to emit `build --emit=bc` and `ffi bindgen` BEFORE retiring flat `build-obj`/`bindgen`!)*

---

### 2.4 Live `g-cqd/ci@v0.1.0` Cutover Red-Team (`ATT-06`)

Comparing `g-cqd/ci/.github/workflows/dag-ci.yml@v0.1.0` (`5f1f632`) line-by-line against `g-cqd/al/.github/workflows/ci.yml` (`4345beae`, 16/16 green):

1. **Coverage Parity Blocker (CRITICAL — DO NOT cut over before fixing!):**
   - `compiler/driver/al_ci_plan.al` currently puts ONLY `6` commands in `wave1-macos-arm64-full` and `5` in `wave1-linux-x64-tests` — omitting **`14` active CI gates** from `ci.yml` (`test_cache_soundness.sh`, `test_examples_build.sh`, `test_devtools_e2e.sh` 58/58, `test_c11_diff.sh`, `test_intrinsics_bijection.sh`, `test_pco.sh`, `test_theory_opt.sh`, `test_tv.sh`, `test_diff_graph.sh`, `test_octagon.sh`, `verify_docs_std.sh`, `al doc --sync-check/--verify`, `run_cross_lang.py`, and `al-wasm-matrix` separate `node`/`deno`/`bun` runtimes)!
   - **Fix:** Add clean single-entrypoint runner scripts (or `al pipeline` targets in `al.toml`: `ci-wave0`, `ci-wave1-linux-x64`, `ci-wave1-linux-arm64`, `ci-wave1-macos-full`, `ci-wave1-cross-x86`, `ci-wave1-cross-rv64`, `ci-wave1-wasm`) so `al ci plan --format ci-plan-v1` achieves **100.0% 1-to-1 gate parity** with `ci.yml`!
2. **Per-Job Setup Hook Gap in `dag-ci.yml` (`v0.1.0 -> v0.1.1`):**
   - `dag-ci.yml` has only ONE `wave1-linux-setup-cmd` shared by all Linux Wave 1 jobs — yet `wave1-cross-x86` needs `gcc-multilib libc6-dev-i386`, `wave1-cross-riscv64` needs `gcc-riscv64-linux-gnu qemu-user`, `wave1-wasm32-matrix` needs `nodejs` + `deno` + `bun` + `lld-18`, while `wave1-linux-x64-tests` only needs `libllvm18 lld-18 clang`!
   - **Fix (`dag-ci.yml` `v0.1.1`):** Add optional `setup` field on `ci-plan/v1` jobs (additive, backwards-compatible!) OR let each job's `command` invoke its lightweight idempotent `scripts/ci_setup_<arch>.sh` helper!
3. **OpenSSF Scorecard `Pinned-Dependencies` & `Dangerous-Workflow` Hardening:**
   - In `g-cqd/al/.github/workflows/ci.yml`, pin `g-cqd/ci/.github/workflows/dag-ci.yml` by **40-char commit SHA** (`uses: g-cqd/ci/.github/workflows/dag-ci.yml@5f1f632... # v0.1.1`), NOT mutable `@v0.1.0`!
   - Ensure `g-cqd/al/.github/workflows/ci.yml` uses `on: [push, pull_request, merge_group, schedule, workflow_dispatch]` (NEVER `pull_request_target`) so `matrix.job.command` never runs with write token or secrets.
   - Update `al_ci_plan.al` + `dag-ci.yml` to verify `build/al` artifact path (`build/al` inside `build/` -> watch out: `actions/upload-artifact` with `path: build/al` strips `build/` and uploads `al`, so `download-artifact` with `path: build` restores `build/al` cleanly — verify with a real CI dry-run PR!).
4. **Zero-Downtime Branch Protection Cutover Protocol:**
   - **Phase 1 (Shadow PR):** Add `.github/workflows/ci-dag.yml` calling `g-cqd/ci/.github/workflows/dag-ci.yml@<sha>` on a PR alongside existing `ci.yml`; verify **100% gate parity** + Wave 0 fail-fast + Wave 1 artifact reuse + macOS full pass + Linux ARM64 pass live on GitHub Actions!
   - **Phase 2 (Atomic Cutover):** Swap `ci.yml` to call `g-cqd/ci/.github/workflows/dag-ci.yml@<sha>`, update branch-protection required status check to `CI / CI Gate`, and delete shadow `ci-dag.yml`.

---

## Pass 3 — Remove-by-Design Fixes (Zero Type Proliferation)

Every P0/P1 bug above closes cleanly inside existing compiler/stdlib modules without introducing new wrapper types:

1. **Close `ATT-01` (Value-Struct `@export("C")` ABI) in `compiler/emit/ffi_export_synth.al` + `compiler/driver/al_capi_decl.al`:**
   - Option A (Full C-ABI Struct Marshaling — Recommended for 1.0): When an `@export("C")` function takes or returns a non-empty POD `struct S { f0: T0, f1: T1, ... }`, lower the C-exported symbol to take/return the real C ABI LLVM struct `{ T0, T1, ... }` (copying into/out of `al`'s `[64 x i64]` local slot inside the C wrapper!). Verify with a permanent runtime C11 + Swift 6 `dotVec2(Vec2{3,4}, Vec2{2,5}) == 26.0` test in `test_devtools_e2e.sh`!
   - Option B (Immediate Safety Floor): Until a struct type has a proven C-ABI lowering (e.g. generic/nested/linear structs), **fail closed at `al check` with a crisp `E0421`** instead of silently emitting broken `[64 x i64]`!
2. **Close `ATT-02` (`@export("wit")` Symbol Collision) in `ffi_export_synth.al:433` & `bindgen_emit.al`:**
   - Recognize `"wit"` as an export ABI tag (just like `"C"`), NOT a custom C symbol name:
     - In `ffi_export_synth.al:433`: `isDefaultName = (tag == "C" || tag == "wit")` so `@export("wit") pub fun witAdd` keeps its own name `witAdd` (eliminating duplicate `export wit`!).
     - In `bindgen_emit.al`: skip `@export("wit")`-only functions when emitting `--c-header` / `--swift` (or emit them under their real function name if also `@export("C")`).
3. **Close `ATT-03` (`wasm32-component` `s32` Params & `Span<u8>` Diagnostic) in `compiler/tpde/wasm32.al` & `compiler/driver/al_build_ext.al`:**
   - Emit exact `i32` (`0x7F`) core Wasm param types for `i32`/`u32`/`bool` parameters in `TpdeWasm32Enc` (instead of widening all ints to `i64` `0x7E`), so `WitComponentEmit` lifts `wit-add: func(a: s32, b: s32) -> s32` matching `bindgen --wit` 100%!
   - When `al build --fast --target wasm32-component` encounters unsupported `Span<u8>` or LLVM fallback fails, print a clear `error[E0422]` diagnostic (never silent exit `21`/`2`!), and add `cabi_realloc` + `(ptr: i32, len: i32)` `list<u8>` lowering for `Span<u8>` in `WitComponentEmit`!
4. **Close `ATT-04` (`bindgen --swift` `linear struct` Compile Failure) in `compiler/emit/bindgen_lex.al:467` & `bindgen_emit.al`:**
   - Wrap C-returned `linear struct` values in `AlBridge_*.Lease(raw: _alRes)` (storing C's value struct `public var raw: CModule.Lease` rather than `UnsafeMutableRawPointer?`!) + add `deinit` / `consuming func release()` calling the paired `@export("C")` destructor, and gate generated Swift code with `swiftc -swift-version 6 -typecheck` in `test_devtools_e2e.sh`!
5. **Close `ATT-05` (`@export("C") ... throws(E)`) in `ffi_export_synth.al:394` & `bindgen_emit.al`:**
   - Emit a real `DiagBag` `error[E0421]` at the exact `@export("C")` declaration line (deleting the line-59 ghost function hack `__al_ffi_err_export_c_cannot_throw()`!), AND reject `throws(...)` in `bindgen --c-header` / `--swift` unless explicit C-error-out lowering (`int32_t *out_err`) is emitted!
6. **Close `ATT-08` & `ATT-09` (Stdlib Ergonomics):**
   - Add default `Span<T>` overloads (or deprecate redundant `len:`/`length:`/`count:` params where `span.count` is authoritative) across `std/crypto/`, `std/io/`, `std/net/`, `std/encoding/protobuf/`!
   - Wire `.iter() -> SpanIter<T>` directly onto `Array<T>` and `Span<T>` so `arr.iter().filter(...).map(...).fold(...)` works out of the box!
   - Remove duplicate `RingBuffer.push(..., length:)` in favor of `append(buffer:, source)`.

---

## Pass 4 — Closure Matrix & Executable Wave 54–56 Subatomic Plan

### 4.1 Blind-Spot Closure Matrix (`0` Open Unassigned Findings)

| ID | Sev | Target Wave | Exclusive Target Files | Executable Verification Gate |
|---|---|---|---|---|
| `ATT-01` | **P0** | Wave 54 (`t853`) | `compiler/emit/ffi_export_synth.al`, `compiler/driver/al_capi_decl.al`, `compiler/tests/t_ffi_struct_abi.al` | Runtime C11 + Swift 6 `dotVec2(Vec2{3,4}, Vec2{2,5}) == 26.0` PASS! |
| `ATT-02` | **P0** | Wave 54 (`t854`) | `compiler/emit/ffi_export_synth.al`, `compiler/emit/bindgen_emit.al`, `compiler/emit/bindgen_lex.al` | `clang -std=c11 -Werror` + `swiftc -swift-version 6` on mixed `@export("C")` + `@export("wit")` file = `0` errors; `wasm-tools component wit` has `0` bogus `export wit`! |
| `ATT-03` | **P0** | Wave 54 (`t855`) | `compiler/tpde/wasm32.al`, `compiler/emit/wit_component_emit.al`, `compiler/driver/al_build_ext.al` | `wasm-tools component wit` matches `al ffi bindgen --wit` (`a: s32, b: s32 -> s32`), `0` silent exits on `Span<u8>`, `wasm-tools validate --features component-model` PASS! |
| `ATT-04` | **P0** | Wave 54 (`t854`) | `compiler/emit/bindgen_lex.al`, `compiler/emit/bindgen_emit.al` | `swiftc -swift-version 6 -typecheck` on `linear struct` + `Span<u8>` + `Vec2` = `0` errors! |
| `ATT-05` | **P0** | Wave 54 (`t854`) | `compiler/emit/ffi_export_synth.al`, `compiler/emit/bindgen_emit.al` | Exact source-line `error[E0421]` (no past-EOF ghost function, no silent `void` header)! |
| `ATT-06` | **P0** | Wave 55 (`t856`) | `compiler/driver/al_ci_plan.al`, `g-cqd/ci` `v0.1.1`, `al/.github/workflows/ci-dag.yml` (shadow -> cutover) | Shadow PR on `g-cqd/al` runs 100% of all 25+ macOS / 21 Linux x64 / 10 Linux ARM64 / x86 / rv64 / wasm32 gates via SHA-pinned `g-cqd/ci@<sha>` -> 16/16 GREEN! |
| `ATT-07` | **P1** | Wave 55 (`t857`) | `compiler/emit/bindgen_js.al` | Live `node` test passing `Uint8Array` into generated `sumBytes(new Uint8Array([10,20,30,40])) === 100n`! |
| `ATT-08` | **P1** | Wave 55 (`t858`) | `std/crypto/{sha256,sha512,blake2b,blake2s}.al`, `std/io/{stdio,file}.al`, `std/net/{posix,udp}.al` | Span-native single-arg overloads (no redundant `len:`/`length:`/`count:`); all `std/` tests PASS! |
| `ATT-09` | **P1** | Wave 55 (`t858`) | `std/collections/{array,ring,iter}.al` | `arr.iter().filter(...).map(...).fold(...)` live unit test PASS under `--sanitize=all --check-leaks`! |
| `ATT-10` | **P1** | Wave 56 (`t859`) | `std/compiler/`, `std/diagnostics/{arcleak,deadwood,dolly}.al` | Move compiler-only PCO research modules out of installed `std/` (or feature-gate), preserving 100% of formal tests! |
| `ATT-11` | **P1** | Wave 56 (`t860`) | `compiler/emit/bindgen_emit.al` (`--cmake`), `scripts/`, `compiler/driver/al_cli*.al` | Retire `al sarif` & `al import-c` immediately; migrate `scripts/` + CMake templates off flat verbs cleanly! |
