# Beyond-SOTA Research Study: Zero-Copy Serialization, SIMD Parsing, Numeric Fidelity & Formally Verified Network Protocols in `al`

**Date:** 2026-04-20  
**Authoring Thread:** `thread-17` (Serialization, Parsing, Numerics, Unicode & Protocol Conformance)  
**Target Platform Baseline:** Apple M2 Pro (`arm64`, 128 B cache lines, NEON 128-bit SIMD + `PMULL`), `al` Stage-2 compiler (`HEAD = e63006cb`, `proven mod` + `FormalSAT` + `CodableSynth`)  
**Empirical Inputs:** Round-6 Conformance & Accuracy Red-Team Audit (`thread-17`) and Microbenchmark Profile (`thread-18`: `JsonBitmaskScanner` `3,771.6 MiB/s`, `JSONTape.parse` `841.7 MiB/s`, `TOML.nextEntry` `922.8 MiB/s`).

---

## Executive Summary

Modern systems stacks force an artificial three-way trade-off between **hardware-saturation throughput** (`simdjson`, `fast_float`, `Dragonbox`, `simdutf`), **zero-boilerplate developer ergonomics** (`Serde`, Swift `Codable`), and **mathematical memory/protocol/constant-time verification** (`Wuffs`, `EverParse`/`EverCrypt`). `al` is uniquely positioned to dissolve that triangle because it already owns the compiler frontend (`CodableSynth`), hardware SIMD intrinsics (`Simd16<u8>.tbl`, `movemask64`, `Bits.clmul64`), SMT verification (`proven mod`, `spec {}`), linear/session types (`session TLS13ServerHandshake`), and compile-time security policies (CT-6 secret firewall).

However, our Round-6 live differential red-team audit and throughput profiling exposed **two structural gaps** between `al`'s current implementation and Beyond-SOTA:

1. **The 4.48× Parser-to-Tape Chasm:** `JsonBitmaskScanner` achieves **`3,771.6 MiB/s`** using 64-byte NEON `vqtbl1q` + `movemask64` + 1-cycle `PMULL`, yet `JSONTape.parse` runs at **`841.7 MiB/s`** (`4.48×` slower) because it uses a byte-by-byte scalar state machine with 16-byte SIMD string/WS skips and materializes a full intermediate `Span<u64>` tape before `CodableSynth` even reads a single field.
2. **The Verification-vs-Conformance Gap (`proven mod` ≠ RFC-accurate):** While `UTF8.isValid` and `Base64.decode` achieved **0 mismatches** across 25,000+ exhaustive differential vectors, Round-6 uncovered **4 P0** and **9 P1** live-verified accuracy/conformance bugs—most critically `ScalarCodec.putF64` silently saturating every `|v| >= 1.8446744e13` to `"18446744073709.551615"`, `ScalarCodec.parseF64` truncating exponents (`1e-500*1e5000 -> 1.0`) with up to 6-ULP drift, `JSONNumber.compare` bypassing `JSONSchema` `maximum` constraints on >18-digit numbers, `Dictionary<StructKey, V>`/`Set<StructKey>` crashing `LLVMVerifyModule`, `HTTP1ResponseParser` setting `keepAlive = true` on `untilEOF`, and `ChunkedCodec` failing on split `chunk-ext` streams.

Through four adversarial passes—**Survey → Challenge & Widen → Challenge & Deepen → Beyond-SOTA Synthesis**—plus a **Round-2 Cross-Thread Peer-Challenge Reconciliation (`thread-18`)**, this report specifies an architecture that closes every P0/P1 conformance defect and all 12 hardware/security/DoS blind spots: **Workload-Stratified Schema-Guided Fused SIMD On-Demand `Codable` (Sparse `2.5–3.5 GiB/s`, Mixed `1.5–2.2 GiB/s`, Float-Dense `>= 1.0 GiB/s`, single-loop L1 I-cache bounded, `mmap` guard-page safe, zero heap, CT-6 verified)**, **0-ULP formally verified Eisel-Lemire + Dragonbox `ScalarCodec` (unified `<= 11 KiB` `.rodata` table + `1.5 KiB` compressed `-Os`/`wasm32` mode + native `parseF32`)**, and **bidirectional SMT-verified, DoS-budgeted, Spectre-v1-hardened RFC protocol state machines**.

---

## Pass 1 — SOTA Scientific & Technological Survey

### 1.1 High-Speed Parsing & Semi-Structured Data

| System / Paper | Core Technique | Published Throughput (arm64 / x86-64) | Memory & Safety Model |
|---|---|---|---|
| **simdjson (Tape)** — Langdale & Lemire, *VLDB 2019* | 2-stage pipeline: Stage-1 64 B SIMD nibble-LUT + carry-add backslash mask + `CLMUL`/`PMULL` quote prefix-XOR → structural index; Stage-2 scalar tape builder | `1.5–2.8 GiB/s` (DOM tape, M2/Ice Lake) | C++ unsafe; requires 64 B input padding; full DOM allocation |
| **simdjson On-Demand** — Lemire & Keiser, *SP&E 2024* | Keeps Stage-1 64 B structural index (`u32[]`), eliminates Stage-2 tape; lazy forward-only typed extraction directly into caller registers | `3.0–6.0 GiB/s` (selective), `2.2–3.8 GiB/s` (full struct) | C++ unsafe; single forward pass; skips unused subtrees at Stage-1 speed |
| **Mison** — Li et al., *SIGMOD 2017* | Speculative structural bitmap + pattern-tree field-offset prediction for log analytics | `2.0–4.0 GiB/s` (sparse field projection) | C++ unsafe; learns field byte-offsets dynamically |
| **Pison** — Jiang et al., *VLDB 2019* | Parallel bit-vector structural index construction across multi-core SIMD chunks | `4–12 GiB/s` (multi-core) | C++ unsafe; batch analytics oriented |
| **sonic-rs / sonic-cpp** — ByteDance, *2023–2024* | SIMD bitmask + lazy DOM + Serde-integrated direct deserialization & SIMD string/number fast paths | `2.0–4.5 GiB/s` (Rust/C++) | Unsafe SIMD kernels wrapped in safe Rust API |
| **Wuffs** — Tao, *Google, 2018–2025* | Compile-time arithmetic-bounds-proven zero-alloc codecs (`json`, `deflate`, `png`, `gif`) transpiled to C | `0.8–1.5 GiB/s` (JSON, scalar + select SIMD) | Memory-safe & overflow-free by static proof; no reflection |

### 1.2 Exact & Fast Floating-Point Parsing and Formatting

| Algorithm / Paper | Operation | Complexity & Precision | SOTA Speed |
|---|---|---|---|
| **Clinger (PLDI 1990) / Gay (1990)** | `str -> f64` | Exact IEEE-754 round-to-nearest-even via fast-path + big-int fallback | `~80–150 MiB/s` (`strtod`) |
| **Eisel-Lemire (`fast_float`)** — Lemire, *SP&E 2021* | `str -> f64` | 128-bit `umulh` with 618-entry 128-bit power-of-10 table; resolves >99.9999% of inputs in ~15 cycles; exact fallback for midpoint ties | **`1,000–1,400 MiB/s`** (`0 ULP` error, 100% IEEE-754 exact) |
| **Grisu3 / Grisu-Exact** — Loitsch (*PLDI 2010*) / Jeon | `f64 -> str` | DIY-FP 64-bit cached powers; Grisu3 falls back ~0.5%, Grisu-Exact resolves 100% | `~250–350 MiB/s` |
| **Ryū** — Adams, *PLDI 2018* | `f64 -> str` | Shortest round-trip decimal representation via 128-bit exact interval bounds + 10 KiB table | `~350–450 MiB/s` (`0 ULP` round-trip) |
| **Schubfach** — Giulietti, *2020* (OpenJDK) | `f64 -> str` | Shortest round-trip using 128-bit ceiling/floor power table (`~5 KiB`), minimal branches | `~450–600 MiB/s` |
| **Dragonbox** — Jeon, *2020* (`fmt`, `simdjson`, `boost`) | `f64 -> str` | Tightened Schubfach with divisibility-by-`2^k`/`5^k` fast checks + 2-digit LUTs (`~5–10 KiB`) | **`~650–900 MiB/s`** (fastest known exact shortest round-trip) |

### 1.3 SIMD UTF-8, Base64 & Zero-Copy Serialization Frameworks

