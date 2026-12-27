# 4p-bSOTA-36: Zero-Alias API Consolidation, Factorization & Rationalization — 100% Features, 0 Alias Sprawl, Maximum Readability

- **Study ID:** `BSOTA-36` (`t855`)
- **Status:** Complete 4-Pass Research Study (`single-reviewer — peer review pending`, zero open P0/P1 blind spots)
- **Date:** 2026-04-17
- **Audited Baseline:** `g-cqd/al` @ `4345beae` (`525` `std/` files / `144,335` LOC, `compiler/sema/intrinsic_registry.al`, `compiler/driver/al_cli*.al`)
- **Core Mandate:**
  1. **Zero Feature Loss:** Every single cryptographic algorithm, SIMD instruction, container operation, verification certificate, cross-compilation target, and FFI/WASM capability stays **100% intact** with **zero runtime/codegen regression** (identical LLVM IR, SIMD, CT-6, and zero extra allocations).
  2. **Zero Alias Sprawl:** Collapse every redundant spelling, `*Span` twin, `push*`/`append*` duplicate, integer bit-property twin, and flat legacy CLI alias into **exactly one canonical, obvious way** (`One Concept -> One Name -> One Signature`).
  3. **Readability & Legibility First:** Every surviving canonical name, parameter label, and code layout optimizes for **crystal-clear human and AI comprehension at the call site** — full self-documenting English words (`leadingZeros` over `clz`, `trailingZeros` over `ctz`, `popcount` / `nonzeroBitCount` standardized, `append` over mixed `push`/`append`), meaningful argument labels (`into:`, `at:`, `key:`, `nonce:`), and clean multi-line formatting over compressed one-liners.

---

## Executive Summary — Exact Measured Alias Sprawl (`4345beae`)

Our live automated census across all `525` `std/` files, `compiler/sema/intrinsic_registry.al`, `std/intrinsics/`, and `compiler/driver/al_cli*.al` cataloged **84 redundant aliases / duplicate method twins across 6 subsystems** — ALL removable with **zero loss of capability**:

| Subsystem | Redundant Aliases / Twins Found | Exact Examples (Verified `file:line`) | Est. LOC Cut | Feature Loss |
|---|---:|---|---:|---:|
| **1. Crypto / Encoding / IO / Text `*Span` vs `(Span, len:)` Twins** | **16 pairs + 98 redundant `len:` params** | `SHA256.hash`+`hashSpan`, `SHA512.hash`+`hashSpan`+`hash384`+`hash384Span`, `BLAKE2b.hash`+`hashSpan`, `Poly1305.mac`+`macSpan`, `HMAC.mac`+`macSpan`+`verify`+`verifySpan`, `ChaCha20.xorStream`+`xorStreamSpan`, `Base64.encode/decode`+`*Span`, `Hex.encode/decode`+`*Span`, `JSON.parse`+`parseSpan`, `StringInterner.hashBytes/lookup/intern`+`*Span`, `JSONBitmaskCursor.indexStructurals`+`indexSpan`, `FDStream.writeAll`+`writeSpan` | **−420 LOC** | **0%** |
| **2. Text & Collections Method Twins & Drift** | **14 aliases** | `String.{pushByte, pushString, pushU64}` vs `append*`; `String.appendByte` vs `append`; `String.appendFixed2` vs `appendFixed(..., decimals: 2)`; `ByteRing.{reset, push}` vs `{clear, append}`; `BitSet256.isSubsetOf` vs `isSubset(of:)`; `BTree.insert` vs `set`; `OutputSpan.removeAll` vs `clear`; `Deque.pushBack/popBackOr` vs `append/pop`; `Substring.fromSpan` vs `Substring(_:)` | **−280 LOC** | **0%** |
| **3. Intrinsics & Fixed-Width Integer Bit-Property Twins** | **15 aliases** | `u32`/`u64`/`i32`/`i64` duplicate `leadingZeroBitCount`+`leadingZeros`, `trailingZeroBitCount`+`trailingZeros`, `nonzeroBitCount`+`popcount` (`numeric.al:126-184`); `Simd.clmul64` forwarding to `Bits.clmul64` (`std/intrinsics/simd.al:356`); `FloatMath.sqrt` vs `Math.sqrt32`; `BitMask.popcount` vs `mask.nonzeroBitCount` | **−140 LOC** | **0%** |
| **4. Factory Constructors (`from*`/`make*`) vs Overloaded `init(...)`** | **14 normalizable** | `SpanIter.from(xs)` -> `xs.iter()` / `SpanIter(xs)`, `RangeIter.from(lo, to: hi)` -> `RangeIter(lo, to: hi)`, `Substring.fromSpan/fromRange/fromCString` -> `Substring(...)`, `Rational.fromInt` -> `Rational(n)` | **−90 LOC** | **0%** |
| **5. CLI Legacy Flat Verbs & Flag / Target Aliases** | **25 aliases** | `16` flat verbs (`sarif`, `import-c`, `emit-llvm`, `emit-c`, `build-obj`, `cert-ct`, `cert-llvm`, `cert-asm`, `map`, `show`, `context`, `search`, `deadcode`, `clones`, `leaks`, `bindgen`); `5` target aliases (`x64`, `x64-avx512`, `wasm`, `wasm-component`, `air64`, `aarch64`); `4` flag aliases (`--emit-bc` vs `--emit=bc`, `--cert-ct` vs `--verify --cert=ct`, `--json` vs `--message-format=json`, `al test --emit-matrix` vs `al ci --emit-matrix`) | **−360 LOC** | **0%** |
| **TOTAL** | **84 aliases + 98 redundant `len:` args** | **100% of features preserved; 1 obvious, legible way per concept** | **~−1,290 LOC** | **0%** |

