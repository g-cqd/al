# Adversarial Challenge Round 1: Critique of `bsota_compiler_safety_codegen.md`

**Challenger:** `thread-17` (Serialization, `Codable` Synthesis, Zero-Copy Parsing, Numeric Accuracy, Generics & RFC Conformance)  
**Target Document:** `/Users/gc/Developer/al/docs/research/bsota_compiler_safety_codegen.md` (`thread-13`)  
**Method:** Evidence-backed adversarial attack grounded in live Round-6 compiler/stdlib reproducers (`R6-CONF-P0-1..4`, `R6-CONF-P1-1..9`), actual `std/` zero-copy parser idioms (`json/query.al`, `tls13_record.al`, `json_simd.al`, `hpack_store.al`, `scalar_codec.al`), and hardware/ABI specifications (AAPCS64, System V AMD64, ISO C11 `-Wpedantic`, IEEE-754-2019).

---

## Executive Verdict

`thread-13`'s study accurately diagnoses the Round-6 ownership, `unsafe`-effect, `SwitchExhaust`, C11-RAII, and `cert-llvm` exploits and articulates a compelling high-level vision (`AL-MIR`, `Octagon × Place-Tree`, pure-`al` TPDE, per-module `ifaceHash`). **However, attacking the blueprint from the serialization, generic-container, numeric-codec, and zero-copy parser domains exposes 12 severe blind spots—including live soundness holes in `thread-13`'s own proposed `originMask`, `ifaceHash`, ABI, and Tier-2 `SwitchExhaust` designs.**

If built as currently specified in `bsota_compiler_safety_codegen.md`, `al` would:
1. Still crash `LLVMVerifyModule` on `Dictionary<StructKey, V>` / `Set<StructKey>` (`R6-CONF-P0-4`) and silently break AAPCS64 C/Swift FFI on `17..32 B` integer structs;
2. Fail to compile `al` itself or `std/` under pure-`al` TPDE (missing NEON `Simd16<u8>`, `PMULL`, atomics, and `u128`/`UMULH`) while introducing **3-way backend divergence** on IEEE-754 FP-to-int casts and `-Wpedantic` C11 `__int128`;
3. Contain a **4-line `LLVM noalias` UB exploit** in `originMask` via `Span`-returning helper functions, loop-carried aliasing, and bit-wrap (`i & 63`) collisions—while simultaneously **false-rejecting** real `std/` zero-copy parsers (`JSONQuery.pointer`, `TLS13RecordLayer`, `HPACKStore`);
4. **Silently poison incremental `.o` caches** on private struct-field edits, `@inline(always)`/generic body edits, and synthesized `Codable` CT-6 secret changes—and **falsely prove `NaN`-missing `f64` switch guards exhaustive**!

Below is the systematic 4-front critique with **exact closure criteria** for every blind spot.

---

## Front 1: Staged `%al_obj` Retirement & Unified `AL-MIR` vs. Generics, `CodableSynth`, Nested/Optional Structs, `Span<Struct>` & C/Swift ABI

### Blind Spot 1.1 — Total Blindness to Generic Monomorphization (`R6-CONF-P0-4`) & `UnsafeRawBuffer.stride<T>()`
- **What `thread-13` claims:** Retire 512 B `%al_obj` (`[64 x i64]`) on `≤ 32 B` structs first, then generalize via `sret`/`byval` (`§3.5`, `P1-2`).
- **Why this breaks:** In Round 6 (`R6-CONF-P0-4`), we live-reproduced that instantiating `Dictionary<MyKey, u64>` or `Set<MyKey>` with a 1-field `struct MyKey: Equatable, Hashable { let id: u64 }` **crashes `LLVMVerifyModule` (exit 21)** because the call site passes `[64 x i64]` (`%al_obj`) to an unmonomorphized `@Dictionary__set(ptr, i64, i64)` / `@Set__insert(ptr, i64)`.
  - Retiring `%al_obj` on `≤ 32 B` structs *without* first fixing full generic monomorphization in `AL-MIR` creates a **deceptive partial-fix hazard**: 1-word structs (`{ i64 }`) might accidentally match `i64` while 2-word structs (`{ i64, i64 }`), narrow structs (`{ u8, u8, u8, u8 }`), optionals (`T?`), and `Span<Struct>` still crash `LLVMVerifyModule` or silently corrupt memory!
  - Worse, `std/collections/{dictionary,set,array}.al` compute raw memory layouts via `UnsafeRawBuffer.stride<K>()`, `UnsafeRawBuffer.load<K>(ptr, at: slot)`, and `SwissLayout.align16(...)`. When `SemaLayout` shrinks a struct from `512 B` to exact size (e.g., `4 B` or `12 B` or `24 B`), **`Span<Struct>`, `Array<Struct>`, `Dictionary<K, V>`, `UnsafeRawBuffer.stride<T>()`, and `#assert(reflect.sizeOf(T))` MUST all query the single `SemaLayout` authority**, and `Dictionary.valuesOffset` / `keysOffset` must guarantee `alignOf(K)` and `alignOf(V)` alignment (not merely 16-byte block alignment when `stride<K>()` is odd/small!).
