# `al` API Consistency & Feature Dogfooding Audit (`compiler/` & `std/`)

> **Scope:** Full static audit of **`compiler/`** (`220` production modules + `47` self-host test modules) and **`std/`** (`463` modules across all `26` domains, `439` non-facade) at Phase 34 (`73c42d0a`).
> **Methodology:** All feature counts strip `//` and `///` comments so compiler documentation/synthesizer strings are never conflated with real code adoption.

---

## Executive Summary

`al` already achieves unusually high rigor on its foundational verification pillars:
- **`proven mod` coverage:** **`98.1%`** of `std/` (`454/463`) and **`82.3%`** of `compiler/` production (`181/220`).
- **Contract & effect discipline:** **`3,701`** `spec { ... }` blocks and **`3,046`** `effects no_alloc` annotations across `compiler/` + `std/`.
- **Executable documentation:** **`438/439` (`99.8%`)** non-facade `std/` modules ship live-verified `/// ```al` doctests (only `std/intrinsics/runtime.al` remains).
- **Lifecycle convergence:** `release()` accounts for **`50/54` (`92.6%`)** of explicit cleanup methods across `std/` linear structs.

However, **Phase 32–34 language features** (`#assert(reflect.layout(...))`, `@budget(...)`, `@derive(...)`, `@propertyWrapper`, `#macro`, granular `effects io.*`, and the brand-new `Box<T>` / `ObjectPool<T>` types in `std/core/`) are **implemented and tested in `compiler/tests/` but almost completely unused in production `compiler/` and `std/` code** (`0%–1.3%` adoption). Closing this dogfooding gap in Phase 35 will simultaneously shrink boilerplate, compile-time lock wire/ABI layouts, enforce zero-trap/zero-alloc hot paths, and exercise every flagship `al` feature on real production code.

---

## 1. Feature Dogfooding Matrix (`compiler/` vs `std/`)

All counts below measure **actual code occurrences** (comments stripped; `f` = files, `m` = matches):

| Language Feature | `compiler/` prod (`220`f) | `compiler/tests/` (`47`f) | `std/` (`463`f) | Dogfooding Status |
| :--- | :---: | :---: | :---: | :--- |
| `proven mod` | `181f / 181m` (`82.3%`) | `30f / 30m` | `454f / 454m` (`98.1%`) | Strong; `39` compiler & `6` std stragglers |
| Plain `mod` (non-`proven`) | `39f / 39m` | `12f / 12m` | `6f / 6m` (+3 facade headers) | Ready for promotion wave |
| `spec { ... }` | `73f / 850m` | `9f / 18m` | `340f / 2851m` | Mature |
| `effects no_alloc` | `67f / 839m` | `6f / 8m` | `260f / 2207m` | Mature |
| `effects unsafe` | `1f / 1m` | `1f / 1m` | `58f / 372m` | Strong in `std/`, under-used in `compiler/driver/` |
| `linear struct` | `2f / 2m` | `1f / 3m` | `54f / 64m` | Strong in `std/`, sparse in `compiler/` |
| `typed *T` pointers | `29f / 137m` | `4f / 15m` | `67f / 509m` | Strong; `37` legacy `load/store` sites left |
| `UnsafeRawBuffer.*` | `24f / 234m` | `1f / 14m` | `43f / 228m` | Mixed: legacy ops removable, FFI/alloc stays |
| `throws(E)` typed throws | `0f / 0m` | `2f / 4m` | `31f / 135m` | `std/` growing; `0%` in `compiler/` prod |
| `enum` (algebraic / raw) | `0f / 0m` | `7f / 8m` | `41f / 58m` | `0%` in `compiler/`; `88` pseudo-enums in `std/` |
| `protocol` | `0f / 0m` | `1f / 1m` | `13f / 53m` | Good in `std/core,collections,ui`; `0%` in `compiler/` |
| `defer { ... }` | `1f / 18m` | `3f / 4m` | `23f / 49m` | Moderate |
| `/// ```al` doctests | `1f / 2m` | `1f / 2m` | `438f / 443m` (`99.8%`) | Complete in `std/` (except `runtime.al`) |
| `effects io.*` (granular) | `1f / 1m` | `1f / 3m` | `6f / 16m` | **Critical gap** (`45` `native fun` files unannotated) |
| `#assert(reflect.*)` | `1f / 10m` | `1f / 8m` | **`0f / 0m`** | **Critical gap** (only in `comptime_reflect.al`) |
| `@budget(...)` | **`0f / 0m`** | `2f / 3m` | **`0f / 0m`** | **Critical gap** (`0` production uses) |
| `@derive(...)` | **`0f / 0m`** | `4f / 8m` | **`0f / 0m`** | **Critical gap** (`0` production uses) |
| `@propertyWrapper` | **`0f / 0m`** | `1f / 1m` | **`0f / 0m`** | **Critical gap** (`0` production uses) |
| `@inline/@cold/@ignored/@threadLocal` | **`0f / 0m`** | `4f / 5m` | `3f / 3m` | Barely used (`base64`, `cdcl_analyze`, `cdcl_heap`) |
| `#macro` / `macro fun` | **`0f / 0m`** | `1f / 1m` | **`0f / 0m`** | **Critical gap** (`0` production uses) |
| `Box<T>` / `ObjectPool<T>` | **`0f / 0m`** | `1f` (`sh46`) | `2f` (defs only) | Brand-new in Phase 34 (`std/core/{box,object_pool}.al`) |