---

## Pass 1 — Primary External Literature & API Legibility Doctrine (Live-Fetched)

Five authoritative external API design standards were **live-fetched and synthesized**:

1. **Swift API Design Guidelines** (`swift.org/documentation/api-design-guidelines/`):
   - *"Clarity at the point of use is your most important goal."*
   - *"Clarity is more important than brevity... Omit needless words — in particular, omit words that merely repeat type information."* -> Condemns both cryptic abbreviations (`clz`, `ctz`) AND type-repeating suffixes (`hashSpan(data)` when `data` is already `Span<u8>`!).
   - *"Default arguments are generally preferable to the use of method families, because they impose a lower cognitive burden."* -> Condemns `appendFixed2(v)` alongside `appendFixed(v, decimals: 2)`, and `SHA256.hash(msg, len:, out:)` alongside `SHA256.hashSpan(msg, out:)`.
   - *"Prefer grammatical English phrases at the call site"* -> `a.isSubset(of: b)` reads naturally; keeping BOTH `isSubsetOf(b)` and `isSubset(of: b)` creates pointless ambiguity.
2. **Rust API Guidelines Checklist** (`rust-lang.github.io/api-guidelines/checklist.html`):
   - `C-ITER`: Collections expose `.iter()` directly (`arr.iter()`).
   - `C-GETTER` / `C-WORD-ORDER`: Uniform vocabulary across every container (`count`, `isEmpty`, `append`, `pop`, `clear`, `get`, `set`, `remove`).
   - `C-NO-OUT` & `C-GOOD-ERR`: Consistent typed errors (`throws(E)`) rather than mixing raw `bool` / `i32` / `i64` across sibling functions.
3. **Go Proverbs — Rob Pike** (`go-proverbs.github.io/`):
   - *"Clear is better than clever."*
   - *"The bigger the interface, the weaker the abstraction."*
   - *"Design the architecture, name the components, document the details."*
   - One orthogonal primitive per concept beats five overlapping convenience aliases.
4. **Zig 0.15.1 Standard Library Rationalization** (`ziglang.org/download/0.15.1/release-notes.html`):
   - Deleted 5 competing ring buffers (`LinearFifo`, `RingBuffer`, `CircularBuffer`, etc.) and redundant stream wrappers (`CountingWriter`, `BufferedWriter`, `GenericReader`, `AnyReader`), converging on **one obvious, zero-overhead canonical interface**.
5. **Joshua Bloch — *"How to Design a Good API and Why It Matters"* (OOPSLA 2006, pp. 506–507)** (`research.google/pubs/how-to-design-a-good-api-and-why-it-matters/`):
   - **Rule of Conceptual Weight:** *"When in doubt, leave it out."* Every duplicate alias increases the API's conceptual surface area without increasing expressive power, forcing both humans and LLMs to guess which variant is canonical, faster, or safer.
   - **Principle of Least Astonishment & Symmetry:** Parallel abstractions (`SHA256`, `SHA512`, `BLAKE2b`, `BLAKE2s`, `HMAC`, `Poly1305`) MUST share identical method names, parameter order, and argument labels.