- **Closure Criterion:**
  1. `AL-MIR` performs complete type-specialized generic monomorphization (`Dictionary__set__MyKey__u64`) keyed on canonical `SemaLayout` IDs before any backend lowering.
  2. Single-source `SemaLayout` drives LLVM types, C11 `typedef struct`, TPDE offsets, `UnsafeRawBuffer.stride<T>()`, `Span<Struct>` indexing, and `reflect.sizeOf/alignOf`.
  3. CI generic matrix compiles and executes `Dictionary<K,V>`, `Set<T>`, `Array<T>`, `OrderedDictionary<K,V>`, and `Span<T>` across `{u8, u64, f64, EmptyStruct, Packed4B, Struct16B, Struct24B, Struct40B, NestedOptStruct, Str, Span<u8>}` with **0 `LLVMVerifyModule` errors** and **0 ASan/UBSan hits**.

### Blind Spot 1.2 — AAPCS64 & System V AMD64 C-ABI / Swift-FFI Violations in the `≤ 32 B` Cutoff
- **What `thread-13` claims:** Use `%al_obj1..4` (`≤ 32 B`) in registers and `byval`/`sret` for `> 32 B`, claiming this matches AAPCS64 and enables exact C-ABI structs (`§1.5`, `§2.1 Challenge 5`, `§3.5`).
- **Why this is WRONG under AAPCS64, System V AMD64, and ISO C11:**
  1. **AAPCS64 (Apple Silicon / ARM64) Rule §6.8.2:** A non-HFA composite type larger than **16 bytes** (NOT 32 bytes!) is passed **indirectly via pointer** and returned via **`x8` (`sret`)**! Passing a 24-byte or 32-byte integer struct (e.g., `struct FourU64 { a, b, c, d: u64 }`) in `x0–x3` works only for *internal* `al`-to-`al` calling convention—it **corrupts every `@export("C")` and Swift `@_cdecl` boundary**! Only **HFAs/HVAs** (homogeneous `f32`/`f64`/`Simd16` up to 4 elements: 16 B `f32×4`, 32 B `f64×4`, 64 B `Simd16×4`) pass in `v0–v3`!
  2. **System V AMD64 Rule §3.2.3:** Composite types `> 16 bytes` ALWAYS go to memory (`sret`/stack); `≤ 16 B` structs require per-eightbyte classification (`INTEGER` in `rax`/`rdx` vs `SSE` in `xmm0`/`xmm1`). Flattening `{ i32, f64 }` to `[2 x i64]` breaks x86-64 C/Swift FFI!
  3. **Strict ISO C11 `-Wpedantic` vs Empty Structs:** `struct Empty {}` is illegal in strict ISO C11 (`-Wpedantic -Werror` rejects empty struct definitions). `c11` lowering must emit `struct Empty { uint8_t _al_zst; };` and exclude ZST parameters from C ABI or document `@export("C")` forbids empty structs.
  4. **Padding Determinism & `Optional<Struct>` Boundary:** A `32 B` struct `S` wrapped as `S?` becomes `33..40 B`, crossing `thread-13`'s `32 B` staged boundary! Furthermore, struct padding bytes (e.g., `{ u8, u64 }`) are indeterminate in LLVM/C11; synthesized `==`, `hash(into:)`, and C-FFI struct marshaling must never `memcmp` raw struct bytes, and `@export("C")` boundary writes must zero padding.
- **Closure Criterion:**
  1. Explicitly split **Internal `al` FastCC** (register-packed up to 32 B / HFA in `x0–x3` or `v0–v3`) from **External `extern "C"` / `@export("C")` ABI** (exact AAPCS64 `≤ 16 B` + HFA rule and SysV AMD64 eightbyte classifier).
  2. Add a live cross-language ABI test compiling C11 (`clang -std=c11 -Wpedantic -Werror`) and `al` object files together, passing/returning `{u8}`, `{u8, u64}`, `{i64, i64}`, `{i64, i64, i64}`, `{i64, i64, i64, i64}`, `{f64, f64, f64, f64}` (HFA), and `{i32, f64}` across `@export("C")` on both `arm64` and `x86_64`.