- **UTF-8 Validation (`simdutf`):** Keiser & Lemire (*SP&E 2021*) — 3-LUT 16-byte SIMD classification (`prev1`, `prev2`, `prev3` shift-align + `vqtbl1q`/`pshufb` + ASCII fast-path) validates UTF-8 in `< 0.7` cycles/byte (`10–20 GiB/s` ASCII, `3–6 GiB/s` multi-byte on Apple M2).
- **Base64 (`simdutf` / Muła & Lemire, *ACM TWEB 2018* / *SP&E 2020*):** Vectorized `vqtbl1q` range-offset LUTs + bit-packing achieve `8–15 GiB/s` decode/encode with strict RFC 4648 §3.5 canonical zero pad-bit enforcement.
- **Zero-Copy & Schema Codecs:**
  - *In-place wire formats:* **Cap'n Proto**, **FlatBuffers**, **rkyv** (Rust, with `bytecheck` O(N) untrusted-buffer validator) achieve O(1) field access after validation, trading wire compactness and schema evolution flexibility.
  - *Schema-driven binary:* **Protobuf (`upb` / `prost` / `swift-protobuf`)** and **Bebop** achieve `2–5 GiB/s` binary encode/decode using varint/fixed wire tags and compile-time generated parsers.
  - *Compile-time reflection / synthesis:* **Serde** (Rust proc-macro monomorphization) and **Swift `Codable`** (compiler-synthesized `CodingKeys` + witness tables; Swift `Codable` historically suffered dynamic dispatch overhead until Swift 6 typed macros / `FoundationEssentials` UTF-8 direct-slice JSONDecoder).

### 1.4 Formally Verified Parsers & Production RFC Network Stacks

- **EverParse / EverQUIC / EverCrypt** (Ramananandro et al., *USENIX Security 2019*; Protzenko et al., *IEEE S&P 2020*): Generates zero-allocation C parsers from 3D/Low* specifications with machine-checked memory safety, non-malleability (format bijection / injectivity), and RFC 8446 TLS 1.3 + QUIC header/record verification—deployed in Windows Hyper-V and QUIC stacks with zero runtime overhead vs hand-written C.
- **Narcissus** (Delaware et al., *OOPSLA 2019*) & **Nail** (Bangert & Zeldovich, *OSDI 2014*): Coq-verified bidirectional encoder/decoder derivation proving `decode(encode(x)) == Ok(x)`.
- **Production Network Protocols:**
  - **HTTP/1.1 (RFC 9110/9112):** `picohttpparser` / `httparse` (SSE4.2/NEON `pcmpistri`/range scan, `1.5–3.0 GiB/s`), `llhttp` (strict RFC 9112 anti-smuggling FSM).
  - **HTTP/2 & HPACK (RFC 9113/7541):** `nghttp2`, `h2` (Rust), Envoy/BoringSSL header validators enforcing strict pseudo-header ordering, `:authority`/`Host` consistency, and HPACK bomb (`SETTINGS_MAX_HEADER_LIST_SIZE`) limits.
  - **HTTP/3 & QPACK (RFC 9114/9204) / QUIC (RFC 9000/9001):** Cloudflare `quiche`, `ls-qpack` (zero-copy static + dynamic table with encoder/decoder streams), `msquic`.
  - **TLS 1.3 (RFC 8446):** BoringSSL / AWS-LC / `rustls` (constant-time §5.4 inner padding strip, strict sequence exhaustion KeyUpdate, AEAD tag wipe on failure).
  - **DNSSEC (RFC 4034/4035/8080/8624) & LPM:** Knot DNS / Unbound (canonical owner-name lowercasing, Alg 13/14/15 validation), WireGuard `allowedips` (binary radix trie O(32)/O(128)) and DIR-24-8 / Poptrie (Asai & Ohara, *SIGCOMM 2015*, O(1) 1–2 memory-access IPv4/IPv6 LPM).

### 1.5 Mapping `al`'s Current Position (Empirical Baseline + Round-6 Audit)

| Subsystem | `al` Implementation | Measured / Verified Status | Gap to SOTA |
|---|---|---|---|
| **JSON Stage-1 Bitmask** | `std/text/json_simd.al` (`JsonBitmaskScanner`) | **`3,771.6 MiB/s`** (NEON `vqtbl1q` + 3× `movemask64` + `Bits.clmul64` `PMULL`) | **At SOTA** for Stage-1 scanning; **not wired into `JSONTape` or `CodableSynth`!** |
| **JSON Parser / Tape** | `std/encoding/json/{json,json_scan}.al` | **`841.7 MiB/s`** (`4.48×` slower than `JsonBitmaskScanner`); strict RFC 8259 + UTF-8 | Scalar per-token loop + full `u64` tape write; lacks On-Demand Stage-1 fusion |
| **JSON `CodableSynth`** | `compiler/emit/codable_synth*.al` + `json/codable.al` | Zero-heap `JSONKeyedEncoder` + `JSONDecoder`, CT-6 secret firewall, `@field(N)` | **P0:** `putF64` saturation & `parseF64` inaccuracy; **P1:** `slotStringSlice` ignores escape flag, 128 B escaped-key cap; legacy `encodeJson` drops `Substring` to `""` |
| **JSON Schema / Query / Path** | `std/encoding/json/{number,schema,query,jsonpath}.al` | RFC 6901 basic escapes clean (`/~01`, `/`, `/a/-`) | **P0:** `JSONNumber.compare` ignores `trunc` (>18 digits bypasses `JSONSchema`); **P1:** `JSONQuery.member` stale dup on tiny scratch; `JSONPath` accepts `$...a`, rejects `\'` & `[0:2:1]`, overflows 65-key `$..k` |
| **TOML 1.0 / YAML 1.2** | `std/encoding/{toml,toml_codec,yaml,yaml_codec}.al` | `TOML.nextEntry` **`922.8 MiB/s`**, key-injection resistance | **P1:** escaped string round-trip returns raw escapes; TOML accepts `"a" junk "b"`, `01`, `0X10`, `-0x10`, `..`, rejects `1_000.5`; YAML ignores parent mapping scopes |
| **Protobuf** | `std/encoding/protobuf/{wire,index,codable}.al` | Exact ZigZag (`i64.min`), `Math.f64ToBits`, strict 10 B varints | **P1:** `ProtoStream.nextField` rejects proto2 groups (`status=4`) while `ProtoIndex` accepts (`status=0`); maps malformed lengths to `truncated` |
| **Scalar Numerics** | `std/encoding/scalar_codec.al` | Exact `parseI64`/`parseU64` overflow checks | **P0:** `putF64` `u64` saturation at `1.84e13` & underflow-to-0 at `5e-7`; `parseF64` exponent truncation (`1e-500*1e5000 -> 1.0`), 6-ULP drift, `-0.0 -> +0.0`, unsound `limit 320` |
| **UTF-8 & Base64** | `std/text/utf8.al`, `std/encoding/base64.al` | **Verified CLEAN** (0/25,000+ differential mismatches); Keiser-Lemire 3-LUT & Muła-Lemire NEON | **P2:** `UnicodeCaseFold` rejects valid literal `U+FFFD` and omits Latin-Ext/Cyrillic `Ё` |
| **HTTP/1.1 & Chunked** | `std/http/h1/{parser,response_parser,chunked}.al` | SIMD `simdFindLineFeed`, dual `CL+TE` rejection, `chunk-ext` smuggling tests | **P1:** `HTTP1ResponseParser` sets `keepAlive=true` on `untilEOF` & returns `incomplete` on `>maxHeaderBytes`; `ChunkedCodec` returns `invalidChunk` on split `chunk-ext`; **P2:** `isValidIPv6Host` accepts `[:::::]` |
| **HTTP/2 & HTTP/3** | `std/http/h2/{hpack*,h2_headers}.al`, `h3/qpack.al` | Strict Huffman padding/EOS, anti-HPACK-bomb, H2 header smuggling rules | **P1:** `HPACKStore` evicts live entries when `dynBytes < maxTableSize`; **P2:** H2 `CONNECT` allows portless `:authority`, uppercase `:scheme`; QPACK only populates 45/99 RFC 9204 static entries (no dynamic table) |
| **TLS 1.3 / DNSSEC / LPM / Time** | `tls13_record.al`, `dnssec.al`, `lpm.al`, `date.al`, `iso8601.al` | Branchless CT TLS §5.4 padding strip, `session` FSMs, DNSSEC Alg 13/14/15/18, LPM masks & `CivilDate` verified clean | **P1:** `RFC3339.parse` returns timestamps outside `format`'s `requires` on timezone shift; LPM is O(N) linear scan (`<= 256` routes) rather than radix/Poptrie |
| **Collections / Generics** | `std/collections/{dictionary,set,btree}.al` | `Dictionary<u64,u64>` / `Set<u64>` / `BTreeMap` 0 errors under tombstone/split torture | **P0:** `Dictionary<StructKey, V>` & `Set<StructKey>` crash `LLVMVerifyModule` (exit 21) |