---

## Pass 2 — Exhaustive Empirical Alias Census (`g-cqd/al` @ `4345beae`)

### 2.1 Category A — `*Span` vs `(Span<u8>, len:)` Duplicate Twins (`16` Pairs + `98` Redundant Length Params)

In early bootstrap waves before `Span<u8>` sub-slicing (`msg[0..n]`) was universal, `al` accumulated C-style `(buf: Span<u8>, len: usize)` signatures — and later added `*Span` wrappers (`hashSpan`, `macSpan`, `encodeSpan`, `parseSpan`, `writeSpan`, `indexSpan`) alongside them! Because `Span<u8>` is a fat pointer `(ptr, count)` with `O(1)` zero-copy slicing `buf[0..n]`, **every single `(buf: Span<u8>, len: usize)` + `*Span` pair is pure historical duplication**:

| Module (`file:line`) | Current Redundant Pair (2 Ways!) | Callers (`*Span`) | Why It Hurts Readability & Safety |
|---|---|---:|---|
| `std/crypto/sha256.al:329,340` | `hash(_ msg: Span<u8>, len:, out:)` **AND** `hashSpan(_ msg: Span<u8>, out:)` | 10 | Forces callers to wonder if `hash` is faster or if `len:` can exceed `msg.count` (mismatch footgun!). |
| `std/crypto/sha512.al:374,389,445,452` | `hash(..., len:, out:)` + `hashSpan(..., out:)`; `hash384(..., len:, out:)` + `hash384Span(..., out:)` | (incl.) | 4 methods for 2 operations! |
| `std/crypto/blake2b.al:117,123` | `hash(_ data: Span<u8>, count:, out:, digestLength:)` **AND** `hashSpan(_ data: Span<u8>, out:, digestLength:)` | (incl.) | Also uses `count:` instead of SHA256's `len:`! |
| `std/crypto/blake2s.al:232` | `hash(_ input: Span<u8>, count:, out:, digestLength:)` | 0 | Uses `count:` (inconsistent with `SHA256` `len:`). |
| `std/crypto/poly1305.al:197,204` | `mac(..., msgLen:, out:)` **AND** `macSpan(key:, _ msg:, out:)` | 3 | Duplicate twin. |
| `std/crypto/hmac.al:39,99,117,123` | `mac(..., keyLen:, msgLen:, out:)` + `macSpan(...)`; `verify(..., keyLen:, msgLen:, ...)` + `verifySpan(...)` | 6 | 4 methods for 2 operations; `keyLen:`/`msgLen:` error-prone! |
| `std/crypto/chacha20.al:95,416` | `xorStream(..., len:, out:)` **AND** `xorStreamSpan(..., input, out:)` | 1 | Duplicate twin (note `xorStreamSimd` is an internal/target variant, not a user alias). |
| `std/crypto/siphash.al:104` | `hash(k0:, k1:, _ msg: Span<u8>, len count: usize, ...)` | 0 | Redundant `len:` on `Span<u8>`. |
| `std/encoding/base64.al:150,260,291,297` | `Base64.encode/decode(..., len:, out:)` **AND** `encodeSpan`/`decodeSpan` | 9 | 4 methods for 2 operations! |
| `std/encoding/base64.al:306,312` | `Hex.encode/decode(..., len:, out:)` **AND** `encodeSpan`/`decodeSpan` | (incl.) | 4 methods for 2 operations! |
| `std/encoding/json/json.al:381,399` | `parse(_ src: Span<u8>, len:, ...)` **AND** `parseSpan(_ src: Span<u8>, ...)` | 5 | Duplicate twin. |
| `std/text/interner.al:33,39,71,131,167,175` | `hashBytes`/`hashSpan`, `lookup`/`lookupSpan`, `intern`/`internSpan` | 4 | **6 methods for 3 operations!** |
| `std/text/json_simd.al:178,185` | `indexStructurals(_ buf:, length:, outIdx:)` **AND** `indexSpan(_ buf:, outIdx:)` | 2 | Duplicate twin. |
| `std/io/stdio.al:131,138,348,354` | `writeAll(fd:, data, len:)` **AND** `writeSpan(fd:, data)`; `writeStdout(data, len:)`, `writeStderr(data, len:)` | 1 | `writeAll(fd:, data)` taking `Span<u8>` directly replaces both! |
| `std/io/file.al:159,172` | `writeString(_ data: Span<u8>, len:)` & `readInto(buf:, len:)` | — | `write(_ data: Span<u8>)` & `read(into: inout Span<u8>)` use `.count` directly! |
| `std/net/posix.al:260,288` & `udp.al:121` | `sendSpan(fd, buf, length:)` & `receiveSpan(fd, buf, length:)` & `sendToLoopback(buf, length:, port:)` | — | Literally named `sendSpan` AND still demands `length:`! |

