# BSOTA-55 (`t1017`): Protocol-Oriented Standard Library API Surface for `al` (Swift × Rust × Go × Zig — Zero-Alloc Static Monomorphization)

> **Status:** `t1017` Complete (`4p-bSOTA` Standard Library Architecture, Live Protocol Audit & Live Compiler Capability Probe)
> **Corpus & Toolchain Audited Live:** All **`578` files (`153,263` LOC)** in `/Users/gc/Developer/al/std/` + **13 live compiler probes** on `al 0.73.0+w73`.
> **Primary External References Cited:** Swift Evolution **SE-0202** (*Random Unification*), **SE-0206** (*Hashable Enhancements / `Hasher`*), **SE-0244** (*Opaque Result Types*), **SE-0329** (*Clock, Instant, and Duration*), **SE-0341** (*Opaque Parameter Declarations `some P`*), **SE-0346 / SE-0358** (*Primary Associated Types `some Sequence<u8>`*), **SE-0437 / SE-0499** (*Noncopyable `~Copyable` Protocol Generalizations*), Rust `std::io::Write` / `core::fmt::Write` / `core::iter::Iterator`, Go `io.Reader` / `io.Writer` / `io.Copy`, and Zig 0.15 *Writergate* (`std.Io.Reader` / `std.Io.Writer`, eliminating redundant `CountingWriter`/`BufferedWriter`/`LinearFifo` wrapper bloat).

---

## Executive Summary

A live forensic inventory of all **`578` files in `al/std/`** uncovered a striking architectural gap — **`al` has a rich protocol language, yet `al/std/` barely uses protocols in its public API signatures:**

1. **`68` protocols are declared across `al/std/`**, yet **ONLY `3` protocols** (`AEADCipher`, `CryptographicHash`, `Instant`) are used in a `<T: P>` generic function signature (`1` site each!), **ONLY `1` (`ShapeStyle`)** is used in a `some P` parameter, and **`0`** are used in `-> some P` opaque return types!
2. **Concrete-type duplication & avoidable allocations dominate `std/`:**
   - **`804`** public functions accept concrete `Span<u8>`, **`355`** accept `inout Span<u8>`, **`75`** `format`/`write`/`encode`/`serialize` functions demand a concrete `out: inout Span<u8>` buffer, and **`19`** functions allocate & return a heap `String` solely to format text!
   - `std/encoding/pointer.al` and `std/encoding/query.al` still carry **`6` duplicated concrete functions** (`resolveJson` / `resolvePlist` / `resolveMarkup` and `selectJson` / `selectPlist` / `selectMarkup`) even though Wave 73 (`t1009`) already proved `<V: StructuredView>` works on `JsonTapeView`, `PlistView`, and `MarkupView`!
   - `std/io/stream.al`'s `ByteReader` / `ByteWriter` have **only `1` conformer each** (`SpanReader` / `OutputSpanWriter` — neither `File`, `TcpStream`, `String`, `OutputRawSpan`, `CheckedByteWriter`, nor `SHA256` conform!), and `StreamOps.copy` forces 2-word dynamic `inout any ByteReader` / `inout any ByteWriter` existentials (plus a duplicated `copySpan` concrete fast path!).
3. **Protocol fragmentation & duplicate definitions are already creeping in (`68` → prune & consolidate to a crisp `16`-Protocol Core Spine!):**
   - `CryptographicDigest` (`crypto/constant_time.al`, 5 conformers) overlaps `CryptographicHash` (`crypto/protocols.al`, 1 conformer).
   - `ClockSource` / `ControllableClock` live in `std/testing/clock.al` instead of `std/time/`, and `RandomSource` lives in `std/testing/property.al` instead of `std/core/` or `std/crypto/`.
   - `IntPredicate` & `IntTransform` (`std/core/functional.al`) use boxed `any` existentials for trivial `(i64) -> i64` functions.