---

### 1.1 `proven mod` Promotion Candidates

- **`std/` (`6` plain-`mod` stragglers + `3` missing facade headers):**
  - Pure / non-native (promote immediately): `std/intrinsics/memory.al` (`117L`), `std/intrinsics/runtime.al` (`141L`), `std/ml/c_api.al` (`154L`), `std/ml/gguf_loader.al` (`352L`), `std/ml/hf_loader.al` (`224L`).
  - POSIX FFI (promote with `effects unsafe` + `effects io.fs`): `std/io/mmap.al` (`213L`).
  - Missing `proven mod` declaration on facade files: `std/collections/mod.al`, `std/concurrency/async/mod.al`, `std/crypto/mod.al`.
- **`compiler/` production (`39` plain-`mod` stragglers):**
  - **18 zero-native files in `compiler/driver/`** (`al_pure_analyze.al`, `al_pure_capi_{decl,fnmap,names,ops,rt_bench,rt_interp,simd,simd2}.al`, `al_pure_cert.al`, `al_pure_cli{,_aux}.al`, `al_pure_derive.al`, `al_pure_dev_tools.al`, `al_pure_inspect.al`, `al_pure_lint_dir.al`, `al_pure_lsp_{ext,util}.al`, `al_pure_ml_cli.al`, `al_pure_tools.al`) — **100% pure driver/codegen logic** that can be promoted to `proven mod` without touching a single FFI boundary.
  - **21 FFI-bearing driver/lint files** (`al_pure_{cache,capi_objc,capi_rt,capi_rt_buf,capi_rt_core,docverify,fe_par,fs,llvm,llvm_link,llvm_opt,lsp,par,pkg,profile,script,seal}.al`, `compiler/lint/al_style{,_io}.al`) — promote alongside `effects io.*` / `effects unsafe` isolation.

### 1.2 `#assert(reflect.layout(...))` & `reflect.effects(...)` Opportunities

Zero `std/` files currently lock their ABI/wire layout at compile time. High-value targets where silent field reordering or padding drift would break binary compatibility:
- **Network / wire structs:** `std/http/h2/h2.al` (`HTTP2FrameHeader`, `143L`), `std/net/quic/quic_packet.al` (`QUICPacketOpenResult`, `373L`), `std/net/tls/tls13_record.al` (`TLS13RecordOpenResult`, `330L`), `std/encoding/protobuf/wire.al` (`VarintResult`, `TagResult`, `PayloadRange`, `444L`).
- **Compiler / object-file ABI:** `std/compiler/proof_abi.al` (`HighWaterBoundsPlan`, `211L`), `std/compiler/tpde_obj.al` (`213L`), `compiler/driver/al_pure_cache.al` (`462L`), `compiler/driver/al_pure_seal.al` (`344L`).
- **Core handle / ownership layouts:** `std/core/object_pool.al` (`ObjectHandle` — lock exact `8`-byte packed `{index: u32, generation: u32}` layout!), `std/core/box.al` (`Box<T>` — lock `8`-byte single-word handle layout).
- **Effect locks (`#assert(reflect.effects(...))`):** Lock zero-I/O purity on `std/crypto/{sha256,chacha20,aes_gcm,ml_kem}.al` and `compiler/verify/{rup_checker,post_ra_ct}.al`.