**Security & Correctness Bonus:** Eliminating redundant `(buf: Span<u8>, len: usize)` removes an entire class of **length-mismatch bugs** (`len > buf.count` truncation/trap or `len < buf.count` silent partial MAC/hash!) by construction!

---

### 2.2 Category B — Text & Collections Duplicate Methods & Vocabulary Drift (`14` Aliases)

| File (`file:line`) | Current Duplicate / Inconsistent Spellings | Callers | Canonical Zero-Alias Replacement |
|---|---|---:|---|
| `std/text/string.al:215,236,351` | `append(_ byte: u8)` + `appendByte(_ byte: u8)` + `pushByte(_ byte: u8) throws` | 53 `pushByte` | **`append(_ byte: u8)`** (1 method! `tryAppend` only if fallible allocation is ever needed) |
| `std/text/string.al:238,265,356` | `appendBytes(Span<u8>)` + `appendStr(Str)` + `pushString(Str, count:)` | 3 `pushString` | **`append(_ bytes: Span<u8>)`** + **`append(cString: Str)`** (delete `pushString`!) |
| `std/text/string.al:274,367` | `appendU64(_ value: u64)` + `pushU64(_ value: u64) throws` | 3 `pushU64` | **`append(_ value: u64)`** or **`appendU64(_ value: u64)`** (delete `pushU64`!) |
| `std/text/string.al:284,289` | `appendFixed(_ value: f64, decimals: u32)` + `appendFixed2(_ value: f64)` | — | **`appendFixed(_ value: f64, decimals: u32 = 2)`** (Swift default-parameter rule!) |
| `std/text/substring.al:53,59,71` | `Substring.fromSpan(s)` / `fromRange(...)` / `fromCString(...)` | 25 | Overloaded **`Substring(_ bytes: Span<u8>)`**, **`Substring(_ bytes: Span<u8>, range:)`**, **`Substring(cString:)`** |
| `std/collections/ring.al:84,94` | `ByteRing.clear()` **AND** `ByteRing.reset()` | 1 `reset` | **`clear()`** (matches `Array`, `String`, `Dictionary`, `Deque`, `BitSet256`!) |
| `std/collections/ring.al:134,156` | `ByteRing.push(buffer:, _ source:, length:)` **AND** `ByteRing.append(buffer:, _ source:)` | — | **`append(into: inout Span<u8>, _ source: Span<u8>)`** (1 method, no redundant `length:`!) |
| `std/collections/bitset.al:162,190` | `BitSet256.isSubsetOf(_ other)` **AND** `BitSet256.isSubset(of other)` | 9 `isSubsetOf` | **`isSubset(of other: BitSet256)`** (matches Swift & `isStrictSubset(of:)` / `isSuperset(of:)`!) |
| `std/collections/btree.al` | Both `set` AND `insert` | — | **`insert` / `set`** unified with `Dictionary`: `set(key:, value:)` or `insert(key:, value:)` (pick ONE across all maps!) |
| `std/collections/output_span.al` | `removeAll()` vs every other collection's `clear()` | — | **`clear()`** (uniform across all containers!) |
| `std/collections/array.al` + `deque.al` | `Array`: `append`/`pop`/`popOr`/`asSpan`/`asRawByteSpan` vs `Deque`: `pushBack`/`popBackOr` | — | Uniform collection protocol vocabulary: `count`, `isEmpty`, `first`, `last`, `append`, `pop`, `clear`, **`iter()`** (with `Deque` adding `prepend` / `popFirst` — crystal-clear English!) |

---