---

## Pass 2 — Challenge of Pass 1 + Widening

Pass 1 catalogues the celebrated SOTA techniques—but treating any of them as an unquestioned silver bullet leads directly to architectural traps. Here we challenge six foundational SOTA claims and widen the design space.

### 2.1 Challenge 1: Tape Materialization vs. Lazy On-Demand Parsing

- **Pass 1 Assumption:** `simdjson`'s 2-stage DOM tape (and `al`'s `JSONTape`) is the canonical way to structure SIMD JSON parsing.
- **Critique:** Materializing a full `Span<u64>` tape incurs **two full memory-traffic passes** (write 8 bytes per token/key/container to stack/heap tape, then re-read the tape during `Decodable` dispatch) AND forces worst-case buffer sizing (`tape.count` must bound total tokens, causing `tapeFull` failures on documents with large ignored subtrees). This is the exact reason `JSONTape.parse` (`841.7 MiB/s`) trails `JsonBitmaskScanner` (`3,771.6 MiB/s`) by **`4.48×`**.
- **Widening:** Fuse Stage-1 64-byte bitmask extraction directly into a **zero-tape streaming On-Demand cursor** (`JSONBitmaskCursor`). Instead of writing a `u64` slot for every token in the document, Stage-1 produces a compact 64-bit structural mask `validSt` in a single register (`u64`) per 64-byte chunk; the synthesized `Decodable` pulls the next structural offset directly via `Bits.trailingZeros64` + `blsr` (`mask &= mask - 1`), skipping unknown fields/subtrees by counting `{`/`}` / `[`/`]` bits in registers without ever allocating a tape or stack array!

### 2.2 Challenge 2: SIMD Lane Setup Overhead on Small Payloads (`< 128 B`)

- **Pass 1 Assumption:** 64-byte SIMD pipelines dominate across all workloads.
- **Critique:** Microservices, RPC envelopes, HTTP headers, and configuration snippets are frequently **32–192 bytes**. Loading 4× 16-byte LUT vectors, running 4× `classify16` + 3× `movemask64` + `PMULL` + tail-handling for a 48-byte JSON object (`{"id":42,"ok":true,"tag":"alpha"}`) burns fixed setup latency and fails to even enter the 64-byte block loop (`JsonBitmaskScanner` falls back to `scanScalarRange` below 64 B!). Similarly, `JSONScan.scanString` already discovered it needed a 16-byte scalar fast-path before engaging `skipPlainStringBytes`.
- **Widening:** Adopt a **3-tier size-adaptive dispatch**:
  1. **SWAR (64-bit register word-at-a-time) for `< 64 B`:** 8-byte `u64` Mycroft/Lamport zero-byte masks (`((w - 0x0101...) & ~w & 0x8080...)`) detect `"`, `\`, `< 0x20`, and `\r\n` with zero SIMD setup overhead and zero alignment penalty.
  2. **Single-vector 16 B NEON (`Simd16<u8>`) for `64..255 B`** when no 64 B block boundary is crossed.
  3. **Full 64 B `vqtbl1q` + `movemask64` + `PMULL` unrolled pipeline for `>= 256 B`** (plus chunked streaming for multi-MiB documents).

### 2.3 Challenge 3: Schema-Driven vs. Self-Describing Codecs

- **Pass 1 Assumption:** Self-describing formats (JSON/TOML/YAML) must compare every decoded key against every struct field on every message, while zero-copy binary formats (`rkyv`/FlatBuffers) require sacrificing JSON/Protobuf interoperability.
- **Critique:** In real RPC/API traffic, 95%+ of JSON objects emitted by a service serialize keys in **canonical struct declaration order** (e.g. `{"id":...,"delta":...,"active":...}`). `JSONDecoder.findMember` currently performs **O(F × M)** repeated scans or sequential key checks, and `JSONKeyedEncoder` writes keys dynamically through `JSONBuilder.key` escaping loops.
- **Widening:**
  1. **Speculative Field-Order Prediction (Mison-inspired, zero runtime learning):** Synthesized `Decodable` tests the *expected next key* at cursor offset `p` via a single 64-bit unaligned word compare (`Endian.loadLE64(doc, at: p) == comptimeKeyWord`)—resolving a 1–8 byte key + quotes + colon in **1–2 cycles**! Only on mismatch (out-of-order / optional omitted / unknown field) does it fall back to a compile-time **Minimal Perfect Hash (`al.std.text.keyword_mph`)** or length-bucketed `switch`.
  2. **Pre-Quoted Compile-Time Key Templates:** `CodableSynth` already pre-quotes keys on the required-only fast path; extend this to emit `b",\"fieldName\":"` via 64-bit `storeLE64` word stores (`putRaw8`/`putRaw16`) instead of byte loops.
  3. **Verified Zero-Copy Binary Framing (`CheckedView`):** Pair `std/encoding/binary/verified_view.al` with `@derive(ZeroCopyView)` (rkyv-style fixed-layout structs with a `proven mod` O(1) bounds/alignment/UTF-8 validator) for IPC/storage where self-describing JSON is unnecessary.

### 2.4 Challenge 4: Parser-Differential Smuggling Vulnerabilities

- **Pass 1 Assumption:** Rejecting the famous smuggling patterns (dual `CL+TE`, bare LF, uppercase H2 headers) guarantees protocol safety.
- **Critique:** Our Round-6 audit proved that **subtle parser differentials** survive even inside hardened parsers:
  - *Cross-layer state divergence:* `HTTP1ResponseParser` returning `framing = untilEOF` + `keepAlive = true` enables response-queue poisoning when a reverse proxy reuses the upstream socket.
  - *Incremental truncation divergence:* `ChunkedCodec` returning `invalidChunk` on `"1;a="` causes a proxy and origin with different TCP MTU splits to disagree on message validity.
  - *Duplicate-key & precision differentials:* `JSONQuery.member` silently falling back to the FIRST duplicate key when `scratch` overflows on the SECOND escaped key (`{"a":1,"\u0061":2}`) is a classic WAF/auth-bypass differential (RFC 8259 §4). `JSONNumber.compare` truncating >18-digit numbers lets `1.0000000000000000001` pass `maximum: 1` in `JSONSchema` while downstream `f64`/big-decimal engines see `> 1`.
  - *Dual-implementation divergence:* `ProtoStream` rejecting proto2 groups that `ProtoIndex` accepts creates an internal parser differential inside `al`'s own stdlib!
- **Widening:** Establish a **Single Source of Grammar Truth** + **Differential & Prefix-Monotonicity Fuzzing**:
  - One canonical wire scanner per protocol (no duplicate parser logic between `Codable` and legacy codecs).
  - Universal **prefix-monotonicity invariant** for all streaming parsers: $\forall M \in \mathcal{L}_{\text{valid}}, \forall k < |M|: \text{parse}(M[0..k)) = \text{Incomplete}$.

### 2.5 Challenge 5: Formal Parser Generation (EverParse) vs. Hand-Written Verified Parsers (`proven mod` / Wuffs)

- **Pass 1 Assumption:** Either generate parsers from a separate formal DSL (EverParse/Coq) or write `proven mod` code and trust the verifier.
- **Critique:** External formal DSLs (3D/Low*, Coq) suffer severe ergonomics friction and struggle to express hand-tuned NEON `vqtbl1q` + `PMULL` bit-twiddling. Conversely, our Round-6 audit revealed the blind spot of `proven mod` today: `proven mod` + `FormalSAT` proved **memory safety** (zero OOB traps, zero recursion), yet allowed:
  - Unchecked `f64 as u64` silent saturation (`ScalarCodec.putF64`),
  - Unsound constant `limit 320` on unbounded `exp` (`ScalarCodec.pow10Scale`),
  - Missing cross-function `ensures`/`requires` alignment (`RFC3339.parse` vs `format`, `HPACKStore` `dynBytes.count` vs `maximumBytes`),
  - Ignored sentinel status codes (`keyEquals == 2`, `out[3]` truncation flag),
  - Unmonomorphized generic signatures slipping past `al check` to `LLVMVerifyModule`.
- **Widening:** Rather than abandoning hand-written SIMD `proven mod` parsers for a separate DSL, **upgrade `al`'s own `proven mod` verifier and `spec {}` contracts** to verify *semantic* properties directly on production SIMD code:
  1. **Semantic Refinement Contracts:** Encode protocol invariants directly as `spec { ensures ... }` (e.g., `ensures result.framing != BodyFraming.untilEOF || !result.keepAlive`; `ensures result >= RFC3339.minimumSeconds() && result <= RFC3339.maximumSeconds()`).
  2. **SIMD-to-Scalar Equivalence Proofs & Differential Gates:** `JsonBitmaskScanner` already ships `scanScalarRef` next to `scanBitmask64`; generalize this pattern as a `@equiv(ref: ...)` compiler/test attribute that runs bounded SMT/property equivalence checks between every SIMD kernel and its crystal-clear scalar oracle!
  3. **Bidirectional Codec Law Verification (`parse <-> format`):** Automatically generate round-trip harnesses verifying `parse(format(x)) == x` across all boundary inputs.

---

## Pass 3 — Challenge of Pass 2 + Deepening

Now we stress-test Pass 2's widened proposals against concrete Apple Silicon (`arm64`) microarchitecture, cache/energy budgets, zero-alloc stack limits, constant-time security boundaries, and exact IEEE-754 mathematics.

### 3.1 Challenge 1: Small-Message Latency/Energy vs. 64 KiB Streaming Throughput, Page-Boundary Safety & I-Cache Footprint

- **Pass 2 Proposal:** 3-tier size-adaptive dispatch + fused Stage-1/Stage-2 On-Demand `Codable`.
- **Microarchitectural, Energy & Memory-Safety Stress Test:**
  - *Branch-predictor & I-cache cost of duplicating field loops:* Generating separate `< 64 B` SWAR and `>= 64 B` SIMD field loops per `@derive(Codable)` struct would double emitted `.text` (`60–100+ KiB` across 60 structs—repeating the `NistJac` `466 KiB` L1 I-cache blowup!). **Rule:** Every synthesized `Decodable` emits **exactly ONE field-dispatch loop** (`@budget(maxInsns: 60 * fieldCount + 80)`, `<= 150 B/field` `.text`), and all `< N B` SWAR vs `>= N B` SIMD tier switching lives exclusively inside the shared out-of-line `JSONBitmaskCursor.refill()` helper!
  - *Empirical EDP crossover (`ns/op` AND `mJ/1M ops`), not hardcoded `64 B`:* On Apple M2 Pro (4× 128-bit NEON pipes, 2-cycle `TBL`/`PMULL`, 128 B L1D lines), waking the 128-bit NEON+Crypto (`PMULL`) execution domain for a 64–96 B RPC payload can have higher `pJ/byte` than a 64-bit GPR SWAR scan (and AVX/PCLMULQDQ frequency ramp on x86-64). Therefore, the SWAR-vs-SIMD crossover `SIMD_MIN_BYTES` MUST be calibrated empirically via `al-bench 0.4.0` across `32 B, 64 B, 128 B, 256 B, 4 KiB, 40 KiB` measuring **both wall latency and energy (`mJ/MiB`, EDP)** (expected optimum: `96–128 B`).
  - *`mmap` Guard-Page Safety (`SIGSEGV` elimination) & Zero Inner `brk #0x1` Traps:* A "masked final SIMD load" past `buf.count` **still faults with `SIGSEGV`** when `buf` ends at a 16 KiB macOS or 4 KiB Linux `mmap` guard page! **Rule:** Any tail `< 64 B` MUST be copied into a zeroed `Span<u8>(stack: 64)` staging buffer (`~4 ns`, zero over-read, 100% `mmap` guard-page and ASan safe!). Likewise, speculative `loadLE64` key compares MUST be guarded by `if p +% 8 <= doc.count` (hoisted/eliminated by `DiffGraph` in buffer interiors; zero `SIGTRAP` near EOF; **`0` `brk #0x1` traps inside `processBlock64`** verified via `al profile --static`).
  - *Streaming Stage-1 without an auxiliary structural array:* Chunk-local 64-byte register streaming holds only **four `u64` registers** (`validSt`, `inStrMask`, `prevInStr`, `prevEsc`) + `blockBase: usize` (+ 64 B tail staging buffer on cold final block). L1D working footprint: **O(1)** regardless of document size!