### 1.3 `@budget(maxTraps: 0, maxHeapAllocs: 0)` Hot-Path Kernel Targets

Phase 33 wired transitive `@budget` enforcement into the compiler (`sh45_phase33_caps_budget.al`), yet **0 production functions** carry `@budget(...)`. Highest-value targets (all already `no_alloc`-clean):
- **`compiler/verify/`:** `post_ra_ct_insn.al` (`24` `no_alloc` fns), `post_ra_ct.al` (`17`), `rup_checker.al` (`12`), `simd_dfa_synth.al` (`11`), `proof_token.al` (`11`), `layout_synth.al` (`10`).
- **`std/crypto/`:** `sha256.al` (`17`), `chacha20.al` (`16`), `ml_kem_ntt16.al` (`15`), `keccak.al` (`14`), `aes_gcm.al` (`13`), `curve25519_field.al` (`13`), `ml_kem.al` (`12`).
- **`std/ml/`:** `constrained_decode.al` (`24`), `nn_ops.al` (`19`), `dequant.al` (`17`), `samplers_ext.al` (`14`), `transformer.al` (`12`).
- **`std/http/` & `std/formal/`:** `std/http/h1/parser.al` (`13`), `std/http/h2/h2_frames.al` (`10`), `std/http/h2/hpack.al` (`7`), `std/formal/lrat.al` (`13`).

### 1.4 `@derive(Equatable, Hashable, CaseIterable, OptionSet)` Opportunities

We identified **88 hand-written pseudo-enum / bitflag constant-bag `struct`s** across `std/` (structs with `>= 3` `pub static let` / `pub static fun` integer constants and zero stored fields) plus **24 files with manual `equals`/`hash`/`compare` helpers**:
- **Bitflag structs -> `@derive(OptionSet)`:**
  - `std/compiler/proof_opt.al`: `PcoEffectAttrs` (`9` flags), `PcoArithFlags` (`7` flags)
  - `std/encoding/json/schema.al`: `SchemaTypeMask` (`7` flags)
  - `std/http/h2/h2_frames.al`: `HTTP2Flags` (`5` flags)
  - `std/net/epoll.al`: `Epoll` (`11` flags); `std/net/reactor.al`: `Reactor` (`8` flags)
- **Discrete tag structs -> `enum` + `@derive(Equatable, Hashable, CaseIterable)`:**
  - `std/ui/core/input.al`: `KeyCode` (`22` constants)
  - `std/http/h2/h2_frames.al`: `HTTP2ErrorCode` (`14`), `HTTP2StreamState` (`7`)
  - `std/http/h2/h2.al`: `HTTP2FrameType` (`10`); `std/http/h3/h3.al`: `HTTP3FrameType` (`7`)
  - `std/http/types.al`: `HTTPMethod` (`10`); `std/http/headers.al`: `KnownHeader` (`11`)
  - `std/encoding/protobuf/wire.al`: `WireStatus` (`10`); `std/encoding/json/json.al`: `JSONKind` (`7`)
  - `std/ui/core/arena.al`: `UINodeKind` (`10`); `std/ui/dsl/menu_dsl.al`: `MenuAction` (`11`)
  - `std/graphics/render/render.al`: `DrawOp` (`8`); `std/graphics/render/window_style.al`: `MaterialThickness` (`8`)
  - `std/tools/bindgen_emit.al`: `BindgenType` (`10`)
- **Manual `Equatable` / `Hashable` structs -> `@derive(Equatable, Hashable)`:**
  - `std/core/units.al` (`5` hand-written `hash` methods), `std/net/addr.al` (`2`), `std/time/date.al`, `std/math/decimal.al`, `std/ui/dsl/commands.al`, `std/encoding/json/number.al`.

### 1.5 `@propertyWrapper` & `#macro` Opportunities

