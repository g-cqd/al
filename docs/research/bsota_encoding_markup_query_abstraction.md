# BSOTA-50 (`t966`): Unified `std/encoding/` & `std/text/markup/` Query, Navigation & Manipulation Abstraction Layer

> **Status:** `t966` Complete (`4p-bSOTA` Standard Library Architecture & Security Research Study)
> **Scope:** Unifying structured-data & markup querying, RFC 6901 pointer navigation, safe linear-time RFC 9535 path selection, and RFC 6902 / surgical span manipulation across `al.std.encoding.*` (`JSON`, `Plist`, `TOML`, `YAML`, `KDL`, `Protobuf`, `CSV`, `Binary`) and `al.std.text.markup.*` (`XML`, `HTML`, `SVG`) with **zero universal wrapper DOM, zero hidden heap allocations, and formal DoS/injection guarantees**.

---

## Executive Summary

A live audit of `/Users/gc/Developer/al/std/encoding/` and `/Users/gc/Developer/al/std/text/markup/` (`19,955` LOC across `68` files) revealed **six independent, incompatible data-access models** with duplicated path/query logic and inconsistent semantics:

- **JSON (`5,021` LOC)** has the richest zero-alloc query stack (`JSONTape` via `std/core/tape.al`, RFC 6901 `JSONQuery.pointer`, RFC 9535 `JSONPath.select`, RFC 6902/7396 `JSONPatch`), but it is **hardwired to `JSONTape`** and unusable for Plist, XML/HTML, TOML, or YAML.
- **Plist (`2,462` LOC)** has an excellent flat SoA mutable `linear struct PlistDocument`, but its `lookupPath(b"A/B")` lacks **RFC 6901 `~1`/`~0` escaping** and **cannot traverse array indices** (e.g. `/ProgramArguments/0`).
- **Markup (`3,519` LOC)** has a flat `8 * u32` arena `MarkupTree` + `MarkupDocument`, but offers **zero path/selector queries** and **zero DOM mutation**.
- **TOML / YAML / KDL / FrontMatter (`2,026` LOC)** are stateless streaming line/item tokenizers with **no unified key-path query** and **no comment-preserving mutation** (`al.toml` / config patching requires manual ad-hoc loops).

**Recommended Architecture (Option C + Shared Verified Path/Patch Engine — Zero Wrapper Bloat!):**
Reject a heavy universal `ValueDocument` AST (which forces double-parsing, heap churn, and lossy impedance mismatch between XML attributes/mixed text, Plist `UID`/`Date`/`Data`, and JSON). Instead, introduce a **3-layer zero-alias static-dispatch stack (`~1,100` LOC total across `4` `proven mod` files):**

1. **6-Method Static-Dispatch Protocol `StructuredView` (`al.std.encoding.view`):** Zero-overhead monomorphized read interface (`rootNode`, `nodeKind`, `childByKey`, `childAt`, `childCount`, `copyScalar`) implemented directly by existing native representations (`JSONTapeView`, `PlistDocument`, `MarkupTreeView`, `ConfigScanView`) — **zero format conversion, `effects no_alloc, no_recursion` compatible**.
2. **One Shared RFC 6901 Pointer + Bounded Linear-Time RFC 9535 Query Engine (`al.std.encoding.pointer` + `al.std.encoding.query`):** Evaluates RFC 6901 pointers (`/a/b~1c/0`, `/html/body/div/0/@href`) and bounded RFC 9535 selectors (`$.store.book[*].author`, `$..ProgramArguments[0]`) uniformly over *any* `V: StructuredView`, with **visited `(step, node)` bitset deduplication** guaranteeing $O(\text{steps} \times N)$ worst-case time (zero `$..a..a..a` exponential blowup, `CWE-400`) and parameterized `QueryStep` builders (zero `CWE-643` injection!).
3. **Dual Manipulation Path (`StructuredMut` + Surgical `SpanPatch`):** In-memory structural mutation (`RFC 6902` `add`/`remove`/`replace`/`move`/`copy`/`test`) over mutable SoA documents (`PlistDocument`, future `JSONDocument`), paired with a tiny `< 120`-LOC **`SpanPatch` byte-range splicer** giving Rust `toml_edit`-style comment- and whitespace-preserving edits on `al.toml` / XML / JSON without building a heavy CST!