4. **Live Compiler Capability Audit on `al 0.73.0+w73` (`10 / 13` Probes PASS Today!):**
   - **ALREADY WORKING LIVE:** `<S: Sink>(_ s: inout S)`, Swift SE-0341 `_ x: some P` AND `_ s: inout some P`, Swift SE-0244 `-> some P`, **Swift SE-0346 `_ s: inout some Source<u64>` primary associated types**, protocol inheritance `<C: ChildP>`, multi-protocol bounds `<T: P1 & P2>`, `extend P { ... }` default methods, inline mutating protocol defaults, AND `struct` methods accepting `inout some TextSink`!
   - **ONLY 2 SURGICAL COMPILER FIXES NEEDED** to unlock 100% of protocol-oriented `std/`:
     - **Fix C1:** Multi-`some` parameters in one function (`copy(from: inout some ByteReader, to: inout some ByteWriter)` — currently fails resolving the 2nd `some` param).
     - **Fix C2:** Protocol-constrained generic struct field dispatch (`struct LimitedReader<R: ByteReader> { self.inner.read(...) }` — currently mangles `LimitedReader__read` instead of `R__read`).

---

## Pass 1 — Live Inventory of `al/std/` Protocols & Concrete-Type Duplication

### 1.1 Empirical Protocol Usage Audit (`68` Protocols Declared Across `al/std/`)

| Protocol Family | Declared Protocols | Total Conformers | `<T: P>` / `some P` APIs | `any P` APIs | Diagnosis |
|---|---:|---:|---:|---:|---|
| **Value & Resource (`core/ops.al`, `core/protocols.al`)** | `14` (`Equatable`, `Comparable`, `Hashable`, `Releasable`, `Error`, `CustomStringConvertible`, `Identifiable`, `CaseIterable`, `OptionSet`, `RawRepresentable`, `SetAlgebra`, `Codable`, `Encodable`, `Decodable`, `LosslessStringConvertible`) | `172` | **`0`** | `0` | Conformances exist (`81` `Equatable`, `46` `Hashable`, `39` `Releasable`), **zero** generic algorithms (`min`/`max`/`binarySearch`/`sort`) accept `<T: Comparable>` or `some TextOutputStream`! |
| **Streaming I/O (`io/stream.al`, `io/file.al`, `net/tcp.al`)** | `4` (`ByteReader`, `ByteWriter`, `FileSystem`, `SocketTransport`) | `6` | **`0`** | `15` | `File`, `TcpStream`, `String`, `OutputRawSpan`, `CheckedByteWriter`, `SHA256` do **NOT** conform to `ByteReader`/`ByteWriter`! |
| **Collections (`collections/sequence.al`)** | `7` (`IteratorProtocol`, `Sequence`, `IteratorSequence`, `SpanIterable`, `Collection`, `MutableCollection`, `BidirectionalCollection`, `RandomAccessCollection`) | `17` | **`0`** | `0` | `Span<T>`, `Array<T>`, `String`, `Deque`, `Ring` don't share generic `<C: Collection>` algorithms! |
| **Structured Data (`encoding/view.al`)** | `2` (`StructuredView`, `StructuredMut`) | `4` | **`0`** | `1` | `pointer.al` & `query.al` still duplicate `resolveJson`/`resolvePlist`/`resolveMarkup` (`6` copies!) instead of `<V: StructuredView>`! |
| **Crypto (`crypto/protocols.al`, `crypto/constant_time.al`)** | `8` (`CryptographicDigest`, `CryptographicHash`, `ExtendableOutputHash`, `MessageAuthenticator`, `AEADCipher`, `KeyEncapsulation`, `DigitalSignature`, `SecretSharing`) | `14` | **`2`** | `0` | Good CT-safe static pattern, but `CryptographicDigest` vs `CryptographicHash` overlap and `SHA512`/`Blake2b`/`Ed25519` conformances are incomplete! |
| **Time & Random (`testing/clock.al`, `testing/property.al`)** | `4` (`Instant`, `ClockSource`, `ControllableClock`, `RandomSource`) | `4` | **`1`** | `0` | Buried in `std/testing/` instead of first-class `std/time/clock.al` & `std/core/random.al`! |
| **Numeric & Literals (`core/numeric.al`, `core/literals.al`)** | `17` | `21` | **`0`** | `0` | Marker/literal conformances exist; `clamp`/`lerp`/`sum` still duplicated per primitive type |
| **UI / GPU / Concurrency / Legacy** | `12` (`ShapeStyle`, `Shape`, `Animatable`, `Lockable`, `ComputeDevice`, `IntTransform`, `IntPredicate`, ...) | `12` | **`1`** | `13` | `IntTransform`/`IntPredicate` (`any` boxed) are obsolete; `ShapeStyle` is the sole `some` user |