### 2.3 Category C — Intrinsics & Fixed-Width Integer Bit-Property Twins (`15` Aliases)

Look at what we found live in `std/core/numeric.al:125-184` and `std/intrinsics/simd.al:286-358`:
- **Good news:** `compiler/sema/intrinsic_registry.al` is ALREADY remarkably clean and collision-free (`0` snake_case duplicates like `reduce_add`, `0` C-style `clz`/`ctz`/`sqrtf` aliases!).
- **Remaining duplicate twins:**
  1. **`std/core/numeric.al:125-184` (`u32`, `u64`, `i32`, `i64` — `12` duplicate properties!):** Every fixed-width integer defines **BOTH** Swift-style verbose names AND BSOTA-11 shorter names doing the exact same single hardware instruction:
     - `leadingZeroBitCount` **AND** `leadingZeros` -> **Consolidate to `leadingZeros`** (crystal-clear full English words, zero cryptic abbreviation, concise at the call site: `mask.leadingZeros`, matches `Bits.leadingZeros64`!).
     - `trailingZeroBitCount` **AND** `trailingZeros` -> **Consolidate to `trailingZeros`** (`mask.trailingZeros`, matches `Bits.trailingZeros64`!).
     - `nonzeroBitCount` **AND** `popcount` -> **Consolidate to `nonzeroBitCount`** (wait — let's apply the user's **readability & legibility** rule carefully in Pass 3: `nonzeroBitCount` is self-documenting to EVERY programmer, whereas `popcount` is hardware jargon, OR `setBitCount` / `popcount` — see Pass 3 comparison!).
  2. **`std/intrinsics/simd.al:353-358`:** `Simd.clmul64(a, b)` is a 1-line alias solely calling `Bits.clmul64(a, b)`. Delete `Simd.clmul64`; keep **`Bits.carrylessMultiply64`** / **`Bits.clmul64`** as the single canonical home (`Bits` already owns all scalar bit ops!).
  3. **`std/core/protocols.al:110`:** `BitMask.popcount(mask)` duplicates `mask.nonzeroBitCount` / `Bits.popcount64(mask)`.
  4. **`std/math/float_math.al:70` vs `Math.sqrt32`:** Clarify the boundary: `Math.sqrt32`/`Math.sqrt64` are hardware IEEE-754 intrinsics, while `FloatMath` owns transcendental functions (`sin`, `cos`, `exp`, `ln`, `pow`, `atan2`) — remove redundant `FloatMath.sqrt` or make `Math` the single unified scalar math namespace (`Math.sqrt`, `Math.sin`, `Math.cos`, `Math.ln`, `Math.exp`)!

---

### 2.4 Category D — CLI Verbs, Flags & Target Aliases (`25` Aliases)

| Group | Redundant Aliases (`al_cli*.al` / `al_build_ext.al` / `al_llvm_link.al`) | Canonical Zero-Alias Form |
|---|---|---|
| **Legacy Flat Verbs (`16`)** | `emit-llvm`, `emit-c`, `build-obj`, `cert-ct`, `cert-llvm`, `cert-asm`, `sarif`, `map`, `show`, `context`, `search`, `deadcode`, `clones`, `leaks`, `bindgen`, `import-c` | `build --emit=llvm\|c\|obj\|bc`, `verify --cert=ct\|llvm\|asm`, `check\|verify --message-format=sarif`, `inspect <map\|show\|context\|search\|deadcode\|clones\|leaks>`, `ffi <bindgen\|import-c>` |
| **Target Name Aliases (`6`)** | `x64` (alias of `x86_64`), `x64-avx512` (alias of `x86_64-avx512`), `i686` (alias of `x86`), `wasm` (alias of `wasm32`), `wasm-component` (alias of `wasm32-component`), `air64` (alias of `metal-air`), `aarch64` (alias of `arm64`) | **One canonical name per target:** `arm64`, `arm64-linux`, `arm64-ios`, `arm64-iossim`, `x86_64`, `x86_64-avx512`, `x86_64-zen4`, `x86_64-zen5`, `x86`, `riscv64`, `riscv64-rvv`, `wasm32`, `wasm32-component`, `metal-air`, `all`, `host` |
| **Duplicate Flags (`4`)** | `--emit-bc` (vs `--emit=bc`), `--cert-ct` (vs `verify --cert=ct`), `--json` (vs `--message-format=json`), `al test --emit-matrix` (vs `al ci --emit-matrix`) | `--emit=bc`, `verify --cert=ct`, `--message-format=json` (keep `--json` ONLY on pure-JSON subcommands `pipeline`/`ci` OR standardize `--format json` everywhere!), `al ci --emit-matrix` |
| **Shorthand `-j` vs `--jobs`** | `-j N`, `--jobs N`, `-j=N`, `--jobs=N` | Keep standard POSIX `-j N` / `--jobs N` (standard universal CLI convention, not alias bloat — drop redundant inline `-j=N`/`--jobs=N` parser branches if not needed, or keep single clean parser). |