---

## Pass 1 — Live Inventory of `al/std/encoding/` & `al/std/text/markup/` + Primary External Standards

### 1.1 Empirical Inventory (`19,955` LOC across `68` files)

| Subsystem | Files / LOC | Storage Model | Existing Query API | Existing Mutation / Write API | Alloc Profile | Key Gaps |
|---|---:|---|---|---|---|---|
| **`std/encoding/json/`** | 17 / `5,021` | `u64` `TapeSlot` (`std/core/tape.al`) + raw `Span<u8>` | `JSONQuery.pointer` (RFC 6901), `JSONPath.select` (RFC 9535 subset) | `JSONPatch` (RFC 6902 `test` + RFC 7396 Merge), `JSONWriter`, `JSONEncoder` | `no_alloc` (caller stack tape) | Query/Path/Patch locked to `JSONTape`; `JSONPath` working set capped at `128` without visited dedup |
| **`std/encoding/plist/`** | 9 / `2,462` | Flat SoA `linear struct PlistDocument` (`nodeMeta`/`nodePayload` + intrusive `dictKeys`/`dictVals`/`dictNext` + `String` arena) | `lookup`, `lookupPath(b"A/B")`, `arrayItemAt` | In-place `set*`, `removeKey`, `arrayAppend*`, `toXml`, `toBinary`, `toOpenStep` | Contiguous SoA arenas (0 per-node allocs) | `lookupPath` lacks `~1`/`~0` escape handling & array indexing; no wildcard/descendant query |
| **`std/text/markup/`** | 12 / `3,519` | `MarkupDocument` (`u64` tape) + `MarkupTree` (`8 * u32` flat arena, HTML/SVG/MathML namespaces) | `findAttributeValue`, `nextPreorder`, `HTMLExtractor` | `XMLWriter` streaming serializer | Contiguous linear arenas | Zero path/CSS/XPath-like selector query; zero in-place element/attr editing |
| **`std/encoding/{toml,yaml,kdl,front_matter}`** | 7 / `2,221` | Stateless line/item scanners (`TOMLEntry`, `YAMLEntry`, `KDLItem`) + `ConfigScalarEmit` | Manual caller loops only | Streaming write-only `TOMLEncoder` / `YAMLEncoder` | `no_alloc` | No path lookup (`/package/name`); no comment-preserving edit |
| **`std/encoding/protobuf/`** | 12 / `3,383` | Wire field scanner + `ProtoIndex` + `ProtoCodable` | Field-number lookup | `ProtoEncoder` + `ProtoJson` | `no_alloc` | Schema-driven by numeric tags (distinct from string-keyed formats) |
| **`std/encoding/{csv,binary,base64,codable,...}`** | 11 / `3,349` | `VerifiedView` / streaming `CSV` / `Codable` umbrella | Column/field index | `BinaryViewWriter` | `no_alloc` | `Codable` covers compile-time structs; lacks dynamic untyped path query |

### 1.2 Primary External Standards & SOTA Systems Cited

1. **IETF RFC 9535 (*JSONPath: Query Expressions for JSON*, Feb 2024):**
   - Formalizes `$` root, `@` current node, child segments `[<selectors>]`, descendant segments `..[<selectors>]`, name/wildcard/index/slice (`start:end:step` with I-JSON `[-(2^53)+1, (2^53)-1]` exact integers) / filter (`?`) selectors, and **Normalized Paths** (`$['a']['b'][0]`).
   - **RFC 9535 §2.1 & §4 (Security Considerations):** Well-formedness and validity MUST be checked independently of input data; implementations MUST NOT silently overflow and MUST defend against resource exhaustion on descendant (`..`) and filter expressions.
