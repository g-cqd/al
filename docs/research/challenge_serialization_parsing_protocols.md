# Adversarial Cross-Thread Challenge: `bsota_serialization_parsing_protocols.md`

**Challenge Round:** 1 (Cross-Thread BSOTA Convergence)  
**Target Document:** [`docs/research/bsota_serialization_parsing_protocols.md`](bsota_serialization_parsing_protocols.md) (`thread-17`)  
**Challenger:** `thread-18` (Cryptography, Constant-Time / Microarchitectural Side Channels, Hardware Energy/IPC/I-Cache/Stack Budgets, ARM64/LLVM Codegen)  
**Empirical Anchor:** Live Apple Silicon (`arm64`) measurements & `objdump -d` disassemblies at `HEAD = e63006cb` (Rounds 5 & 6).

---

## Executive Verdict

`thread-17`'s study is strong on conformance breadth and RFC accuracy, and its four pillars (Fused On-Demand `Codable`, 0-ULP Eisel-Lemire + Dragonbox `ScalarCodec`, Bidirectional Protocols, and `al-spec-oracle`) are directionally right. **However, from a hardware-codegen, energy/memory-budget, cryptographic side-channel, and adversarial DoS lens, the study contains 12 material blind spots — including 4 architectural claims that will either fail to hit their stated targets, cause I-cache/energy regressions, leak secrets, or introduce DoS/crash vectors if implemented as currently specified.**

Below is a relentless challenge of all four focus areas, with concrete failure mechanisms, quantitative counter-evidence from `HEAD = e63006cb`, and mandatory **Closure Criteria** required before locking the unified BSOTA roadmap.

---

## Challenge Area 1 — Fused Schema-Guided SIMD On-Demand `Codable` (`2,500–3,500 MiB/s` Target)

### Blind Spot 1.1: The `2.5–3.5 GiB/s` Target Ignores the Reality of Typed Extraction, Escaping & `ScalarCodec` Latency
- **Claim in Study (Pillar 1, §4.3):** Combining `JsonBitmaskScanner` (`3,771.6 MiB/s`) with `CodableSynth` will achieve **`2,500–3,500 MiB/s`** typed struct decode.
- **Adversarial Refutation:**
  1. `JsonBitmaskScanner` achieved `3,771.6 MiB/s` ONLY while computing a trivial 3-instruction FNV/polynomial hash over structural bytes — **zero UTF-8 validation, zero number parsing, zero key matching, zero string unescaping, zero struct writes!**
  2. Look at `thread-17`'s own targets in §4.3: Eisel-Lemire `parseF64` is targeted at `>= 900 MiB/s` (`~18` cycles/float = `~5 ns`/float). On a numeric-heavy JSON payload (e.g., GeoJSON/telemetry with 30% float bytes), **Amdahl's Law caps total decode throughput at `<= 1.4–1.8 GiB/s`** regardless of how fast Stage 1 runs!
  3. Worse, `JsonBitmaskScanner.processBlock64` (`std/text/json_simd.al:159-162`) has a hidden **cliff**: `if (bs & (~inStrMask)) != 0 { scanScalarRange(...) }` AND uses `3× movemask64` + `4× (shl(2)|shl(3)|shl(4))` (`~35` NEON insns/64B). Adding Keiser-Lemire 3-LUT UTF-8 validation (`~18` more NEON insns/64B) into the same 64-byte loop cuts Stage-1 alone from `3.77 GiB/s` to `~2.3–2.6 GiB/s` before a single field is decoded!
  4. **Actual achievable target:** `2.5–3.5 GiB/s` is realistic **only for selective/sparse field projection** (skipping 70%+ of fields) or integer/boolean-heavy objects; full-struct decode with floats & UTF-8 validation will realistically land at **`1.4–2.2 GiB/s`** (still beating Rust `serde_json` by `3–5×` and Swift `JSONDecoder` by `5–10×`!). Claiming `2.5–3.5 GiB/s` unqualified invites credibility failure under `al-bench`.