---

## Pass 3 — Adversarial Red-Team Challenge & Legibility Stress-Test

Before locking the canonical table, we challenge every proposed consolidation for **zero feature loss**, **zero perf/CT-6 regression**, and **maximum human + AI legibility**:

1. **Challenge 1 — *"Does deleting `(buf: Span<u8>, len: usize)` in `SHA256.hash` / `Base64.encode` / `FDStream.writeAll` lose the ability to hash/encode a prefix of a larger stack buffer?"***
   - **NO!** `al` already has zero-cost, bounds-checked `O(1)` sub-slicing:
     - **Before (2 ways, redundant & error-prone):**
       ```al
       SHA256.hash(buf, len: n, out: &digest)      // or was it SHA256.hashSpan(buf[0..n], out: &digest)?
       BLAKE2b.hash(buf, count: n, out: &digest, digestLength: 32)  // `count:` instead of `len:`!
       ```
     - **After (1 crystal-clear, safe, identical-codegen way):**
       ```al
       SHA256.hash(buf[0..n], into: &digest)
       BLAKE2b.hash(buf[0..n], into: &digest, digestLength: 32)
       ```
   - **LLVM IR & CT-6 check:** `buf[0..n]` constructs `{ ptr, n }` in two registers (zero copy, zero allocation, 100% constant-time when `n` is public, and **eliminates `len > buf.count` out-of-bounds bugs by construction**!).

2. **Challenge 2 — *"On fixed-width integers, should we keep `popcount` or `nonzeroBitCount`?"***
   - **Legibility comparison:**
     - `leadingZeros` and `trailingZeros` are **universally clear, full English words** (`x.leadingZeros`, `x.trailingZeros`) — strictly more readable than `clz`/`ctz` AND cleaner than verbose `leadingZeroBitCount`.
     - Between `popcount` and `nonzeroBitCount`: **`setBitCount`** or **`nonzeroBitCount`** reads as crystal-clear English to every developer (no need to know "population count" hardware etymology), while `Bits.popcount64` exists for low-level intrinsic specs. Keeping **`nonzeroBitCount`** (Swift stdlib standard, already used across `std/core/numeric.al`!) on integers and deleting duplicate `x.popcount` gives 100% readability + Swift familiarity! *(Or if low-level `popcount` is preferred by the user, pick ONE and delete the other — never both!)*

3. **Challenge 3 — *"Does retiring flat CLI verbs (`build-obj`, `emit-llvm`, `cert-ct`) break existing user muscle memory or external scripts?"***
   - **Refinement:** `al` is **pre-1.0** (`0.x`)! Every internal caller is inside `g-cqd/al` (`scripts/`, `docs-site/`, `tests/`). Retiring all 16 flat aliases *before* 1.0 gives `al 1.0` a **razor-sharp, 14-command CLI** (`new`, `build`, `bundle`, `run`, `test`, `check`, `verify`, `lint`, `format`, `fix`, `doc`, `pipeline`, `ci`, `hooks`, `ffi`, `inspect`, `dev`, `lsp`, `guide`) with **zero legacy clutter** to carry for a decade!
   - **Migration discipline:** Migrate `scripts/`, `docs-site/`, and `bindgen --cmake` templates FIRST in one atomic wave, verify `16/16` CI green, THEN delete the flat aliases from `al_cli*.al`!

4. **Challenge 4 — *"Could removing `Simd.clmul64` or `String.pushByte` break third-party code or `GeneralsX`?"***
   - **Check:** All callers are in-repo (`pushByte`: 53 sites across `std/`/`al_tests/`; `Simd.clmul64`: 4 sites in `std/intrinsics/simd.al` & `std/text/json_simd.al`; `isSubsetOf`: 9 sites; `hashSpan`: 10 sites). Updating all in-repo callers in one subatomic wave per subsystem keeps every test 100% green and removes **~1,290 LOC** of dead forwarding boilerplate!