2. **IETF RFC 6901 (*JSON Pointer*, Apr 2013):**
   - Minimal, unambiguous singular path syntax: `""` (root) or `*( "/" reference-token )`.
   - **Normative §4 Escape Order:** Decode `~1` → `/` **BEFORE** `~0` → `~` (so `~01` decodes to `~1`, never `/`).
   - **Normative §4 Array Index ABNF:** `array-index = "0" / (%x31-39 *(%x30-39))` (leading zeros like `01` MUST fail) or `"-"` (append sentinel).
   - **Normative §8 Security:** Reference tokens may contain `U+0000` NUL; implementations using length-prefixed `Span<u8>` avoid C-string truncation bugs automatically.
3. **IETF RFC 6902 (*JSON Patch*, Apr 2013):**
   - Atomic 6-operation mutation algebra (`add`, `remove`, `replace`, `move`, `copy`, `test`) addressed by RFC 6901 pointers.
   - **Normative §4.4 Cycle Guard:** `move` MUST fail if `from` is a proper prefix of `path` (cannot move a node into its own descendant!).
   - **Normative §5 Atomicity:** If any operation in a patch sequence fails (including `test`), the entire patch MUST leave the document unchanged (or return an error before commit).
4. **`simdjson` On-Demand Design (Lemire & Keiser):**
   - Proves why **type-directed, zero-DOM access** (`getInt()`, `getString()`, `getBool()`) eliminates *type blindness* branch mispredictions and cuts memory by `5×–10×` compared to eager universal DOM trees.
   - Confirms the **two-tier split**: use `Codable` / On-Demand cursors for known-schema hot paths, and flat SoA tapes/documents when random-access navigation or mutation is required.
5. **Go `gjson` / `sjson` & Rust `toml_edit`:**
   - `gjson` achieves **`0 B/op`, `0 allocs/op`, `~202 ns/op`** path lookups directly over raw bytes by keeping path resolution stateless and typed.
   - `toml_edit` demonstrates why config files (`al.toml`, `LaunchAgent.plist`, `.pbxproj`) benefit from **preserving user comments, indentation, and key ordering** during surgical updates — achievable cleanly in `al` via **source-byte-span splicing (`SpanPatch`)** without a multi-thousand-line CST!
6. **MITRE CWE-643 (*XPath / Query Injection*, v5.1) & CWE-400 (*Algorithmic Complexity DoS*):**
   - Interpolating untrusted strings into query syntax (`"//users/user[login='" + input + "']"`) allows predicate hijacking. Parameterized step builders and RFC 6901 token escaping structurally eliminate query injection by separating data plane from control plane.

---

## Pass 2 — 4p Architectural Evaluation (Comparing A, B, and C)

### 2.1 Honest Head-to-Head Comparison