- **`@propertyWrapper` (`0` production uses):** Ideal for clamped/bounded numeric fields currently enforced by manual helper functions in `std/process/types.al` (`ProcessLimits`), `std/graphics/render/glass_style.al` (`ClearGlassStyle`), `std/ui/motion/scroll_physics.al` (`ScrollConfig`), and `std/bench/runner.al` (`BenchConfig`), plus reactive UI state in `std/ui/core/observation.al`.
- **`#macro` / `macro fun` (`0` production uses):** Ideal for compile-time lookup table generation (e.g. `std/encoding/base64.al` decode tables, `std/text/keyword_mph.al` perfect-hash tables, `std/http/headers.al` known-header tables) and repetitive SIMD lane unrolling in `std/ml/dequant.al`.

### 1.6 Granular `effects io.*` Capability Adoption

Only **6 `std/` files** (`std/http/h2/h2_exchange.al` + 5 `std/ui/` window/app files) and **1 `compiler/` file** (`effect_caps.al`) annotate `effects io.*`. Meanwhile, **45 production files declare `native fun` OS/FFI calls without any `effects io.*` annotation**:
- **`effects io.fs`:** `std/io/{file,atomic_file,mmap}.al`, `std/bench/baseline.al`, `std/graphics/font/{font,font_io,font_discovery,font_raster}.al`, `compiler/driver/al_pure_{fs,cache,seal,docverify}.al`, `compiler/lint/al_style{,_io}.al`.
- **`effects io.net`:** `std/net/{posix,reactor,tcp,udp}.al`, `std/http/{client,server/server}.al`.
- **`effects io.process`:** `std/process/{posix,process,pipeline}.al`, `std/bench/cmd_runner.al`, `compiler/driver/al_pure_{llvm,llvm_link,pkg}.al`.
- **`effects io.clock` / `io.entropy`:** `std/time/clock.al`, `std/bench/{clock,counters}.al`, `std/crypto/csprng.al`.
- **`effects io.stdio`:** `std/io/stdio.al`, `compiler/driver/al_pure_lsp.al`, `compiler/verify/ownership_env.al`.

### 1.7 `Box<T>` & `ObjectPool<T>` Adoption Targets

Phase 34 added `std/core/box.al` (`Box<T>`) and `std/core/object_pool.al` (`ObjectPool<T>` + `ObjectHandle`), currently used only in `sh46_phase34_fmt_reflect_objects.al`. High-leverage adoption targets replacing manual heap slabs/handle arrays:
- `std/ui/core/arena.al` (`446L`) & `std/ui/core/concentric.al` (`321L`) — generational scene/concentric handle storage.
- `std/http/server/conn_slab.al` & `std/http/server/buffer_pool.al` — connection/buffer slot reuse.
- `std/graphics/font/font_raster.al` (`466L`) & `std/graphics/vector/vector_outline.al` (`378L`) — owned atlas/outline storage.
- `compiler/driver/` — heap-allocated scratch buffers currently managed with raw `Span<u64>(heap: ...)` + manual `.deallocate()`.

### 1.8 Typed `*T` Pointers vs `UnsafeRawBuffer.*` Inventory

Exact breakdown of all **`462` remaining `UnsafeRawBuffer.*`** calls across `compiler/` production (`234`) and `std/` (`228`):

| Method | `compiler/` | `std/` | Verdict & Action |
| :--- | :---: | :---: | :--- |
| `load` / `store` | `6` (`1f`) | `37` (`4f`) | **Migrate to typed `*T` indexing!** Concentrated in `std/collections/{array,deque,dictionary,set}.al` (all 4 already use `UnsafeRawBuffer.alloc/free`) & `compiler/emit/tls_synth.al`. |
| `u64ToPointer` | `1` (`1f`) | `0` (`0f`) | **Retire last site** in `compiler/emit/tls_synth.al` -> typed `as *T` / `as Str`. |
| `atomic_load_u64` / `atomic_store_u64` | `0` | `3` (`1f`) | **Unify snake_case legacy aliases** in `std/concurrency/worksteal.al` -> `AtomicU64` / `atomicLoad` / `atomicStore`. |
| `stringByte` | `2` (`2f`) | `3` (`2f`) | **Retire** in `std/text/substring.al`, `std/bench/cli.al` (use `Span<u8>` / `*u8` indexing). |
| `alloc` / `free` / `realloc` / `stride` | `1` (`1f`) | `152` (`37f`) | **Legitimate low-level allocator intrinsic** (keep inside `std/core/{box,object_pool}.al` & `std/collections/*`; avoid leaking into higher layers). |
| `makeSpan` | `60` (`5f`) | `4` (`3f`) | **Legitimate slice-view intrinsic** (candidate for `Span<T>.fromRaw(ptr, count:)` sugar). |
| `argvAt` | `50` (`10f`) | `5` (`2f`) | **Candidate to collapse via `ArgCursor`** (`std/cli/args.al`) in `compiler/driver/al_pure_cli*.al`. |
| `call0..call7` | `109` (`8f`) | `0` (`0f`) | **Legitimate dynamic `dlsym` FFI trampoline** inside `compiler/driver/al_pure_llvm*.al` & `al_pure_capi_rt*.al`. |
| `loadSIMD16` / `trap` / `tlsGet` / `tlsSet` | `3` (`1f`) | `33` (`10f`) | **Legitimate hardware/runtime intrinsics** (`tlsGet/tlsSet` replaceable by `@threadLocal` once compiler driver uses it). |