5. **Challenge 5 — *"Readability rule on code formatting (`al format` & stdlib style): compressed one-liners hurt legibility!"***
   - Notice that chasing the 500-line file ceiling occasionally tempts developers to pack `if cond { stmt1; stmt2 }` onto dense single lines. Under **BSOTA-36**, readability wins: split oversized files along cohesive boundaries (or keep each helper <= 25 lines with clean multi-line braces) rather than compressing control flow onto single lines!

---

## Pass 4 — Master Canonical Zero-Alias API Table & Subatomic Execution Plan

### 4.1 Master Canonical Zero-Alias Reference Table (100% Features, 1 Legible Way!)

| Domain | Deleted Aliases (0 Feature Loss) | Single Canonical, Legible API |
|---|---|---|
| **Hashing (`SHA256`, `SHA512`, `BLAKE2b`, `BLAKE2s`, `SipHash`)** | `hashSpan`, `hash384Span`, redundant `len:`/`count:` on `Span<u8>` | `SHA256.hash(_ data: Span<u8>, into out: inout Span<u8>)` · `SHA512.hash(...)` · `SHA512.hash384(...)` · `BLAKE2b.hash(_ data: Span<u8>, into out: inout Span<u8>, digestLength: usize = 64)` · `SipHash.hash(key0:, key1:, _ data: Span<u8>) -> u64` |
| **MAC & Stream Crypto (`HMAC`, `Poly1305`, `ChaCha20`)** | `macSpan`, `verifySpan`, `xorStreamSpan`, redundant `keyLen:`/`msgLen:`/`len:` | `HMACSHA256.mac(key: Span<u8>, _ message: Span<u8>, into out: inout Span<u8>)` · `HMACSHA256.verify(key: Span<u8>, _ message: Span<u8>, tag: Span<u8>) -> bool` · `Poly1305.mac(key: Span<u8>, _ message: Span<u8>, into out: inout Span<u8>)` · `ChaCha20.xorStream(key: Span<u8>, counter: u32, nonce: Span<u8>, _ input: Span<u8>, into out: inout Span<u8>)` |
| **Encoding (`Base64`, `Hex`, `JSON`, `Protobuf`)** | `encodeSpan`, `decodeSpan`, `parseSpan`, redundant `len:`/`length:` | `Base64.encode(_ data: Span<u8>, into out: inout Span<u8>) -> usize` · `Base64.decode(_ text: Span<u8>, into out: inout Span<u8>) throws(EncodingError) -> usize` · `Hex.encode(...)` · `Hex.decode(...)` · `JSON.parse(_ source: Span<u8>, ...)` · `ProtoCodec.getVarint(_ buffer: Span<u8>, field: u32, fallback: u64 = 0) -> u64` |
| **Text (`String`, `Substring`, `StringInterner`, `JSONBitmaskCursor`)** | `pushByte`, `pushString`, `pushU64`, `appendByte`, `appendFixed2`, `fromSpan`/`fromRange`/`fromCString`, `hashSpan`/`lookupSpan`/`internSpan`, `indexSpan` | `String.append(_ byte: u8)` · `appendBytes(_ bytes: Span<u8>)` · `appendCString(_ text: Str)` · `appendU64(_ value: u64)` · `appendFixed(_ value: f64, decimals: u32 = 2)` · `clear()` · `asSpan()` · `Substring(_ bytes: Span<u8>)` · `StringInterner.{hash, lookup, intern}(_ bytes: Span<u8>)` · `JSONBitmaskCursor.indexStructurals(_ source: Span<u8>, into outIdx: inout Span<u32>) -> usize` |
| **Collections (`Array`, `Deque`, `ByteRing`, `Dictionary`, `OrderedSet`, `BTree`, `BitSet256`, `OutputSpan`, `SpanIter`)** | `ByteRing.reset`, `ByteRing.push(..., length:)`, `BitSet256.isSubsetOf`, `OutputSpan.removeAll`, `BTree.insert` (vs `set`), `SpanIter.from` (keep `arr.iter()`) | Universal verb set across ALL collections: **`count`**, **`isEmpty`**, **`first`**, **`last`**, **`append`**, **`pop`**, **`clear`**, **`iter()`** (`Array`/`Span`/`Deque`), **`isSubset(of:)`** (`BitSet256`), **`set(key:, value:)`** (`Dictionary`/`BTree`), `Deque.{prepend, popFirst}` |
| **I/O & Networking (`FDStream`, `File`, `PosixNet`, `UDPSocket`)** | `writeSpan`, redundant `len:`/`length:` on `Span<u8>` | `FDStream.writeAll(fd:, _ data: Span<u8>) -> bool` · `FDStream.writeStdout(_ data: Span<u8>) -> bool` · `File.write(_ data: Span<u8>) throws(IOError) -> i64` · `File.read(into buf: inout Span<u8>) throws(IOError) -> i64` · `PosixNet.send(fd, _ data: Span<u8>) -> i64` · `UDPSocket.sendToLoopback(_ data: Span<u8>, port: u16) throws(UDPError) -> i64` |
| **Integers, Bits & SIMD (`numeric.al`, `std/intrinsics/simd.al`)** | `leadingZeroBitCount`, `trailingZeroBitCount`, `x.popcount` (keep `nonzeroBitCount`), `Simd.clmul64` | `x.leadingZeros`, `x.trailingZeros`, `x.nonzeroBitCount`, `x.byteSwapped` on all integers; `Bits.{leadingZeros, trailingZeros, popcount, byteSwap, rotateLeft, rotateRight, clmul}{32,64}` as single intrinsic home |
| **CLI (`al`)** | `16` flat verbs (`emit-*`, `build-obj`, `cert-*`, `sarif`, `map`, `show`, `context`, `search`, `deadcode`, `clones`, `leaks`, `bindgen`, `import-c`), `6` target aliases (`x64`, `x64-avx512`, `i686`, `wasm`, `wasm-component`, `air64`, `aarch64`), `4` flag aliases (`--emit-bc`, `--cert-ct`, `--json` on diag cmds, `test --emit-matrix`) | One canonical grouped CLI (`build --emit=`, `verify --cert=`, `inspect <subcmd>`, `ffi <bindgen\|import-c>`, `ci <plan\|--emit-matrix>`) + one canonical target name per architecture (`x86_64`, `arm64`, `x86`, `riscv64`, `riscv64-rvv`, `wasm32`, `wasm32-component`, `metal-air`) |