### Blind Spot 1.3 — `CodableSynth` Text-Splicing Sits *Outside* `AL-MIR`, Creating Permanent Drift & Skipping Frontend Type Checks
- **What `thread-13` claims:** `AL-MIR` eliminates backend/synthesis drift (`BSOTA-2`) and `SemaTable` `symHasSecretBit` fixes `CodableSynth` CT-6 (`BSOTA-4`).
- **Why this still leaks:**
  - `CodableSynth` (`compiler/emit/codable_synth*.al`) currently operates by **text-splicing `.al` source strings before typechecking**, detecting active formats via raw `hasUseLine` string matching (`codable_synth.al:52-79`), and manually emitting duplicated legacy (`encodeJson`, which currently silently emits `b""` for `Substring` fields at `codable_synth_json.al:116`!) vs fast (`encodeJsonBytes`) paths.
  - Worse, we proved in Round 6 that **`al check` fails to reject misordered labeled arguments** (e.g., `JSONSchema.checkNumberRange` with swapped labels passed `al check` and crashed `LLVMVerifyModule` with exit 21!). Any mismatch in `CodableSynth` or user code leaks straight past `al check` into raw LLVM crashes.
  - Text-spliced `Codable` also breaks on **generic structs (`struct Envelope<T: Codable>`)**, **type aliases (`type Token = Secret<u64>`)**, and **cross-module nested structs** unless synthesis runs *after* semantic type resolution (at HIR/AL-MIR lowering) using resolved `SemaType` + `SemaLayout` + `symHasSecretBit`.
- **Closure Criterion:**
  1. Move `Codable` / `Equatable` / `Hashable` synthesis to consume resolved `SemaType` + `SemaLayout` + transitive `symHasSecretBit` (closing type aliases, cross-module nested structs, optionals `T?`, and generic `Codable` structs).
  2. Enforce full call-site argument label order and lowered parameter type checking in `al check` so `LLVMVerifyModule` is **unreachable** from invalid user or synthesized code.

---

## Front 2: Pure-`al` TPDE (`~7 KLOC`, Zero `libLLVM`) & Strict ISO C11 `-Wpedantic` vs. IEEE-754, SIMD/PMULL, `u128` & Parser Hot Loops

### Blind Spot 2.1 — TPDE's Opcode List Cannot Compile `al` or `std/` (Missing SIMD, `PMULL`, Bit-Ops & Atomics!)
- **What `thread-13` claims:** Pure-`al` TPDE (`~7 KLOC`, `proven mod`) lowers `binPool` (`ADD, SUB, MUL, LOAD, STORE, ICMP, BR, CALL, RET, GEP, PHI`) directly to ARM64/x86-64 in `< 170 ms` cold on the **222-file self-hosted compiler** with zero `libLLVM` (`§3.5`, `P2-1`).
- **Why this is impossible as specified:**
  - Both `std/` and `compiler/` itself depend heavily on hardware intrinsics completely absent from `thread-13`'s TPDE specification:
    - `Simd16<u8>` (`load`, `store`, `splat`, `tbl`/`vqtbl1q`, `eq_mask`, `movemask`, `movemask64`, `shl`, `shr`, `and`, `or`, `xor`, `sub`, `any_nonzero`, `all_zero`) — used in `UTF8`, `Base64`, `JSONScan`, `JsonBitmaskScanner`, `HTTP1Scanner`, `Dictionary`, `Set`!
    - ARMv8 Crypto `Bits.clmul64` (`PMULL` / `PCLMULQDQ`) — used in `JsonBitmaskScanner` (`3,771.6 MiB/s`) and `AES-GCM` GHASH!
    - `Bits.trailingZeros32/64` (`RBIT`+`CLZ`), `Bits.leadingZeros64` (`CLZ`), `Bits.popcount64` (`CNT`+`ADDV`), `Endian` byte swaps (`REV`).
    - `Atomic<u64>` (`LDAR`/`STLR`/`LDAXR`/`STLXR` or `LDADDAL` LSE) — used by **`compiler/driver/al_par.al` itself** (`thread-13` even adds LPT `Atomic<u64>` work-stealing in `P1-1`!)!
    - `ConstantTime` / `msr DIT` (`post_ra_ct.al`!).
  - Regalloc for 128-bit NEON vector registers (`v0..v31`, 16 B spill slots) + ARM64 SIMD/PMULL/LSE instruction encoders adds real complexity (`~3–4 KLOC`, not zero!). Without them, `--fast` cannot even build the 222-file compiler or `std/`!
- **Closure Criterion:**
  1. Publish the complete **`AL-MIR` Intrinsic Contract** covering all `Simd16<u8>`, `Bits.*` (`clmul64`, `ctz`, `clz`, `popcnt`), `Atomic<T>`, `Math.f64ToBits`/`bitsToF64`, and `msr DIT` ops.
  2. Mandate that TPDE implements native ARM64 NEON + LSE + PMULL encodings (with 128-bit `v0..v31` register/spill support) **AND** passes a bit-exact differential suite (`--fast` TPDE output == `-O3` LLVM output == C11 output) across `UTF8`, `Base64`, `JsonBitmaskScanner`, `Dictionary`, `AES128GCM`, and `al_par.al`.

