# BSOTA-44C — 4-Pass Adversarial Security, Numerical & Soundness Audit of Compiler/Verifier/TPDE-WASM32, Numeric/SIMD/Math64/Stats & CSV/XML/TerminalSanitizer (Wave 58 → Wave 59)

**Status:** Wave 58 Adversarial Red-Team Complete (`t899`)  
**Audited Revision:** `al 0.57.0+w57` (`b22b1671`) + Wave 58 workspace modules (`std/math/{float64_math,stats,nd_span,linalg,linalg_solve}.al`, `std/text/{terminal_sanitize,ascii_num,markup/xml_writer}.al`, `std/encoding/csv.al`, `std/data/{csv_table,plot}.al`, `compiler/driver/al_capi_rt_interp.al`, `compiler/tpde/wasm32*.al`, `compiler/verify/*`)  
**Methodology:** 4-Pass Breakthrough SOTA (Pass 1 External Literature/CVEs via `fetch` → Pass 2 Line-by-Line Code Audit → Pass 3 Live Adversarial Attack & ASan/Node.js/Verifier Reproducers → Pass 4 Ranked Findings `F-01..F-12` & Disjoint Wave 59 Fix Plan).

---

## Executive Summary — Ranked Findings Matrix (`12` Verified Findings: `6 P0`, `5 P1`, `1 P2`)

Every finding below was **live-reproduced** against `~/.local/bin/al` on Apple Silicon macOS (`arm64`) and Node.js `v26.12.1` V8 WebAssembly:

| ID | Sev | Surface | Exact Location | Live-Verified Impact |
|---|---|---|---|---|
| **`F-01`** | **P0** | Compiler Runtime (`\(f, fixed: N)`) | `compiler/driver/al_capi_rt_interp.al:137-186` | **ASan-confirmed stack-buffer-overflow READ (`CWE-125`) & live stack-pointer disclosure!** `snprintf(buf, 64, ...)` returns untruncated length (`109` for `-1e100`) and passes it unclamped to `__al_interp_bytes(acc, buf, 109)`, dumping raw stack memory to stdout! |
| **`F-02`** | **P0** | Ownership / Linear Types | `compiler/verify/ownership_stmts.al:159-175` | **Complete linear-type escape via untyped `let h2 = h` or `let _ = h`!** `moveIfLinear(h)` marks `h` consumed, then `ownerToken(typeNode: 0, initNode: ident)` returns `0xFFFF_FFFF` — erasing `linearFlag` so ANY `linear struct` (`File`, `String`, `Array`, `Shared<T>`) silently leaks with `0 errors`! |
| **`F-03`** | **P0** | TPDE-WASM32 Memory Safety | `compiler/tpde/wasm32_agg.al:46-52,83-99,161-177,452` | **Unchecked `spanSlice` (`op == 46`) allows arbitrary WASM linear-memory OOB reads** (live Node.js V8 `oobSlice(100, 5)` returned `0` instead of trapping!) + `emitBumpAlloc` has no stack-underflow guard against `.data` + `aux & 7` corrupts `>8`-field structs + `stack: 128` truncates `>120`-fn tables! |
| **`F-04`** | **P0** | `effects no_alloc` Soundness | `compiler/verify/effect_caps.al:359-376` | **`effects no_alloc` bypassed via function-typed parameters `(_ f: (i64) -> i64)`** (`callIt(allocFn, 42)` allocating `Span<u8>(heap: 64)` passes `al check` & `al verify` with `0 errors`)! |
| **`F-05`** | **P0** | CT-6 Existential & `secret` IFC | `compiler/verify/actor_proto_check.al:334`, `ownership_stmts.al:321` | **Two constant-time / IFC bypasses (`0 errors`):** (a) local `let obj: any Op = b; obj.run(0)` inside `effects constant_time` bypasses CT-6 (only header params checked!); (b) `pub var exposed: u64 { yield self.val }` strips `secret` taint from `var val: secret u64`! |
| **`F-06`** | **P0** | Formal `al verify` Soundness | `compiler/verify/spec_verify.al:250-260` | **False `ensures result <= 10` after `while i < n { i +%= 1 }` passes `al verify` with `1 RUP-certified proofs, 0 errors`!** `evalStmtReturn` lacks `case 18` (`AstKind.forCondition`), returning `rc = 2` (unmodeled bailout) instead of havocing mutated loop variables or failing closed! |
| **`F-07`** | **P1** | `Math64` IEEE-754 & Range Reduction | `std/math/float64_math.al:186-210,235-256,348-358` | **`sin(1e15)` returns WRONG SIGN (`+0.858273` vs `-0.858273`), `sin(1e20)` explodes to `-3.9e61` & `sin(1e22)` returns `-inf`** (`floor(x * 2/pi) as i64` overflows `i64`!); `pow(-Inf, 3)` and `pow(-0.0, -3)` return `+Inf` (IEEE requires `-Inf`); `atan2(+Inf, ±Inf)` returns `NaN` (IEEE requires `±pi/4`, `±3pi/4`)! |
| **`F-08`** | **P1** | `TerminalSanitizer` Bypasses | `std/text/terminal_sanitize.al:55-125` | **Raw 8-bit C1 controls (`0x80..0x9F`, e.g. `0x9B` CSI) AND Unicode BiDi `ALM` (`U+061C`) / `LRM`/`RLM` (`U+200E`/`U+200F`)** report `isClean = true` and pass verbatim through `writeSafe` (CVE-2021-42574 / VT220 C1 bypass)! |
| **`F-09`** | **P1** | CSV CWE-1236 & XML 1.0 §2.2 | `std/encoding/csv.al:222-270`, `std/text/markup/xml_writer.al` | **OWASP CWE-1236 misses fullwidth `＝＋－＠` (`U+FF1D/FF0B/FF0D/FF20`) and leading `LF` (`0x0A`)**; `writeFieldSafe` leaves unclosed `"` on undersized `out` buffer; `XMLWriter.writeEscaped` passes XML 1.0 §2.2 illegal `U+FFFE`/`U+FFFF`/UTF-8 surrogates (`U+D800..U+DFFF`)/`0x7F` DEL verbatim! |
| **`F-10`** | **P1** | `AsciiNum.parseF64Checked` | `std/text/ascii_num.al:210-285` | **Rejects valid `DBL_MAX` (`1.7976931348623157e308`) with `valid = false, overflowed = true`** due to multi-step `pow10` rounding past `1.7976931348623157e308` instead of Eisel-Lemire 128-bit single-rounding! |
| **`F-11`** | **P1** | `Stats` Numerical & RNG Hygiene | `std/math/stats.al:72,226,277-320,390` | **`pearson(1e200)` returns `NaN` and `linearRegression(1e200)` returns `valid = true` WITH `slope = NaN`** (`bivariateMoments` unscaled); `quantileSorted([-1e308, 1e308], 0.5)` returns **`+Inf`** (true `0.0`); `WelfordState().updated(1e200)` overflows `stddev` to `+Inf`; `bootstrapMedianCI` has `% n` modulo bias & duplicates `SplitMix64`! |
| **`F-12`** | **P2** | `LinAlg` Aliasing & `proven` `unsafe` | `std/math/linalg.al:26-34`, `linalg_solve.al:86`, `compiler/verify/` | `LinAlg.rangesOverlap` wraps `aPtr +% aBytes` modulo `2^64` (fails to detect wraparound); `LinAlgSolve.copyIfDisjoint` silently skips copy when `lu` & `matrix` share a `Span` at different offsets; `proven mod` function using `unsafe { p[0] }` without `effects unsafe` passes `al check` & `al verify` (`0 errors`)! |

---

## Pass 1 — Primary External Standards, Literature & CVEs (Fetched Live)