---

## 2. API Consistency Scorecard (`std/` All 26 Domains + `compiler/`)

`Lbl` = multi-parameter `pub` function label style: **Sw** (`_ first, lbl: rest`, Swift canonical) / **Al** (all labeled) / **Un** (all unlabeled `_ a, _ b`) / **Mx** (mixed with unlabeled non-first parameter).

| Domain | Files | `proven` | Doctests | `linear` | `init` | `throws(E)` | `Lbl (Sw/Al/Un/Mx)` | Primary Lifecycle |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `std/bench` | 16 | 16 | 15/15 | 0 | 1 | 0 | 17 / 16 / 3 / 17 | — |
| `std/cli` | 3 | 3 | 2/2 | 0 | 1 | 0 | 2 / 2 / 0 / 0 | — |
| `std/collections` | 13 | 12 | 12/12 | 10 | 16 | 0 | 7 / 4 / 1 / 4 | `release` (10) |
| `std/compiler` | 15 | 15 | 14/14 | 0 | 1 | 1 | 25 / 48 / 4 / 6 | — |
| `std/concurrency` | 12 | 11 | 11/11 | 4 | 13 | 0 | 20 / 12 / 1 / 0 | `release` |
| `std/core` | 24 | 24 | 23/23 | 1 | 18 | 13 | 31 / 16 / 6 / 21 | `release` (1), `free` (1) |
| `std/crypto` | 20 | 19 | 19/19 | 1 | 1 | 2 | 34 / 6 / 11 / 34 | `release` (1) |
| `std/diagnostics` | 6 | 6 | 5/5 | 0 | 0 | 0 | 4 / 0 / 0 / 9 | — |
| `std/encoding` | 42 | 42 | 38/38 | 1 | 1 | 6 | 71 / 7 / 1 / 52 | `release` (1) |
| `std/formal` | 47 | 47 | 46/46 | 2 | 0 | 0 | 74 / 92 / 19 / 92 | — |
| `std/graphics` | 43 | 43 | 43/43 | 9 | 5 | 8 | 44 / 39 / 29 / 47 | `release` (9), `clear` (2) |
| `std/http` | 39 | 39 | 38/38 | 0 | 8 | 8 | 55 / 37 / 1 / 21 | — |
| `std/intrinsics` | 3 | 1 | **2/3** | 0 | 0 | 0 | 0 / 0 / 1 / 0 | — |
| `std/io` | 7 | 6 | 6/6 | 3 | 2 | 12 | 14 / 9 / 1 / 10 | `release` (1) |
| `std/math` | 5 | 5 | 5/5 | 0 | 6 | 2 | 11 / 4 / 18 / 2 | — |
| `std/meta` | 3 | 3 | 2/2 | 0 | 0 | 0 | 1 / 1 / 0 / 2 | — |
| `std/ml` | 33 | 30 | 32/32 | 0 | 0 | 2 | 37 / 34 / 3 / 66 | — |
| `std/net` | 16 | 16 | 15/15 | 6 | 4 | 23 | 31 / 30 / 2 / 18 | `release` (4) |
| `std/observation` | 4 | 4 | 3/3 | 1 | 1 | 1 | 3 / 4 / 2 / 4 | `release` (1) |
| `std/platform` | 5 | 5 | 5/5 | 5 | 1 | 10 | 12 / 6 / 21 / 4 | `release` (5) |
| `std/process` | 5 | 5 | 4/4 | 2 | 0 | 4 | 9 / 5 / 0 / 0 | `release` (2) |
| `std/testing` | 10 | 10 | 9/9 | 1 | 10 | 0 | 28 / 9 / 5 / 2 | — |
| `std/text` | 27 | 27 | 26/26 | 5 | 8 | 36 | 34 / 20 / 18 / 28 | `release` (5), `clear` (1) |
| `std/time` | 4 | 4 | 3/3 | 0 | 3 | 7 | 3 / 0 / 1 / 0 | — |
| `std/tools` | 14 | 14 | 13/13 | 0 | 0 | 0 | 9 / 4 / 2 / 18 | — |
| `std/ui` | 47 | 47 | 47/47 | 13 | 19 | 0 | 68 / 91 / 16 / 43 | `release` (10), `close` (3) |
| **`std/` Total** | **463** | **454** | **438/439** | **64** | **119** | **135** | **644 / 496 / 166 / 500** | `release` (50) |
| **`compiler/` (prod)** | **220** | **181** | **1/220** | **2** | **3** | **0** | **384 / 194 / 210 / 883** | — |