- **Closure Criterion 1.1:** Split the `al-codable-v2` target into **three explicit workload classes** pinned in `al-bench 0.4.0`: (a) Sparse projection (`2.5–3.5 GiB/s`), (b) Full mixed-struct (`1.5–2.2 GiB/s`), and (c) Float-dense (`>= 1.0 GiB/s`), and report `mJ/MiB` energy alongside `MiB/s`.

### Blind Spot 1.2: Code-Size & L1 I-Cache Explosion Across 50+ `@derive(Codable)` Structs (The `NistJac` Warning!)
- **Claim in Study (§4.1 Risk 1):** Keep Stage-1/Dragonbox/Eisel-Lemire out-of-line so synthesized `Codable` emits "only a razor-thin ~15–40 instruction field loop."
- **Adversarial Refutation:** That estimate is **off by `5–10×`**!
  - In a realistic microservice/API binary with **60 `@derive(Codable)` structs** averaging 10 fields each:
    - Each field emits: speculative `loadLE64` compare + branch to fallback + `keyword_mph` / length-switch arm + `JSONString.unescapedEquals` call + presence bitmask update + typed decode call + error-return epilogue (`~25–40` insns **per field**, NOT per struct = **`250–400` insns per struct** = **`60–100 KiB` of `.text`** across 60 structs!).
    - In Round 6 we literally just saw what happens when `Codable`/crypto synthesis ignores I-cache: `NistJac` blew up `.text` to **`466 KiB`** (`> 7×` Apple Silicon's `64 KiB` P-core L1 I-cache) and pushed `-O3 --whole-program` compile time to **`16.44 seconds`**!
    - Furthermore, `CodableSynth` proposes generating BOTH a `< 64 B` SWAR path AND a `>= 64 B` SIMD path — if the compiler duplicates the field loop per tier, code size doubles again!
- **Closure Criterion 1.2:**
  1. Never duplicate the synthesized field loop for `< 64 B` vs `>= 64 B`: dispatch ONLY inside the shared out-of-line `JSONBitmaskCursor.refill()` helper (so each `Decodable` struct has **one** field-dispatch body).
  2. Enforce `@budget(maxInsns: 60 * fieldCount + 80)` on `CodableSynth` output and add a **50-struct realistic schema compile-time + `.text`-size + L1 I-cache benchmark** (target: `<= 150 B/field` emitted `.text`, `< 500 ms` total `-O3` build).

### Blind Spot 1.3: Page-Boundary Over-Read (SIGSEGV / ASan) & Remaining `brk #0x1` Traps on `loadLE64` + `Simd16<u8>.load`
- **Claim in Study (§2.3, §4.2 Pillar 1):** "requiring **zero 64-byte input padding** (handles tail safely via masked final load)" AND "Speculative in-order key match: `1× loadLE64(doc, at: p)`."
- **Adversarial Refutation (CRITICAL MEMORY SAFETY & PERFORMANCE TRAP!):**
  1. **Unpadded Tail Page Fault:** On ARM64/x86-64, a "masked final SIMD load" (`Simd16<u8>.load` at `base + 48` when `buf.count == 52`) **STILL FAULTS WITH `SIGSEGV`** if `buf` ends at the end of a 16 KiB macOS (or 4 KiB Linux) `mmap` guard page! The ONLY safe way to load a partial tail without padding is either (a) scalar/SWAR tail copy into a 64 B zero-padded stack buffer (`memcpy` of `rem < 64` bytes — `~4 ns`!), OR (b) checking `((ptr + rem) & 4095) <= 4096 - 16` (unsafe & ASan-hostile!). The study says "masked final load" without specifying stack-buffer tail staging — an immediate crash vector on `mmap`-backed JSON files!
  2. **`loadLE64` Speculative Key Bounds Traps (`brk #0x1`):** Round 6's `objdump -d` of `Benchmarks/comprehensive/suite.al` proved that naive `Endian.loadLE64(doc, at: p)` or `buf[o..o+3]` leaves **`brk #0x1` bounds checks inside the hot loop** (`CHACHA` had `64` bounds checks per 64B block; `PROTO` had `49` branches vs C's `18`!) unless `p + 8 <= doc.count` is checked once or discharged by `DiffGraph`/`OctagonPass`! On speculative key matches near the end of a document (`p + 8 > doc.count`), calling `loadLE64` directly will **trap (`SIGTRAP`)** instead of falling back cleanly!