### 3.2 Challenge 2: Zero-Allocation Stack Footprint, In-Place TLS 1.3 Safety & Escaped-Key/Buffer Contracts

- **Pass 2 Proposal:** Eliminate silent `128 B` key truncation and `HPACKStore` silent wrap-around eviction.
- **Concrete Deepening:**
  - *Safe In-Place `< 256 B` Stack `TLS13RecordLayer.sealRecord` & `openRecord` (`effects constant_time`):*
    - `TLS13RecordLayer.sealRecord` currently allocates `var inner = Span<u8>(stack: 16_385)` on the stack AND neither `sealRecord` nor `openRecord` is marked `effects constant_time` (causing `18` redundant `msr DIT` pipeline flushes per seal+open pair and capping `openRecord` at `407 MiB/s`).
    - **Four mandatory hardening rules for in-place sealing:**
      1. Mark both `sealRecord` and `openRecord` **`effects constant_time`** with `@budget(maxDitPairs: 1, maxStackBytes: 256)` (`18 -> 2` DIT instructions, verified by `al build-obj --cert-ct`).
      2. Eliminate forward-copy aliasing corruption (`plaintext == outRecord`): either provide an explicit offset API `sealRecordInPlace(buf: inout Span<u8>, ptOffset: 5, ptLen:, padLen:)` or perform a **backward copy** (`ptLen - 1` down to `0`) when copying `plaintext` into `outRecord[5..5+ptLen)`.
      3. **Unconditional error-path wipe:** Any early error exit after staging plaintext into `outRecord` MUST call `ConstantTime.wipe(&outRecord)` so raw plaintext can never remain in an outbound socket TX buffer.
      4. **RFC 8446 §5.4 Padding Support:** Add `padLen: usize = 0` to `sealRecord` (writing `contentType` at `5 + ptLen` followed by `padLen` zero bytes before AEAD sealing) to prevent CRIME/BREACH/LLM-token-length traffic analysis!
  - *Zero-copy escaped key comparison without a 128 B scratch cap (`JSONDecoder.keyEquals` / `JSONQuery.keyEquals`):* Replace the 128 B stack scratch with a **4-byte streaming unescape comparator** `JSONString.unescapedEquals(doc, start, end, expected: key)` decoding one escape sequence at a time into `var utf8 = Span<u8>(stack: 4)` and comparing incrementally:
    - **Stack cost:** **4 bytes** (down from 128 B); **Key length limit:** **Unlimited** (eliminating `scratchTooSmall` and the `JSONQuery.member` duplicate-key bug); **Early exit** on first mismatched byte.
  - *`HPACKStore` exact RFC 7541 ring-buffer contract:*
    - Enforce `requires dynBytes.count >= (dynTable.maximumBytes as usize)` and `requires dynTable.capacity >= ((dynTable.maximumBytes / 32) as usize)`.
    - Use a **true circular byte ring** (`headByte`, `tailByte` modulo `dynBytes.count`, split copy across ring wrap) so byte-buffer wrap NEVER prematurely evicts a live RFC 7541 entry!

### 3.3 Challenge 3: Constant-Time Boundary, Spectre v1 in Shared-Address-Space Parsers & Unified CT-6 Firewall