### 2.1 Axis-by-Axis Findings

1. **Constructors (`init` vs `create` / `make` / `fresh` / `defaults` / `zero` / `empty`):**
   - `std/` uses `pub init(...)` (`119` sites) alongside `from*` (`18`), `create` (`15`), `zero` (`10`), `open` (`6`), `empty` (`5`), `standard` (`4`), `invalid` (`4`), `identity` (`3`), `make` (`3`), `fresh` (`1`), `defaults` (`1`).
   - **Actionable duplicates:** `73c42d0a` added canonical `create(...)` aliases, leaving transitional duplicate pairs that should deprecate/remove the non-canonical alias once callers migrate:
     - `create` + `make` in `std/formal/contracts.al` (`NonZeroU64`), `std/formal/euf.al` (`Rational`), `std/ui/core/virtual_window.al` (`VisibleRange`).
     - `create` + `fresh` in `std/concurrency/raft.al` (`RaftReplica`).
     - `defaults()` in `std/process/types.al` (`ProcessLimits`) vs `standard()` in `std/bench/{runner,cmd_runner}.al` — converge on `standard()` (or `default` static property).
2. **Lifecycle (`release` vs `close` vs `free`):**
   - **`release()`** is the clear canonical RAII/linear teardown verb (**`50`** structs across `collections`, `graphics`, `net`, `platform`, `process`, `text`, `ui`, `io`, `observation`, `core`).
   - Only **4** exceptions exist in all of `std/`:
     - `std/core/raw_address.al`: `RawAddress.free()` (low-level raw pointer wrapper — keep or alias `release()`).
     - `std/ui/window/{window,cpu_window,render_backend}.al`: `consuming fun close()` (window teardown semantics; intentionally distinct from memory release, though conforming to `Releasable` via `release()` or documenting `close()` for OS handles makes the rule explicit).
3. **Sizing (`count` vs `length` vs `len` vs `size` vs `byteCount` vs `byteLength`):**
   - **Inconsistency #1 (property vs method):** Collections (`Array`, `Deque`, `Dictionary`, `Set`, `BTreeMap`, `Heap`, `Ring`, `BitSet256`, `ObjectPool`, `String`) expose `pub fun count()` (`18` methods), whereas `Span<T>`, `Substring`, and several parsers expose `pub let count` / `pub let length` properties (`16` properties).
   - **Inconsistency #2 (naming drift):**
     - `std/ui/controls/text_field.al` (`TextBuffer`) exposes **both** `pub fun length()` and `pub fun count()`.
     - Byte-length fields split across `byteCount()` (`std/io/mmap.al`, `std/text/markup/escape.al`), `byteLength` (`std/crypto/obfuscation.al`, `std/text/utf8_decoder.al`), `length` (`10` structs across `encoding`, `text`, `io/path`, `graphics/font`, `http/h2`), and `len` (`std/text/markup/lexer.al`).
     - `std/math/geometry.al` uses `pub var size: Size` (legitimate geometric `Size`, not element count).