- **Closure Criterion 1.3:**
  1. Mandatorily stage `< 64 B` tails into a zeroed `Span<u8>(stack: 64)` (zero hardware over-read, 100% `mmap`-guard-page & ASan safe!).
  2. Guard speculative `loadLE64` with `if p +% 8 <= doc.count` (which `DiffGraph` hoists/eliminates in the interior of the buffer) AND require **`0` `brk #0x1` traps inside `JSONBitmaskCursor.processBlock64`** verified via `al profile --static` + a live `mmap` end-of-page guard-page regression test!

### Blind Spot 1.4: Small-Message (<128 B) NEON/PMULL Energy (`mJ/op`) Overhead
- **Claim in Study (§3.1):** 2-tier split at `len >= 64` bytes with NEON `vqtbl1q` + `PMULL`.
- **Adversarial Refutation:** On Apple Silicon, waking the 128-bit NEON + Crypto (`PMULL`) execution domain and loading two 16 B LUTs (`loLut`, `hiLut`) for a **64–120 byte** RPC message (1–2 blocks) has higher **energy per byte (`pJ/byte`)** than a 64-bit GPR SWAR loop, and on `x86-64` AVX/PCLMULQDQ incurs frequency-licensing/power ramp overhead. Throughput (`MiB/s`) on a 40 KiB buffer hides the **energy-delay product (`EDP`)** penalty on real 80-byte REST/JSON-RPC payloads!
- **Closure Criterion 1.4:** Measure the exact `SWAR` vs `SIMD64` crossover on **`al-bench 0.4.0` for `32 B`, `64 B`, `128 B`, `256 B`, `4 KiB`, `40 KiB`** using **BOTH wall latency (`ns/op`) AND energy (`mJ/1M ops`)** before hardcoding the `64 B` threshold (likely optimal at `96–128 B` for EDP!).

---

## Challenge Area 2 — Formally Verified 0-ULP `ScalarCodec v2` (Eisel-Lemire + 768 B Fallback + Dragonbox)

### Blind Spot 2.1: `~20.2 KiB` Lookup-Table Cache & `.rodata` Footprint (`10.4 KiB` Eisel-Lemire + `9.8 KiB` Dragonbox)
- **Claim in Study (§3.4):** Ship a `10.4 KiB` 651-entry 128-bit table for Eisel-Lemire (`parseF64`) AND a separate `9.8 KiB` 617-entry 128-bit table for Dragonbox (`putF64`).
- **Adversarial Refutation:**
  1. **Duplicate `~10 KiB` Power-of-10 Tables!** Eisel-Lemire (`k ∈ [-342..308]`) and Dragonbox (`k ∈ [-292..324]`) store **almost the exact same 128-bit powers of 10** (differing only by a 1-ULP rounding/floor vs ceil bit that can be computed or unified into a single `~10.7 KiB` table covering `[-342..324]`, saving `~9.5 KiB` of `.rodata` AND cutting L1 D-cache pressure in half on encode+decode workloads!).
  2. **Cold-Cache Penalty on Small Services:** On an Apple Silicon P-core (128 KiB L1D) or E-core (64 KiB L1D), cold random misses into two disjoint 10 KiB tables cost `~15–30` cycles (`~50–100 pJ`) each, plus inflate **every** small `al` CLI/WASM binary that imports `ScalarCodec` by `+20 KiB` (huge on `wasm32`!).
  3. **Dragonbox Compressed Cache (Jeon 2020 §6.3):** Dragonbox explicitly defines a **compressed table mode** (`~1.2 KiB` — `8×` smaller!) that stores every 27th power of 10 and recovers intermediate powers with 1 extra `mul64x64` (`+2 ns`, fits in `10` cache lines!).
- **Closure Criterion 2.1:** Unify the Eisel-Lemire & Dragonbox power-of-10 cache into **one shared table** (`<= 11 KiB` total, or `~1.5 KiB` compressed mode under `-Os`/`--target wasm32`), and benchmark both hot-cache and cold-cache (`L2`-evicted) `parseF64`/`putF64` latency & energy (`mJ`).