### Blind Spot 2.2 — Three-Way IEEE-754 Backend Divergence (`fcvtzu` Saturation vs. LLVM `poison` vs. C11 UBSan)
- **What `thread-13` misses completely:** Floating-point semantics appear only once (`v0-v7 FP`) in the entire 461-line document! Yet in Round 6 (`R6-CONF-P0-1`), we proved that a single `al` line in `proven mod` (`(mag * 1e6 + 0.5) as u64` in `ScalarCodec.putF64`) exposes a **catastrophic 3-way backend divergence**:
  - **ARM64 TPDE (`FCVTZU`):** silently saturates `1e20` → `u64.max` (`18446744073709.551615`), `-1.0` → `0`, `NaN` → `0`.
  - **x86-64 TPDE (`CVTTSD2SI`):** produces `0x8000_0000_0000_0000` (signed indefinite) — **different result from ARM64!**
  - **LLVM 23 (`fptoui`):** out-of-range float-to-int produces **`poison` (instant UB!)**, allowing LLVM `-O3` to miscompile surrounding branches!
  - **Strict ISO C11 (`-fsanitize=undefined`):** `(uint64_t)x` traps with **UBSan `float-cast-overflow`**!
  - **Additional FP traps:**
    - Clang C11 defaults to `-ffp-contract=on` (FMA contraction), changing rounding results vs LLVM/TPDE unless `-ffp-contract=off` is forced.
    - `-0.0` sign preservation (`0.0 - 0.0 == +0.0` vs unary `-0.0 == -0.0` — `R6-CONF-P0-2`!).
    - `NaN` unordered comparisons (`FCMP` `VS` bit on ARM64, `UCOMISD` `PF` bit on x86-64) — naive TPDE branch lowering routinely gets `NaN != NaN` or `!(NaN < x)` wrong!
- **Closure Criterion:**
  1. Define **one canonical `al` IEEE-754 semantics** in `AL-MIR`:
     - All `f64`/`f32` → integer casts in `proven mod` require either an SMT-discharged range+finiteness guard (`0.0 <= x && x < 2^64`) OR explicit saturating intrinsic `Math.f64ToU64Saturating` lowered identically across LLVM (`llvm.fptoui.sat.i64.f64`), ARM64 TPDE (`FCVTZU`), x86-64 TPDE (clamped branch), and C11 (guarded C helper, zero UBSan!).
     - Force `-ffp-contract=off` in C11 gate and explicit unordered-aware `FCMP` lowering in TPDE.
  2. Add a cross-backend IEEE-754 differential test (`LLVM -O3` == `TPDE --fast` == `C11 -Wpedantic -fsanitize=undefined`) covering `±0.0`, `±Inf`, `qNaN`/`sNaN`, subnormals (`5e-324`), `DBL_MAX`, and out-of-range FP-to-int casts.

### Blind Spot 2.3 — `u128`/`i128` (`UMULH`/`ADDC`) vs. Strict ISO C11 `-Wpedantic -Werror`
- **What `thread-13` misses:** Our BSOTA numeric core (Eisel-Lemire `parseF64`, Dragonbox `putF64` — required to fix `R6-CONF-P0-1/P0-2`) and `std/crypto/` (`Poly1305`, `X25519`, `ECDSA P-256/P-384`, `std/math/wide_int.al`) rely on **64×64→128-bit widening multiplication (`UMULH` / `MUL`)** and 128-bit add-with-carry (`ADDS`/`ADC`).
  - Under `thread-13`'s strict **`clang -std=c11 -Wall -Wextra -Werror -Wpedantic`** gate, GNU `unsigned __int128` is a **compile error**!
  - Conversely, lowering `WideInt.mul64x64` without a dedicated `AL-MIR` op forces LLVM/TPDE to emit slow 32×32 Karatsuba instead of 1-cycle ARM64 `UMULH`+`MUL`, tanking Eisel-Lemire/Dragonbox/crypto throughput by 3–5×!
- **Closure Criterion:**
  - Add first-class `AL-MIR` widening ops `MULH_U64` / `ADDC_U64` / `SUBB_U64` lowered to: (a) `i128` `zext+mul+lshr` in LLVM (1-cycle `UMULH`), (b) direct `UMULH` / `MUL`+`RDX` in TPDE, and (c) pure ISO C11 32×32→64 bit-exact helper in `c11` (100% `-std=c11 -Wpedantic -Werror` clean!).