4. **Error Enums & `throws(E)`:**
   - Strong typed-throws adoption in `std/text` (`36`), `std/net` (`23`), `std/core` (`13`), `std/io` (`12`), `std/platform` (`10`), `std/graphics` (`8`), `std/http` (`8`), `std/time` (`7`), `std/encoding` (`6`), `std/process` (`4`).
   - **`compiler/` production has `0` `throws(E)` functions** — every pass returns `bool` or sentinel `u32`, forcing manual error-flag plumbing through `inout Span<u32>` state bags.
   - `std/encoding` (`42` files, only `6` `throws(E)`) and `std/tools` (`14` files, `0` `throws(E)`) heavily use `WireStatus` / `LispStatus` / `.valid: bool` result structs instead of typed `throws(E)`.
5. **Parameter Label Symmetry (`_ first, label: rest`):**
   - In `std/`, **`644` (`35.7%`)** multi-arg functions follow Swift's `_ first, labeled: rest` convention and **`496` (`27.5%`)** label all parameters (`63.2%` clean).
   - However, **`500` (`27.7%`)** `std/` functions and **`883` (`52.8%`)** `compiler/` functions have **unlabeled non-first parameters** (mostly `inout Span<T>` output buffers like `(_ a: Span<u8>, _ b: Span<u8>, &out)` in `std/formal/` (`92`), `std/ml/` (`66`), `std/encoding/` (`52`), `std/graphics/` (`47`), `std/ui/` (`43`), `std/crypto/` (`34`)). Establishing an explicit rule (`_ first` unlabeled, all subsequent params labeled EXCEPT trailing `out: inout Span<T>` or math binary ops `(_ a, _ b)`) in `STYLE_GUIDE.md` + `al lint` will eliminate future drift.

---

## 3. Prioritized Phase 35 Dogfooding Backlog (Top 10 Refactors)