| Evaluation Criterion | Option A: Standalone Static `DataPointer` Helpers Only | Option B: Canonical Universal `ValueDocument` SoA Bridge | Option C (Recommended): **6-Method `StructuredView` Protocol + Shared Verified Pointer/Query/Patch Engine + `SpanPatch`** |
|---|---|---|---|
| **Zero-Alias / Zero-Wrapper Discipline** | High, but duplicates traversal per format | **FAILS:** adds a 4th universal DOM type duplicating `JSONTape`, `PlistDocument`, and `MarkupTree`! | **PASSES 100%:** zero new DOM wrapper types; native formats conform directly via monomorphized protocol |
| **Allocation & Speed (`simdjson` / `gjson` parity)** | Zero alloc on JSON, ad-hoc elsewhere | **FAILS:** double-parses & copies entire input into universal arena even to read 1 key | **PASSES 100%:** `0` heap allocs on `JSONTapeView` & `ConfigScanView`; `0` extra copies on `PlistDocument` & `MarkupTree` |
| **Format Fidelity (No Lossy Impedance Mismatch)** | Format-native | **FAILS:** XML mixed text + attributes + namespaces, Plist `UID`/`Date`/`Data`, TOML comments all lose fidelity | **PASSES 100%:** each format keeps its exact native semantics (`@attr` for XML/HTML, `UID`/`Date` for Plist, raw slices for JSON) |
| **Cross-Format Code Reuse** | Low (every format re-implements RFC 6901/9535/6902) | High | **MAXIMAL:** ONE RFC 6901 pointer resolver, ONE bounded linear-time RFC 9535 query evaluator, ONE RFC 6902 patcher, ONE `SpanPatch` splicer shared by all formats! |
| **Formal Verification (`proven mod`, `no_alloc`, `no_recursion`)** | Partial | Hard (`ValueDocument` requires heap `Array`s everywhere) | **100% `proven mod`:** read-only `StructuredView` + `DataPointer` + `DataQuery` remain strictly `effects no_alloc, no_recursion`! |

### 2.2 Adversarial Self-Critique of Option C (`CH-1` through `CH-6`)

| ID | Adversarial Risk | Concrete Failure Mode | Structural Mitigation in Option C |
|---|---|---|---|
| **CH-1** | **Exponential Descendant Blowup (`CWE-400`)** | Query `$..a..a..a..a` over a 1,000-node tree with 5 levels of `..` causes $O(N^k)$ duplicate visits in naive recursive-descent evaluators (`JSONPath` today limits `maxWorkingSet = 128`, overflowing prematurely on wide trees without deduplicating!). | Maintain a compact **caller-owned/stack visited bitset** (`visited[(nodeIdx >> 6)] & (1 << (nodeIdx & 63))`) per descendant step — each node enters the next step's working set **at most once**, guaranteeing strict **`O(steps × N)` worst-case time**! |
| **CH-2** | **Query Injection (`CWE-643`)** | Caller builds `"/EnvironmentVariables/" + userKey` where `userKey` contains `"../"` or `"/PATH"` or `~1`! | Provide **`DataPointer.escapeToken(raw, &out)`** (`~` → `~0`, `/` → `~1`) AND a **typed step-slice API `DataPointer.resolveSteps(view, steps: Span<PathStep>)`** so untrusted keys NEVER undergo delimiter parsing! |
| **CH-3** | **XML/HTML Element vs. Attribute Ambiguity** | XML elements have *both* attributes (`<a href="...">`) and repeated child elements (`<li>1</li><li>2</li>`), whereas JSON/Plist maps have unique string keys. | Clean, unambiguous convention in `MarkupTreeView`: `childByKey(el, b"@href")` resolves attribute `"href"` (zero collision with valid XML element names, which cannot start with `'@'` per XML 1.0 `NameStartChar`!), `childByKey(el, b"body")` resolves the first child `<body ...>`, and `childAt(el, i)` resolves the `i`-th child node (`i`-th element or text)! |
| **CH-4** | **TOML/YAML Streaming vs. Random-Access `u32` Node IDs** | `TOML.nextEntry` and `YAML.nextEntry` are stateless line scanners with no node table — how can they implement `StructuredView` without allocating a DOM? | For stateless config formats (`TOML`, `YAML`), `ConfigView` uses the **byte offset in the source buffer (`u32`)** as the `nodeId` (`0` = root)! `childByKey` scans matching `[section]` / `key = val` spans in $O(\text{bytes})$ with **`0` heap allocations** (identical to `gjson`!). For repeated queries on huge configs, callers can optionally build a flat `TapeSlot` index once (`std/core/tape.al`). |
| **CH-5** | **RFC 6901 Duplicate-Key Differential (`CWE-436`)** | RFC 6901 §4 leaves duplicate object keys undefined, while Apple CoreFoundation (Plist) and `JSONQuery` use **last-wins** (and strict security audits want duplicate-key rejection). | Mandate **last-wins** as the canonical `childByKey` contract across every `StructuredView` conformance (`JSONTapeView`, `PlistDocument`, `ConfigView`), matching `JSONQuery` and `plutil` — eliminating cross-format parser differentials! |
| **CH-6** | **Atomicity of RFC 6902 Patch Sequences** | RFC 6902 §5 requires that a failed `test` or `remove` at op #4 leaves the document unchanged. Mutating in-place breaks atomicity! | Two-phase `DataPatch.apply`: Phase 1 validates every op syntax, checks `from` is not a proper prefix of `path` (RFC 6902 §4.4), and verifies every `test` / target existence before Phase 2 commits mutations (or operates on a transactional journal / clone for `PlistDocument`)! |