### Blind Spot 2.4 — Zero-Inlining TPDE Catastrophically Slows Parser/Codec `--fast` Test & Fuzz Runs
- **What `thread-13` misses:** `al`'s `std/` parsers (`JsonBitmaskScanner`, `JSONScan`, `UTF8`, `Base64`, `HTTP1Scanner`, `ProtoWire`) are intentionally factored into dozens of 2–5 instruction `@inline(always)` helpers (`TapeSlot.tag`, `ASCII.isHexDigit`, `classify16`, `RingMath.slot`) to satisfy `al style` modularity limits.
- Under a strictly single-pass zero-inlining TPDE, every byte/slot iteration incurs 3–5 full `BL` call/spill/reload frames—making `al test --fast` **5–15× slower** on parser differential suites and wiping out the `200 ms` compile-time savings!
- **Closure Criterion:**
  - Run a bounded, single-pass **trivial-leaf `@inline(always)` expander** (`<= 16` `AL-MIR` ops, no loops/calls, ~120 LOC) in `AL-MIR` before TPDE, targeting `al test --fast` runtime within `≤ 2.5×` of LLVM `-O0` on `JsonBitmaskScanner` / `UTF8` / `Base64` / `ScalarCodec`.

---

## Front 3: Place-Tree + 64-bit `originMask` + `Octagon × Place-Tree` vs. Real Zero-Copy Parser Idioms

This is the sharpest technical flaw in `thread-13`'s proposal: **`originMask` as written is simultaneously UNSOUND (allows LLVM `noalias` UB!) AND TOO RESTRICTIVE (false-rejects real `std/` zero-copy parsers!).**

### Blind Spot 3.1 — FOUR Soundness Holes in `thread-13`'s `originMask` (`§3.1`, Breaking the LLVM `noalias` Soundness Lemma!)
1. **Hole A — `Span`-Returning Function Calls Get a "Fresh" Origin Bit (`bsota_compiler_safety_codegen.md:219`):**
   `thread-13` states: *"For unknown/param Span `s_k`: unique fresh origin bit `(1 << (slot & 63))`"*.
   **4-line `LLVM noalias` UB exploit:**
   ```al
   fun sub(_ s: Span<u8>) -> Span<u8> { s[0..s.count] }
   fun smash(buf: inout Span<u8>) {
       var aliased: Span<u8> = sub(buf)  // treated as "unknown" -> fresh origin bit!
       mutateBoth(&buf, &aliased)        // origin(buf) & origin(aliased) == 0 -> ACCEPTED + LLVM noalias UB!
   }
   ```
2. **Hole B — Incoming Parameter Structs Containing `Span` Fields (`p: inout Pair`):**
   `thread-13` tracks `fieldOrigin[p, a]` only when `p = Pair(a: buf, b: buf)` is constructed locally (`§3.1`). If `Pair` is passed as a parameter (`fun f(p: inout Pair)`), the caller may have passed `Pair(a: buf, b: buf)`. Inside `f`, `p.a` and `p.b` MUST share `p`'s origin bit (NOT be treated as disjoint fields!) unless `Pair` carries a disjointness invariant.
3. **Hole C — Loop-Carried Aliasing Without Fixpoint Widening:**
   ```al
   var prev: Span<u8> = buf1
   for i in 0..2 {
       var cur: Span<u8> = (i == 0) ? buf2 : prev
       mutateBoth(&prev, &cur)  // iteration 0: disjoint; iteration 1: ALIASED!
       prev = cur
   }
   ```
   A single-pass AST walk assigns `origin(prev) = {buf1}`, `origin(cur) = {buf1, buf2}` only if it joins across back-edges (fixpoint over loop-modified bindings); without loop-fixpoint joining, `prev = cur` on iteration 0 leaks `buf2` into `prev` on iteration 1 undetected!
4. **Hole D — Bit-Wrap Bug in `1 << (i & 63)` (`bsota_compiler_safety_codegen.md:217 vs 242`):**
   Line 217 computes `1 << (i & 63)`, which wraps slot 64 onto **bit 0** (silently aliasing slot 0 instead of setting the sticky overflow bit 63 described on line 242!). Correct formula: `i < 63 ? (1 << i) : (1 << 63)`.

### Blind Spot 3.2 — False Rejects on Real `std/` Zero-Copy Parser Idioms (`JSONQuery.pointer`, `TLS13RecordLayer`, `HPACKStore`)
Inspecting actual `std/` zero-copy code reveals three real patterns that `thread-13`'s `Octagon × Place-Tree` fails to handle as described:
1. **Named Sub-Slice Variables Across Statements & Loops (`std/encoding/json/query.al:270-272`):**
   ```al
   let half: usize = scratch.count / 2
   var tokenBuf: Span<u8> = scratch[0..half]
   var keyBuf: Span<u8> = scratch[half..scratch.count]
   for _ in 0..n {
       ... stepPointerNode(buf, tape, node, tokenBuf, len, &keyBuf)
   }
   ```
   - `BSOTA-1` (`§4.2`) only describes inline expressions `swap(&buf[0..k], &buf[k..n])`. To accept `JSONQuery.pointer`, `BindingSlot` MUST persist symbolic slice intervals `(baseSlot, loSym, hiSym)` onto named `Span` variables (`tokenBuf`, `keyBuf`) and invalidate them whenever `loSym`/`hiSym`/`baseSlot` is mutated!