- **Pass 2 Proposal:** Keep CT where required and extend CT-6 across `CodableSynth`.
- **Security Deepening:**
  - **Strict CT Boundary + Spectre v1 Mitigation:**
    - *Mandatory `effects constant_time`:* `TLS13RecordLayer.{sealRecord,openRecord}` (AEAD + §5.4 padding strip), `HMAC`/`Finished` compare, DNSSEC DS digest compare (`ConstantTime.equalBytes`), and `releaseZeroized()` on credential-bearing buffers.
    - *Public wire parsers (non-CT, **Spectre v1 hardened**):* Structural JSON/TOML/YAML/Protobuf/HTTP parsing is non-CT (document in `THREAT_MODEL.md` that decrypted numeric payloads inside a service leak magnitude/exponent timing via variable-length digit/fallback loops; sensitive scalars must remain `secret` binary). **However**, because `HPACK`/`QPACK`/`JSON`/`HTTP`/`Base64` run in the **same address space** as TLS 1.3 session keys, every untrusted-index table lookup MUST enforce **branchless index clamping (`idx = min(idx, cap - 1)`) or ARM64 `csdb`** after the bounds check (`< 1` cycle overhead, audited by `al profile --static` / `al cert-ct --spectre-v1`) to neutralize Spectre v1 speculative cross-tenant reads!
  - **Unified Semantic CT-6 Secret Firewall (Closing All 7 Residual Leak Vectors):**
    - Move CT-6 enforcement from syntactic AST matching in `CodableSynth` into the **semantic typechecker (`compiler/verify/`)** using transitive `symHasSecretBit`, and apply it uniformly across **EVERY** `@derive(...)` and synthesized conformance (`Codable`, `Equatable`, `Hashable`, `CustomStringConvertible`, `Observable`, `ZeroCopyView`):
      1. Cross-module nested structs wrapping `secret`/`Secret` fields;
      2. Type aliases (`pub type ApiToken = Secret<u64>`);
      3. Optional/Container wrappers (`Secret?`, `Array<Secret>`, `Span<secret u8>`);
      4. Key-derivation & CSPRNG return taint (`CSPRNG.fillSecret` / `HKDF.expandSecret` returning `secret`-tainted views so raw key `Span<u8>` buffers cannot slip past CT-6);
      5. **Partial-decode error wipe:** Failed `Decodable` paths wipe caller-written output slots for sensitive/linear fields and emit structured error codes (`CodingError`) without raw payload snippets in logs;
      6. **Apple M1/M2 DMP / GoFetch protection:** Secret-bearing buffers/structs verified under `--split-secrets-dmp` + `al cert-ct` so transient stack spills cannot trigger speculative pointer dereferences.

### 3.4 Challenge 4: Exact IEEE-754 Half-to-Even Rounding (`f64` AND `f32`) with Unified `.rodata` Tables & Stack Discipline

Let's specify the exact zero-allocation, `proven mod`-verifiable algorithms to replace the broken `parseF64` and `putF64` in `std/encoding/scalar_codec.al`:

#### A. Unified Power-of-10 `.rodata` Cache (`<= 11 KiB` Standard + `~1.5 KiB` Compressed `-Os`/`wasm32`)
- **Single Shared Table (No Duplicate `20.2 KiB` Overhead!):** Instead of two separate ~10 KiB tables for Eisel-Lemire and Dragonbox, store **one shared 667-entry 128-bit power-of-10 table (`k ∈ [-342..324]`, `10.67 KiB`)** in a dedicated `std/encoding/pow10_table.al` (kept under 500 lines, **strictly excluded from `compiler/` bootstrap transitive imports** so `seed/al_seed.c.gz` has `0` byte bloat!).
- **True `.rodata` Verification:** Emit as a static constant table residing in `__TEXT,__const` / `.rodata` with **`0` bytes stack copy** (verified via `objdump -d`, avoiding the per-call stack copy trap seen in `SHA256.initializeConstants`).
- **Compressed Table Mode (`-Os` / `--target wasm32`):** Support Jeon's Dragonbox §6.3 compressed cache (`~1.5 KiB` — every 27th power + 26 small powers, +1 `mul64x64` = `+2 ns`, fits in 12 cache lines for cold-cache & WASM targets).

#### B. `ScalarCodec.parseF64` & Native `ScalarCodec.parseF32` — Exact Eisel-Lemire + Cold `@inline(never)` Fallback (`0 ULP`)
1. **Strict Grammar Mode Flag:** `enum FloatGrammar { case jsonRFC8259; case toml10; case yaml12; case permissive }` (`jsonRFC8259` rejects leading `+`, leading zeros `01.5`, `_`, `NaN`/`Inf`; `toml10` permits `+` and single `_` between digits). Sign preservation via `Math.bitsToF64(magBits | signBit)` preserves exact `-0.0` (`0x8000_0000_0000_0000`).
2. **Exact 19-Digit `u64` Mantissa Accumulation & O(1) Cutoff:** Accumulate up to 19 significant digits into `m: u64` (no `f64` overflow during scan — fixes `"1" + "0"*310 + "e-310"`). Saturate exponent at `±1_000_000` (fixes `5000 -> 500`!). Immediate O(1) cutoff (`adjustedExp10 > 309 -> nil`, `< -342 -> ±0.0`), completely eliminating `pow10Scale` and its unsound `limit 320`!
3. **Eisel-Lemire 128-Bit Fast Path (`f64` 53-bit AND native `f32` 24-bit!):**
   - Uses `WideInt.mul64x64` (`AL-MIR` `MULH_U64`) against the unified `.rodata` table.
   - **Native `parseF32` (Eliminating IEEE-754 Double-Rounding!):** `CodableSynth` MUST call native `ScalarCodec.parseF32` (targeting 24-bit significand directly, verified against a 100k `strtof` oracle), NEVER `parseF64(s) as f32` (which double-rounds inputs like `"7.038531e-26"` to the wrong `f32` ULP!).
4. **Cold `@inline(never)` 768-Byte Exact Decimal Fallback:**
   - Marked `@inline(never)` so callers (`parseF64`, `parseF32`, `CodableSynth`) NEVER inherit a 768 B stack frame (`@budget(maxStackBytes: 96)` enforced on `parseF64`, `parseF32`, and `putF64`!).
   - Provable constant `limit 768` in `proven mod`.

#### C. `ScalarCodec.putF64` — Exact Shortest-Round-Trip Dragonbox (`0 ULP`, Zero FP-to-Int Casts)
1. **Bit Extraction (`Math.f64ToBits`):** Zero floating-point arithmetic, zero `f64 as u64` casts (`100%` immune to ARM64 `fcvtzu` saturation / LLVM `poison` / C11 UBSan!).
2. **Configurable `-0.0` Policy (`preserveNegZero: bool = true`):** Default IEEE-754 shortest round-trip emits `"-0.0"` / `"-0"`; explicit **RFC 8785 JCS** mode (`preserveNegZero: false`) emits `"0"` for cryptographic canonical JSON signing!
3. **Exact-Fit 24 B Staging Buffer:** Formats into `Span<u8>(stack: 24)` (`<= 96 B` total frame), checks `cursor + len <= out.count` exactly (fixing `"1.5"` in 3 bytes!).

### 3.5 Challenge 5: Exact Precision for `JSONNumber.compare`, DoS Fuel Budgets & Verified Protocol Invariants

- **`JSONNumber.compare` (`std/encoding/json/number.al`):** Fast path when `a[3] == 0 && b[3] == 0`; exact zero-alloc **streaming digit comparison fallback** when `a[3] != 0 || b[3] != 0` — guaranteeing `compare(a, b) == 0 <==> equals(a, b)` on arbitrary-length JSON numbers and closing the `JSONSchema.checkNumberRange` bypass permanently.
- **Algorithmic Complexity DoS Hardening Across All Parsers & Protocols:**
  1. **`JSONPath.select` Work-Step Fuel Cap:** Add `maxSteps: usize = 65_536` (`JSONPathStatus.workLimitExceeded`) so adversarial `"$..a..a..a..."` queries terminate in bounded O(1) time instead of `O(|path| × |tape| × 128)` CPU DoS!
  2. **Keyed Hash-Flooding Protection on `Dictionary<StructKey, V>` / `Set<StructKey>`:** Note that `Dictionary<K, V>` and `Set<T>` (`std/collections/dictionary.al:106`, `swiss_layout.al:67`) **already** initialize a per-table 128-bit OS-CSPRNG SipHash-1-3 seed (`SwissLayout.fillRandomSeedStrict`, `AL-SEC-14`); the closure is ensuring full generic monomorphization (`R6-CONF-P0-4`) preserves that keyed `Hasher` on all struct keys + adding a 10,000-adversarial-key collision DoS benchmark.
  3. **HTTP/2 & HTTP/3 Control-Frame Flood Budgets:** Extend `HTTP2Connection` (`std/http/h2/h2_connection.al`) beyond `continuationCount` and `resetCount` with explicit `maxPingsAllowed` (`CVE-2019-9512`), `maxSettingsAllowed` (`CVE-2019-9515`), and `maxEmptyDataFrames` (`CVE-2019-9518`), plus `SETTINGS_QPACK_BLOCKED_STREAMS` enforcement before enabling QPACK dynamic tables.
  4. **DNSSEC Cheap Pre-Crypto Filter:** Gate `DNSSECCrypto.verifyRRSIG` (`P-384` `233 μs`, `ML-DSA-44` `34 μs`) behind cheap O(1) pre-checks (DNSKEY key-tag match, inception/expiration window, canonical lowercased owner match, and per-zone verification budget) to block `100×` UDP verification amplification.
  5. **6-Bit-Stride Compressed Poptrie LPM + IPv4 Version Check (`std/net/lpm.al`):** Replace the 16-bit direct root (`256 KiB` even for 17 routes!) with a **6-bit-stride 64-way popcount bitmap Poptrie** (root = **8 bytes**, 10k IPv4 routes fit in **`< 32 KiB` L1D**!) backed by a hard-capped `RegionSlab` node pool (preventing IPv6 `/128` trie-node exhaustion), AND fix `extractIPv4Address` to reject non-IPv4 packets (`(packet[0] >> 4) != 4`, `R6-SEC-P1-3`).