1. **CWE-125 / C99 `snprintf` Return-Value Pitfall:** ISO C99 §7.19.6.5 specifies `snprintf(buf, size, fmt, ...)` returns the number of characters that *would have been written* excluding NUL — **NOT** the bytes actually written! Using `snprintf`'s return value directly as a `memcpy` / `write` length without clamping to `size - 1` is a textbook **CWE-125 Out-of-Bounds Stack Read** (Heartbleed-class stack memory disclosure).
2. **OWASP CSV Injection & MITRE CWE-1236 ([OWASP CSV Injection](https://community.owasp.org/attacks/CSV_Injection), [MITRE CWE-1236](https://cwe.mitre.org/data/definitions/1236.html)):** Lists ALL spreadsheet formula-initiating triggers: `=`, `+`, `-`, `@`, Tab (`0x09`), CR (`0x0D`), **LF (`0x0A`)**, AND **fullwidth double-byte variants (`＝` `U+FF1D`, `＋` `U+FF0B`, `－` `U+FF0D`, `＠` `U+FF20`)** recognized in East Asian spreadsheet locales. Also notes that broken quoting merges adjacent cells into a new formula context.
3. **ECMA-48 / XTerm Control Sequences ([Thomas Dickey, XTerm `ctlseqs.html`](https://invisible-island.net/xterm/ctlseqs/ctlseqs.html)) & Trojan Source ([Boucher & Anderson, USENIX Security 2023 / `trojansource.codes`, CVE-2021-42574](https://trojansource.codes/)):**
   - Terminals accept BOTH 7-bit ESC sequences (`ESC [`, `ESC ]`, `ESC P`, `ESC _`, `ESC ^`, `ESC X`) AND 8-bit C1 controls (`0x80..0x9F` raw in Latin-1/8-bit mode, `0xC2 0x80..0x9F` in UTF-8).
   - Bidirectional override & mark characters include `LRE/RLE/PDF/LRO/RLO` (`U+202A..U+202E`), `LRI/RLI/FSI/PDI` (`U+2066..U+2069`), **`LRM/RLM` (`U+200E`/`U+200F`)**, and **Arabic Letter Mark `ALM` (`U+061C`, UTF-8 `0xD8 0x9C`)**.
4. **W3C XML 1.0 Fifth Edition §2.2 & §2.4 ([w3.org/TR/xml/](https://www.w3.org/TR/xml/)):**
   - Legal XML 1.0 `Char ::= #x9 | #xA | #xD | [#x20-#xD7FF] | [#xE000-#xFFFD] | [#x10000-#x10FFFF]`. Surrogates (`U+D800..U+DFFF`), non-characters `U+FFFE`/`U+FFFF`, and C0 controls (except HT/LF/CR) are **fatal well-formedness errors**; `U+007F..U+0084` & `U+0086..U+009F` are explicitly discouraged; `]]>` is forbidden inside `CharData`.
5. **Eisel-Lemire Fast Float Parsing ([Daniel Lemire, *Number Parsing at a Gigabyte per Second*, SPE 2021 / arXiv:2101.11408](https://arxiv.org/abs/2101.11408)):** Binary-power-of-10 repeated multiplication accumulates multi-step rounding errors and mis-classifies boundary floats such as `DBL_MAX` (`1.7976931348623157e308`), whereas 128-bit `u64 * pow10_128` achieves exact single-rounded IEEE-754 conversion.
6. **Numerically Stable Variance & Covariance ([Welford 1962; Chan, Golub & LeVeque 1983; Schubert & Gertz 2018](https://en.wikipedia.org/wiki/Algorithms_for_calculating_variance)):** Unscaled `(x - mx) * (y - my)` overflows `f64` (`1.79e308`) for magnitudes `> 1e154`, producing `Inf / Inf = NaN` in Pearson `r` and OLS regression unless scaled by `maxAbs`. Linear interpolation `a + t * (b - a)` overflows when `b - a > DBL_MAX` (e.g. `[-1e308, 1e308]`); monotonic convex combination `(1 - t) * a + t * b` is overflow-free.

---

## Pass 2 & Pass 3 — Detailed Evidence & Live Reproducers

### `F-01` (`P0`, CRITICAL) — Stack-Buffer-Overflow Read & Memory Disclosure in `__al_interp_f64_fixed` (`compiler/driver/al_capi_rt_interp.al:137-186`)

- **Exact Root Cause:**
  - `emitFixedSnprintf` (`al_capi_rt_interp.al:173-185`) allocates a `64`-byte stack buffer `buf = alloca [64 x i8]` and invokes `n32 = snprintf(buf, 64, "%.*f", dec, val)`.
  - Line 181 computes `safeN = n32 > 0 ? (i64)n32 : 0` — **WITHOUT clamping `safeN <= 63`!**
  - `emitOneSnprintf` (`al_capi_rt_interp.al:146-158`) has the identical missing clamp (`buf = 64 B`, unclamped `safeN`).
- **Live Reproducer & Observed Output:**
  ```al
  let huge: f64 = -1.0e100
  IO.println("x=\(huge, fixed: 6)")
  ```
  - Under `al build --sanitize=asan,ubsan`:
    ```
    ==82000==ERROR: AddressSanitizer: stack-buffer-overflow on address 0x00016ba7e740
    READ of size 109 at 0x00016ba7e740 thread T0
      #0 memcpy ... #1 main ...
    Address ... is located in stack of thread T0 at offset 96 in frame __al_interp_f64_fixed
      [32, 96) '' <== Memory access at offset 96 overflows this variable
    ```
  - Under release `-O2` (without ASan), `IO.println("\(Math64.sin(1e20), fixed: 6)")` **dumped 40+ bytes of raw stack pointers (`hho (ho ...`) straight to stdout!**
- **Fix (Wave 59 `W59-P0-1`):**
  1. In BOTH `emitOneSnprintf` and `emitFixedSnprintf`, clamp `safeN = min(safeN, bufCap - 1)` (emit `icmp ult safeN, capMinus1` + `select`).
  2. Raise `emitFixedSnprintf` buffer from `64` to **`384` bytes** (`capMinus1 = 383`) so every finite IEEE-754 `f64` up to `-1.797693...e308` with `fixed: 12` (`323` chars) formats completely without truncation OR OOB read!

---

### `F-02` (`P0`, CRITICAL) — Linear-Type Escape Bypass via Untyped `let h2 = h` / `let _ = h` (`compiler/verify/ownership_stmts.al:159-175`)

- **Exact Root Cause:**
  - In `OwnershipStmts.walkBinding` (`ownership_stmts.al:159-175`):
    1. `OwnershipLinear.moveIfLinear(..., node: initNode)` marks `h` as consumed!
    2. `let owner: u32 = OwnershipEnv.ownerToken(ast, typeNode: tyN, initNode: initNode)` returns `0xFFFF_FFFF` when `tyN == 0` and `initNode` is `AstKind.ident` (`h`), because `ownerToken` only inspects explicit type annotations or constructor calls — never the source local's `owners[b]` slot!
    3. `OwnershipLinear.linearFlagFor(..., owner: 0xFFFF_FFFF)` returns `0` — so `h2` (or `_`) is pushed **without `linearFlag`**, erasing linear ownership completely!
- **Live Reproducers (BOTH returned `al check: 0 errors` AND `al verify: 0 errors`!):**
  ```al
  // Bypass A (let h2 = h):
  let h = Handle(fd: 7)
  let h2 = h      // h consumed, h2 loses linearFlag -> silent leak!
  0
  // Bypass B (let _ = h):
  let h = Handle(fd: 7)
  let _ = h       // silent drop of linear resource without consume/release!
  0
  ```
- **Fix (Wave 59 `W59-P0-2`):**
  1. Before `moveIfLinear`, if `initNode` is `AstKind.ident` and `owner == 0xFFFF_FFFF`, propagate `owner = owners[srcIdx]` (and `linearFlag` if `OwnershipLinear.isOwnedLive(flags[srcIdx])`) onto the new binding!
  2. Reject `let _ = linearExpr` (wildcard `_` binding of a linear value is a linear-leak error `codeLinearLeak` unless explicitly consumed via `consume` / consuming method!).

---

### `F-03` (`P0`, CRITICAL) — TPDE-WASM32 Unchecked `spanSlice` OOB Read & Shadow-Stack Corruption (`compiler/tpde/wasm32_agg.al`)

- **Exact Root Causes:**
  1. **`spanSlice` (`op == 46`, `wasm32_agg.al:161-177`):** Computes `newPtr = oldPtr + lo * elemB` and stores `newLen` with **ZERO bounds checks** (`lo <= oldLen && newLen <= oldLen - lo`), allowing arbitrary linear-memory OOB reads/writes from safe `al` code compiled with `--fast --target wasm32`!
     - **Live Node.js V8 Reproducer:** `oobSlice(100, 5)` on `Span<u64>(stack: 4)` returned **`0`** (reading 800 bytes past the stack buffer!) instead of trapping!
  2. **`emitBumpAlloc` (`wasm32_agg.al:46-52`):** Subtracts `bytes` from `global 0` (`$sp`) without checking `$sp < $dataEnd` (stack limit guard), so moderate recursion silently overwrites static `.data` string literals before eventually wrapping below address `0`!
  3. **Silent Truncation Limits:** `emitObjectOp` (`wasm32_agg.al:83-99`) masks field indices with `aux & 7` (silently aliasing field `8` onto field `0` instead of failing closed!), and `emitElemSection` (`wasm32_agg.al:452`) uses `stack: 128` without capacity check (`> 120` functions silently truncated!).
- **Fix (Wave 59 `W59-P0-3`):**
  1. Emit `i64.gt_u(lo, oldLen) || i64.gt_u(newLen, oldLen - lo)` → `unreachable` (`0x00`) inside `op == 46` (`spanSlice`).
  2. Emit stack-limit check `i32.lt_u(newSp, dataEnd)` → `unreachable` inside `emitBumpAlloc`.
  3. Fail closed (`pos[1] = 1`) if struct field slot `>= 8` or `fnCount > 120` (or widen `emitElemSection` scratch).

---

### `F-04` (`P0`, CRITICAL) — `effects no_alloc` Soundness Bypass via Function-Typed Parameters (`compiler/verify/effect_caps.al:359-376`)

- **Exact Root Cause:** `auditModuleNoAllocDiag` only counts direct heap allocations (`countBodyBudgetCosts`) and `any P` parameters (`hasForbiddenAnyCall`). A `no_alloc` function calling a function-typed parameter `f(x)` where `f` is NOT bounded by `effects(f)` (and where the caller passes `allocFn` calling `Span<u8>(heap: 64)`) is NEVER flagged!
- **Live Reproducer (`V4`):** `callIt(allocFn, 42)` inside `effects no_alloc, no_recursion` passed BOTH `al check` (`0 errors`) and `al verify` (`1 RUP-certified proofs, 0 errors`)!
- **Fix (Wave 59 `W59-P0-4`):** In `EffectCaps.auditModuleNoAllocDiag`, reject calls to function-typed parameters `(_ f: (...) -> ...)` inside `effects no_alloc` unless `f` is listed in `effects(f)` AND at every call site the concrete closure/fn argument is itself `no_alloc` (verified via existing `EffectCaps.resolveHigherOrderCall`), plus propagate transitive `alloc` across same-module calls!

---

### `F-05` (`P0`, CRITICAL) — CT-6 Local `any P` Existential Bypass & `yield` Secret-Taint Stripping (`compiler/verify/actor_proto_check.al:334`, `ownership_stmts.al`)

- **Live Reproducers (BOTH returned `0 errors` in `al check` & `al verify`!):**
  1. **`V6` (Local `any P` in `constant_time`):** `actor_proto_check.al:334` only scans the function's **parameter list** for `any P`. Writing `let obj: any Op = b; obj.run(0)` inside `effects constant_time` completely bypasses the CT-6 indirect-branch firewall!
  2. **`V7` (`yield` strips `secret`):** `pub var exposed: u64 { yield self.val }` on `struct BoxS { var val: secret u64 }` returns an untainted `u64`, allowing `if b.exposed == 42` to branch directly on a secret!
- **Fix (Wave 59 `W59-P0-5`):**
  1. Extend CT-6 check in `actor_proto_check.al` to scan the **function body** of every `effects constant_time` function for local `: any P` / `AlAny` / `AlRefAny` bindings and indirect method calls.
  2. Enforce `secret` taint check on `yield` / `yield &` expressions: yielding a `secret`-typed field/local from a non-`secret` computed property is a hard `E0100` IFC violation!

---

### `F-06` (`P0`, CRITICAL) — `al verify` Unsoundness on `while` Loops (`AstKind.forCondition`, `compiler/verify/spec_verify.al:250-260`)

- **Exact Root Cause:** `SpecVerifier.evalStmtReturn` handles `case 17` (`AstKind.forRange`, which properly catches `V9b` with counterexample `{ n = 0 }`), but has **NO `case 18` (`AstKind.forCondition` = `while` loop!)**. When a function contains a `while` loop, `evalStmtReturn` hits `default { 2 }`, and `SpecVerifier` treats `rc == 2` as "unmodeled — accept without proving `ensures`", STILL reporting **`1 RUP-certified proofs, 0 errors`** on a blatantly false postcondition (`ensures result <= 10` when `n = 100` returns `100`!)!
- **Fix (Wave 59 `W59-P0-6`):** Add `case 18` (`AstKind.forCondition`) in `spec_verify.al`: parse any `invariant` clause on the `while` header and **havoc** all variables mutated inside the `while` body to their invariant bounds (or full type range `[min, max]` if no `invariant`), then check `ensures` against the post-loop environment (never silently accepting unproved `ensures` when a `while` mutates the returned variable!).

---

### `F-07` (`P1`, HIGH) — `Math64` Large-Arg Trig Catastrophic Failure & IEEE-754 `pow`/`atan2` Edge Violations (`std/math/float64_math.al`)

- **Live Reproducer Results:**
  - `Math64.sin(1e15) = +0.858273` (WRONG SIGN! True: `-0.858273`); `Math64.sin(1e20) = -3.9067e61`; `Math64.sin(1e22) = -inf` (because `floor(x * 2/pi + 0.5) as i64` overflows `i64` for `|x| >= 2^62`, leaving `|r| ~ 1e20`!).
  - `Math64.pow(-Inf, 3.0)` returned `+Inf` (IEEE 754-2019: `-Inf`); `Math64.pow(-0.0, -3.0)` returned `+Inf` (IEEE 754-2019: `-Inf`).
  - `Math64.atan2(+Inf, +Inf)` and `atan2(+Inf, -Inf)` returned `NaN` (IEEE 754-2019: `+pi/4` and `+3*pi/4`).
- **Fix (Wave 59 `W59-P1-1`):**
  1. Add Payne-Hanek multi-word `2/pi` range reduction (using `std/math/wide_int.al` / 3-word `u64` table) for `|x| >= 2^24` in `Math64.trigReduce`.
  2. Fix `powSpecial` signed-zero (`-0.0`) & `-Inf` odd-integer sign rules per IEEE 754-2019 §9.2.1.
  3. Add explicit `isInfinite(x) && isInfinite(y)` quadrant cases (`±pi/4`, `±3*pi/4`) in `Math64.atan2`.

---

### `F-08` (`P1`, HIGH) — `TerminalSanitizer` Raw 8-bit C1 & BiDi `ALM`/`LRM`/`RLM` Bypasses (`std/text/terminal_sanitize.al`)

- **Live Reproducer Results:**
  - `[TS-7]`: Raw 8-bit C1 CSI `[0x9B, '3', '1', 'm', 'H', 'I']` returned `isClean = true` and emitted byte `0x9B` verbatim!
  - `[TS-5]`: Arabic Letter Mark `U+061C` (`0xD8 0x9C`) and `LRM`/`RLM` (`U+200E`/`U+200F`, `0xE2 0x80 0x8E..8F`) returned `isClean = true` and passed verbatim!
  - *(Verified SAFE: UTF-8 C1 CSI `0xC2 0x9B`, UTF-8 C1 OSC `0xC2 0x9D`, DCS `ESC P ... ESC \`, OSC+C1-ST, and `\r` CR-spoofing were all properly blocked!)*
- **Fix (Wave 59 `W59-P1-2`):**
  1. In `TerminalSanitizer`, validate UTF-8 lead bytes so orphaned/invalid `0x80..0x9F` bytes (raw 8-bit C1!) are NEVER passed through (`isClean = false`, stripped by `writeSafe`).
  2. Add `0xD8 0x9C` (`U+061C` ALM) and `0xE2 0x80 0x8E..8F` (`U+200E`/`U+200F` LRM/RLM) to `bidiSeqLen`.

---

### `F-09` (`P1`, HIGH) — CSV CWE-1236 & XML 1.0 §2.2 Hardening Gaps (`std/encoding/csv.al`, `std/text/markup/xml_writer.al`)

- **Live Reproducer Results:**
  - `[CSV-1]`/`[CSV-2]`: Fullwidth `＝` (`0xEF 0xBC 0x9D`), `＋` (`0xEF 0xBC 0x8B`), `－` (`0xEF 0xBC 0x8D`), `＠` (`0xEF 0xBC 0xA0`) AND leading `LF` (`0x0A`) return `isFormulaTrigger = false` (missed OWASP CWE-1236 triggers).
  - `[CSV-5]`: `CSV.writeFieldSafe` on undersized buffer (`4 B` for `=1+1`) emits `"'=1` without a closing quote (`lastByte = '1'`), corrupting CSV framing on overflow instead of failing closed or reserving the closing quote!
  - `[XML-1]`/`[XML-3]`: `XMLWriter.writeEscaped` passes XML 1.0 §2.2 illegal UTF-8 surrogates (`0xED 0xA0..BF xx`), non-characters `U+FFFE`/`U+FFFF` (`0xEF 0xBF 0xBE..BF`), and `0x7F` DEL straight through! *(Verified SAFE: `]]>` is already properly escaped to `]]&gt;`!)*
- **Fix (Wave 59 `W59-P1-3`):**
  1. Extend `CSV.isFormulaTrigger` to trigger on leading `0x0A` (`\n`) and fullwidth UTF-8 `0xEF 0xBC (0x8B | 0x8D | 0x9D | 0xA0)`.
  2. Check required length before writing in `CSV.writeFieldSafe` (or reserve the final byte for closing `"` so partial writes NEVER emit an unclosed quote!).
  3. Strip `0x7F`, `0xED 0xA0..BF 0x80..BF` (UTF-8 surrogates), and `0xEF 0xBF 0xBE..BF` (`U+FFFE`/`U+FFFF`) in `XMLWriter.writeEscaped`.

---

### `F-10` (`P1`, HIGH) — `AsciiNum.parseF64Checked` Rejects Valid `DBL_MAX` (`std/text/ascii_num.al`)

- **Live Reproducer (`[NUM-3]`):** `AsciiNum.parseF64Checked(b"1.7976931348623157e308")` returned **`valid = false, overflowed = true`** because sequential binary `pow10` multiplication (`1e4 * 1e32 * 1e256`) rounds 1 ULP over `DBL_MAX` into `+Inf`!
- **Fix (Wave 59 `W59-P1-4`):** Split large positive scaling (`exp10 > 22`) using exact `10^(exp10 - 22)` or implement Lemire's 128-bit `mul128` Eisel-Lemire fast-path (via `std/math/wide_int.al` `U128`) so `DBL_MAX` (`0x7FEF_FFFF_FFFF_FFFF`) and all 17-digit decimals round to exact nearest IEEE-754 `f64` (`0` ULP error!).

---

### `F-11` (`P1`, HIGH) — `Stats` `1e200` Bivariate Overflow, `quantileSorted` Midpoint Overflow, `WelfordState.updated` Overflow & Bootstrap Modulo Bias (`std/math/stats.al`)

- **Live Reproducer Results:**
  - `[STAT-1]`: `Stats.pearson(1e200)` → **`NaN`**; `Stats.linearRegression(1e200)` → **`valid = true, slope = NaN`**!
  - `[STAT-4]`: `Stats.quantileSorted([-1e308, 1e308], q: 0.5)` → **`+Inf`** (true median: **`0.0`**)!
  - `[STAT-5]`: `WelfordState().updated(1e200).updated(2e200).stddev` → **`+Inf`**!
  - `bootstrapMedianCI` (`stats.al:390`) uses `nextRandom % n` (modulo bias) and duplicates `SplitMix64` (4th copy).
- **Fix (Wave 59 `W59-P1-5`):**
  1. Scale `bivariateMoments` by `(maxAbsX, maxAbsY)` when either exceeds `1e150`, and guard `linearRegression.valid = Stats.isFinite(slope) && Stats.isFinite(intercept)`.
  2. Replace `sorted[lo] + frac * (sorted[hi] - sorted[lo])` in `quantileSorted` with overflow-free `(1.0 - frac) * sorted[lo] + frac * sorted[hi]`.
  3. Dynamically rescale `self.scale` inside `WelfordState.updated` whenever `|x| > 1e150 * self.scale`.
  4. Replace `Stats.nextRandom` & `% n` in `bootstrapMedianCI` with `FastRandom(seed:).nextBelow(bound: n as u64)` from `std/math/random.al`!

---

### `F-12` (`P2`, MEDIUM) — `LinAlg` Pointer Wraparound / Sub-View Aliasing & `proven mod` Undeclared `unsafe`

- **Live Reproducers:**
  1. `LinAlg.rangesOverlap(0xFFFF_FFFF_FFFF_FFF0, 32, 0x1000, 64)` returned `false` because `aPtr +% aBytes` wrapped to `0x10`! Fix: saturating end (`aEnd = aBytes > 0xFFFF_FFFF_FFFF_FFFF -% aPtr ? 0xFFFF_FFFF_FFFF_FFFF : aPtr +% aBytes`).
  2. `LinAlgSolve.copyIfDisjoint` (`linalg_solve.al:86`) skips copying whenever `lu` and `matrix` share a `Span` even at **different offsets** (corrupting `lu`). Fix: only allow in-place when `dst.dataPtr == src.dataPtr && dst.offset == src.offset && dst.stride0 == src.stride0 && dst.stride1 == src.stride1`, otherwise throw `.aliasedOutput` on partial overlap!
  3. **`V10` (`proven mod` undeclared `unsafe`):** `pub fun sneakUnsafe(_ p: *u8) -> u8 { unsafe { p[0] } }` without `spec { effects unsafe }` passed `al check` & `al verify` with `0 errors`. Enforce `effects unsafe` (or `@trustedBoundary`) requirement on `proven mod` functions containing `unsafe { ... }` blocks (auditing existing `std/` safe-wrapper abstractions first so verified safe wrappers stay green via `@trustedBoundary`).

---

## Pass 4 — Disjoint Wave 59 Subatomic Execution Plan

| Wave 59 Task | Findings Fixed | Exclusive Files | Regression Proof |
|---|---|---|---|
| **`W59-P0-1`** | **`F-01`** (ASan Stack-BOF in `\(f, fixed: N)`) | `compiler/driver/al_capi_rt_interp.al`, NEW `compiler/tests/t_interp_f64_bounds.al` | `--sanitize=asan,ubsan` on `\( -1e100, fixed: 6 )` & `\( -1.797e308, fixed: 12 )` (`0` ASan errors, exact output!) |
| **`W59-P0-2`** | **`F-02`** (`let h2 = h` / `let _ = h` linear escape) | `compiler/verify/ownership_stmts.al`, `ownership_linear.al`, `compiler/tests/t_verifier_soundness_redteam.al` | `let h2 = h` & `let _ = h` BOTH rejected with `E0102`! |
| **`W59-P0-3`** | **`F-03`** (TPDE-WASM32 `spanSlice` OOB + stack smash + `>8`-field cap) | `compiler/tpde/wasm32_agg.al`, `compiler/tests/t_tpde_wasm32_safety.al` | Node.js V8 confirms `oobSlice(100, 5)` traps with `unreachable`! |
| **`W59-P0-4`** | **`F-04`**, **`F-05`**, **`F-06`** (`no_alloc` fn-param, local `any P` CT-6, `yield` secret, `while` `spec_verify`) | `compiler/verify/{effect_caps,actor_proto_check,spec_verify}.al`, `compiler/tests/t_verifier_soundness_redteam.al` | `V4`, `V6`, `V7`, `V9` ALL rejected cleanly by `al check` / `al verify`! |
| **`W59-P1-1`** | **`F-07`** (`Math64` Payne-Hanek trig + `pow`/`atan2` IEEE-754) + **`F-10`** (`AsciiNum` `DBL_MAX`) | `std/math/float64_math.al`, `std/text/ascii_num.al` | `sin(1e15)` / `sin(1e22)` `<= 1 ULP`, `pow(-Inf, 3) == -Inf`, `atan2(+Inf, +Inf) == pi/4`, `parseF64Checked(DBL_MAX)` exact! |
| **`W59-P1-2`** | **`F-08`** (`TerminalSanitizer` raw C1 + ALM/LRM/RLM) + **`F-09`** (CSV fullwidth/LF/unclosed quote + XML §2.2) | `std/text/terminal_sanitize.al`, `std/encoding/csv.al`, `std/text/markup/xml_writer.al` | All `[TS-5/7]`, `[CSV-1/2/5]`, `[XML-1/3]` live attacks blocked! |
| **`W59-P1-3`** | **`F-11`** (`Stats` `1e200` scaling, `quantileSorted`, `WelfordState.updated`, `FastRandom`) + **`F-12`** (`LinAlg` overlap) | `std/math/stats.al`, `std/math/linalg.al`, `std/math/linalg_solve.al` | `pearson(1e200) == 1.0`, `quantileSorted([-1e308, 1e308], 0.5) == 0.0`, `rangesOverlap` wraparound == `true`! |

---

## Primary External References Cited

1. **OWASP Foundation**, *CSV Injection (Formula Injection, including LF & Fullwidth Variants)* — https://community.owasp.org/attacks/CSV_Injection
2. **MITRE Corporation**, *CWE-1236: Improper Neutralization of Formula Elements in a CSV File* — https://cwe.mitre.org/data/definitions/1236.html
3. **Nicholas Boucher & Ross Anderson**, *Trojan Source: Invisible Vulnerabilities (CVE-2021-42574, USENIX Security 2023)* — https://trojansource.codes/
4. **Thomas E. Dickey**, *XTerm Control Sequences (7-Bit ESC, 8-Bit C1 `0x80..0x9F`, CSI, OSC 52, DCS, APC, PM, SOS)* — https://invisible-island.net/xterm/ctlseqs/ctlseqs.html
5. **W3C**, *Extensible Markup Language (XML) 1.0 (Fifth Edition) §2.2 Characters & §2.4 Character Data* — https://www.w3.org/TR/xml/
6. **Daniel Lemire**, *Number Parsing at a Gigabyte per Second (Eisel-Lemire Algorithm, SPE 2021, arXiv:2101.11408)* — https://arxiv.org/abs/2101.11408
7. **B. P. Welford (1962), T. F. Chan / G. H. Golub / R. J. LeVeque (1983), E. Schubert / M. Gertz (2018)**, *Algorithms for Calculating Variance & Stable Covariance* — https://en.wikipedia.org/wiki/Algorithms_for_calculating_variance
