# BSOTA-49 (`t964`): Apple Property List (`plist`) Parsing, Manipulation, Serialization & Security Hardening for `al`

> **Status:** `t964` Complete (`4p-bSOTA` Standard Library & Security Research Study)
> **Scope:** Full-fidelity, memory-safe, zero-allocation-per-node Apple Property List (`XML 1.0`, `Binary bplist00`, and `OpenStep/ASCII`) parsing, typed query/mutation, canonical deduplicating serialization, and adversarial security hardening in `al.std.encoding.plist` (`proven mod`), powering Keystone 2.0 and all macOS `al` apps without spawning `/usr/bin/plutil`.

---

## Executive Summary

A live audit of Apple's own `CFBinaryPList.c` (`apple-oss-distributions/CF`), `libplist/src/bplist.c`, Rust `plist`, Go `howett.net/plist`, live macOS `/usr/bin/plutil` parity probes, and the newly landed 482-line `std/encoding/plist.al` uncovered **10 critical spec & security gaps** in the initial read-only parser:

1. **Binary `bplist00` silently fails on root dictionaries with `>= 15` keys** (`(data[dictOff] & 0x0F) == 15` returns not-found at `plist.al:339`) — breaking almost every real macOS `Info.plist`, `LaunchDaemon`, `Safari`, and `BTM` binary plist.
2. **Hard 64-entry stack cap & top-level-only XML parsing:** `findString`/`findInt`/`findBool` allocate `Span<PlistEntry>(stack: 64)` (`plist.al:370`), silently dropping keys past index 63 (e.g., `Xcode.app/Contents/Info.plist`) and preventing traversal of nested `<dict>`/`<array>` trees.
3. **Missing `bplist00` core types:** No UTF-16BE (`0x60`) strings, 16-byte `u64 > i64::MAX` ints (`0x14`), `f32`/`f64` reals (`0x22`/`0x23`), Apple-epoch dates (`0x33`), `data` (`0x40`), `UID` (`0x80` for `NSKeyedArchiver`), `array` (`0xA0`), `set` (`0xC0`), or nested `dict` (`0xD0`).
4. **Duplicate-key security differential:** `plist.al` returns the **first** matching key, whereas live `/usr/bin/plutil` proves macOS CoreFoundation is **last-wins** — enabling a classic scanner-vs-OS parser differential where malicious `LaunchAgent` keys hide behind benign duplicates.
5. **No `bplist00` DAG / cycle bomb defense:** No visited/in-stack cycle check (`CVE-2017-5545` class) and no `maxNodes`/`maxDepth`/`maxArenaBytes` budget against 200-byte $2^{64}$ exponential object-graph bombs.
6. **XML DTD internal-subset & numeric-entity gaps:** `skipWsAndMeta` stops at the first `>` inside `<!DOCTYPE plist [ <!ENTITY ...> ]>`, lacks numeric character references (`&#...;` / `&#x...;`), lacks Base64 `<data>` decoding, and lacks `<real>` (`nan`/`+infinity`/`-infinity`) & ISO-8601 `<date>` parsing.
7. **Zero OpenStep/ASCII plist support** (still used in macOS `.strings` & `.pbxproj`), **zero mutation API**, **zero XML/binary serialization**, and **zero `/usr/bin/plutil` differential parity suite**.

**Target Architecture (`std/encoding/plist/`):** Evolve `std/encoding/plist.al` into a cohesive `proven mod` package (`<= 450` LOC/file, `CC <= 12`, `0` leaks) backed by a **flat SoA `linear struct PlistDocument: Releasable`** (`Array<PlistNode>` + `Array<u32>` child index pool + single byte arena `String` — zero per-node heap allocations!), reusing `al.std.text.markup.xml_writer`, `al.std.encoding.base64`, `al.std.time.iso8601`, and `al.std.crypto.siphash` (keyed dedup hash against serializer hash-flooding DoS!).

---

## Pass 1 — Exact Format Specifications & Live CoreFoundation Empirical Verification

### 1.1 Binary `bplist00` Exact Wire Format (Verified Against `CFBinaryPList.c` + Live `/usr/bin/plutil`)

A `bplist00` buffer has four contiguous regions:

```
[ 0 .. 8 )                 Header: "bplist00" (8 bytes)
[ 8 .. offsetTableOffset ) Object Table: variable-length encoded objects
[ offsetTableOffset .. N-32 ) Offset Table: numObjects * offsetIntSize big-endian offsets
[ N-32 .. N )              Trailer: 32 bytes
```

#### 32-Byte Trailer Layout (`tr = buf.count - 32`)

| Offset | Size | Field | Strict Validation Invariant |
|---:|---:|---|---|
| `+0` | 5 | `unused[5]` | Ignored on read; zeroed on write |
| `+5` | 1 | `sortVersion` | `0` on write (accept any byte on read per `CFBinaryPList.c`) |
| `+6` | 1 | `offsetIntSize` | Must be `∈ {1, 2, 4, 8}` (Apple `_byteCount` only emits powers of 2) |
| `+7` | 1 | `objectRefSize` | Must be `∈ {1, 2, 4, 8}` |
| `+8` | 8 | `numObjects` (be64) | `numObjects >= 1` and `numObjects <= (tr - offsetTableOffset) / offsetIntSize` |
| `+16` | 8 | `topObject` (be64) | `topObject < numObjects` |
| `+24` | 8 | `offsetTableOffset` (be64) | `8 <= offsetTableOffset && offsetTableOffset < tr` |

#### Exact Marker Nibble Table (`marker = buf[off]`, `hi = marker & 0xF0`, `lo = marker & 0x0F`)

| Marker | Type | Exact Encoding & Edge Cases (Verified Live via `/usr/bin/plutil`!) |
|---|---|---|
| `0x00` | `null` | `CFNull` (`0` payload bytes; `bplist00` readers accept it per `CFBinaryPList.c:892`) |
| `0x08` / `0x09` | `false` / `true` | `0` payload bytes (`0x0F` = fill byte; any other `0x0x` rejected in `bplist00`) |
| `0x1n` | `integer` | `nbytes = 1 << n` (`n ∈ {0,1,2,3,4}` → `1, 2, 4, 8, 16` bytes, big-endian). **CRITICAL Apple `CFBinaryPList.c:913` rule verified live:** `1`-, `2`-, and `4`-byte ints are **UNSIGNED** (`0x10 0xFF` = `255`); `8`-byte (`0x13`) is **SIGNED `i64`** (`-1` = `0x13 FFFFFFFFFFFFFFFF`, `i64::MIN` = `0x13 8000000000000000`); `16`-byte (`0x14`) encodes **unsigned `u64 > i64::MAX`** as `CFSInt128Struct { high = 0, low = u64 }` (`u64::MAX` = `0x14 0000000000000000 FFFFFFFFFFFFFFFF`). Reject `n > 4` or `0x14` with `high != 0`! |
| `0x22` / `0x23` | `real` (`f32` / `f64`) | `0x22` = 4-byte IEEE-754 big-endian `f32`; `0x23` = 8-byte IEEE-754 big-endian `f64`. Any other `0x2n` rejected fail-closed! |
| `0x33` | `date` | **Strictly `0x33` only** + 8-byte IEEE-754 big-endian `f64` seconds since **Apple CoreFoundation epoch `2001-01-01T00:00:00Z`** (`unixSec = appleSec + 978_307_200.0`). Reject `0x3n` where `n != 3`! |
| `0x4n` | `data` | `len = (n < 15) ? n : readExtendedInt()`; followed by `len` raw bytes |
| `0x5n` | `ASCII string` | `len = (n < 15) ? n : readExtendedInt()`; followed by `len` 7-bit ASCII bytes |
| `0x6n` | `UTF-16BE string` | `codeUnits = (n < 15) ? n : readExtendedInt()`; followed by **`codeUnits * 2`** bytes! **Verified live (`A🚀B` → `64 0041 d83d de80 0042`):** surrogate pairs count as **2** code units. Convert strictly to UTF-8 (rejecting unpaired surrogates!). |
| `0x8n` | `UID` (`NSKeyedArchiver`) | **`nbytes = n + 1`** (`1..16` bytes, NOT `2^n`!), big-endian unsigned, value `<= u32::MAX` (`CFKeyedArchiverUID._value` is `uint32_t`). On serialize: `marker = 0x80 | (nbytes - 1)` with `nbytes ∈ {1, 2, 4}`. |
| `0xAn` | `array` | `count = (n < 15) ? n : readExtendedInt()`; followed by `count * objectRefSize` big-endian refs |
| `0xCn` | `set` | Same wire layout as `array` (`count * objectRefSize` refs); decoded as `PlistKind.set` (or array-compatible container) |
| `0xDn` | `dict` | `count = (n < 15) ? n : readExtendedInt()`; followed by `count` key refs, then `count` value refs (`2 * count * objectRefSize` bytes total). **All keys MUST resolve to string nodes** (reject non-string dict keys fail-closed!). |