### Blind Spot 2.2: `C11` Bootstrap, Compile-Time & Stack Cost of `651`-Entry `const` Tables & `768 B` Fallback
- **Claim in Study (§3.4):** Put 651-entry `const` 128-bit tables in `std/encoding/scalar_codec.al` and a `768 B` stack decimal fallback.
- **Adversarial Refutation:**
  1. **Check `al`'s `const` Array Lowering!** Today in `al`, `let tbl: Span<u64> = [ ... ]` inside a function often lowers to a **stack copy (`memcpy` / `stp` sequence) on every call** (we literally saw this in `SHA256.initializeConstants` and `NistECTable.loadP384Lo` in Round 5/6!) unless hoisted to a true static `.rodata` global! Copying `10.4 KiB` onto the stack per `parseF64` call would be a `100×` catastrophe — and putting `651 × 2 = 1,302` literal elements in a file violates `al`'s strict **500-line per-file ceiling** AND bloats `seed/al_seed.c.gz` if `ScalarCodec` is transitively imported by `compiler/`!
  2. **768 B Stack Fallback Must Be `@inline(never)` Cold Path:** If `parseF64Fallback` (`var dec = Span<u8>(stack: 768)`) is inlined into `parseF64` (and then into `CodableSynth`), **every** JSON decoder function frame silently grows by `+768 B` even though the fallback executes `< 0.0001%` of the time!
- **Closure Criterion 2.2:**
  1. Verify via `objdump -d` that the power-of-10 table lives in `.rodata` (`__TEXT,__const`) with **zero stack copy (`0` bytes stack)** and stays strictly excluded from `compiler/` bootstrap transitive imports (keeping `seed/al_seed.c.gz` lean).
  2. Mark the 768 B decimal fallback `@inline(never)` + cold path, and enforce `@budget(maxStackBytes: 96)` on `parseF64` and `putF64`!

### Blind Spot 2.3: Edge-Case Traps (`-0.0`, Subnormals, `f32` Double-Rounding!) & Timing Side Channels on Sensitive Numeric Payloads
- **Claim in Study (§3.4):** `0 ULP` across all IEEE-754 `f64` values; JSON parsing is "explicitly non-CT."
- **Adversarial Refutation:**
  1. **`f32` Double-Rounding Bug Not Addressed!** If `CodableSynth` decodes an `f32` field by calling `parseF64(s) as f32`, **IEEE-754 double-rounding occurs** (e.g., `"7.038531e-26"` rounds to the wrong `f32` ULP when parsed as `f64` then narrowed to `f32`!). `ScalarCodec v2` must provide native `parseF32` (Eisel-Lemire targeting 24-bit significand) or reject double-rounding on `f32`!
  2. **JSON `-0.0` vs RFC 8259 / Canonical JSON (RFC 8785 JCS):** Emitting `"-0"` for `-0.0` breaks RFC 8785 (JSON Canonicalization Scheme, used in cryptographic signing!) which mandates `"0"` for `-0.0`, while IEEE-754 round-trip wants `"-0.0"`. The policy must be an explicit flag (`preserveNegZero`), not an implicit guess.
  3. **Numeric Timing Side Channels on Sensitive Financial/Medical/Telemetry Data:** While JSON *structure* is public on unencrypted wire, **inside an encrypted TLS 1.3 tunnel or TEE**, `ScalarCodec`'s fast-path vs 768 B fallback (`18` cycles vs `~400` cycles) and variable-length digit loops leak the magnitude/exponent of parsed floats (e.g., financial amounts, ML model logits/gradients, differential-privacy noise) to co-resident timing/cache observers. The study dismisses CT for all serialization without noting that **numeric magnitude leakage exists when deserializing decrypted payloads inside a service**.
- **Closure Criterion 2.3:** Add native `parseF32` (no double-rounding, verified against `strtof` 100k oracle), make `-0.0` formatting configurable (default IEEE round-trip, RFC 8785 JCS mode emits `"0"`), and explicitly document in `THREAT_MODEL.md` that `ScalarCodec` is non-CT (value-magnitude timing visible to local observers; sensitive scalars must use fixed-width binary or `secret` types barred from `Codable`).