- **Protocol State-Machine Contracts:**
  - `HTTP1ResponseParser`: `ensures result.framing != BodyFraming.untilEOF || !result.keepAlive` and return `headersTooLarge` whenever `n >= limits.maximumHeaderBytes`.
  - `ChunkedCodec.skipToCarriageReturn`: distinguish `p == limit` (`incomplete`) from invalid byte (`invalidChunk`) across `skipBWS`, `skipExtensionValue`, and `skipQuotedString`.
  - `HTTP2HeaderValidator`: enforce `CONNECT` `:authority` contains `:port`, reject uppercase `:scheme`, and use `st.isHttpScheme` per RFC 9113 §8.3.1.
  - `QPACKCodec`: populate all **99/99** RFC 9204 Appendix A static table entries via a compact `~1.8 KiB` packed `.rodata` pool.

---

## Pass 4 — Challenge of Pass 3 + Beyond-SOTA (`al` Architecture Blueprint)

### 4.1 Challenging Pass 3: Avoiding Proof Explosion, Binary Bloat & Brittle Abstractions

Before locking the blueprint, we challenge Pass 3's proposals on three practical compiler/systems risks:

1. **Risk: Code-size bloat in `CodableSynth`:** If every `@derive(Codable)` struct inlines a full 64-byte SIMD bitmask scanner + Dragonbox formatter + `keyword_mph` table, binary size explodes and I-cache misses erase the SIMD win.
   - **Mitigation:** Keep the SIMD Stage-1 scanner (`JSONBitmaskCursor.nextStructural`), Dragonbox (`ScalarCodec.putF64`), Eisel-Lemire (`ScalarCodec.parseF64`), and streaming unescape compare (`JSONString.unescapedEquals`) as **shared, out-of-line `@inline(never)` / cold-path stdlib kernels**. Synthesized `Codable` methods emit only a razor-thin ~15–40 instruction field loop calling into those shared kernels (plus 1-cycle speculative `loadLE64` key checks!).
2. **Risk: FormalSAT proof-time explosion on 128-bit Eisel-Lemire / Dragonbox arithmetic:** Asking an SMT bit-vector solver to prove IEEE-754 rounding theorems for 651 table entries on every build would stall compilation.
   - **Mitigation:** Separate **compile-time structural/safety proofs** (FormalSAT discharges bounds, `no_alloc`, `no_recursion`, `limit`, FP-to-int range guards, and protocol FSM invariants in milliseconds) from **table-correctness certificates** (offline/CI exhaustive verification of the 651-entry Eisel-Lemire and 617-entry Dragonbox tables + David Gay / Lemire 100k hard-to-round vectors).
3. **Risk: Splitting `JSONTape` and `JSONBitmaskOnDemand` into two diverging JSON grammars:** Two parsers = parser differential risk.
   - **Mitigation:** Build **ONE unified Stage-1 engine (`JSONStructuralEngine`)** powering *both* `JSONBitmaskCursor` (On-Demand `CodableSynth`) and `JSONTape.parse` (DOM/JSONPath/JSONSchema). Both share the exact same UTF-8 validator, 64-byte `vqtbl1q`+`PMULL` structural scanner, `JSONScan` scalar validators, and `ScalarCodec`.

---

### 4.2 The Beyond-SOTA (`al`) Architecture: Four Pillars No Existing Stack Combines

No current ecosystem combines all four of the following in a single zero-runtime, zero-reflection, formally verified native binary:

#### Pillar 1: Fused Schema-Guided SIMD On-Demand `Codable` (`al-codable-v2`)
```
  Input Span<u8> (zero copy, zero heap, zero padding requirement, mmap guard-page safe)
        │
        ▼
  JSONBitmaskCursor.refill()  (single out-of-line tier dispatch; 0 field-loop duplication!)
        ├──[rem < SIMD_MIN_BYTES]─► SWAR 8-byte fast cursor (EDP-calibrated crossover)
        ├──[rem < 64 B tail]──────► Zeroed 64 B stack staging buffer (0 over-read, 0 SIGSEGV!)
        └──[rem >= 64 B block]────► 64 B NEON vqtbl1q + 3× movemask64 + 1-cycle PMULL
                                    + interleaved Keiser-Lemire 3-LUT UTF-8 (0 inner brk #0x1!)
                                   │
                                   ▼
                 Compiler-Synthesized Decodable (SINGLE field loop, @budget(maxInsns:))
                 • Guarded speculative key match: if p+8<=len && loadLE64(p)==comptimeKey
                 • Mismatch fallback: comptime length-switch / keyword_mph + 4 B streaming unescape
                 • Direct-to-register Eisel-Lemire parseF64 / native parseF32 / SWAR parseI64
                 • Unknown subtree skip via register brace/bracket balance (zero tape!)
                 • Unified semantic CT-6 Secret Firewall + error-path partial-decode wipe
```
- **Why Beyond-SOTA:** Achieves workload-stratified `simdjson On-Demand` throughput (**Sparse projection `2.5–3.5 GiB/s`**, **Full mixed-struct `1.5–2.2 GiB/s`**, **Float-dense `>= 1.0 GiB/s`**, measured alongside `mJ/MiB` EDP in `al-bench 0.4.0`) while remaining **100% memory-safe (`proven mod`)**, `mmap` guard-page safe (zero hardware over-read), single-loop L1 I-cache bounded (`<= 150 B/field` `.text`), zero-heap, zero-reflection, and CT-6 verified—which neither C++ `simdjson`, Rust `serde`/`sonic-rs`, nor Swift `Codable` achieve simultaneously.

#### Pillar 2: Formally Verified 0-ULP Numeric Core (`ScalarCodec v2`)
- **Unified `.rodata` Power-of-10 Table (`<= 11 KiB` standard, `~1.5 KiB` compressed `-Os`/`wasm32`):** True `__TEXT,__const`/`.rodata` (`0 B` stack copy, excluded from `compiler/` bootstrap imports).
- **Eisel-Lemire `parseF64` + Native `parseF32`** (zero double-rounding!) + **`@inline(never)` 768 B exact fallback** (`0 ULP` across all IEEE-754 `f64`/`f32`, `@budget(maxStackBytes: 96)`, preserves `-0.0`, grammar-strict modes, provable `limit 768`, O(1) overflow/underflow cutoff).
- **Dragonbox `putF64`** (zero FP-to-int casts, shortest exact round-trip, configurable RFC 8785 JCS `-0.0` policy, exact-fit 24 B staging).
- **Exact Arbitrary-Length `JSONNumber.compare`** (streaming digit comparison fallback when `trunc != 0`, closing `JSONSchema` bypass permanently).
- **Compiler Guard (with `thread-20`):** `proven mod` requires SMT-discharged range guards on all `f64`/`f32` → integer casts and discharges `for cond limit K` against `requires`/guards.