---

### 4.2 Executable Subatomic Consolidation Plan (Zero Feature Loss, Zero Regression)

| Task | Wave | Scope (Disjoint Files) | Aliases Cut | Verification Gate |
|---|---|---|---:|---|
| **`ZAP-1`** | Wave 54 | `std/crypto/{sha256,sha512,blake2b,blake2s,poly1305,hmac,chacha20,siphash}.al` + callers | 10 pairs + 8 `len:`/`count:` | `al test -j 4 std/crypto` + `test_crypto_ct.sh` 100% PASS + 0 Wycheproof regressions! |
| **`ZAP-2`** | Wave 55 | `std/encoding/{base64,json/json,protobuf/codec}.al`, `std/text/{string,substring,interner,json_simd}.al` + callers | 14 aliases | `al test -j 4 std/encoding std/text` + `al doc --verify` 100% PASS! |
| **`ZAP-3`** | Wave 55 | `std/collections/{array,deque,ring,bitset,btree,output_span,iter}.al` + `std/io/{stdio,file}.al` + `std/net/{posix,udp}.al` | 12 aliases + wire `.iter()` | `al test -j 4 std/collections std/io std/net` + `--sanitize=all --check-leaks` 100% PASS! |
| **`ZAP-4`** | Wave 56 | `std/core/numeric.al`, `std/intrinsics/simd.al`, `std/math/float_math.al` | 15 aliases | `al test -j 4 std/core std/intrinsics std/math` + `test_intrinsics_bijection.sh` (`0` phantoms)! |
| **`ZAP-5`** | Wave 56 | `scripts/`, `docs-site/`, `compiler/emit/bindgen_emit.al` (`--cmake`), `compiler/driver/al_cli*.al` | 25 CLI aliases | `scripts/gate.sh` 15/15 + `58/58` DevTools + `16/16` CI ALL-GREEN! |