---

## Challenge Area 3 — CT-6 Secret Firewall on `Codable` & In-Place `< 128 B` `TLS13RecordLayer.sealRecord`

### Blind Spot 3.1: Four Bypass Vectors That Still Defeat the Proposed CT-6 Firewall on `Codable`
- **Claim in Study (§3.3):** Move CT-6 secret taint to `compiler/verify/` covering cross-module structs, type aliases, optionals, and containers.
- **Adversarial Refutation:** Even with those 3 holes closed, **four real-world secret leakage vectors remain wide open**:
  1. **Manual `Encodable`/`Decodable` Implementations & Raw Byte Arrays:** A struct holding `var apiKey: Span<u8>` or `let keyBytes: Array<u8>` (not wrapped in `Secret<T>`) bypasses CT-6 completely unless `secret` taint is propagated from key-derivation/CSPRNG return types (`CSPRNG.fillSecret`, `HKDF.expandSecret` returning `secret Span<u8>`)!
  2. **Error Diagnostics & Partial-Decode Buffers:** When `Decodable` fails mid-struct (e.g., invalid field 5 after decoding fields 1–4), partially decoded fields remain unzeroized on the stack, AND error paths (e.g., logging failing JSON snippet or token offset) can leak adjacent sensitive fields in plaintext logs.
  3. **Compiler Temporaries & Register-Allocator Stack Spills (Apple Silicon M1/M2 DMP / GoFetch):** Even when a type is marked `secret`, if any generic serializer or `Span<u8>` copy temporarily copies 64-bit secret words onto `[SP]` or `[X29]`, Apple M1/M2 DMP can speculatively dereference secret bytes that match canonical EL0 addresses unless `--split-secrets-dmp` + `al cert-ct` verify the emitted machine code.
  4. **Transitive `String` / `CustomStringConvertible` / `Debug` / `Hashable` Leakage:** Blocking `Codable` while leaving `Hashable` or string interpolation (`"\(obj)"`) unguarded lets secrets leak straight into hash-table buckets (timing!) or logs. *(Note: `al`'s `Wire.symHasSecretBit()` already covers `Equatable`/`Hashable`/`Codable`, so the semantic firewall MUST remain unified across ALL synthesized conformances — `Equatable`, `Hashable`, `Codable`, `CustomStringConvertible`, `Observable`, and `ZeroCopyView`!)*
- **Closure Criterion 3.1:** Unify the semantic CT-6 firewall across **every** `@derive(...)` and synthesized conformance (`Codable`, `Equatable`, `Hashable`, `Observable`, `ZeroCopyView`), ensure failed `Decodable` paths wipe caller-written output slots if any field is marked sensitive/linear, and add negative compiler fixtures testing cross-module nested structs, type aliases (`type Tok = secret u64`), `Option`/`Array` wrappers, and manual `extend` conformances.

### Blind Spot 3.2: In-Place `< 128 B` `TLS13RecordLayer.sealRecord` Has 4 Concrete Cryptographic & Memory-Safety Hazards!
- **Claim in Study (§3.2, §4.2 Pillar 3):** Encrypt `outRecord[5..5+ptLen+1]` in-place to cut `sealRecord` stack from `16,420 B` to `< 128 B`.
- **Adversarial Refutation (Inspecting `std/net/tls/tls13_record.al:56-103` Directly!):**
  1. **Aliasing Bug (`plaintext` == `outRecord` Overlapping Copy!):** If a caller passes `plaintext` aliasing `outRecord[0..ptLen]` (classic in-place network buffer reuse where caller puts plaintext at offset 0 and wants the 5-byte TLS header prepended at `outRecord[0..5]`), a forward copy `for i in 0..ptLen { outRecord[5 + i] = plaintext[i] }` **CORRUPTS THE PLAINTEXT** (overwriting `plaintext[5..]` before reading it)! It MUST copy backwards (`for step in 0..ptLen` from `ptLen - 1` down to `0`) OR reject overlapping buffers cleanly!
  2. **Temporary Plaintext Exposure in Output Wire Buffer:** Writing plaintext + `contentType` into `outRecord[5..5+ptLen+1]` *before* encrypting means if `AES128GCM.seal` / `ChaCha20Poly1305.seal` traps or returns early on an error, **raw unencrypted plaintext sits in the outbound socket transmit buffer `outRecord`**! If a caller ignores a `0` return or reuses the TX buffer, plaintext leaks onto the wire!
  3. **Missing RFC 8446 §5.4 Random/Configured Padding Support in `sealRecord`:** `openRecord` goes to great lengths to strip RFC 8446 §5.4 inner zero padding branchlessly (`stripInnerPaddingInPlace`), yet `sealRecord` currently emits **zero padding (`innerLen = ptLen + 1`)** — exposing exact application plaintext lengths (CRIME/BREACH/traffic-analysis length oracle for API/LLM token streaming!). Adding optional `padToMultiple` / `padLen` is trivial during in-place sealing and essential for real traffic-analysis resistance.
  4. **Missing `effects constant_time` on `sealRecord` / `openRecord` (`18` Redundant DIT Flushes!):** Round 5 `objdump -d` proved `TLS13RecordLayer.sealRecord` (`6` DIT insns) and `openRecord` (`12` DIT insns) are currently **NOT** marked `effects constant_time`, causing back-to-back `msr DIT, x8; mrs x22, DIT; msr DIT, #0x1` pipeline flushes inside `openRecord` (`407 MiB/s` instead of `~900+ MiB/s`)! AND `openRecord` STILL has a `16,624 B` stack/caller requirement + `AES128GCM.open`/`ChaCha20Poly1305.open` must be verified to wipe `plaintextOut` on auth failure **without** leaking `authOk` via early exit before `stripInnerPaddingInPlace`!
- **Closure Criterion 3.2:**
  1. Mark `sealRecord` and `openRecord` `effects constant_time` (collapsing `18 -> 2` DIT insns, verified via `@budget(maxDitPairs: 1, maxStackBytes: 256)`).
  2. Support safe backward-copy (or explicit non-overlap/offset API `sealRecordInPlace(buf, ptOffset: 5, ptLen:, padLen:)`) AND unconditionally zeroize `outRecord` on any error exit.
  3. Add optional RFC 8446 §5.4 `padLen: usize` parameter to `sealRecord` so callers can hide payload lengths, and verify `al build-obj --cert-ct` CERTIFIES both `sealRecord` and `openRecord`!

---

## Challenge Area 4 — RFC / Protocol FSMs (H1/H2/H3/HPACK/QPACK/DNSSEC/LPM) DoS, Memory & Speculative Side Channels

### Blind Spot 4.1: Algorithmic Complexity DoS Vectors Left Unaddressed in the Study
- **Missing from `thread-17`'s Study:**
  1. **`JSONPath` Quadratic/Exponential Blowup (`$..*..*..*`):** Inspecting `std/encoding/json/jsonpath.al` shows `maxWorkingSet = 128` caps output nodes, which stops memory OOM, **but does NOT bound total AST steps**: a crafted path like `"$..a..a..a..a..a"` (500 bytes = 125 `..a` segments) on a 128-node document executes `O(|path| × |tape| × 128)` = **`~10^7` node visits** per tiny HTTP query (CPU DoS)!
  2. **Hash-Flooding DoS in `Dictionary<StructKey, V>` / `Set<StructKey>` (`Hashable`):** Fixing generic monomorphization (`P0`) without verifying **keyed SipHash / random per-process seed** on `Dictionary`/`Set` leaves every HTTP header map, JSON object map, or routing cache vulnerable to O(N²) collision-flooding CPU DoS from untrusted network keys!
  3. **HTTP/2 & HTTP/3 Slowloris / Control-Frame Floods Beyond `CONTINUATION`:** While `al` caps `CONTINUATION` (`>16`) and Rapid Reset, `std/http/h2/` and `h3/` still need explicit rate/count budgets for: `PING` floods (`CVE-2019-9512`), `SETTINGS` floods (`CVE-2019-9515`), `0`-length `DATA` frame floods (`CVE-2019-9518`), and QPACK dynamic-table blocked-stream pinning (`SETTINGS_QPACK_BLOCKED_STREAMS` when dynamic table is added in P2!).
  4. **DNSSEC Algorithmic Verification Amplification (`Alg 18 ML-DSA` / `P-384`):** Verifying untrusted DNSSEC `RRSIG`s with `ECDSAP384` (`233 μs`) or `ML-DSA-44` (`34 μs`) on unvalidated spoofed UDP packets without a pre-crypto cheap filter (DNSKEY key-tag match, inception/expiration window, canonical owner check, and per-zone signature-verify budget) turns `DNSSECCrypto.verifyRRSIG` into a `100×` CPU amplification vector.
  5. **Poptrie LPM Memory Footprint & Build-Time Cost (P2 Proposal):** Proposing a 16-8-8-bit Poptrie for `CryptoKeyRouter` (`std/net/lpm.al`) omits its memory & DoS profile: a 16-bit root bitmap/direct table costs **`256 KiB` (`65,536 × 4 B`)** even for 17 routes — blowing `phys_footprint` and L2 cache! Worse, on IPv6 (`128` bits), an attacker injecting 10,000 adversarial `/128` routes with shared `/64` prefixes can trigger worst-case trie node explosion unless node pool capacity is bounded (`RegionSlab` / `ObjectPool`).
- **Closure Criterion 4.1:**
  1. Add a strict **total work-step fuel cap** (e.g., `maxSteps: usize = 65_536`) to `JSONPath.select` and `JSONTape` query scans (returns `JSONPathStatus.workLimitExceeded`).
  2. Verify per-process keyed hashing (SipHash-1-3 or rapidhash with CSPRNG seed) on `Dictionary`/`Set` and add a 10,000-adversarial-key collision DoS benchmark.
  3. Add explicit `PING` / `SETTINGS` / empty-`DATA` control-frame flood budgets to `HTTP2Connection` and `QPACK` blocked-stream limits before enabling QPACK dynamic tables.
  4. For `CryptoKeyRouter` LPM, replace the bloated 16-bit direct root with a **compressed 6-bit-stride Poptrie / 64-way popcount bitmap trie** (root = 64 bits = **8 bytes**! 10k IPv4 routes fit in `< 32 KiB` L1D!) with a hard node-slab cap, AND fix `extractIPv4Address` to reject IPv6 (`(pkt[0] >> 4) != 4`, from Round-6 `R6-SEC-P1-3`).

### Blind Spot 4.2: Speculative Execution (Spectre v1) Side Channels in Public Wire Parsers Sharing a Process with Secrets
- **Missing from `thread-17`'s Study:** §3.3 declares JSON/HTTP/HPACK/QPACK/Protobuf parsers "explicitly non-CT" and stops there. **This ignores Spectre v1 (Bounds-Check Bypass)!**
  - In a real TLS 1.3 + HTTP/2 + JSON server written in `al`, the HTTP/2 HPACK decoder and JSON parser run **in the same address space** as the TLS session keys and signing keys!
  - An attacker sending an out-of-bounds `HPACK` static/dynamic index (`idx >= table.count`) or crafted `QPACK` index or `JSON` UTF-8 lookup index can train the branch predictor to mispredict `if idx < table.count`, speculatively reading **secret TLS keys from neighboring heap/stack memory** and leaking them through cache timing — even though the parser itself handles "public" wire bytes!
- **Closure Criterion 4.2:**
  1. For every untrusted-index table lookup in `HPACK`, `QPACK`, `JSON`, `HTTP/1`, and `Base64`, enforce **branchless index clamping (`idx = min(idx, cap - 1)` or `csdb` after bounds check)** — costing `< 1` cycle (`0.3%` overhead) while neutralizing Spectre v1 cross-tenant secret reads inside multi-tenant TLS/HTTP servers!
  2. Add a Spectre-v1 bounds-masking audit check to `al profile --static` / `al cert-ct --spectre-v1` on network-facing parsers (`std/http/`, `std/encoding/`, `std/net/`).

---

## Summary Matrix: All 12 Blind Spots & Required Convergence Closures

| # | Area | Severity | Blind Spot in `bsota_serialization_parsing_protocols.md` | Required Closure Criterion |
|---|---|---|---|---|
| **1** | Codable SIMD | **P1** | `2.5–3.5 GiB/s` target ignores float/UTF-8 Amdahl limit (`JsonBitmaskScanner` did no decode) | Split targets: Sparse `2.5–3.5`, Mixed `1.5–2.2`, Float-dense `>= 1.0 GiB/s` + `mJ/MiB` |
| **2** | Codable I-Cache | **P0** | 50+ `@derive(Codable)` structs risk `60–100+ KiB` `.text` blowup (like `NistJac` `466 KiB`) | Single field loop (tier dispatch inside `refill()` only) + `@budget(maxInsns:)` + 50-struct benchmark |
| **3** | Memory Safety | **P0** | "Masked final SIMD load" faults on `mmap` page boundary; speculative `loadLE64` traps near EOF | Stack-stage `< 64 B` tail into zeroed 64 B buffer; guard `p + 8 <= count`; `0` inner `brk` + `mmap` guard-page test |
| **4** | Small-Msg Energy | **P1** | `64 B` SIMD crossover unmeasured for NEON/PMULL energy (`mJ/op`) on 64–128 B RPCs | Sweep `32 B..40 KiB` with `al-bench 0.4.0` (wall + `mJ`) to set optimal EDP crossover |
| **5** | ScalarCodec Cache | **P1** | Duplicate `10.4 + 9.8 = 20.2 KiB` pow10 tables hurt L1D & WASM/CLI binary size | Unify into 1 table (`<= 11 KiB`, plus `~1.5 KiB` compressed mode for `-Os`/`wasm32`) |
| **6** | ScalarCodec ABI | **P0** | `let tbl = [...]` risks per-call stack copy & 500L/seed bloat; 768 B fallback inflates caller stack | True `.rodata` table (`0 B` stack, excluded from `compiler/`), `@inline(never)` fallback, `@budget(maxStackBytes: 96)` |
| **7** | ScalarCodec Math/CT | **P1** | Missing native `parseF32` (double-rounding bug); `-0.0` vs RFC 8785 JCS ambiguity; decrypted-float timing | Add native `parseF32` (100k `strtof` oracle), configurable JCS `-0.0`, document non-CT numeric timing |
| **8** | CT-6 Firewall | **P0** | Raw `Span<u8>` keys, partial-decode stack remnants, DMP spills, and non-Codable derives can still leak | Unify semantic CT-6 across ALL `@derive`s + CSPRNG/HKDF `secret` returns + wipe partial decode on error |
| **9** | TLS 1.3 In-Place | **P0** | In-place `sealRecord` risks overlap corruption, plaintext-in-TX-buffer on error, 0 padding, & `18` DIT flushes | Mark `sealRecord`/`openRecord` `effects constant_time` (`<= 1` DIT pair), backward copy / explicit offset, wipe on error, add §5.4 `padLen`, pass `al cert-ct` |
| **10** | Protocol DoS | **P0** | `JSONPath` `$..a..a` CPU DoS, unseeded `Dictionary` hash-flood, H2 `PING`/`SETTINGS`/0-`DATA` floods, DNSSEC verify amp | Add `JSONPath` `maxSteps` fuel cap, keyed SipHash/rapidhash in `Dictionary`, H2 control-frame budgets, DNSSEC cheap pre-filter |
| **11** | LPM Memory/Bug | **P1** | 16-bit Poptrie root costs `256 KiB` for 17 routes; `extractIPv4Address` accepts IPv6 (`0x60`) | Use 6-bit-stride Poptrie (`8 B` root, `< 32 KiB` for 10k routes) with slab cap + fix IPv4 version nibble check |
| **12** | Spectre v1 Parsers | **P1** | Untrusted `HPACK`/`QPACK`/`JSON` table indices in shared TLS address space can speculatively leak keys | Branchless index clamp or `csdb` on untrusted table lookups (`< 1` cycle) + Spectre-v1 static audit |