---

## Pass 3 — Concrete Zero-Alias API & Security Specification

### 3.1 Core Protocols (`al.std.encoding.view`, `~140` LOC, `proven mod`, `no_alloc`)

```al
proven mod al.std.encoding.view

/// Unified scalar/container discriminator shared across JSON, Plist, XML/HTML, TOML, YAML, and KDL.
pub enum DataKind: u8 {
    case none = 0       // absent / invalid node sentinel
    case null = 1       // JSON null / Plist CFNull
    case bool = 2       // true / false
    case int = 3        // signed 64-bit integer
    case uint = 4       // unsigned 64-bit integer (Plist 0x14, large JSON u64)
    case float = 5      // IEEE-754 f64
    case string = 6     // UTF-8 text scalar / XML attribute or text node
    case bytes = 7      // raw binary (Plist <data> / OpenStep <hex>)
    case date = 8       // timestamp (Plist Apple epoch / TOML datetime)
    case array = 9      // indexed sequence (JSON array, Plist array/set, TOML array)
    case map = 10       // string-keyed map (JSON object, Plist dict, TOML table, YAML mapping)
    case element = 11   // markup element (XML/HTML/SVG tag with `@attr` + ordered children)
}

/// Sentinel node ID meaning "not found / invalid" (`0xFFFF_FFFF`).
pub struct DataNode: Sendable {
    pub static let none: u32 = 0xFFFF_FFFF
}

/// Zero-allocation, static-dispatch read view over ANY structured or markup format.
pub protocol StructuredView {
    fun rootNode() -> u32
    fun nodeKind(_ node: u32) -> DataKind
    /// Looks up a child by decoded UTF-8 key (`last-wins` for maps; `@name` = attribute, `tag` = child for markup).
    fun childByKey(_ node: u32, key: Span<u8>) -> u32
    /// Looks up the `index`-th child of an array, map (in document order), or markup element.
    fun childAt(_ node: u32, index: usize) -> u32
    /// Number of direct children (0 for scalars).
    fun childCount(_ node: u32) -> usize
    /// Writes decoded UTF-8 scalar bytes into `out`, returning written length (`> out.count` signals truncation).
    fun copyScalar(_ node: u32, out: inout Span<u8>) -> usize
}

/// Optional companion protocol for mutable SoA documents (e.g., `PlistDocument`, future `JSONDocument`).
pub protocol StructuredMut: StructuredView {
    mutating fun setScalar(_ parent: u32, key: Span<u8>, kind: DataKind, value: Span<u8>) -> bool
    mutating fun removeKey(_ parent: u32, key: Span<u8>) -> bool
    mutating fun appendScalar(_ arrayNode: u32, kind: DataKind, value: Span<u8>) -> bool
    mutating fun removeAt(_ arrayNode: u32, index: usize) -> bool
}
```

### 3.2 Shared RFC 6901 Pointer & Safe Parameterized Query Engine (`al.std.encoding.pointer` & `al.std.encoding.query`)