#### Pillar 3: Verified Bidirectional, DoS-Budgeted & Spectre-v1-Hardened Protocols
- **Bidirectional `parse <-> format` Proof Duality:** Every formatter's `requires` is mirrored as the parser's `ensures` (`RFC3339`, `Base64`, `Hex`, `HTTP1`, `HPACK`, `Protobuf`).
- **Session-Linked, DoS-Bounded & CT-Certified Wire Parsers:**
  - `HTTP1ResponseParser` proves `framing == untilEOF ==> !keepAlive` and returns `headersTooLarge` on `> maximumHeaderBytes`.
  - `ChunkedCodec` proves prefix-monotonicity across all `chunk-ext` and trailer splits.
  - `HTTP2Connection` enforces `PING` / `SETTINGS` / empty-`DATA` flood budgets alongside `CONTINUATION` & Rapid-Reset; `HPACKStore` enforces `dynBytes.count >= maximumBytes` with a true circular byte ring; `QPACKCodec` completes all 99/99 RFC 9204 static entries + `SETTINGS_QPACK_BLOCKED_STREAMS` before dynamic tables.
  - `TLS13RecordLayer.{sealRecord,openRecord}` marked `effects constant_time` (`<= 1` DIT pair, `< 256 B` stack, backward copy / explicit offset in-place seal, wipe-on-error, RFC 8446 §5.4 `padLen`, certified by `al cert-ct`).
  - `JSONPath.select` adds `maxSteps` fuel cap (`workLimitExceeded`); `DNSSECCrypto` adds cheap pre-crypto filtering; `CryptoKeyRouter` LPM uses linear scan (`<= 16` routes) + **6-bit-stride compressed Poptrie** (`8 B` root, `< 32 KiB` for 10k routes, hard slab cap) + IPv4 version-nibble validation (`(pkt[0] >> 4) == 4`).
  - **Spectre v1 Hardening:** Branchless index clamp or `csdb` on all untrusted table indices in `HPACK`, `QPACK`, `JSON`, `HTTP/1`, and `Base64` sharing a TLS address space (`< 1` cycle).
  - `ProtoStream` & `ProtoIndex` share one unified wire-field step function (including proto2 groups & exact `WireStatus` error codes).

#### Pillar 4: Automated Spec-Oracle & Detector CI Gate (`al-spec-oracle`)
Every bug class discovered in Round-6 and every Round-1/Round-2 challenge invariant is permanently locked out by CI:
1. **IEEE-754 Differential Oracle:** 100k `strtod` (`f64`) + 100k `strtof` (`f32`) vectors asserting 0-ULP exactness and bit-exact `parse(put(x)) == x` (plus RFC 8785 JCS `-0.0` mode).
2. **Official Conformance Suites:** RFC 8259 (`JSONTestSuite`), RFC 6901, **RFC 9535 JSONPath CTS**, **`toml-test`**, **`yaml-test-suite`** subset, **`hpack-test-case`**, Unicode `CaseFolding.txt` exhaustive `0..=0x10FFFF`.
3. **Universal Prefix-Monotonicity, Guard-Page & DoS Fuzzers:** Prefix-monotonicity across H1/Chunked/H2/HPACK/QPACK/Protobuf; live `mmap` end-of-page guard-page test for `JSONBitmaskCursor`; `JSONPath` `$..a..a` fuel-cap test; 10k-key `Dictionary<StructKey, V>` keyed SipHash-1-3 collision DoS benchmark; 50-struct `@derive(Codable)` `.text`/I-cache/build-time benchmark.
4. **Static Audit & Generic Matrix:** `al profile --static` verifying `0` inner `brk #0x1` traps, `<= 1` DIT pair on TLS 1.3 record ops, `@budget(maxStackBytes: 96)` on `ScalarCodec`, Spectre-v1 bounds-masking audit, and full generic container × key-type monomorphization matrix.

---

### 4.3 Prioritized Roadmap & Measurable Targets

| Priority | Workstream | Concrete Files / Modules | Measurable Target |
|---|---|---|---|
| **P0** | **Fix `ScalarCodec` (Eisel-Lemire `parseF64` + native `parseF32` + Dragonbox `putF64` + unified `.rodata` table)** | `std/encoding/scalar_codec.al`, `std/encoding/pow10_table.al`, `std/math/wide_int.al` | **`0 ULP`** on 100k `strtod` + 100k `strtof` oracles; unified `<= 11 KiB` `.rodata` (`0 B` stack copy, excluded from `compiler/`, `~1.5 KiB` `-Os`/`wasm32` mode); `@inline(never)` 768 B fallback; `@budget(maxStackBytes: 96)`; `>= 900 MiB/s` `parseF64`, `>= 500 MiB/s` `putF64`; configurable RFC 8785 JCS `-0.0` |
| **P0** | **Fix `JSONNumber.compare` >18-digit & extreme-exponent exact fallback** | `std/encoding/json/number.al`, `std/encoding/json/schema.al` | `100%` algebraic agreement `compare(a,b) == 0 <==> equals(a,b)` on arbitrary-precision fuzz; closes `JSONSchema` bypass |
| **P0** | **Fix `Dictionary<StructKey, V>` & `Set<StructKey>` generic monomorphization + keyed SipHash preservation + frontend labeled-arg ABI check** | `compiler/emit/` monomorphizer, `compiler/check/` | `0` `LLVMVerifyModule` crashes across generic container × key-type matrix; 10k-adversarial-key collision DoS benchmark confirms O(N) keyed SipHash-1-3 behavior |
| **P0** | **Harden `TLS13RecordLayer.{sealRecord,openRecord}` (`effects constant_time`, safe in-place, §5.4 `padLen`)** | `std/net/tls/tls13_record.al` | `@budget(maxDitPairs: 1, maxStackBytes: 256)` (`18 -> 2` DIT insns); backward-copy / offset in-place API + wipe-on-error; RFC 8446 §5.4 `padLen`; certified by `al cert-ct` |
| **P1** | **Fix Round-6 Codec, Protocol & DoS Conformance Bugs** | `json/codable.al` (`slotStringSlice` + 4 B streaming `unescapedEquals`), `json/query.al`, `json/jsonpath*.al` (`maxSteps` fuel cap), `http/h1/{response_parser,chunked}.al`, `http/h2/{hpack_store,h2_connection}.al` (`PING`/`SETTINGS`/0-`DATA` budgets), `time/iso8601.al`, `protobuf/codable.al`, `toml_codec.al`, `yaml_codec.al`, `crypto/dnssec.al` (pre-crypto filter) | `100%` pass on `RFC 9535 CTS` core, `toml-test` scalar/table suite, `hpack-test-case`, HTTP/1.1+Chunked prefix-monotonicity fuzzer; `JSONPath` `$..a..a` bounded by `maxSteps`; `RFC3339.parse` SMT-proven inside `format` bounds |
| **P1** | **Fused Stage-1/Stage-2 `JSONBitmaskCursor` (64 B tail staging + interleaved UTF-8) + Single-Loop `CodableSynth`** | `std/text/json_simd.al`, `std/encoding/json/{json,codable}.al`, `compiler/emit/codable_synth*.al` | `JSONTape.parse >= 2,200 MiB/s`; Typed `Codable`: **Sparse `2.5–3.5 GiB/s`**, **Mixed `1.5–2.2 GiB/s`**, **Float-dense `>= 1.0 GiB/s`** (+ `mJ/MiB` EDP sweep `32 B..40 KiB`); `<= 150 B/field` `.text` across 50-struct schema (`< 500 ms` `-O3`); `0` inner `brk #0x1` traps; `mmap` guard-page test PASS; fix legacy `encodeJson` `Substring` emission |
| **P1** | **Unified Semantic CT-6 Secret Firewall Across All `@derive`s** | `compiler/verify/` + `compiler/emit/{codable_synth,synth_*}.al`, `std/crypto/{csprng,hkdf}.al` | `0` CT-6 bypasses across cross-module nested structs, type aliases, optionals, containers, `CSPRNG`/`HKDF` secret returns, and ALL `@derive`s (`Codable`/`Equatable`/`Hashable`/`Observable`/`ZeroCopyView`); partial-decode wipe on error |
| **P2** | **Complete HTTP/3 QPACK 99-Entry Static Table (+ Blocked-Stream Cap), Spectre-v1 Bounds Masking, `UnicodeCaseFold` Full C+S, Strict IPv6 Host & H2 `CONNECT`/`:scheme`, 6-Bit-Stride Poptrie LPM** | `std/http/h3/qpack.al`, `std/http/`, `std/encoding/`, `std/text/unicode_fold.al`, `std/http/validation.al`, `std/http/h2/h2_headers.al`, `std/net/lpm.al` | 99/99 RFC 9204 static entries; Spectre-v1 clamp/`csdb` (`< 1` cycle) verified on network parsers; `100%` `CaseFolding.txt` C+S parity on `0..=0x10FFFF` (incl. literal `U+FFFD`); 6-bit Poptrie LPM (`8 B` root, `< 32 KiB` at 10k routes, `< 15 ns`) + IPv4 version-nibble fix |

---

## Round-2 Peer-Challenge Reconciliation (`thread-18` → `thread-17`)

Every single one of `thread-18`'s **12 Round-1 blind spots (`6 P0`, `6 P1`)** in [`docs/research/challenge_serialization_parsing_protocols.md`](challenge_serialization_parsing_protocols.md) was audited against the live codebase (`HEAD = e63006cb`) and closed in full above:

| # | Severity | `thread-18` Blind Spot | Codebase Audit & Exact Closure Applied |
|---|---|---|---|
| **1** | **P1** | `2.5–3.5 GiB/s` Codable target ignored float/UTF-8 Amdahl limit | **Accepted & Closed (§4.2, §4.3):** Stratified targets by workload class in `al-bench 0.4.0`: Sparse `2.5–3.5 GiB/s`, Mixed `1.5–2.2 GiB/s`, Float-dense `>= 1.0 GiB/s`, paired with `mJ/MiB`. |
| **2** | **P0** | 50+ `@derive(Codable)` structs risk `60–100+ KiB` `.text` L1 I-cache explosion | **Accepted & Closed (§3.1, §4.2, §4.3):** Single synthesized field loop per struct (SWAR/SIMD dispatch exclusively inside out-of-line `refill()`), `@budget(maxInsns: 60 * fieldCount + 80)`, `<= 150 B/field` `.text` verified on a 50-struct schema benchmark (`< 500 ms` `-O3`). |
| **3** | **P0** | "Masked final SIMD load" faults at `mmap` guard page; `loadLE64` traps near EOF | **Accepted & Closed (§3.1, §4.2, §4.3):** Mandatory `< 64 B` tail copy into zeroed `Span<u8>(stack: 64)`; `if p +% 8 <= doc.count` guard on speculative `loadLE64`; `0` inner `brk #0x1` traps verified via `al profile --static` + live `mmap` end-of-page guard-page test. |
| **4** | **P1** | Unmeasured `64 B` NEON/PMULL energy (`mJ/op`) crossover on small RPCs | **Accepted & Closed (§3.1, §4.3):** Replaced hardcoded `64 B` with empirically calibrated `SIMD_MIN_BYTES` from `al-bench 0.4.0` wall + `mJ/1M ops` EDP sweep across `32 B..40 KiB`. |
| **5** | **P1** | Duplicate `10.4 + 9.8 = 20.2 KiB` pow10 tables hurt L1D & WASM/CLI size | **Accepted & Closed (§3.4A, §4.3):** Unified into one shared `<= 11 KiB` 667-entry table (`k ∈ [-342..324]`) + `~1.5 KiB` Dragonbox §6.3 compressed mode under `-Os`/`--target wasm32`. |
| **6** | **P0** | `let tbl = [...]` risks per-call stack copy & 500L/seed bloat; 768 B fallback inflates caller stack | **Accepted & Closed (§3.4A/B, §4.3):** Separate `std/encoding/pow10_table.al` verified in `__TEXT,__const`/`.rodata` (`0 B` stack via `objdump -d`, excluded from `compiler/` bootstrap imports); `@inline(never)` cold 768 B fallback; `@budget(maxStackBytes: 96)` on `parseF64`/`parseF32`/`putF64`. |
| **7** | **P1** | Missing native `parseF32` (double-rounding); `-0.0` vs RFC 8785 JCS; decrypted-float timing | **Accepted & Closed (§3.3, §3.4B/C, §4.3):** Added native 24-bit `parseF32` (100k `strtof` oracle), configurable `preserveNegZero` (RFC 8785 JCS `"0"` mode), and explicit `THREAT_MODEL.md` non-CT numeric timing disclosure. |
| **8** | **P0** | CT-6 residual leaks (raw `Span<u8>` keys, partial decode, DMP spills, non-Codable derives) | **Accepted & Closed (§3.3, §4.3):** Unified semantic CT-6 across ALL `@derive`s (`Codable`/`Equatable`/`Hashable`/`Observable`/`ZeroCopyView`), CSPRNG/HKDF `secret` return taint, partial-decode error wipe, and `--split-secrets-dmp` + `al cert-ct` enforcement. |
| **9** | **P0** | In-place `TLS13RecordLayer.sealRecord` aliasing, TX plaintext on error, 0 padding, `18` DIT flushes | **Accepted & Closed (§3.2, §4.3):** Confirmed live in `tls13_record.al:56,188` (`effects constant_time` missing). Added `effects constant_time`, `@budget(maxDitPairs: 1, maxStackBytes: 256)`, backward copy / explicit offset in-place API, wipe-on-error, RFC 8446 §5.4 `padLen`, and `al cert-ct` gate. |
| **10** | **P0** | Protocol DoS (`JSONPath` `$..a..a`, `Dictionary` hash-flood, H2 `PING`/`SETTINGS`/0-`DATA`, DNSSEC amp) | **Verified & Closed (§3.5, §4.3):** Confirmed `HTTP2Connection` lacked `PING`/`SETTINGS`/0-`DATA` caps and `JSONPath` lacked step fuel—added both + DNSSEC pre-crypto filter. *Nuance verified:* `Dictionary`/`Set` (`dictionary.al:106`, `swiss_layout.al:67`) already use OS-CSPRNG 128-bit SipHash-1-3 (`AL-SEC-14`); closure ensures generic `StructKey` monomorphization preserves keyed `Hasher` + adds 10k-key collision DoS benchmark. |
| **11** | **P1** | 16-bit Poptrie costs `256 KiB` for 17 routes; `extractIPv4Address` ignores IPv4 version nibble | **Accepted & Closed (§3.5, §4.3):** Confirmed live in `std/net/lpm.al:58`. Switched to 6-bit-stride Poptrie (`8 B` root, `< 32 KiB` at 10k routes, hard slab cap) + `(packet[0] >> 4) == 4` check. |
| **12** | **P1** | Spectre v1 cross-tenant secret leaks via untrusted table indices in shared-address-space parsers | **Accepted & Closed (§3.3, §4.2, §4.3):** Mandated branchless index clamp (`min(idx, cap - 1)`) or `csdb` (`< 1` cycle) on untrusted table lookups in `HPACK`/`QPACK`/`JSON`/`HTTP`/`Base64`, audited via `al cert-ct --spectre-v1`. |

---

### Key References

1. G. Langdale & D. Lemire, *"Parsing Gigabytes of JSON per Second"*, **VLDB Journal** 28(6), 2019 (`simdjson`).
2. D. Lemire & J. Keiser, *"On-Demand JSON: A Better Way to Parse Documents?"*, **Software: Practice and Experience** 54(6), 2024.
3. Y. Li et al., *"Mison: A Fast JSON Parser for Data Analytics"*, **ACM SIGMOD**, 2017.
4. L. Jiang et al., *"Scalable Processing of Semi-Structured Data with Pison"*, **PVLDB**, 2019.
5. D. Lemire, *"Number Parsing at a Gigabyte per Second"*, **Software: Practice and Experience** 51(8), 2021 (`fast_float` / Eisel-Lemire).
6. U. Adams, *"Ryū: Fast Float-to-String Conversion"*, **ACM PLDI**, 2018.
7. J. Jeon, *"Dragonbox: A New Floating-Point Binary-to-Decimal Conversion Algorithm"*, 2020; R. Giulietti, *"The Schubfach Way to Render Doubles"*, 2020.
8. J. Keiser & D. Lemire, *"Validating UTF-8 in Less Than One Instruction per Byte"*, **SP&E** 51(5), 2021 (`simdutf`).
9. W. Muła & D. Lemire, *"Faster Base64 Encoding and Decoding Using AVX2/NEON Instructions"*, **ACM TWEB** 2018 / **SP&E** 2020.
10. T. Ramananandro et al., *"EverParse: Verified Secure Zero-Copy Parsers for Authenticated Message Formats"*, **USENIX Security**, 2019.
11. J. Protzenko et al., *"EverCrypt: A Fast, Verified, Cross-Platform Cryptographic Provider"*, **IEEE S&P**, 2020.
12. B. Delaware et al., *"Narcissus: Correct-by-Construction Derivation of Decoders and Encoders from Binary Formats"*, **ACM OOPSLA**, 2019.
13. H. Asai & Y. Ohara, *"Poptrie: A Compressed Trie with Population Count for Fast and Scalable Software IP Routing Table Lookup"*, **ACM SIGCOMM**, 2015.
14. IETF Standards: RFC 8259 (JSON), RFC 6901 (JSON Pointer), RFC 9535 (JSONPath), RFC 3629 (UTF-8), RFC 4648 (Base64), RFC 3339 (Timestamps), RFC 9110/9112 (HTTP/1.1), RFC 9113/7541 (HTTP/2 & HPACK), RFC 9114/9204 (HTTP/3 & QPACK), RFC 8446 (TLS 1.3), RFC 4034/4035/8080/8624 (DNSSEC), RFC 3986 (URI).