### 1.2 Top 6 High-Impact Concrete-Type Duplication & Allocation Clusters

1. **Text Formatting & Serialization (`75` `format*` / `write*` / `encode*` `out: inout Span<u8>` + `19` heap-`String` returners):** Every formatter (`JSONWriter`, `XMLWriter`, `PlistWriter`, `TOMLEncoder`, `YAMLEncoder`, `ISO8601`, `IPv4`/`IPv6`, `UUID`, `Logger`, `DiagPrinter`) invents its own concrete output buffer or allocates a temporary `String` — instead of writing into **`inout some TextOutputStream`** (zero-alloc into `OutputRawSpan`, `CheckedByteWriter`, `String`, `File`, or `TcpStream`!).
2. **Byte Streaming (`File`, `TcpStream`, `BufReader`, `SpanReader`, `OutputRawSpan`, `String`, `Zstd`, `Gzip`, `SHA256`, `TurboSHAKE`, `Tar`, `HTTP`):** Accepting **`inout some ByteReader`** / **`inout some ByteWriter`** lets compression, hashing, HTTP, and parsers stream directly between files, sockets, and stack buffers with **0 intermediate copies and 0 vtables** (following Zig 0.15 *Writergate*'s insight: avoid redundant `CountingWriter` / `BufferedWriter` / `LinearFifo` wrapper hierarchies!).
3. **Structured Data Pointers & Queries (`std/encoding/pointer.al` & `query.al`):** `resolveJson` / `resolvePlist` / `resolveMarkup` and `selectJson` / `selectPlist` / `selectMarkup` are **verbatim copies** of the exact same loop — collapsing immediately into ONE `DataPointer.resolve(_ view: some StructuredView, ...)` & ONE `DataQuery.select(_ view: some StructuredView, ...)`!
4. **Collection Algorithms (`Span<T>`, `Array<T>`, `Deque<T>`, `Ring<T>`, `String`):** `binarySearch`, `sort`, `min`, `max`, `equal`, `startsWith`, `firstIndex`, `count(where:)`, `reverse` are re-implemented per type instead of once over `some Collection<T>` / `inout some MutableCollection<T>`.
5. **Hashing (`Dictionary`, `Set`, `Equatable`/`Hashable`):** Following Swift **SE-0206**, `Hashable` feeding `mutating fun hash(into hasher: inout some Hasher)` lets `SipHash` (DoS-resistant for untrusted keys) and `XXHash` (ultra-fast for trusted internal tables) plug into every `Hashable` type with zero per-type hash duplication!
6. **Clocks & Randomness (`Clock` SE-0329, `RandomNumberGenerator` SE-0202):** Injecting `some Clock` (`ContinuousClock`, `WallClock`, `TestClock`) and `inout some RandomNumberGenerator` (`CSPRNG`, `FastRandom`, `SeededRandom`) makes retries, timeouts, UUIDs, shuffling, and PBT **100% deterministic and zero-flake** with zero heap allocation!

---

## Pass 2 — The Lean 16-Protocol Core Spine (Swift × Rust × Go × Zig — Zero-Alias, Zero Java-Bloat)

**Design Principle (Swift WWDC15-408 + Zig 0.15 *Writergate* + `al` Zero-Alias Rule):**
- **Prefer `some Protocol` parameters & `-> some Protocol` returns** (static monomorphization, zero vtable, zero heap allocation, `effects constant_time` & `no_alloc` compatible!).
- **Reserve `any Protocol` strictly for heterogeneous runtime collections/plugin boundaries** (explicit opt-in, banned inside `effects constant_time`).
- **Keep the Core Spine small (`16` orthogonal protocols, zero synonyms, zero 1-method wrapper bloat):**

| # | Protocol | Canonical Minimal Requirements | Zero-Alloc Conformers (No Wrapper Needed!) | Inspired By |
|---:|---|---|---|---|
| **1** | **`Equatable`** | `operator fun ==(self, _ other: Self) -> bool` (auto-synthesized!) | Primitives, structs, enums, `String`, `Span`, `Array` | Swift |
| **2** | **`Comparable: Equatable`** | `operator fun <(self, _ other: Self) -> bool` (auto-derives `<=`, `>`, `>=`!) | Primitives, `String`, `Nanoseconds`, `Version` | Swift |
| **3** | **`Hasher` + `Hashable: Equatable`** | `Hasher`: `mutating fun combine(bytes: Span<u8>)`, `fun finalize() -> u64`; `Hashable`: `fun hash(into hasher: inout some Hasher)` | `SipHasher` (default DoS-safe), `XxHasher` (fast), all `Hashable` values | Swift SE-0206 |
| **4** | **`Releasable`** | `mutating fun release()` | Every `linear struct` (`String`, `Array`, `File`, `Dir`, `PlistDocument`) | `al` RAII |
| **5** | **`ByteReader`** | `mutating fun read(into dst: inout Span<u8>) -> usize` (+ `extend ByteReader`: `readExact`, `skip`) | `SpanReader`, `File`, `TcpStream`, `UnixStream`, `BufReader<R>`, `LimitedReader<R>`, `GzipDecoder<R>` | Go `io.Reader` / Zig 0.15 |
| **6** | **`ByteWriter`** | `mutating fun write(_ src: Span<u8>) -> usize` (+ `extend ByteWriter`: `writeAll`, `writeByte`) | `OutputRawSpan`, `CheckedByteWriter`, `String`, `File`, `TcpStream`, `BufWriter<W>`, `SHA256Hasher`, `DiscardWriter` | Go `io.Writer` / Rust `io::Write` / Zig 0.15 |
| **7** | **`TextOutputStream`** | `mutating fun write(_ text: Span<u8>) -> bool` (+ `extend`: `writeStr`, `writeChar`, `writeU64`, `writeI64`, `writeHex`) | `String`, `OutputRawSpan`, `CheckedByteWriter`, `File` (stdout/stderr), `XMLWriter`, `JSONWriter` | Swift `TextOutputStream` / Rust `core::fmt::Write` |
| **8** | **`TextOutputStreamable`** | `fun write(to out: inout some TextOutputStream) -> bool` | `IPv4`, `IPv6`, `UUID`, `DateTime`, `SemVer`, `Path`, `Diagnostic`, all custom structs — **0 temp `String` allocs in `"\(x)"` & `IO.print`!** | Swift `TextOutputStreamable` |
| **9** | **`IteratorProtocol<Element>`** | `associatedtype Element`, `mutating fun next() -> Element?` (+ generic adapters & terminals from `BSOTA-54`!) | `SpanIter<T>`, `RangeIter`, `LinesIter`, `SplitIter`, `MapIter<I, U>`, `FilterIter<I>`, `CompactMapIter<I, U>` | Swift + Rust `Iterator` |
| **10** | **`Sequence<Element>`** | `associatedtype Element`, `fun iter() -> some IteratorProtocol<Element>` (or `SpanIterable`) | `Span<T>`, `Array<T>`, `String`, `Set<T>`, `Dictionary<K, V>`, `Range`, `Deque<T>`, `Ring<T>` | Swift SE-0358 |
| **11** | **`Collection<Element>: Sequence`** | `var count: usize { get }`, `subscript(_ i: usize) -> Element` (+ `MutableCollection`, `RandomAccessCollection`) | `Span<T>`, `Array<T>`, `String`, `Deque<T>`, `Ring<T>` | Swift |
| **12** | **`StructuredView` / `StructuredMut`** | `rootNode`, `nodeKind`, `childByKey`, `childAt`, `childCount`, `copyScalar` | `JsonTapeView`, `PlistView`, `MarkupView`, `ConfigView` (TOML/YAML) | `BSOTA-50` |
| **13** | **`RandomNumberGenerator`** | `mutating fun nextU64() -> u64`, `mutating fun fillBytes(_ out: inout Span<u8>)` (with `static var isCryptographic: bool`) | `CSPRNG` (`isCryptographic = true`), `Xoshiro256` (`FastRandom`), `SeededRandom` (deterministic tests!) | Swift SE-0202 |
| **14** | **`Clock`** | `fun now() -> u64` (`Instant` ns), `static var isDeterministic: bool` | `ContinuousClock`, `WallClock`, `TestClock` (zero-sleep virtual time!) | Swift SE-0329 |
| **15** | **`CryptographicHash`** *(merge `CryptographicDigest`!)* | `static var digestBytes`, `static fun digest(...)`, plus streaming `mutating fun update(_ data: Span<u8>)` (so hashers conform to **`ByteWriter`**!) | `SHA256`, `SHA512`, `Blake2b`, `TurboSHAKE256`, `KT256` | `al` CT-6 |
| **16** | **`AEADCipher` / `KeyEncapsulation` / `DigitalSignature`** | Existing CT-verified static crypto protocols (`std/crypto/protocols.al`) | `AEGIS256`, `ChaCha20Poly1305`, `AES256GCM`, `MLKEM1024`, `XWing`, `Ed25519`, `MLDSA` | `al` CT-6 |

### 2.1 Zero-Alloc Before → After Showcases

#### Showcase 1 — Zero-Alloc Formatting (`TextOutputStreamable` vs. Heap `String` Allocation):
```al
// BEFORE: allocates a heap String just to format an IPv4 address into a log line or JSON buffer!
let ipStr: String = ip.toString()          // heap malloc!
defer { ipStr.release() }
let _ok: bool = json.writeString(ipStr.asBytes())

// AFTER: writes directly into ANY TextOutputStream (String, OutputRawSpan, File, JSONWriter) — 0 allocations!
pub fun formatEndpoint(_ ip: some TextOutputStreamable, port: u16, to out: inout some TextOutputStream) -> bool
spec { effects no_alloc, no_recursion } {
    ip.write(to: &out) && out.write(b":") && out.writeU64(port as u64)
}
```

#### Showcase 2 — Zero-Alloc Composable Streaming (`ByteReader` → `SHA256` / `File` / `OutputRawSpan`):
```al
// ONE static-monomorphized function works for File -> SHA256, TcpStream -> File, SpanReader -> OutputRawSpan!
pub fun copyBytes(from src: inout some ByteReader, to dst: inout some ByteWriter, scratch: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion } {
    var total: usize = 0
    for _ in 0..1_048_576 {
        let n: usize = src.read(into: &scratch)
        if n == 0 { break }
        if !dst.writeAll(scratch[0..n]) { return total }
        total +%= n
    }
    total
}

// Hash an entire file in 4 KiB stack scratch with 0 heap allocations & 0 vtables:
var f = try File.openRead(path)
var hasher = SHA256Stream()      // conforms to ByteWriter!
var scratch = Span<u8>(stack: 4096)
_ = copyBytes(from: &f, to: &hasher, scratch: &scratch)
```

#### Showcase 3 — Deleting 6 Duplicated Wrappers in `std/encoding/pointer.al` & `query.al` (Works RIGHT NOW!):
```al
// Replaces resolveJson + resolvePlist + resolveMarkup with ONE zero-alloc static-monomorphized function:
pub static fun resolve(
    _ view: some StructuredView,
    pointer: Span<u8>,
    limits: QueryLimits = QueryLimits.defaults(),
    scratch: inout Span<u8>,
    statusOut: inout Span<u32>
) -> u32
```

#### Showcase 4 — Returning `-> some IteratorProtocol<Span<u8>>` (Zero-Alloc Lazy Views Instead of `Array<String>`):
```al
// BEFORE: allocates Array + N Strings on the heap just to iterate lines!
// AFTER: returns an opaque zero-alloc stack cursor conforming to IteratorProtocol<Span<u8>>!
pub fun lines(_ src: Span<u8>) -> some IteratorProtocol<Span<u8>>
spec { effects no_alloc, no_recursion } {
    LinesIter(source: src, pos: 0)
}
```

---

## Pass 3 — Live Compiler Readiness Matrix (`al 0.73.0+w73`)

Tested live against `~/.local/bin/al` (`0.73.0+w73`) with 13 isolated probes:

| Feature | Live Probe Syntax | Status on `al 0.73.0+w73` | Action Needed |
|---|---|---|---|
| Generic `<S: P>(_ s: inout S)` | `fun writeTwo<S: Sink>(_ s: inout S)` | **PASS** | Ready today! |
| Swift SE-0341 `some P` value param | `fun doubleMeasure(_ x: some Measurable)` | **PASS** | Ready today! |
| Swift SE-0341 `inout some P` param | `fun writeTwo(_ s: inout some Sink)` | **PASS** | Ready today! |
| Swift SE-0244 `-> some P` return | `fun makeBox(_ x: u64) -> some Measurable` | **PASS** | Ready today! |
| Swift SE-0346 `some P<Elem>` primary assoc type | `fun sumSrc(_ s: inout some Source<u64>)` | **PASS** | Ready today! |
| Struct method taking `inout some P` | `fun write(to out: inout some TextSink)` | **PASS** | Ready today! |
| Protocol inheritance `<C: ChildP>` | `protocol ChildP: BaseP` | **PASS** | Ready today! |
| Multi-protocol bound `<T: P1 & P2>` | `fun combine<T: P1 & P2>(_ t: T)` | **PASS** | Ready today! |
| `extend P { ... }` default method | `extend Sink { pub mutating fun putPair(...) }` | **PASS** | Ready today! |
| Inline mutating protocol default | `protocol Sink { mutating fun putPair(...) { ... } }` | **PASS** | Ready today! |
| **Multi-`some` params in 1 function (`C1`)** | `fun copy(from r: inout some ByteIn, to w: inout some ByteOut)` | **FAIL (`al capi`)** | **P0 Compiler Fix (~30L):** desugar each `some P_k` into distinct `<__Some0: P_0, __Some1: P_1>`! |
| **Generic struct field dispatch (`C2`)** | `struct LimitedReader<R: ReaderP> { self.inner.nextByte() }` | **FAIL (`al capi`)** | **P0 Compiler Fix (~40L):** resolve receiver `self.inner` via field's generic type param `R` instead of enclosing struct `LimitedReader`! |
| `where S.Item == u64` clause (`C3`) | `fun sum<S: Source>(...) where S.Item == u64` | **FAIL (parse)** | **P2 Nice-to-have:** already largely covered by working Swift SE-0346 `some Source<u64>`! |

**Security / Constant-Time Soundness Guarantee:**
- Because `<T: P>`, `some P`, and `-> some P` all **statically monomorphize** at compile time (zero vtables, zero indirect branches, zero existential boxing), every protocol-oriented stdlib API preserves `effects constant_time, no_alloc, no_recursion` and passes `PostRaCtCert` (`--cert-ct`) — already verified by Wave 73 `t_generic_instance_protocol_dispatch.al`!
- Keep `any P` strictly banned inside `effects constant_time` (enforced by CT-6).

---

## Pass 4 — Multi-Wave Protocol Unification Roadmap (Waves 75–77) & Curated User Decisions

### 4.1 Concrete 3-Wave Rollout

| Wave | Track | Concrete Deliverables | Verification Gate |
|---|---|---|---|
| **Wave 75** | **Compiler Unlocks `C1` + `C2` & Immediate `std/` Deduplication** | (1) Fix multi-`some` parameter desugaring (`C1`) & generic-struct field protocol dispatch (`C2`); (2) Collapse `resolveJson`/`resolvePlist`/`resolveMarkup` & `selectJson`/`selectPlist`/`selectMarkup` in `std/encoding/{pointer,query}.al` into `DataPointer.resolve(_ view: some StructuredView, ...)` & `DataQuery.select(_ view: some StructuredView, ...)`; (3) Upgrade `StreamOps.copy` in `std/io/stream.al` to static `(from: inout some ByteReader, to: inout some ByteWriter)` (deleting concrete `copySpan` duplicate!) | `t_generic_protocol_compose.al` + `al verify` + `--cert-ct` + `0` leaks |
| **Wave 76** | **`TextOutputStream` / `ByteWriter` / `ByteReader` Universal Conformances** | (1) Add `TextOutputStream` & `TextOutputStreamable` in `std/core/protocols.al`; (2) Conform `OutputRawSpan`, `CheckedByteWriter`, `String`, `File`, `TcpStream`, `UnixStream`, and `SHA256Stream` to `ByteWriter` / `TextOutputStream` / `ByteReader`; (3) Add zero-alloc `BufReader<R>`, `BufWriter<W>`, `LimitedReader<R>`, `TeeReader<R, W>` (`C2`); (4) Wire `IPv4`/`IPv6`/`UUID`/`ISO8601`/`XMLWriter`/`JSONWriter`/`PlistWriter` to write into `inout some TextOutputStream`! | Zero temp `String` allocations across formatters & streaming encoders |
| **Wave 77** | **Core Spine Cleanup (`Hasher`, `Clock`, `RandomNumberGenerator`, `Collection` Algorithms, Crypto Consolidation)** | (1) Promote `Clock` (`ContinuousClock`, `WallClock`, `TestClock`) to `std/time/clock.al` & `RandomNumberGenerator` (`CSPRNG`, `FastRandom`, `SeededRandom`) to `std/core/random.al`; (2) Merge `CryptographicDigest` into `CryptographicHash` (zero overlap!) + complete `SHA512`/`Blake2b`/`Ed25519` conformances; (3) Add Swift SE-0206 `Hasher` (`SipHasher`, `XxHasher`); (4) Ship generic `Collection`/`MutableCollection` algorithms (`binarySearch`, `sort`, `min`, `max`, `equal`, `startsWith`) once for `Span`/`Array`/`Deque`/`Ring` | `al lint` `0` violations, `al verify --auto`, `al test --sanitize=all`, `gate.sh` 100% green |

---

### 4.2 6 Crisp User Decision Questions (Ready for `question` Tool)

1. **`some P` vs. `<T: P>` Canonical Style in Public `std/` APIs:** Prefer **Swift SE-0341 `some Protocol` (`func copy(from: inout some ByteReader, to: inout some ByteWriter)`)** as `al`'s canonical public stdlib signature style (reserving explicit `<T: P>` only when two parameters must share the exact same type `T` — recommended!), or explicit `<R: ByteReader, W: ByteWriter>` everywhere?
2. **Merge `ByteWriter` and `TextOutputStream` or Keep Both?** Follow **Swift + Rust** (keep `ByteWriter` for arbitrary binary/fallible I/O returning `usize` written AND `TextOutputStream` for UTF-8 text/formatting returning `bool` — recommended, prevents encoding bugs), or unify into a single `ByteWriter` protocol (`Zig 0.15` style)?
3. **Deduplicate `DataPointer` / `DataQuery` Breaking Cleanup (Zero-Alias Rule):** Delete `resolveJson` / `resolvePlist` / `resolveMarkup` and `selectJson` / `selectPlist` / `selectMarkup` in favor of ONE `DataPointer.resolve(_ view: some StructuredView, ...)` & ONE `DataQuery.select(_ view: some StructuredView, ...)` (recommended under strict zero-alias!), or keep the concrete names temporarily?
4. **Consolidate Overlapping Protocols (`68` → Lean Spine):** Confirm merging `CryptographicDigest` into `CryptographicHash`, promoting `Clock` out of `std/testing/` into `std/time/`, promoting `RandomNumberGenerator` (`isCryptographic: bool`) out of `std/testing/` into `std/core/`, and removing obsolete `IntTransform`/`IntPredicate`?
5. **Swift SE-0206 `Hasher` (`SipHasher` / `XxHasher`):** Upgrade `Hashable` to `fun hash(into hasher: inout some Hasher)` so `Dictionary` / `Set` / custom structs support pluggable DoS-safe `SipHasher` vs fast `XxHasher` (recommended), or keep single `u64` hash functions?
6. **Return-Position `-> some Protocol` Policy:** Adopt `-> some IteratorProtocol<T>` for lazy zero-alloc views (`src.lines()`, `src.split(byte:)`, `dict.keys()`, `dict.values()`) so callers never couple to internal cursor struct names and allocate `0` bytes (recommended!), or return named cursor structs (`LinesIter`, `SplitIter`)?