```al
/// Security budgets preventing CWE-400 / CWE-1333 DoS across all formats.
pub struct QueryLimits: Sendable {
    pub let maxSteps: u32           // default: 64
    pub let maxDepth: u32           // default: 128
    pub let maxWorkingSet: u32      // default: 256
    pub let maxVisitedNodes: u32    // default: 65_536
    pub let maxTokenBytes: u32      // default: 1_024
    pub static fun defaults() -> QueryLimits { ... }
}

/// RFC 6901 JSON Pointer resolver & escaper — works identically on JSON, Plist, XML/HTML, TOML, YAML!
pub struct DataPointer: Sendable {
    /// Strict RFC 6901 §4 resolution (`~1` -> `/`, then `~0` -> `~`; rejects leading-zero array indices).
    pub static fun resolve<V: StructuredView>(
        _ view: V,
        pointer: Span<u8>,
        limits: QueryLimits = QueryLimits.defaults(),
        scratch: inout Span<u8>,
        statusOut: inout Span<u32>
    ) -> u32

    /// CWE-643-safe parameterized resolution (zero delimiter parsing on untrusted key bytes!).
    pub static fun resolveKey<V: StructuredView>(_ view: V, from: u32, key: Span<u8>) -> u32

    /// Escapes a single reference token (`~` -> `~0`, `/` -> `~1`) for safe RFC 6901 construction.
    pub static fun escapeToken(_ raw: Span<u8>, out: inout Span<u8>) -> usize
}

/// Bounded linear-time RFC 9535 subset selector (`$`, `.key`, `['key']`, `[i]`, `[-1]`, `[start:end:step]`, `[*]`, `..key`, `..[*]`, `@attr`).
pub struct DataQuery: Sendable {
    /// Selects matching `u32` node IDs into `outMatches` in guaranteed O(steps * visitedNodes) time!
    pub static fun select<V: StructuredView>(
        _ view: V,
        expr: Span<u8>,
        limits: QueryLimits = QueryLimits.defaults(),
        scratch: inout Span<u8>,
        outMatches: inout Span<u32>
    ) -> QueryResult
}
```

### 3.3 Surgical Comment-Preserving Editing (`SpanPatch`, `~110` LOC, `no_alloc` on Buffer)

Inspired by Rust `toml_edit` and Go `sjson`, without paying for a 5,000-LOC lossless CST:
- Every zero-copy parser (`JSONTape`, `TOML`, `YAML`, `MarkupDocument`) already tracks exact `(startByte, endByte)` offsets into the original source buffer!
- `SpanPatch` collects `<= 64` non-overlapping `(start, end, replacement)` edit records, sorts them ascending by `start` (rejecting overlapping spans fail-closed!), and streams the patched output into a single `String` / `Span<u8>` — **preserving 100% of surrounding comments, blank lines, indentation, and key order** when updating `al.toml`, `Info.plist`, or `pf` configs!

---

## Pass 4 — Concrete Implementation Blueprint & User Decision Questions

### 4.1 Clean Modular Rollout (`4` New `proven mod` Files + Non-Breaking Conformances, `<= 400` LOC Each)