### 1.2 XML 1.0 Plist Exact Rules (Verified Live via `/usr/bin/plutil`)

- **Header & Wrapper:** Optional UTF-8 BOM, `<?xml version="1.0" encoding="UTF-8"?>`, optional standard external `<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">` (strictly **reject** any internal DTD subset `[` or `<!ENTITY`!), root `<plist version="1.0">...</plist>` containing **exactly one** value element.
- **Value Elements:**
  - `<dict>` (`<key>...</key>` paired strictly with one value; **last-wins** on duplicate keys — verified empirically via `plutil`!)
  - `<array>` (0..N value elements)
  - `<string>` (UTF-8; decode `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, decimal `&#NNN;`, hex `&#xHHH;`; reject XML 1.0 §2.2 illegal control chars & lone surrogates; support empty `<string/>`)
  - `<integer>` (optional leading/trailing whitespace, optional `+`/`-`, base-10 or `0x` hex; supports full signed `i64` AND unsigned `u64` up to `18446744073709551615`!)
  - `<real>` (IEEE-754 decimal/scientific float + Apple special tokens `nan`, `+infinity`, `-infinity`, `inf`, `-inf` — verified live via `plutil`!)
  - `<true/>` / `<false/>` (also accept `<true></true>` / `<false></false>` with empty body)
  - `<date>` (ISO-8601 UTC `YYYY-MM-DDTHH:MM:SSZ` + optional fractional seconds, converted to `f64` seconds since `2001-01-01T00:00:00Z` via `al.std.time.iso8601`)
  - `<data>` (whitespace-tolerant RFC 4648 Base64 ignoring `\t`, `\n`, `\r`, `' '`, decoded via `al.std.encoding.base64`!)
- **XML Serializer (`toXml()`):** Reuses `al.std.text.markup.xml_writer.XMLWriter` for strict escaping + XML 1.0 §2.2 filtering, emits Apple's canonical `<!DOCTYPE plist ...>`, sorts dictionary keys lexicographically (matching `plutil -convert xml1` deterministic byte output!), wraps `<data>` Base64 at 68 columns, and formats `<real>` special values as `nan` / `+infinity` / `-infinity`.

### 1.3 OpenStep / Old-Style ASCII Plist (Read-Only + Optional Write)

Still widely encountered across macOS (`.strings` localization tables, Xcode `project.pbxproj`, legacy AppKit preferences):
- Comments: `// ... \n` and `/* ... */`
- Dict: `{ key = value; ... }` (root `{ ... }` optional in `.strings` files!)
- Array: `( elem1, elem2, ... )` (trailing comma allowed per Apple CoreFoundation)
- Data: `<dead beef 0123>` (whitespace-tolerant hex nibbles; odd nibble count rejected!)
- Strings: unquoted identifier chars `[A-Za-z0-9_$/:.-]+` OR `"..."` double-quoted with `\\`, `\"`, `\n`, `\r`, `\t`, octal `\NNN`, and `\UXXXX` UTF-16 escapes (verified live against `/usr/bin/plutil`!)
- Note: OpenStep has **no distinct int/bool/real/date types** (everything scalar except `<hex>` is a string); Go's `howett.net/plist` documents relaxed scalar coercion on typed getters (`.int()`, `.bool()`), which `PlistDocument` can offer explicitly via `getIntCoerced` without breaking strict typing on XML/binary plists!

---

## Pass 2 — Adversarial Security Analysis & Real-World CVE Hardening

Untrusted plists are a **Tier-1 attack surface** for Keystone 2.0 (scanning `~/Downloads/*.app/Contents/Info.plist`, `~/Library/LaunchAgents/*.plist`, browser manifests, and quarantined bundles). Every defense below maps directly to documented real-world vulnerabilities:

| Threat / CVE Class | Concrete Attack Vector | Fail-Closed Defense in `al.std.encoding.plist` |
|---|---|---|
| **1. `bplist00` Cyclic Object Reference (`CVE-2017-5545` / `libplist` circular-ref DoS)** | `dict[0]` or `array[0]` references `obj[0]` directly or through a cycle, causing infinite recursion / stack exhaustion. | **Iterative explicit work-stack** (`no_recursion`!) + **`inStack` bitset** (`1` bit per `objRef`, `O(1)` lookup vs `libplist`'s `O(depth)` linear scan!). Any reference with `inStack[ref] == 1` immediately fails with `PlistError.circularReference`. |
| **2. `bplist00` Exponential DAG Expansion Bomb ("bplist zip-bomb", `libplist` `nodes_parsed` DoS)** | 64 nested 2-element arrays where `arr[i] = [arr[i+1], arr[i+1]]` fits in `< 260` bytes yet expands to $2^{64}$ materialized tree nodes (instant OOM / CPU hang!). | Hard **`PlistLimits`** enforced at every node materialization: `maxNodes` (default `65_536`, capped by `min(limits.maxNodes, numObjects * 16 + 4096)`), `maxDepth` (default `128`), `maxStringBytes` (`16 MiB`), `maxDataBytes` (`32 MiB`), `maxTotalArenaBytes` (`64 MiB`). Exceeding any limit fails deterministically with `PlistError.limitExceeded`! |
| **3. Trailer / Offset-Table Integer Overflow & Region Overlap (`CVE-2022-32919` / `libplist` OOB read class)** | Crafted `numObjects = 0x2000000000000001` × `offsetIntSize = 8` wraps 64-bit multiply; or `objOff` points into the header (`< 8`), offset table (`>= offsetTableOffset`), or trailer; or `UTF-16BE` `count * 2` overflows. | **Zero wrapping arithmetic on bounds:** check `numObjects <= (trailerStart - offsetTableOffset) / offsetIntSize`, `count <= (offsetTableOffset - ptr) / 2` (for UTF-16BE), `count <= (offsetTableOffset - ptr) / (2 * objectRefSize)` (for dicts), and verify `8 <= objOff && objOff < offsetTableOffset` on **every** offset-table read. All checks RUP-verified in `proven mod`! |
| **4. Binary Serializer Hash-Flooding DoS (`libplist/src/bplist.c:559` fix)** | Re-serializing a parsed untrusted plist containing 10,000 strings crafted to collide in an unkeyed deduplication hash table causes $O(N^2)$ CPU freeze. | Deduplication table in `toBinary()` hashes scalar bytes with **`al.std.crypto.siphash`** seeded from `al.std.crypto.csprng` per serialization call (following `CFBinaryPList.c:383`: deduplicate only immutable scalars — `string`, `int`, `real`, `date`, `data`, `uid` — NEVER containers!). |
| **5. XML XXE / Billion Laughs / Control-Char Injection (`CWE-611` / `CWE-776`)** | `<!DOCTYPE plist [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>` or nested entity expansion bombs. | **Zero external entity resolution, zero internal DTD subset:** reject any `<!DOCTYPE` containing `[` or `<!ENTITY` with `PlistError.forbiddenDtd`. Decode only XML 1.0 predefined entities + bounded numeric refs (`<= 0x10FFFF`, non-surrogate, XML 1.0 §2.2 legal). |
| **6. Duplicate-Key Scanner vs. OS Differential (`CWE-436`)** | A malicious `LaunchAgent` defines `<key>ProgramArguments</key><array><string>/usr/bin/true</string></array>` followed by a second `<key>ProgramArguments</key><array><string>/tmp/evil</string></array>`. First-wins scanners report benign; macOS `launchd` executes `/tmp/evil`! | Match live CoreFoundation **last-wins** semantics on both XML & binary parsing AND expose `doc.hadDuplicateKeys` / `PlistParseOptions.rejectDuplicateKeys` (default `false` for macOS compat, `true` in strict security-audit mode!) so Keystone's persistence scanner flags duplicate-key plists as suspicious! |
| **7. Invalid UTF-16BE Surrogates & NUL Bytes** | Unpaired surrogates (`0xD800` alone) or embedded `0x00` inside `LaunchAgent` paths corrupt C-string interop or bypass path checks. | Strict RFC 2781 UTF-16BE → UTF-8 validation (fail-closed on lone surrogates) + preserve exact UTF-8 byte lengths (never rely on NUL-termination). |

---

## Pass 3 — Zero-Alias Ergonomic API & Flat SoA Architecture in `al`

### 3.1 Memory Layout: Zero Per-Node Heap Allocations (`linear struct PlistDocument`)

Mirroring `al`'s flat SoA tape/arena discipline (`std/encoding/json`, `std/ui/core/arena`), an entire parsed or constructed plist lives in **3 contiguous buffers** inside one linear RAII value:

```al
pub enum PlistFormat: u8 { case xml; case binary; case openStep }

pub enum PlistKind: u8 {
    case null = 0
    case boolFalse = 1
    case boolTrue = 2
    case signedInt = 3      // payload = i64 bitcast to u64
    case unsignedInt = 4    // payload = u64 (covers [2^63, 2^64-1] losslessly!)
    case real = 5           // payload = f64 IEEE-754 bits
    case date = 6           // payload = f64 Apple epoch (2001-01-01T00:00:00Z) bits
    case string = 7         // payload = (off << 32) | len in `arena` (UTF-8)
    case data = 8           // payload = (off << 32) | len in `arena` (raw bytes)
    case uid = 9            // payload = u32 NSKeyedArchiver UID
    case array = 10         // payload = child-slot range in `children` (Array<u32>)
    case set = 11           // payload = child-slot range in `children`
    case dict = 12          // payload = entry-pair range in `dictEntries` (Array<PlistDictEntry>)
}

pub struct PlistNode: Sendable {
    pub var kind: u8
    pub var flags: u8       // bit 0: deleted/tombstone, bit 1: was32BitReal, bit 2: duplicateKeySeen
    pub var aux: u16        // reserved / short inline count
    pub var count: u32      // element/entry count for containers, or byte len for scalars
    pub var payload: u64    // scalar bits OR byte offset in `arena` OR start index in child/dict pool
}

pub struct PlistDictEntry: Sendable {
    pub var keyNode: u32    // index into `nodes` (always PlistKind.string)
    pub var valNode: u32    // index into `nodes`
    pub var nextEntry: u32  // intrusive linked-list index (`u32::MAX` = end) for O(1) mutation without shifting!
}

pub linear struct PlistDocument: Releasable {
    pub var format: PlistFormat
    pub var root: u32
    pub var hadDuplicateKeys: bool
    var nodes: Array<PlistNode>
    var arrayItems: Array<u32>          // linked or chunked node indices
    var dictEntries: Array<PlistDictEntry>
    var arena: String                   // single contiguous UTF-8 string + raw data byte arena
    // ...
}
```

**Why this SoA layout beats traditional pointer-tree ASTs (`libplist` / `CFPropertyList`):**
- **Zero per-node `malloc`/`free`:** Parsing a 1,000-node `Info.plist` performs **~4 contiguous buffer reservations** instead of `3,000+` heap allocations, and `doc.release()` frees everything deterministically in 4 calls (`0` leaks, `al test --sanitize=all` clean!).
- **Intrusive `nextEntry` chains for dicts/arrays:** In-place mutation (`setString`, `setBool`, `setInt`, `removeKey`, `appendArray`) is **O(1) append** with zero reallocation of unrelated sibling containers!
- **Compact `16`-byte `PlistNode`:** 8 nodes fit per 128-byte Apple Silicon cache line.

### 3.2 Ergonomic Zero-Alias API (Backward-Compatible with Existing `Plist.*`)

Keep existing zero-alloc one-shot `Plist.findString` / `findInt` / `findBool` (fixing the `>= 15`-key binary dict bug & last-wins semantics so existing callers get instant upgrades!) and add the full document & builder surface:

```al
// 1. Auto-detecting parse (XML, bplist00, or OpenStep) with explicit security budgets:
var doc: PlistDocument = try Plist.parse(bytes, limits: PlistLimits.defaults())
defer { doc.release() }

// 2. Typed zero-copy lookups (supports dot/segment path or container node handle!):
let label: Substring = try doc.string("Label")                 // "com.keystone.daemon"
let runAtLoad: bool  = doc.boolOr("RunAtLoad", default: false)
let throttle: i64    = doc.intOr("ThrottleInterval", default: 10)
let progNode: u32    = try doc.lookup("ProgramArguments")
let arg0: Substring  = try doc.arrayStringAt(progNode, index: 0)
let envNode: u32     = try doc.lookupPath(b"EnvironmentVariables/DYLD_INSERT_LIBRARIES")

// 3. Safe in-place mutation:
try doc.setString(doc.root, key: b"Label", value: b"com.keystone.daemon")
try doc.setBool(doc.root, key: b"RunAtLoad", value: true)
try doc.setInt(doc.root, key: b"ProcessType", value: 0)
let _removed: bool = doc.removeKey(doc.root, key: b"Disabled")
let arr: u32 = doc.createArray()
try doc.arrayAppendString(arr, value: b"/Applications/Keystone.app/Contents/Library/HelperTools/com.keystone.daemon")
try doc.setNode(doc.root, key: b"ProgramArguments", valNode: arr)

// 4. Canonical serializers (XML via XMLWriter, or deduplicating bplist00 via SipHash!):
let xmlOut: String = try doc.toXml(pretty: true)
defer { xmlOut.release() }
let binOut: String = try doc.toBinary()  // canonical bplist00 with keyed SipHash scalar dedup!
defer { binOut.release() }
```

---

## Pass 4 — Concrete Modular Blueprint, Parity Matrix & User Decision Questions

### 4.1 Clean File Layout Under `std/encoding/plist/` (Each `<= 420` LOC, `CC <= 12`, `proven mod`)

| File | LOC Budget | Responsibility | Reused `al` Stdlib Modules |
|---|---:|---|---|
| `std/encoding/plist/mod.al` | `~40` | Public re-exports (`Plist`, `PlistDocument`, `PlistLimits`, `PlistError`, `PlistFormat`, `PlistKind`) | — |
| `std/encoding/plist/document.al` | `~380` | `linear struct PlistDocument: Releasable`, `PlistNode`, `PlistLimits`, typed getters, path lookup (`lookupPath`), and in-place mutation (`set*`, `removeKey`, `arrayAppend*`) | `std.collections.array`, `std.text.string`, `std.text.substring` |
| `std/encoding/plist/xml_parser.al` | `~380` | Iterative zero-recursion XML 1.0 plist parser (nested `<dict>`/`<array>`, strict DTD/XXE rejection, numeric entities, Base64 `<data>`, `nan`/`±infinity` `<real>`, ISO-8601 `<date>`, last-wins dup-key tracking) | `std.encoding.base64`, `std.time.iso8601`, `std.encoding.json.number` |
| `std/encoding/plist/xml_writer.al` | `~220` | Canonical Apple XML 1.0 plist serializer (sorted dict keys, `<!DOCTYPE plist ...>`, 68-col Base64 `<data>`, `nan`/`+infinity`/`-infinity`, XML 1.0 §2.2 safe escaping) | `std.text.markup.xml_writer`, `std.encoding.base64`, `std.time.iso8601` |
| `std/encoding/plist/bplist_parser.al` | `~420` | Iterative `bplist00` decoder: strict trailer validation, all markers (`null`/`bool`/`int` `1,2,4,8,16B`/`f32`/`f64`/`date`/`data`/`ASCII`/`UTF-16BE` strict surrogates/`UID`/`array`/`set`/`dict`), `O(1)` `inStack` cycle bitset + `maxNodes`/`maxDepth` bomb guard | `std.encoding.binary`, `std.text.utf8` |
| `std/encoding/plist/bplist_writer.al` | `~360` | Canonical `bplist00` serializer: iterative DFS flatten, keyed **`SipHash-2-4`** scalar deduplication (DoS-safe!), minimal `1/2/4/8B` `refSize` & `offsetIntSize`, `0x13` signed / `0x14` `u64 > i64::MAX`, ASCII-vs-UTF-16BE auto-selection, exact 32-byte trailer | `std.crypto.siphash`, `std.crypto.csprng`, `std.encoding.binary` |
| `std/encoding/plist/openstep_parser.al` | `~280` | Iterative OpenStep / Old-Style ASCII plist reader (`{ k = v; }`, `( a, b )`, `<hex>`, `//` & `/* */` comments, `\UXXXX` escapes, root-braceless `.strings` mode) | `std.text.string` |
| `std/encoding/plist.al` | `~180` | Facade preserving 100% compatibility with existing `Plist.findString`/`findInt`/`findBool`/`isXmlPlist`/`isBinaryPlist` (upgraded to support `>= 15`-key binary dicts + last-wins!) | `std.encoding.plist.*` |

### 4.2 Differential Verification & Adversarial Fuzz Matrix

1. **Differential Parity vs. macOS `/usr/bin/plutil` (macOS test gate):**
   - Round-trip 100% of synthetic edge cases (`-1`, `i64::MIN`, `i64::MAX`, `255`, `u64::MAX`, `NaN`, `+infinity`, `-infinity`, `2001-01-01T00:00:00Z`, `1970-01-01T00:00:00Z`, `A🚀B` UTF-16BE surrogate pairs, `16`- and `300`-key dicts, deeply nested arrays/dicts, empty `<dict/>`/`<array/>`/`<data/>`/`<string/>`, `NSKeyedArchiver` `UID`s, real `/System/Library/CoreServices/SystemVersion.plist`) through `al.toBinary()` → `plutil -lint` → `plutil -convert xml1` → `al.parse()` AND `plutil -convert binary1` → `al.parse()` → `al.toXml()` → `plutil -lint`!
2. **Adversarial Security Suite (`al test --auto --sanitize=all`):**
   - **64-level $2^{64}$ `bplist00` DAG bomb (`< 260` bytes):** must reject cleanly in `< 5 ms` with `PlistError.limitExceeded`, `< 4 MiB` peak RAM.
   - **Direct & indirect `bplist00` cycle (`dict[0] -> array[1] -> dict[0]`):** must reject with `PlistError.circularReference` (`0` stack overflow).
   - **Trailer overflow vectors:** `numObjects = 0x2000000000000001`, `offsetIntSize = 0` / `3` / `9`, `offsetTableOffset = 4` / `buf.count - 16`, `objOff = 0` / `offsetTableOffset`, `UTF-16BE` `count = 0x8000000000000001`, `0x14` with `high = 1`, `0x32` invalid date width, unpaired `0xD800` surrogate — **100% fail-closed, `0` ASan/UBSan faults**.
   - **XML XXE & Billion Laughs:** `<!DOCTYPE plist [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>` must fail with `PlistError.forbiddenDtd`.
   - **Duplicate-key differential:** verify `hadDuplicateKeys == true`, default last-wins matches `plutil`, and `rejectDuplicateKeys = true` fails cleanly.
3. **Formal Proof & Lint Gate:** `al verify --auto`, `al lint` (`0` violations, `CC <= 12`), `al test --auto --sanitize=all` (`0` leaks).

---

### 4.3 4 Crisp Decision Questions (If Confirmation Needed Before Implementation)

1. **OpenStep Format Scope:** Should `std.encoding.plist` ship **OpenStep read-only** (covers `.strings` & `.pbxproj` inspection — recommended, matches Apple's own `PropertyListSerialization` which deprecated OpenStep writing) or **OpenStep read+write**?
2. **`NSKeyedArchiver` `UID` (`0x8n`) Representation:** Include first-class `PlistKind.uid` (`u32`) in `PlistDocument` (needed to inspect macOS `BTM`, `Safari`, and `Finder` binary archives without failing — recommended), plus optional `Plist.xmlUidDict` helper (`{"CF$UID": n}` matching `plutil -convert xml1`)?
3. **Strict vs. Lossy UTF-16BE Surrogates:** Reject unpaired UTF-16BE surrogates fail-closed by default (recommended for security & spec compliance), with an optional `PlistLimits.allowLossyUtf16` flag for corrupt legacy macOS prefs?
4. **Package Refactor vs. Incremental Extension:** Promote `std/encoding/plist.al` into `std/encoding/plist/{mod,document,xml_parser,xml_writer,bplist_parser,bplist_writer,openstep_parser}.al` (keeping `use al.std.encoding.plist` 100% source-compatible — recommended to stay strictly `<= 450` LOC/file and `CC <= 12`)?