2. **Wrapping Arithmetic `+%` in Zero-Copy Record Slicing (`std/net/tls/tls13_record.al:89, 204-206`):**
   ```al
   let aad: Span<u8> = record[0..5]
   let ct: Span<u8> = record[5..(5 +% innerLen)]
   let tag: Span<u8> = record[(5 +% innerLen)..(5 +% innerLen +% 16)]
   ```
   - `std/` uses `+%` ubiquitously in `proven mod`. Unless `OctagonPass` proves no-wrap from `requires innerLen <= 16_624` and promotes `5 +% innerLen` to linear `5 + innerLen`, `Octagon` drops `+%` to `⊤` and **false-rejects `TLS13RecordLayer`**!
3. **Non-Linear / Modular Ring Buffers (`std/http/h2/hpack_store.al`):**
   - Octagon ($\pm x \pm y \le c$) **cannot** prove modular disjointness on circular ring buffers (`dynBytes[writeOff..writeEnd]` vs `dynBytes[readOff..readEnd]` wrapped modulo `dynBytes.count`). Without a safe stdlib primitive like `Span.splitAt(mid) -> (Span<T>, Span<T>)` (carrying a trusted disjoint-origin postcondition!), ring-buffer parsers are forced into `unsafe`.
4. **Sub-Slice Return from Dying Local `Span(heap:)` (Generalization of `4J`):**
   - `let b = Span<u8>(heap: 64); let sub = b[4..12]; return sub` cannot transfer `free()` ownership because `sub.ptr = b.ptr + 4` is not a malloc base pointer! `OwnershipCheck` must forbid escaping **any** sub-slice whose `originMask` intersects a dying local `Span(heap:)` or `Span(stack:)` (`~Escapable` discipline).

- **Closure Criteria for Front 3:**
  1. **Sound Origin Transfer Rules:** (a) Call returning `Span`/struct-with-`Span` unions `originMask` of ALL `Span`-bearing arguments (or sets sticky bit 63 if any raw pointer/global involved); (b) Incoming parameter struct `p` initializes all its `Span` fields to share `p`'s origin bit; (c) Loop back-edges run a bounded `≤ 4`-pass monotonic fixpoint joining `originMask` of loop-mutated bindings; (d) Fix `i < 63 ? (1 << i) : (1 << 63)`.
  2. **Persisted Symbolic Slice Bounds + `+%` Promotion:** Attach `(baseSlot, loSym, hiSym)` to `BindingSlot` (invalidated on mutation of `loSym`/`hiSym`/`baseSlot`), promote proven-no-wrap `+%` to linear `+` in `OctagonPass`, and ship `Span.splitAt(mid)` as a verified disjoint-origin splitter for non-linear/ring cases.
  3. **Must-Pass Real-World Corpus:** `JSONQuery.pointer`, `TLS13RecordLayer.{sealRecord,openRecord}`, `HPACKStore`, `swap(&buf[0..k], &buf[k..n])` MUST pass `OwnershipCheck` with **0 false rejects**, while `sub(buf)` aliasing, loop-carried aliasing, parameter-struct `Pair(a: buf, b: buf)` aliasing, and `return b[4..12]` from local `Span(heap:)` MUST all be **rejected**.

---

## Front 4: Zero-Daemon Merkle Incremental Pipeline & Two-Tier `SwitchExhaust` vs. Synthesized Impls, Generics, `enum` Additions & `NaN`

### Blind Spot 4.1 — `ifaceHash[m]` Causes Silent ABI Corruption & Ghost Bugs on 3 Real `al` Features
`thread-13` defines `ifaceHash[m]` (`§3.6`) as hashing *only `pub` declarations — ignoring all private declarations and function bodies*. That definition is **unsound** in `al` for three reasons:
1. **Private fields of `pub struct`s (`JSONKeyedEncoder`, `Dictionary<K, V>`, `HTTP2PseudoState`):** Adding/reordering/retyping a `private var` field inside a `pub struct` changes `sizeof`, `alignof`, field offsets, AAPCS64 register-vs-`sret` ABI, synthesized `Codable`/`Equatable`/`Hashable` codegen, AND **CT-6 `symHasSecretBit`**! Excluding `private` fields from `ifaceHash[m]` causes silent cross-module ABI corruption and CT-6 bypass on incremental builds!
2. **Generic function bodies & `@inline(always)` functions:** `Dictionary<K, V>`, `Set<T>`, `Array<T>`, `JSONScan.scanString`, `Base64.decodeSimdChunk`, and `ConfigScalarEmit.append*` are monomorphized/inlined directly into **importing** shards. Excluding their bodies from `ifaceHash[m]` means fixing a bug in `Dictionary.set` or `JSONScan.scanString` fails to recompile callers (`0` invalidations = silent stale binaries!).
3. **Synthesized `Codable` / `Equatable` / `Hashable` conformances & attributes:** Changing `@field(1)` → `@field(2)`, adding `: Codable`, or changing `use al.std.encoding.toml_codec` changes the exported synthesized methods and wire tags of `pub struct`s.

