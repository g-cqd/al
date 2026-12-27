# Beyond-SOTA Study #35 (`BSOTA-35`): Zero-Retrocompat Purge Plan — Deleting ALL Pre-1.0 Legacy Shims Repo-Wide

> **Task:** `t854` (Wave 53 Pre-1.0 Cleanup Study — 4-Pass Beyond-SOTA Audit)
> **Mandate:** Direct user directive: *"something about al, we don't care about legacy and retro-compatibility, have a thread going bsota on getting rid of that"*
> **Baseline:** Self-hosted `al 0.52.0` at commit `4345beae` (`1,385` `.al` files, `40` `scripts/*.sh` totaling `10,700` LOC).
> **Headline Finding:** Pre-1.0 retro-compatibility shims currently account for **57 distinct legacy paths across 5 subsystems** (`~1,220` LOC of dead/dual compiler & stdlib code + `~1,700` LOC of AST-interpreter playground fallback + `~3,000+` LOC of pre-`al pipeline` shell wrapper sprawl). Deleting them cleanly **before 1.0** shrinks the TCB, cuts parser/sema/CLI branching in half, and eliminates every dual-spelling trap for humans and AI agents.

---

## Pass 1 — External Literature: How Best-in-Class Languages Purge Pre-1.0 Debt

We fetched primary release notes and stabilization postmortems from the three canonical systems-language pre-1.0 purges:

| Language & Era | Primary Source (Fetched) | What Was Ruthlessly Deleted Pre-1.0 | Core Engineering Lesson for `al` |
|---|---|---|---|
| **Zig 0.14 → 0.15.1** (2025) | [Zig 0.15.1 Release Notes](https://ziglang.org/download/0.15.1/release-notes.html) | Deleted `usingnamespace`, `async`/`await` keywords, `std.BoundedArray`, `std.fifo.LinearFifo`, `std.RingBuffer`, `CountingWriter`, `BufferedWriter`, `SeekableStream`, `BitReader`/`BitWriter`, `GenericReader`/`AnyReader`, and deprecated `root_source_file` in one coordinated cycle ("Writergate"). | **Never preserve two ways to do I/O, buffers, or namespaces pre-1.0.** As Andrew Kelley noted on `BoundedArray` & `RingBuffer`: *"having an extra field/implementation is more complicated than not having it — the simplicity of only having one implementation is quite valuable."* |
| **Go pre-1.0 → Go 1** (2011–2012) | [Go 1 Compatibility Promise](https://go.dev/doc/go1compat), [Introducing Gofix](https://go.dev/blog/introducing-gofix) (Russ Cox, 2011) | Broke `http.Handler`, `net.Dial`, `os.Open`, and `reflect` cleanly pre-1.0, pairing every breaking deletion with a mechanical AST codemod (`gofix`) — and explicitly **excluded tools & pre-release code** from compatibility promises until 1.0 froze. | **Pair ruthless deletion with a 1-command mechanical codemod (`al fix`)**, not permanent dual-mode parser/CLI branches! Once 1.0 ships, every retained alias becomes permanent maintenance tax. |
| **Rust pre-1.0** (2014–2015) | [Stability as a Deliverable](https://blog.rust-lang.org/2014/10/30/Stability/) (Aaron Turon & Niko Matsakis, 2014) | Removed `~T`, `@T`, `do`, old closure/box syntax, and unstabilized syntax extensions before 1.0, rejecting opt-in legacy flags on stable: *"merely advertising instability doesn't work — once features are available at all, it is very hard to prevent them from being used."* | **Hard-delete deprecated syntax instead of merely warning or documenting it away.** Keeping `native fun`, bare `target(...)`, or flat `emit-llvm` "for compatibility" guarantees LLMs and new code keep generating the old spelling! |

---

## Pass 2 — Exhaustive Forensic Inventory at `4345beae`

Every entry below was measured directly across `compiler/`, `std/`, `scripts/`, `seed/`, `.github/`, `docs-site/`, and `examples/`.

### 2.1 Retired / Duplicate Grammar & Syntax Still Accepted by `compiler/`

| # | Legacy Syntax | Canonical Replacement | Real Callers Remaining | Exact Compiler Locations (`4345beae`) | Est. LOC Deleted |
|---|---|---|---:|---|---:|
| **G1** | `native fun ...` | `extern "C" { ... }` / `extern "C" fun` | **`0`** across `compiler/`, `std/`, `examples/`, `al_tests/` (only 2 legacy tests `t_target_attr_syntax.al:29`, `t_at_target_packed_attr.al:32`) | `compiler/ast/parse_ext.al:160` (`0x65766974616E`), `compiler/lint/lint_checks.al:94`, `compiler/lint/diag_codes.al:266`, `compiler/semir/pipeline.al:211`, `compiler/verify/boundary_audit.al:128-129`, `compiler/sema/symbols_target.al:96` | **~75** |
| **G2** | Bare `target(...)` | `@target(...)` | **`0`** across `std/`, `examples/`, `al_tests/`, `compiler/` (only `t_target_attr_syntax.al` 14 lines + string probes) | `compiler/ast/parse_mod_members.al:267`, `compiler/checker/target_prop.al:331`, `compiler/emit/llvm_bin_pack.al:217`, `compiler/sema/symbols_overload.al:92`, `compiler/sema/symbols_target.al:53`, `compiler/driver/al_affected.al:36-51`, `compiler/lint/format_helpers_emit.al:252` | **~95** (+ `135`L deleting/merging `t_target_attr_syntax.al` into `t_at_target_packed_attr.al`) |
| **G3** | Bare `packed struct` | `@packed(be\|le)` + `@bits(N)` | **`0`** in `std/` | `compiler/ast/parse_ext.al:172` (`0x64656B636170`) | **~15** |
| **G4** | Conditional `for <cond> [limit N]` | `while <cond> [limit N]` | **`0`** in `std/`; **`33`** remaining lines in `compiler/` (`target_prop.al`, `sha256.al`, `al_build_ext.al`, `wit_component.al`, etc.) | `compiler/ast/parse_stmt.al` (dual `for-in` vs `for-cond` branch) | **~45** (plus cleanest single-meaning `for` = iteration, `while` = condition!) |
| **G5** | Legacy 3-param `subscript_set` (`0xFFFF_FF9D`) & explicit `subscript(self, ...)` | Implicit-`self` `subscript(_ i)` + addressor `yield &` (`BSOTA-30`) | `16` `subscript(self, ...)` (`8` `compiler/` + `8` `std/`) + `9` 3-param `mutating subscript(_ i, _ v)` | `compiler/emit/llvm_bin_pack.al:135`, `compiler/emit/llvm_collections.al:17,204`, `compiler/sema/symbols_defaults.al:410`, `compiler/sema/symbols_overload.al:113`, `compiler/emit/attr_synth.al:244` | **~90** |
| **G6** | `@derive(Codable)` | Swift-style `: Codable` / `: Encodable` / `: Decodable` | **`0`** real `std/` uses (only comments + tests) | `compiler/ast/parse_ext.al:386`, `compiler/emit/codable_synth.al:413`, `compiler/emit/synth_core.al:237` (leaving ONLY `@derive(Observable)` — or retiring `@derive` altogether!) | **~55** |
| **G7** | Custom legacy `: mut T` / `: move T` parser-rejection scanners | Standard unexpected-token parse error | `0` real uses | `compiler/ast/parse_family1.al:62-93`, `compiler/ast/parse_protocol.al:117`, `compiler/ast/parse_type.al:306` | **~60** |
| **G8** | Mutation-surface outliers (`BSOTA-30`): `yield mut`, `&any P`, `: borrowing T`, `mutating` (if Option M2 chosen) | `yield &`, `any P` / `inout any P`, `inout fun` / `inout subscript` | `yield mut` (`6`), `&any P` (`9`), `: borrowing` (`1`), `mutating` (`397`) | `compiler/ast/parse_stmt.al`, `compiler/verify/ownership_stmts.al`, `compiler/emit/existential_synth.al:408`, `compiler/ast/parse_mod_fn.al` | **~110** |

### 2.2 Redundant Flat CLI Verbs & Duplicate `--target` Aliases

| # | Legacy CLI Surface | Canonical Replacement (Shipped in Waves 42–52!) | Repo Caller Count (`scripts/` + `seed/` + `.github/`) | Exact Driver Locations | Est. LOC Deleted |
|---|---|---|---:|---|---:|
| **C1** | Flat `al emit-llvm`, `al emit-c`, `al build-obj` | `al build --emit=llvm\|c\|obj\|bc` | `25` (`scripts/`: 20 `build-obj`, 3 `emit-c`; `seed/`: 1 `emit-c`, 1 `build-obj`) | `compiler/driver/al_cli_aux.al:136,151,152` | **~45** |
| **C2** | Flat `al cert-ct`, `al cert-llvm`, `al cert-asm` | `al verify --cert=ct\|llvm\|asm` | `18` (`scripts/`: 8 `cert-ct`, 5 `cert-asm`, 4 `cert-llvm`; `.github/`: 1 `cert-ct`) | `compiler/driver/al_tools.al:435`, `compiler/driver/al_cert.al:114-117`, `compiler/driver/al_cli_aux.al` (inline direct dispatch instead of spawning `cert-*`!) | **~65** |
| **C3** | Flat `al map`, `show`, `context`, `search`, `expand`, `deadcode`, `clones`, `leaks` | `al inspect <subcmd>` | `13` (`scripts/`: 4 `map`, 4 `context`, 2 `show`, 1 each `deadcode`/`clones`/`leaks`) | `compiler/driver/al_introspect.al`, `compiler/driver/al_tools.al`, `compiler/driver/al_cli_aux.al:340-342` (dispatch directly instead of spawning flat verb!) | **~85** |
| **C4** | Flat `al bindgen`, `al import-c` | `al ffi bindgen`, `al ffi import-c` | `1` (`scripts/`: 1 `bindgen`) | `compiler/driver/al_tools.al:431`, `compiler/driver/al_cli_aux.al:389` | **~30** |
| **C5** | Legacy synonyms: `al jit` (`= test`), `al style` (`= format`), `al sarif` (`= check --message-format=sarif`), `al bench-suite` (`= bench`) | `al test`, `al format`, `--message-format=sarif`, `al bench` | `0` in `scripts/` / `.github/` | `compiler/driver/al_cli_aux.al:138`, `compiler/driver/al_cli.al:404`, `compiler/driver/al_tools.al` | **~75** |
| **C6** | Duplicate `--target` aliases (`x64`, `wasm`, `wasm-component`, `air64`, `aarch64`, `i686`, `arm64-linux`) | Canonical `x86_64`, `wasm32`, `wasm32-component`, `metal-air`, `arm64`, `x86` | `32` internal alias branches | `compiler/checker/target_prop.al:103,266,273,360-368`, `compiler/driver/al_cli_aux.al:177,187`, `compiler/driver/al_llvm_link.al:380,384`, `compiler/driver/al_build_ext.al:99`, `compiler/driver/al_asm_targets.al:64` | **~50** |

### 2.3 Internal Compiler Dual-Mode & Dead Retrocompat Shims

| # | Internal Shim | Evidence & Exact Locations | Est. LOC Deleted |
|---|---|---|---:|
| **I1** | **`rep[10]` dual legacy `0x1000 \| feat` vs lifted `TargetProp.maskFlag` (`0x1_0000`)** | `compiler/checker/target_prop.al:37,81-85,410,488`, `compiler/sema/symbols_target.al:202`, `compiler/driver/al_cli_aux.al:191`. Every caller already passes `TargetMask`; carrying both encodings doubles branching in `checkIntrinsic` & `narrowRep10`! | **~120** |
| **I2** | **Dead `UnsafeRawBuffer.u64ToPointer` runtime & intrinsic** | **`0` callers** across all `1,385` `.al` files! Still wired in `compiler/driver/al_capi_rt_buf.al:106`, `compiler/driver/al_capi_synth.al:266`, `compiler/emit/c11_rt.al:73`, `compiler/sema/intrinsic_registry.al:190`, `std/intrinsics/memory.al:84`. | **~25** |
| **I3** | **`llvm_bin_pack.al` legacy target codes (`1..6`) alongside composable `TargetMask`** | `compiler/emit/llvm_bin_pack.al:392-406` maintains two separate dispatch evaluators (`tCode <= 6` legacy multi-version vs `tCode >= 8` predicate list). Unify onto `TargetMask`! | **~85** |
| **I4** | **`tpde/wasm32.al:301` legacy stride-6 `fnMeta` entry point** | `compiler/tpde/wasm32.al:301` keeps an older stride-6 `fnMeta` layout alongside the current header format. | **~40** |
| **I5** | **Misc internal legacy branches** | `compiler/semir/check_effects.al:25` (legacy non-CT code `5`), `compiler/semir/check_ifc.al:281` (legacy single-pass test), `compiler/verify/manifest_caps.al:171` (unrestricted legacy mode when `[capabilities]` absent — should default-deny or be explicit!), `compiler/emit/llvm_obj_render.al` (`152L`) & `llvm_rt_hdr.al` (`314L`) post-Wave-44 leftover audit. | **~110** |
| **I6** | **`docs-site/playground/al_playground_eval*.al` (4 AST-interpreter files!)** | `al_playground_eval.al` (`488L`) + `_cls.al` (`310L`) + `_fp.al` (`407L`) + `_ops.al` (`494L`) = **`1,699` LOC** living alongside real WASM-compiles-WASM `al_playground_wasm.al` (`244L`)! *(See Pass 3 red-team caution below!)* | **up to `1,699`** *(gated on TPDE coverage)* |

### 2.4 Standard Library Forwarding & Alias Shims (`std/`)

| # | Legacy Shim in `std/` | Canonical Replacement | Callers in `std/` | Exact Location | Est. LOC Deleted |
|---|---|---|---:|---|---:|
| **S1** | `Substring.fromSpan(_ bytes: Span<u8>)` (`{ Substring(bytes) }`) | `Substring(bytes)` | `20` (`std/bench/`, `std/cli/`, etc.) | `std/text/substring.al:53` | **~10** |
| **S2** | `String.pushByte` / `pushString` / `pushU64` | `append` / `appendBytes` / `appendU64` (matching `StringBuilder`) | `3` decls (`std/text/string.al:351-370`) | `std/text/string.al:351-370` | **~25** |
| **S3** | `ByteRing.reset()` (`{ self.clear() }`), duplicate `usedBytes`/`count` & `freeBytes`/`available` | `clear()`, `count`, `available` | `std/collections/ring.al:94-121` | `std/collections/ring.al:94-121` | **~25** |
| **S4** | `ObjCObject.fromRaw` / `ObjCClass.fromRaw` factory methods | `init(raw:)` | `std/platform/objc/objc_object.al:77,330` | `std/platform/objc/objc_object.al:77,330` | **~10** |
| **S5** | `std/intrinsics/memory.al:84` `u64ToPointer` | Typed `*T` (`addr as *u8`) | **`0`** | `std/intrinsics/memory.al:84` | **~5** |

### 2.5 Legacy Bash Script Sprawl (`scripts/*.sh` = `40` Files, `10,700` LOC!)

- `scripts/test_devtools_e2e.sh` alone is **`1,951` LOC** (larger than 4 compiler modules!), duplicating CLI invocations now testable directly in `compiler/tests/` + `al.toml` `[pipeline.*]`.
- `scripts/harness.sh` (`124L`), `scripts/linux.sh` (`46L`), `scripts/test_waves_e2e.sh` (`231L`), `scripts/test_diffgraph_cli.sh` (`352L`), `scripts/test_octagon_simd_tools.sh` (`325L`) predate `al test -j 4`, `al test --list --classify`, and `al pipeline`.
- Collapsing redundant shell wrappers into `al.toml` declarative pipelines + native `compiler/tests/` suites eliminates **`~2,500–3,500` LOC** of brittle bash while making `ci-plan/v1` the single source of truth!

---

## Pass 3 — Adversarial Red-Team Challenge & Readability/Legibility Survival Rubric

### 3.1 Readability & Legibility First: Which Canonical Form Survives?

Per the user's explicit design principle — **"readability and legibility of the APIs, concepts, and important matters is especially important"** — every deletion in this study follows a strict **Legibility Survival Rule**: when two forms exist, we keep the **clearest, most self-documenting, least cryptic** spelling (never optimizing for fewest keystrokes at the cost of clarity!):

| Purged Legacy Form | Surviving Canonical Form | Why the Survivor Wins on Readability & Legibility |
|---|---|---|
| `native fun foo(...)` | `extern "C" { fun foo(...) }` | Explicitly names the ABI (`"C"`), visually separates foreign imports from `al` code, immediately legible to any systems engineer or AI agent. |
| Bare `target(...)`, `packed struct` | `@target(...)`, `@packed(be\|le)` + `@bits(N)` | Uniform `@attribute` visual cue separates metadata from declarations at a glance; `@packed(be\|le)` makes wire endianness explicit instead of implicit. |
| Conditional `for cond limit N` | `while cond limit N` | Clean conceptual separation: `for x in range` = bounded iteration; `while cond` = condition loop. Zero dual-purpose `for` ambiguity. |
| `&any P` / `yield mut` / `: borrowing` | `any P` vs `inout any P`, `yield &x`, implicit read-only default (`BSOTA-30`) | Eliminates `&` meaning "immutable" on types vs "mutable" at calls; kills the resurrected `mut` word; keeps explicit call-site `&x` so side effects are always visible when reading a call! |
| `@derive(Codable)` | `struct T: Codable` | Reads directly in the conformance clause alongside `: Equatable`, `: Hashable`, `: Sendable` — one uniform conformance concept instead of split macro vs protocol syntax. |
| `al build-obj`, `al emit-c`, `al cert-ct`, `al jit`, `al style`, `al sarif` | `al build --emit=llvm\|c\|obj\|bc`, `al verify --cert=ct\|llvm\|asm`, `al inspect <cmd>`, `al ffi <cmd>`, `al test`, `al format` | Grouped by user intent (4 clear top-level workflows instead of 28 flat verbs); flags read like English (`al build --emit=bc`, `al verify --cert=ct`). |
| Short target aliases (`x64`, `wasm`, `air64`, `i686`) | Full canonical targets (`x86_64`, `wasm32`, `metal-air`, `x86`, `arm64`, `riscv64`) | Explicit architecture & bit-width in CLI invocations, CI matrices, and diagnostics — zero cryptic shorthand. |
| `Substring.fromSpan(s)`, `String.pushByte`, `ByteRing.reset`/`usedBytes`/`freeBytes`, `ObjCObject.fromRaw` | `Substring(s)`, `String.append*`, `ByteRing.clear()`/`count`/`available`, `ObjCObject(raw:)` | One consistent, self-documenting stdlib vocabulary across `Array`, `String`, `StringBuilder`, `Substring`, and `ByteRing` (zero duplicate synonyms to memorize). |

### 3.2 Red-Team Guardrails: Safe-Now Deletions vs Live Callers

Before deleting blindly, we red-team every category against **four real failure modes**:

### 1. Live External & CI Callers of Flat CLI Verbs (`GeneralsX`, `scripts/`, `seed/`, `.github/`)
- **Risk:** Deleting `al build-obj`, `al emit-c`, `al emit-llvm`, `al cert-ct`, `al bindgen` in one shot breaks **`57` lines** inside `scripts/` (54), `seed/` (2), `.github/` (1) — **plus external `GeneralsX` CMake files** calling `al build-obj --emit-bc` / `al bindgen`!
- **Clean 1-Command Migration (Zero Dual-Mode Permanence!):**
  - Inside `al` repo (`scripts/`, `seed/`, `.github/`): update all **`57` lines** in the **same wave** (`build-obj` -> `build --emit=obj`, `build-obj --emit-bc` -> `build --emit=bc`, `emit-c` -> `build --emit=c`, `emit-llvm` -> `build --emit=llvm`, `cert-ct|llvm|asm` -> `verify --cert=ct|llvm|asm`, `map|show|context|deadcode|clones|leaks` -> `inspect <subcmd>`, `bindgen|import-c` -> `ffi <subcmd>`), then **delete all flat verbs from `compiler/driver/`**!
  - Inside `GeneralsX`: 1-line `sed` (or regenerate CMake via `al ffi bindgen --cmake=thinlto`, which itself switches to `al build --emit=bc`!).

### 2. `docs-site/playground/al_playground_eval*.al` (`1,699` LOC) — DO NOT Blindly Delete Yet!
- **Red-Team Trap:** `al_playground_wasm.al` (`244L`) compiles pure integer/loop functions via `TpdeWasm32Enc` (`pg_compile_wasm`), which does **not** yet lower full `Str` interpolation, structs, `Span`, floats, or `IO.println` in the browser!
- **Verdict:** **DO NOT delete `al_playground_eval*.al` until TPDE WASM32 covers `Str` + structs + `expect()`** — otherwise half the Playground examples stop running! Keep it explicitly tracked as **Deferred Wave P5** once `TpdeWasm32Enc` reaches full example parity.

### 3. Protocol/Standard Wire Format "Legacy" (`std/http`, `std/net/tls`, `std/encoding/protobuf`, `std/graphics/font`)
- **Red-Team Trap:** Our `grep` flagged `9` hits of the word `"legacy"` in `std/` — ALL 9 are **external IETF/OpenType wire specs** (TLS 1.3 RFC 8446 `legacy_record_version = 0x0303`, OpenType `kern` format 0, Protobuf wire types `3`/`4`, HTTP/0.9 opt-in).
- **Verdict:** **DO NOT touch external protocol RFC fields!** They are wire-format compliance, not `al` language retro-compatibility.

### 4. Stage-0 C11 Seed (`seed/al_seed.c.gz`) Ordering Discipline
- **Red-Team Trap:** When deleting `native fun`, bare `target(...)`, or conditional `for <cond>` from the parser, remember that `seed/bootstrap.sh` compiles `compiler/` from `seed/al_seed.c.gz`!
- **Verdict:** Always migrate all remaining `compiler/` sources (e.g. the `33` conditional `for <cond>` loops in `compiler/`) **FIRST**, verify `0` remaining uses in `compiler/`, delete the legacy parser branch, and **regenerate `seed/al_seed.c.gz`** at the end of the purge wave so `seed/bootstrap.sh` and `seed/verify_ddc.sh` stay 100% green!

---

## Pass 4 — Concrete Zero-Retrocompat Deletion Plan (Wave-by-Wave)

| Wave | Scope | Exact Deletions | Files Touched | Projected LOC Deleted | External Impact |
|---|---|---|---:|---:|---|
| **P1 (Grammar Hard-Purge)** | Retire `native fun`, bare `target(...)`, bare `packed struct`, `: borrowing`, `yield mut`, `&any P`, `@derive(Codable)`, legacy `: mut`/`: move` scanners, and the `33` conditional `for <cond>` loops in `compiler/` | `G1`, `G2`, `G3`, `G4`, `G6`, `G7`, `G8` (pairs with `BSOTA-30` Option M1/M2!) | ~28 files | **~585 LOC** | `0` (all `std/` & `examples/` already migrated!) |
| **P2 (Internal Compiler & `std/` Shim Purge)** | Unify `rep[10]` onto `TargetMask` (delete `0x1000` legacy branch), delete dead `UnsafeRawBuffer.u64ToPointer` everywhere, unify `llvm_bin_pack` onto `TargetMask`, drop `tpde/wasm32` stride-6 compat, delete `Substring.fromSpan`, `String.push*`, `ByteRing.reset`/`usedBytes`/`freeBytes`, `ObjC*.fromRaw`, unify `subscript` implicit `self` + drop legacy 3-param `subscript_set` | `I1`, `I2`, `I3`, `I4`, `I5`, `G5`, `S1–S5` | ~35 files | **~525 LOC** | Mechanical `std/` call-site updates (`~25` lines) |
| **P3 (CLI Flat-Verb & Target-Alias Purge)** | Update the `57` call sites in `scripts/`, `seed/`, `.github/` to unified `al build --emit=*`, `al verify --cert=*`, `al inspect *`, `al ffi *`; then **delete all 17 flat legacy verbs** + `6` duplicate `--target` aliases (`x64`/`wasm`/`air64`/`aarch64`/`i686`/`wasm-component`) + direct-dispatch `inspect`/`ffi`/`verify --cert=` without child self-spawns! | `C1–C6` | ~22 files | **~350 LOC** (+ removes `17` redundant CLI verbs & eliminates self-spawn latency!) | 1-line `sed` on `GeneralsX` CMake |
| **P4 (Bash Wrapper Collapse)** | Migrate `scripts/test_waves_e2e.sh`, `test_diffgraph_cli.sh`, `test_octagon_simd_tools.sh`, `harness.sh`, `linux.sh`, and split/port `test_devtools_e2e.sh` (`1,951L`) into `al.toml` `[pipeline.*]` + native `compiler/tests/` | `scripts/*.sh` | ~12 files | **~2,500–3,500 LOC** | `0` (`scripts/gate.sh` invokes `al pipeline`) |
| **P5 (Deferred — Post-TPDE Parity)** | Retire `docs-site/playground/al_playground_eval*.al` (`1,699L`) once `TpdeWasm32Enc` runs full `Str`/struct/float Playground examples natively in WASM | `I6` | 5 files | **~1,699 LOC** | Zero browser regression |

### Total Projected Pre-1.0 Reduction
- **Immediate Waves P1–P3 (Compiler + CLI + `std/`):** **`~1,460` LOC deleted**, **`17` legacy CLI verbs deleted**, **`7` legacy grammar/syntax forms hard-deleted**, **`0` dual-encoding branches** in `TargetProp` / `LlvmBinPack`, **1 canonical spelling per concept** across the entire language!
- **Including Wave P4 (Bash Collapse) & P5 (Playground Eval):** **`~5,660–6,660` total LOC deleted** across the repository!

### Recommended Execution Order
Execute **P1 + `BSOTA-30` (Mutation Rationalization)** together in one clean grammar-lock wave, followed immediately by **P2 (Internal & `std/` Shim Purge)** and **P3 (CLI Flat-Verb Purge + `seed/al_seed.c.gz` refresh)** — locking a razor-clean, zero-retrocompat 1.0 specification before freezing compatibility!