| Priority | Refactor | Exact Target Files & Size | Feature Exercised | Impact |
| :---: | :--- | :--- | :--- | :--- |
| **P0-1** | **Promote `std/` plain-`mod` stragglers + finish `100%` `std/` doctests** | `std/intrinsics/{memory.al (117L), runtime.al (141L)}`, `std/io/mmap.al (213L)`, `std/ml/{c_api.al (154L), gguf_loader.al (352L), hf_loader.al (224L)}`, plus `proven mod` headers on `std/{collections,crypto,concurrency/async}/mod.al` | `proven mod`, `/// ```al` doctests | Brings `std/` to **`100%` `proven mod`** (`463/463`) and **`100%` doctests** (`439/439`). |
| **P0-2** | **Lock wire & ABI layouts with `#assert(reflect.layout(...))`** | `std/http/h2/h2.al (143L)`, `std/net/quic/quic_packet.al (373L)`, `std/net/tls/tls13_record.al (330L)`, `std/encoding/protobuf/wire.al (444L)`, `std/core/{box.al (91L), object_pool.al (193L)}`, `std/compiler/proof_abi.al (211L)` | `#assert(reflect.layout(...))`, `#assert(reflect.effects(...))` | First real `std/` dogfooding of comptime reflection; prevents silent ABI drift. |
| **P0-3** | **Enforce `@budget(maxTraps: 0, maxHeapAllocs: 0)` on zero-alloc kernels** | `std/crypto/{sha256.al (460L), chacha20.al (420L), aes_gcm.al (495L), ml_kem_ntt16.al (285L)}`, `std/http/h1/parser.al (361L)`, `std/http/h2/h2_frames.al (232L)`, `std/ml/dequant.al (359L)`, `compiler/verify/{post_ra_ct_insn.al (298L), rup_checker.al (346L)}` | `@budget(maxTraps: 0, maxHeapAllocs: 0)` | Machine-verifies zero-trap & zero-alloc guarantees on critical crypto, parser, ML, and verifier kernels. |
| **P1-4** | **Annotate `effects io.*` on all `std/` OS boundary modules** | `std/io/{file.al, atomic_file.al, mmap.al, stdio.al}`, `std/net/{posix.al, reactor.al, tcp.al, udp.al}`, `std/process/{posix.al, process.al, pipeline.al}`, `std/time/clock.al`, `std/crypto/csprng.al` | `effects io.{fs,net,process,clock,stdio}` | Turns `al audit --boundaries` into a complete transitive capability map across the whole stdlib. |
| **P1-5** | **Convert top bitflag & tag structs to `enum` + `@derive(OptionSet, CaseIterable, Equatable, Hashable)`** | `std/compiler/proof_opt.al (382L)` (`PcoEffectAttrs`, `PcoArithFlags`), `std/http/h2/h2_frames.al (232L)` (`HTTP2Flags`, `HTTP2ErrorCode`, `HTTP2StreamState`), `std/encoding/json/schema.al (254L)` (`SchemaTypeMask`), `std/ui/core/input.al (156L)` (`KeyCode`), `std/core/units.al` (`5` manual `hash` fns) | `@derive(OptionSet)`, `@derive(CaseIterable)`, `@derive(Equatable, Hashable)` | Eliminates ~300 lines of hand-written bitflag/tag/hash boilerplate and dogfoods all 4 value derives in `std/`. |
| **P1-6** | **Eliminate remaining legacy `UnsafeRawBuffer.{load,store,u64ToPointer,stringByte,atomic_*}`** | `std/collections/{array.al, deque.al, dictionary.al, set.al}` (`37` `load/store`), `std/concurrency/worksteal.al` (`7` `atomic_*`), `compiler/emit/tls_synth.al` (`7` incl. last `u64ToPointer`), `std/text/substring.al` (`2` `stringByte`) | Typed `*T` pointers, `AtomicU64` | Cuts `UnsafeRawBuffer` to pure allocator/FFI/SIMD intrinsics (`0` legacy `load/store/u64ToPointer/snake_case`). |
| **P1-7** | **Promote 18 zero-native `compiler/driver/` modules to `proven mod`** | `compiler/driver/al_pure_{analyze,cert,cli,cli_aux,derive,dev_tools,inspect,lint_dir,lsp_ext,lsp_util,ml_cli,tools}.al` + `al_pure_capi_{decl,fnmap,names,ops,rt_bench,rt_interp,simd,simd2}.al` | `proven mod` | Lifts `compiler/` production `proven mod` coverage from **`82.3%` -> `90.5%`** with zero FFI risk. |
| **P2-8** | **Dogfood `ObjectPool<T>` / `Box<T>` in `std/ui` & `std/http/server`** | `std/http/server/conn_slab.al`, `std/ui/core/concentric.al (321L)`, `std/ui/core/arena.al (446L)` | `ObjectPool<T>`, `Box<T>`, `ObjectHandle` | Proves `std/core/{box,object_pool}.al` ergonomics on real generational-handle workloads. |
| **P2-9** | **Dogfood `@propertyWrapper` on clamped/validated config structs** | `std/process/types.al (232L)` (`ProcessLimits`), `std/graphics/render/glass_style.al (145L)`, `std/bench/runner.al (334L)` (`BenchConfig`) | `@propertyWrapper` (`@Clamped`) | Exercises `@propertyWrapper` in `std/` and replaces ad-hoc clamping constructors. |
| **P2-10** | **Unify sizing (`byteCount`/`count`) & remove transitional constructor duplicates** | `std/ui/controls/text_field.al` (`length()` vs `count()`), `std/text/markup/lexer.al` (`len` -> `length`), `std/crypto/obfuscation.al` & `std/text/utf8_decoder.al` (`byteLength` -> `byteCount`), `std/process/types.al` (`defaults` -> `standard`), deprecate `make`/`fresh` duplicates in `std/formal/{contracts,euf}.al`, `std/concurrency/raft.al`, `std/ui/core/virtual_window.al` | API consistency (`STYLE_GUIDE.md`) | Establishes one canonical verb per concept (`create`/`init`, `release`, `count`/`byteCount`) across all 26 `std/` domains. |

---

## Verification & Maintenance

Every metric in this audit is mechanically reproducible from repository root:
- `al doc --verify std/` (macOS ARM64) / `bash scripts/verify_docs_std.sh` (Linux x86-64) — tracks `std/` executable doctest coverage.
- `al lint compiler/ std/` — enforces formatting and static lint cleanliness (`0` violations).
- `al audit --boundaries --binary <bin> --json` — validates transitive `effects io.*` capability boundaries as P1-4 rolls out.