- **Closure Criterion:**
  - Define **`ifaceHash[m]`** to hash:
    1. For every `pub struct` / `pub enum`: **ALL fields (`pub` AND `private`)** in declaration order, types, `@field(N)`/`secret` attributes, protocol conformances, resolved `SemaLayout`, resolved `symHasSecretBit`, and `enum` case names + payload layouts;
    2. Signatures, `effects`, `throws(E)`, and `spec { requires/ensures }` of all `pub fun` / `pub protocol`;
    3. **Full normalized AST bodies** of all `pub` generic functions/methods, `@inline(always)` functions, `pub macro`s, `comptime` functions, and evaluated values of `pub static let` constants;
    4. Active synthesized conformance signatures (JSON/Proto/TOML/YAML/Equatable/Hashable/OptionSet).
  - Add an **Incremental Soundness Differential Test** in CI: mutate (a) a `private var` field in a `pub struct`, (b) a `private var secret` field in a `pub struct` imported by a `: Codable` struct, (c) a `Dictionary.set` generic body, (d) an `@inline(always)` body, and (e) a `pub enum` case addition, asserting incremental build output is **byte-for-byte identical** to a clean cold build (or produces the exact same compiler error)!

### Blind Spot 4.2 — Tier-2 `SwitchExhaust` (`Octagon`/`SatRup`) Falsely Proves `f64`/`f32` Guards Exhaustive by Ignoring IEEE-754 `NaN`!
- **What `thread-13` proposes (`§3.3`):** Feed guarded switch arms (`case .val(let x) if x < 0`, `if x == 0`, `if x > 0`) into `OctagonPass`/`SatRup` to prove $\neg(g_1 \lor \dots \lor g_m)$ is `UNSAT`.
- **Critical Numeric Soundness Trap:**
  - For integers (`i64`/`u64`), `x < 0 || x == 0 || x > 0` is a tautology (`UNSAT` negation).
  - For **`f64`/`f32`**, **`x = NaN` satisfies NONE of `x < 0.0`, `x == 0.0`, `x > 0.0`**! Passing float guards into an integer `Octagon` / linear-arithmetic solver **falsely certifies a `NaN`-missing `switch` as `PROVEN EXHAUSTIVE` with a bogus RUP certificate!**
  - Similarly, `SwitchExhaust` MUST run in **`al build`** (not only `al verify`), otherwise an incremental `enum` case addition in module `A` silently compiles a non-exhaustive `switch` in module `B` when developers run `al build`!
- **Closure Criterion:**
  1. Restrict Tier-2 `Octagon`/`SatRup` guard disjunction proofs strictly to **exact integer/boolean/enum types** (explicitly rejecting `f32`/`f64` guards from Tier-2 discharge unless an explicit `x != x` / `isNaN` or wildcard arm is present).
  2. Run Tier-1 `SwitchExhaust` unconditionally in `al check` / `al build` (not only `al verify`).

### Blind Spot 4.3 — Missing `proven mod` Verifier Soundness Holes Discovered in Round-6
`thread-13`'s `P0-1` omits three `proven mod` verifier blind spots that allowed live P0/P1 bugs to pass `al verify` with `0` errors in Round 6:
1. **Unchecked `f64`/`f32` → integer narrowing casts in `proven mod`** (`ScalarCodec.putF64`, `R6-CONF-P0-1`).
2. **Undischarged `for cond limit K` constants in `proven mod`** (`ScalarCodec.pow10Scale` declared `limit 320` on `exp = -1_000_000_000`, `R6-CONF-P0-2` — `limit` is currently unchecked syntax rather than a proven ranking bound!).
3. **Silent sentinel status dropping & unread out-slots** (`JSONNumber.compare` ignoring `out[3]` truncation flag → `JSONSchema` bypass `R6-CONF-P0-3`; `JSONQuery.member` ignoring `keyEquals == 2` → stale duplicate key `R6-CONF-P1-6`).
- **Closure Criterion:** Add to `P0-1` / `compile-time-bug-class-detectors.md`: (a) SMT-guarded FP-to-int cast check in `proven mod`, (b) FormalSAT discharge of `init_measure <= K` for every `limit K` in `proven mod`, and (c) static lint against magic multi-state integer sentinels / unread populated out-span slots + private struct fields written but never read (`HTTP2PseudoState.isHttpScheme`).