| Wave | Target Files | LOC | Deliverables & Verification Gate |
|---|---|---:|---|
| **Wave 1** | NEW `std/encoding/view.al` (`~140L`) + NEW `std/encoding/pointer.al` (`~260L`) | `400` | `DataKind`, `StructuredView`, `StructuredMut`, `QueryLimits`, strict RFC 6901 `DataPointer` (`~1`/`~0` ordering, no leading-zero array indices, `escapeToken`, `U+0000` NUL-safe). Unit tests + `al verify --auto` (`no_alloc`, `no_recursion`). |
| **Wave 2** | Conformances in `json/query.al` (`JSONTapeView`), `plist/document.al` (`PlistDocument: StructuredMut`), `text/markup/tree.al` (`MarkupTreeView` with `@attr`), `toml.al`/`yaml.al` (`ConfigView`) | `~260` | Zero breaking changes! Upgrades `PlistDocument.lookupPath` to full RFC 6901 (`/ProgramArguments/0`, `~1`/`~0`) and gives `MarkupTree` + `TOML`/`YAML` instant RFC 6901 pointer queries! |
| **Wave 3** | NEW `std/encoding/query.al` (`~380L`) | `380` | Generic bounded linear-time RFC 9535 `DataQuery.select<V: StructuredView>` with visited-bitset deduplication (`O(steps × N)` worst-case), negative indices, slices (`start:end:step`), wildcards, descendant `..`, and `@attr` markup selectors. Deduplicates core step logic with `json/jsonpath.al`! |
| **Wave 4** | NEW `std/encoding/span_patch.al` (`~120L`) + generic `DataPatch.apply<D: StructuredMut>` (`~240L`) | `360` | Surgical comment-preserving `SpanPatch` for `al.toml`/YAML/JSON/XML + atomic RFC 6902 `add`/`remove`/`replace`/`move`/`copy`/`test` over `PlistDocument` and any `StructuredMut` document. |

### 4.2 Adversarial & Conformance Test Suite
1. **RFC 6901 Normative Vector Suite (all 12 §5 examples + `~01` → `~1` + leading-zero `01` rejection + embedded `\0` key)** executed identically across `JSONTapeView`, `PlistDocument`, `MarkupTreeView`, and `ConfigView`!
2. **RFC 9535 & DoS Complexity Suite:** `$..a..a..a..a..a` on a 1,024-node nested tree must complete in `< 2 ms` with visited-bitset deduplication (`0` exponential blowup); invalid syntax (`$..`, `$[01]`, unclosed quotes) fails closed before touching data.
3. **CWE-643 Parameterized Injection Suite:** Keys containing `/`, `~1`, `$`, `..`, `[?]`, `'`, `"`, `@` resolved via `DataPointer.escapeToken` + `resolveKey` must never traverse outside the intended member.
4. **RFC 6902 Atomicity & Cycle Suite:** `move` from `/a` to `/a/b` must fail per §4.4; failed `test` at op #3 must leave the target document 100% unmodified.
5. **`SpanPatch` Lossless Round-Trip Suite:** Mutating `[package] version` in a real commented `al.toml` preserves every `#` comment, blank line, and section order byte-for-byte.

---

### 4.3 4 Crisp Decision Questions for the User (Lock Before Wave 1)

1. **Unified Abstraction Shape:** Lock **Option C** (zero-wrapper 6-method `StructuredView` + `StructuredMut` protocols + shared RFC 6901/9535/6902 engine + surgical `SpanPatch` — recommended for zero-alias & `no_alloc` purity), or do you also want an opt-in heap `ValueDocument` bridge for cross-format transcoding (e.g., `JSON ↔ Plist ↔ TOML`)?
2. **RFC 9535 Filter Expressions (`[?@.price < 10]`):** Should Wave 3 `DataQuery.select` include **path + slice + wildcard + descendant (`..`) + `@attr`** first (keeping it strictly `no_alloc` & `<= 380` LOC) with RFC 9535 filter predicates (`?@.x == y`) as Wave 3b, or include comparison filters in Wave 3 day-1?
3. **Markup Selector Syntax (`std/text/markup`):** For HTML/XML/SVG queries, is **RFC 6901 + `@attr` + `DataQuery` (`$.html.body..a.@href`)** sufficient, or do you also want a thin **CSS Selector Level 4 subset** (`div.card > a[href]`, `#id`) mapped onto the same `MarkupTreeView`?
4. **TOML/YAML Comment-Preserving Edits:** Is **`SpanPatch`** (120 LOC byte-span surgical splicing preserving 100% of comments & formatting on updates to existing keys/sections — recommended) sufficient for `al.toml` & config tooling, or do you need full multi-key structural insertion/reordering like Rust `toml_edit`?