---

## Summary Table of Blind Spots & Required Closures

| ID | Blind Spot in `bsota_compiler_safety_codegen.md` | Severity | Required Closure |
|---|---|---|---|
| **CH-1** | Staged `%al_obj` retirement ignores generic monomorphization (`Dictionary<StructKey,V>` / `Set<StructKey>` crash `R6-CONF-P0-4`) & `UnsafeRawBuffer.stride<T>()` alignment | **P0** | Full `AL-MIR` generic monomorphization + single `SemaLayout` authority + generic container × struct-size CI matrix |
| **CH-2** | `≤ 32 B` register cutoff violates AAPCS64 (`> 16 B` non-HFA = indirect/`sret`) & SysV AMD64 eightbyte rules; empty structs fail ISO C11 `-Wpedantic`; padding bytes risk `memcmp`/info-leak | **P0** | Split Internal FastCC vs `@export("C")` ABI (exact AAPCS64/SysV rules) + live C11↔`al` FFI ABI round-trip tests |
| **CH-3** | `CodableSynth` text-splicing sits outside `AL-MIR` & `al check` misses misordered labeled args (crashing `LLVMVerifyModule`) | **P0** | Semantic HIR/AL-MIR `Codable` synthesis using `SemaType`/`symHasSecretBit` + strict `al check` call-site label/ABI validation |
| **CH-4** | Pure-`al` TPDE op list omits `Simd16<u8>`, `PMULL`, `Bits.*`, `Atomic<T>`, `msr DIT` — cannot compile `al` or `std/` | **P0** | Complete `AL-MIR` intrinsic contract + native NEON/PMULL/LSE TPDE lowering + 3-backend bit-exact differential suite |
| **CH-5** | Unspecified IEEE-754 semantics causes 3-way backend divergence (`fcvtzu` saturation vs LLVM `poison` vs C11 UBSan + FMA + `NaN` `FCMP`) | **P0** | Canonical `AL-MIR` IEEE-754 contract (SMT-guarded casts or saturating intrinsic, `-ffp-contract=off`, unordered `FCMP`) + 3-backend FP oracle |
| **CH-6** | `u128`/`UMULH` needed by Eisel-Lemire, Dragonbox & crypto collides with strict ISO C11 `-Wpedantic` (`__int128` rejected) | **P1** | First-class `AL-MIR` `MULH_U64`/`ADDC_U64` (1-cycle `UMULH` in LLVM/TPDE, portable 32×32 ISO C11 helper) |
| **CH-7** | Zero-inlining TPDE slows `@inline(always)`-heavy parser test/fuzz suites by 5–15× | **P1** | Bounded trivial-leaf `@inline(always)` pass (`<= 16` ops) in `AL-MIR` before TPDE |
| **CH-8** | `originMask` has 4 soundness holes (`Span`-returning calls get fresh bit → 4-line `noalias` UB exploit; param structs; loop-carried aliasing; `i & 63` wrap bug) | **P0** | Union-of-args return origin, shared param-struct origin, loop fixpoint widening, `i < 63 ? (1<<i) : (1<<63)` |
| **CH-9** | `Octagon × Place-Tree` false-rejects real `std/` zero-copy code (`JSONQuery.pointer` named slices, `TLS13RecordLayer` `+%`, `HPACKStore` modular ring) + misses `return b[4..12]` from local `Span(heap:)` | **P1** | Persist `(baseSlot, loSym, hiSym)` on `BindingSlot`, promote proven-no-wrap `+%`, add `Span.splitAt`, forbid escaping sub-slices of local `Span(heap:)` |
| **CH-10** | `ifaceHash[m]` omits `private` fields of `pub struct`s, generic/`@inline(always)` bodies, and `Codable` metadata → silent ABI corruption & stale caches | **P0** | Include all `pub struct` fields (`pub`+`private`), `symHasSecretBit`, generic/`@inline(always)` bodies & `Codable` tags in `ifaceHash[m]` + incremental-vs-cold byte-exact CI test |
| **CH-11** | Tier-2 `SwitchExhaust` integer `Octagon` would falsely prove `f64` guards exhaustive (missing `NaN`), and must run in `al build` | **P1** | Restrict Tier-2 guard proofs to exact integer/bool/enum domains; run Tier-1 `SwitchExhaust` unconditionally in `al check`/`al build` |
| **CH-12** | `proven mod` P0-1 omits unchecked FP-to-int casts, undischarged `limit K` bounds (`pow10Scale`), and silent sentinel/out-slot drops | **P0** | Add SMT FP-to-int range guard, FormalSAT `limit K` discharge, and sentinel/out-slot lints to `P0-1` |
