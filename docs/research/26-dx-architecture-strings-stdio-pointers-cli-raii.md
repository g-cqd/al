# Deep Architectural Assessment: Strings, Stdio, Unsafe Pointer Ergonomics, Declarative CLI, String `switch`, and Auto-Release / Manual Deallocation

- **Date:** 2026-12-21
- **Scope:** Full empirical audit of `/Users/gc/Developer/al` (`std/`, `compiler/`, `examples/`) plus local `swift-argument-parser` reference inspection and live LLVM IR verification on `build/al`.

---

## 0. CRITICAL FINDING FIRST — Manual Deallocation & Missing Auto-Drop in Pure-`al`!

> *"I'd also like that we investigate manual dealloc that happens in various places, didn't we implement something to avoid having to do that manually?"*

**YES — you DID design & document it in Stage-0, and we just caught a MAJOR silent memory-leak gap in the pure-`al` (`compiler/emit/`) backend!**

### What Exists vs What Actually Happens Today
1. **The Contract (in `std/intrinsics/memory.al` & `compiler/verify/ownership_linear.al`):**
   - `Span<T>(heap: N)` / `Span<T>(capacity: N)` (when `> 4096` or dynamic) / `Span<T>(mapped: N)` are documented as *"automatically released when its enclosing scope ends"*.
   - `Releasable` `linear struct` types (any `linear struct` with a 0-arg `consuming fun release()`, such as `File`, `String`, `MarkupDocument`, `UIScene`, `GlyphRasterScratch`) are treated as **auto-released** by `compiler/verify/ownership_linear.al:22`:
     > *"A `Releasable` linear type (a zero-argument `release(move self)`) is released automatically at scope exit, as in Stage-0's auto-release, so it carries no obligation here."*
   - `Span<T>.allocate(count:)` + `.deallocate()` is the explicit manual escape hatch (`81` calls across the repo).
2. **What Pure-`al` `compiler/emit/` ACTUALLY Emits Today (Live IR Proof!):**
   - Running `./build/al emit-llvm` on a function with both `var s = Span<u8>(heap: 512)` and `let r = DummyRes.make()` (`linear struct` with `consuming fun release()`) produced:
     - `%v1 = call %al_span @HeapBuf__alloc(i64 512)`
     - `%v7 = call %al_obj @DummyRes__make()`
     - `ret i64 %v17` — **ZERO calls to `@HeapBuf__free` and ZERO calls to `@DummyRes__release`!**
   - **Live test result:** Our `@__al_bench_alloc_stat` probe confirmed **`allocs = 2, frees = 0` (`1,536 B` silently leaked!)**.
   - **Why developers were writing `96` `.deallocate()`, `75` `.release()`, `106` `UnsafeRawBuffer.free()`, and `112` `defer {}` blocks manually:**
     1. **Pure-`al` emitter regression (P0!):** `compiler/verify/ownership_linear.al` *assumes* Stage-0's auto-release happens (so it doesn't even warn you when you omit `.release()`!), while `compiler/emit/llvm_ast_stmt.al` & `c11_stmt.al` **only emit explicit `defer` blocks** and **never push automatic scope-exit cleanups** for `Span(heap:/capacity:/mapped:)` or `Releasable` linear structs! That means **648 `Span<T>(capacity:)` + 4 `Span<T>(heap:)` sites in `std/` silently leak heap memory under `build/al` today!**
     2. **Raw `u64` backing buffers (`UnsafeRawBuffer.alloc`/`free`):** Inside low-level `linear struct` implementations (`UIScene`, `MarkupDocument`, `FontData`, `String`), manual `UnsafeRawBuffer.free` inside `release()` is expected (just like Rust's `Drop::drop` for `Vec`), **not** at every caller!
     3. **Legacy `Span.allocate` + `defer { s.deallocate() }`:** `81` call sites use manual `Span.allocate` + `.deallocate()` solely because `Span(heap: n)` wasn't trusted to auto-free or didn't exist when written.

### Root Fix (Clean, Deterministic, Zero GC)
- **Step A1 (P0 Compiler Fix — ~60 LOC in `compiler/emit/llvm_ast_stmt.al` + `llvm_ast_assign.al` + `c11_stmt.al`):**
  - Reuse the existing `defer` stack (`bst[32..48]`) to automatically push synthetic scope-exit cleanups whenever a scope binds:
    1. A `Span<T>(heap: N)` / `Span<T>(capacity: N)` (heap path) → push `@HeapBuf__free(slot)` (skip if returned/moved out of scope!).
    2. A `Span<T>(mapped: N)` → push wipe + `@HeapBuf__munmap(slot)`.
    3. A `Releasable` `linear struct` (`consuming fun release()`) → push `@Type__release(slot)` guarded by a 1-bit `moved` flag (cleared to `0` if explicitly `consume`d, returned, or `.release()`d manually — preventing double-free!).
- **Step A2 (Stdlib Cleanup):** Once auto-release is live and verified with `@__al_bench_alloc_stat` (`allocs == frees` in CI!), replace manual `Span.allocate` + `defer { .deallocate() }` pairs with plain `var buf = Span<T>(heap: n)` and remove redundant caller-side `doc.release()` / `file.release()` boilerplate (keeping explicit `releaseZeroized()` for crypto secrets).

---

## 1. String Handling Audit — Why It Feels Awful & How to Make It Ergonomic

### Audited Pain Points in `/Users/gc/Developer/al`
Today the codebase is fractured across **THREE incompatible string representations** (`598` `Str`, `54` `String`, `3,754` `Span<u8>`):
1. **`Str` (`598` uses) is an opaque NUL-terminated C `const char*` with ZERO length, ZERO indexing, ZERO equality, and ZERO methods!**
   - To inspect a `Str`, developers write `unsafe { UnsafeRawBuffer.stringByte(s, at: i as u64) }` (**`78` raw unsafe call sites!**).
   - Every CLI/module hand-rolls its own `strEq`, `strLength`, `parseU64`, `startsWith` (**5 duplicated copies** in `al_pure_fs.al`, `al_style_io.al`, `cli_format.al`, `al_pure_cli.al`, `string.al`!).
   - `Str` cannot be compared with `==`, cannot be indexed with `s[i]`, cannot be passed to `Span<u8>` functions without `UnsafeRawBuffer.pointerToU64(s)`, and loses O(1) length!
2. **`Span<u8>` (`3,754` uses) is used as a string slice, but lacks string ergonomics:**
   - No `s == "foo"` operator (must call `Bytes.equals(s, at: 0, len: s.count, "foo")`!), no `s.hasPrefix("--")`, no `s.trim()`, no `s.split(',')`, no string interpolation `"hello \(name)"`, no `Str -> Span<u8>` O(1) conversion without `unsafe`.
3. **`String` (`std/text/string.al`, `54` uses — `0` in `examples/`!) is actually a great 24-byte SSO UTF-8 design, BUT:**
   - Currently blocked in `al_pure` (protocol/generic dispatch), requires manual `release()`, and isn't bridged to `Str` or `Span<u8>` seamlessly (`equalsString` requires manually passing `count: 20`!).
   - C-string FFI (`open`, `posix_spawn`, `argv`) forces `Str`, while pure-`al` APIs want `Span<u8>`, creating constant friction and `unsafe` pointer casts (`442` `pointerToU64` + `77` `u64ToPointer` calls!).

### SOTA Ergonomic Redesign (Swift-Aligned Naming + Systems Zero-Overhead Semantics)
Adopt **Swift-familiar naming** (eliminating `StrView` / Rust-isms) while keeping zero-GC systems semantics:
1. **`Substring` (`std/text/substring.al`) — Borrowed UTF-8 String Slice (fat pointer `(ptr, count: usize)` / `Span<u8>` view, zero-alloc, `Copy`, `Sendable`):**
   - Swift-idiomatic API (zero `unsafe` in callers!):
     - `.count`, `.isEmpty`, `.first`, `.last`, `s[i]`, `.slice(from:to:)`
     - `.equals(_ other)`, `.hasPrefix(_ prefix)`, `.hasSuffix(_ suffix)`, `.contains(_ needle)`, `.indexOf(_ byte)`
     - `.trimmed()`, `.dropFirst(_ n)`, `.dropLast(_ n)`, `.split(separator:)`
     - `.parseInt64()`, `.parseUInt64()`, `.parseFloat64()`
     - `Substring.fromCString(_ raw: Str)` (one safe O(n) bridge at `main(args)` / C FFI entry — **eliminates all 78 `UnsafeRawBuffer.stringByte` calls!**)
2. **`String` (`std/text/string.al`) — Owned 24-Byte SSO UTF-8 String (auto-released via Step A1!):**
   - Automatic `.substring` (`Substring`) & `.utf8` (`Span<u8>`) borrowing, `+=` / `+` concatenation, Swift-style `"\(expr)"` string interpolation lowering directly to a stack-buffered builder (zero heap alloc for `<= 16` B, auto-released on scope exit when `> 16` B!).
3. **`Str` / `CString` — Strictly at C-FFI Boundaries:**
   - String literals `"hello"` stay sentinel NUL-terminated in `.rodata` (Zig-style zero-copy C FFI) while exposing `Substring` / `String` APIs everywhere in `al` code.
4. **Clean `std/cli` Argument Access:**
   - Wrap `argc/argv` once into `Substring` arguments — **eliminating all 26 `UnsafeRawBuffer.argvAt` sites!**

---

## 2. String `switch` Statements — Design & Compiler Implementation

> *"Also regarding strings, it would be interesting to be able to use them in switch, that might simplify how we write code around them."*

**Huge win for readability** — look at `al_pure_cli.al`, `al_style.al`, `std/bench/cli.al`, `std/formal/smt_lexer.al`, and HTTP header/method routers: hundreds of lines of chained `if strEq(arg, "--json") { ... } else if strEq(arg, "--md") { ... }` collapse into:

```al
switch sub {
    case "self" { return AlBenchCLI.runSelf(args) }
    case "cmd" { return AlBenchCLI.runCmd(args) }
    case "http" { return AlBenchCLI.runHttp(args) }
    case "compare" { return AlBenchCLI.runCompare(args) }
    default { AlBenchCLI.printUsage() }
}
```

### Compiler Lowering (Fast, Zero-Alloc, ~50 LOC in `compiler/emit/llvm_ast_stmt.al`!)
Today `lowerSwitch` only compares integer/enum scrutinees with `icmp eq`. Adding string `switch` for `StrView` / `Span<u8>` / `Str` / `String` is remarkably clean and **faster than `if/else` chains**:
1. **Tier 1 (Small switches, `<= 8` arms):** Emit **length pre-switch** (`switch i64 %len`) + inline `i32`/`i64` word load comparison (for `<= 8`-byte literals like `"self"`, `"cmd"`, `"GET"`, `"POST"`, `"--md"` -> **single `icmp eq` instruction, 0 function calls!**) or `@memcmp` for longer strings.
2. **Tier 2 (Larger switches, `> 8` arms, e.g. lexer keywords / CLI flags):** Emit compile-time **length + first-byte / FNV-1a hash switch** (`switch i64 %hash`) followed by exact `memcmp` verification on the matched arm -> **O(1) branch dispatch with zero collision unsafety**!
3. Support multi-pattern arms too: `case "-h", "--help" { ... }`, `case "-n", "--requests" { ... }`.

---

## 3. Unified `stdin` / `stdout` / `stderr` (`std/io/stdio.al` & `std/io/console.al`)

### Audited Duplication Today
`native fun read` / `native fun write` are copy-pasted in **8 separate files** with **3 incompatible signatures** (`buf: Str`, `buf: Span<u8>`, `buf: inout Span<u8>`!), plus **5 separate hand-rolled `printStr`/`printU32`/`writeOut`/`println` helpers** across:
- `compiler/driver/al_pure_fs.al` (`printStr`, `printU32`, `printMs` — ignores short writes & `EINTR`!)
- `compiler/lint/al_style_io.al` (`print`, `printU32`, `printDiag`)
- `compiler/lint/al_style.al`, `compiler/tests/sh21_pure_al_native_cli.al`, `compiler/verify/ownership_env.al`
- `std/bench/cli.al` (`writeOut`, `println`), `std/bench/baseline.al`
- `std/io/file.al`, `std/io/atomic_file.al`

**Security, correctness & efficiency defects in these ad-hoc wrappers:**
- **No `EINTR` retry or partial-write loop** (`write(1, ...)` can legally return `< len` or `-1` with `EINTR` on pipes/TTYs, silently corrupting/truncating output!).
- **No buffering:** `al_pure_fs.al` makes 1 syscall per token (`printU32` + `printStr(".")` + `printStr("0")` + `printU32` = 4 `write(2)` syscalls for one float! `100×` slower than buffered I/O when piped).
- **No `stderr` separation:** Almost everything writes errors to fd `1` (`stdout`), breaking JSON/pipe consumers!
- **No TTY/ANSI awareness:** No `isatty(fd)` check, no `NO_COLOR` env check, no terminal width query (`TIOCGWINSZ`).
- **No `stdin` line/byte reader:** No clean buffered `Stdin.readLine()` / `Stdin.readAll()`.

### SOTA Design (Inspired by Rust `std::io::{BufWriter, BufReader, Stdout, Stderr, Stdin}` + Zig `std.io.Writer` + Go `bufio`)
Build **`std/io/stdio.al`** (re-exported by `std/io/mod.al`) as the **single canonical surface** across `std/`, `compiler/`, and `examples/`:
1. **Low-level safe POSIX stream primitives (`FDStream`):**
   - `FDStream.writeAll(fd, data) throws(IOError)` — loops on short writes AND retries `EINTR`, never truncates, handles `EPIPE` cleanly without silent data loss.
   - `FDStream.readSome(fd, &buf) throws(IOError) -> usize` — retries `EINTR`, returns `0` on EOF.
   - `FDStream.isTTY(fd) -> bool` (`isatty(fd) == 1`) & `FDStream.supportsColor(fd) -> bool` (respects `isatty`, `NO_COLOR`, `TERM != "dumb"`).
2. **Buffered Writers & Readers (`BufWriter` / `BufReader`, caller/stack-backed `4 KiB` buffer, zero heap alloc!):**
   - `BufWriter`: `writeBytes`, `writeStr`, `writeLine`, `writeU64`, `writeI64`, `writeF64(decimals:)`, `flush()` (auto-flushes on `\n` when `lineBuffered && isTTY`, and auto-flushes on scope exit via `Releasable`!).
   - `BufReader`: `readLine(into: &buf, maxLen:)` (bounded to prevent OOM DoS from unbounded stdin lines!), `readAll(into: &buf)`.
3. **Ergonomic Top-Level Facade (`Console` / `Stdio`):**
   - `Console.print(_ s)` / `Console.println(_ s)` (stdout, fd 1)
   - `Console.eprint(_ s)` / `Console.eprintln(_ s)` (stderr, fd 2 — clean pipe separation!)
   - `Console.stdoutWriter()` / `Console.stderrWriter()` / `Console.stdinReader()`
   - **Adoption:** Replace all 8 duplicated `native fun read/write` + 5 custom `print*` helpers across `compiler/` and `std/bench/` with `use al.std.io.stdio`.

---

## 4. Shorter, Type-Inferred Unsafe Pointer Notation (`*T` / `RawPtr<T>`)

### Audited Pain Points Today
Look at the sheer verbosity of unsafe memory code in `/Users/gc/Developer/al`:
- **`593` `UnsafeRawBuffer.load<T>(ptr, at: i)`**
- **`481` `UnsafeRawBuffer.store<T>(ptr, at: i, val)`**
- **`442` `UnsafeRawBuffer.pointerToU64(x)`**
- **`77` `UnsafeRawBuffer.u64ToPointer(x)`**
- **`78` `UnsafeRawBuffer.stringByte(s, at: i)`**
- **Total: `1,671` verbose `UnsafeRawBuffer.*` call sites**, where pointers are untyped `u64` integers (zero compile-time element-type checking, easy to mix `u32` vs `u64` stride offsets!).

Example of current code (`std/ui/core/arena.al` / `std/graphics/render/cpu_blur.al`):
```al
let p: u32 = UnsafeRawBuffer.load<u32>(src, at: rowOff +% (x as u64))
UnsafeRawBuffer.store<u32>(dst, at: dstRow +% (x as u64), out)
let ptr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(src) }
```

### Clean, `al`-Native Pointer Syntax (Zero `*mut` Rust-ism!)
`al` ALREADY uses **`let` vs `var`** (immutable vs mutable bindings, just like Swift!) and **`inout`** (mutable parameter borrows), NOT Rust's `mut`! So `*mut T` feels alien to `al`. Look at the 3 clean, `al`-native alternatives:

| Option | Immutable Pointer | Mutable Pointer | Nullable | Read / Write (`unsafe`) | Verdict |
|---|---|---|---|---|---|
| **A. `*let T` / `*var T`** *(Recommended — 100% consistent with `al`'s `let`/`var`!)* | `*T` *(shorthand for `*let T`)* | **`*var T`** | `(*T)?` / `(*var T)?` | `*p`, `p[i]`, `*p = v`, `p[i] = v` | **Most `al`-idiomatic!** Reuses the exact `let`/`var` vocabulary already in every line of `al`, no new keyword, visually crystal clear (`src: *u32`, `dst: *var u32`)! |
| **B. `let *T` / `var *T`** *(Mutability on the binding/param)* | `src: *u32` (read-only) | `dst: inout *u32` or `var dst: *u32` | `(*T)?` | `*p`, `p[i]`, `p[i] = v` | Shortest syntax (`*T` is the ONLY pointer type!), **caveat:** confounds "can I reassign the pointer variable `p = p + 1`?" vs "can I write through `*p = v`?" |
| **C. `*T` / `*inout T`** *(Matches `al` parameter mutability)* | `*T` | `*inout T` | `(*T)?` | `*p`, `p[i]`, `p[i] = v` | Consistent with `inout Span<T>`, slightly longer than `*var T` |

**Shipped Convention (User Approved): `*T` with `let` / `var` / `inout` (100% symmetric with `Span<T>`, zero `*inout`, zero `*mut`, `*void` opaque FFI, `u64 <-> *T` type/cast coalescing):**
```al
// Before (verbose untyped u64 intrinsics):
pub static fun copyPixels(_ src: u64, _ dst: u64, count: usize) spec { effects unsafe } {
    for i in 0..count {
        let p: u32 = UnsafeRawBuffer.load<u32>(src, at: i as u64)
        UnsafeRawBuffer.store<u32>(dst, at: i as u64, p)
    }
}

// After (*T + let/var/inout + coalescing — zero `*mut`, zero `*inout`, zero redundant casts!):
pub static fun copyPixels(_ src: *u32, _ dst: inout *u32, count: usize) spec { effects unsafe } {
    for i in 0..count {
        dst[i] = src[i]
    }
}

// Local bindings & coalescing:
let ro: *u32 = addr       // read-only (`ro[0] = v` compile-time rejected by `al-pure-check`!)
var rw: *u32 = addr       // writable (`rw[0] = v`, `rw[0] += 1`, `*rw = v`)
let back: u64 = rw        // direct ptr -> u64 coalescing
```

---

### Root Causes of Why String Code STILL Reads Hard (5 Concrete Fixes!)
Auditing the actual hotspots in `std/` (`cli_format.al`: 77 `write*` calls; `report.al`: 72; `charts.al`: 33; `serializer.al`: 32; `command.al`: 25 `sb.append` calls) shows **5 distinct readability killers** — not just one:

1. **Magic ASCII integers everywhere (`b == 34`, `b == 92`, `b == 61`, `out[0] = 48`)** — why?
   - **LIVE COMPILER BUG JUST CAUGHT:** `'a'` and `'\n'` character literals currently compile to **`ret i8 0`** in pure-`al`! (`compiler/lexer/scanners.al:184` lexes them, but `compiler/emit/` doesn't lower char-literal AST nodes!)
   - Fixing char literals (~15 LOC in `compiler/emit/`) turns `if b == 34 || b == 92 || b == 10` into **`if b == '"' || b == '\\' || b == '\n'`** across every parser and formatter!
2. **Manual cursor plumbing & 20-line `.append(...)` walls (`c = writeBytes(&out, pos: c, ...)`, `sb.append(...); sb.appendFixed2(...)`)** — why?
   - No working **string interpolation `"\(expr)"`** and no working **multiline `"""..."""`** yet!
   - Once P2A + P2B land, a 25-line `formatJson` / `formatSummaryLine` / `formatZshCompletion` collapses to **1 readable interpolated template**!
3. **Verbose method names instead of operators (`s.equalsLiteral("--json")` instead of `s == "--json"`, `Substring.fromSpan("foo")` instead of `"foo"`):**
   - Adding **`==` / `!=` on `Substring` / `Span<u8>` / `String` against string literals** + **implicit `Span<u8>`/`"..."` → `Substring` conversion** turns:
     - `if sub.equalsLiteral("self")` → **`if sub == "self"`** (or **`switch sub { case "self" ... }`**!)
     - `Substring.fromSpan("al-bench")` → **`"al-bench"`**!
4. **No `+` concatenation / `+=` append operator on `String` / `StringBuilder`:**
   - Writing `sb += "hello"` or `let full = prefix + "/" + name` reads 3× cleaner than `sb.append("hello")`.
5. **No built-in formatting specifiers inside interpolation (`\(x, .fixed(2))` or `\(x.fixed2)`):**
   - For numeric output (JSON, Markdown tables, CLI summaries), `"\(res.timeMedianNs.fixed2) ± \(res.timeMoE95Ns.fixed2) ns/op"` eliminates ALL 182 `BenchReport.writeBytes`/`writeFixed2`/`writeU64` calls in `std/bench/`!

---

## 5. `std/cli` — Declarative Argument Parser (Inspired by Apple's `swift-argument-parser`)

Auditing `swift-argument-parser` (locally in our SwiftPM cache) alongside `al`'s 3 hand-written CLI parsers (`compiler/driver/al_pure_cli.al`, `compiler/lint/al_style.al`, `std/bench/cli.al`) shows why a standard `std/cli` library pays off immediately:

### What Makes `swift-argument-parser` Great (Adapted to Pure `al` Without Reflection/Macros Required First!)
`swift-argument-parser` separates CLI definition into clean primitives:
- **`CommandSpec` (`CommandConfiguration`):** `name`, `abstract`, `version`, `subcommands`, `defaultSubcommand` → **auto-generates `--help`, `-h`, `--version`, usage errors, and shell completions (`zsh`/`bash`/`fish`)!**
- **Typed option descriptors (`Flag`, `Option`, `Argument`):**
  - Short + long names (`-n` / `--requests`, `-q` / `--qps`, `--latency-correction`)
  - Combined short flags (`-abc`), `--key=value` AND `--key value`, `--` end-of-options terminator (critical for `al-bench cmd -- 'cmdA' 'cmdB'`!)
  - Typed parsers (`u64`, `i64`, `f64`, `bool`, `StrView`, enum choices like `--cluster p|e`) with default values, bounds validation, and exact error messages (`error: invalid value 'abc' for '--rounds': expected integer`).
  - Repeatable options (`-I path1 -I path2`) & variadic positionals (`<files...>`).

### Two-Tier Rollout for `std/cli`
1. **Tier 1 (Immediate, Pure-`al` Zero-Macro Builder API — Works on `build/al` Today!):**
   - `std/cli/args.al`: `ArgCursor` / `ArgParser` wrapping `argc/argv` safely as `StrView` (zero `unsafe` in callers!) supporting:
     - `--flag`, `-f`, `--opt=val`, `--opt val`, `--` separator, subcommand dispatch (`switch cmd { case "self" ... }`), typed `.readU64()`, `.readF64()`, `.readChoice(...)`, `.readPath()`.
   - `std/cli/command.al`: Declarative `CommandSchema` (`addFlag`, `addOption`, `addPositional`, `addSubcommand`) with **automatic `--help` table formatting**, **automatic validation errors to `stderr` + exit code `2`**, and **`--generate-completion-script zsh|bash|fish`**!
   - **Immediate Dogfooding:** Migrate `std/bench/cli.al`, `compiler/lint/al_style.al`, and `compiler/driver/al_pure_cli.al` — deleting ~250 lines of duplicate `while i < argc` parsing boilerplate!
2. **Tier 2 (Future Macro Sugar — True `swift-argument-parser` Ergonomics):**
   - Once pure-`al` `@macro` expansion is wired, layer `@Command`, `@Flag`, `@Option`, `@Argument` struct annotations right on top of `CommandSchema`!

---

## 6. Cross-Language SOTA Comparison (Rust, Swift, Zig, Go, Odin, C3, C++23)

Comparing the best modern systems & ergonomics-focused languages reveals clear winning designs — and traps to avoid — for each of our 6 topics:

### 6.1 Strings (`&str`/`String`, `[]const u8`, `String`/`Substring`, `string`)
| Language | Borrowed / Owned Types | Key Strengths | Traps to Avoid | What `al` Should Adopt |
|---|---|---|---|---|
| **Rust** | `&str` (fat ptr, UTF-8 guaranteed) + `String` (owned heap, `Deref<Target=str>`) + `CStr`/`CString` | Zero-cost slices, `==`/`!=` work seamlessly across `&str`/`String`, rich iterator/split/trim API, strict C-FFI separation (`CStr`) | `String` always heap-allocates (no SSO); `.to_string()`/`.as_str()` noise; indexing disallowed (`s[i]`) | **`StrView` (fat ptr `(ptr, len)`) + 24-byte SSO `String` + `CStr` only at FFI**, with `==`/`!=` across `StrView`/`String` and `.utf8`/`.scalars` views |
| **Swift** | `String` (16B SSO, CoW, Unicode grapheme clusters) + `Substring` + `StringProtocol` + `"\(expr)"` | Best-in-class ergonomics: `"\(x)"` interpolation, `StaticString`, rich `.hasPrefix`/`.split`/`.trimmed`, zero-alloc SSO up to 15B | CoW atomic refcounts & opaque `String.Index` (O(n) indexing surprises systems devs, heavy runtime ICU tables) | **Swift's `"\(expr)"` interpolation + 16B SSO + readable method names**, **WITHOUT** hidden CoW refcounts or ICU bloat |
| **Zig** | `[]const u8` (plain byte slice) + `[:0]const u8` (sentinel-terminated for C FFI!) | Zero hidden allocations; sentinel `[:0]const u8` makes string literals work as BOTH O(1)-length slices AND C `const char*` with zero copies! | No dedicated string type (must call `std.mem.eql(u8, a, b)` everywhere — exact boilerplate `al` suffers from today!) | **Zig's sentinel-terminated string literal guarantee** (literals in `.rodata` already end in `\0`, so `StrView` coerces to `CStr` in O(1)!) **PLUS** real `==` & methods! |
| **Go** | `string` (immutable `(ptr, len)` fat ptr, UTF-8 by convention) + `strings.Builder` | Dead-simple mental model (`==`, `<`, `s[a:b]`, `len(s)`, native `switch s`), almost zero friction | GC-backed heap copies on `[]byte <-> string` | **Go's dead-simple `==`, slicing `s[lo..hi]`, and native `switch s`** |
| **Odin / C3** | `string` (`{ptr, len}`) + `cstring` (`*u8`) | Explicit `string` vs `cstring` separation + built-in `switch str` + `@fmt` | No ownership/lifetime enforcement on backing memory | **Clear `StrView` vs `CStr` separation + zero-alloc `switch`** |

**Winner Synthesis for `al`:** **Zig's zero-copy sentinel literal + Rust's `&str`/`CStr` + Swift's 16B SSO & `"\(x)"` interpolation + Go's `==` & `switch s`** — zero GC, zero refcounting, zero `UnsafeRawBuffer.stringByte`!

---

### 6.2 `stdin` / `stdout` / `stderr` & Buffered I/O
| Language | Core Abstraction | Strengths | Traps to Avoid | What `al` Should Adopt |
|---|---|---|---|---|
| **Rust** | `std::io::{Read, Write, BufRead, BufWriter, BufReader}` + `StdoutLock` + `println!`/`eprintln!` | Explicit `BufWriter` eliminates per-token syscalls; `eprintln!` makes stderr first-class; `write_all` handles short writes + `EINTR`; `IsTerminal` in stdlib | Unbuffered/line-buffered `stdout()` acquires a global mutex on EVERY `println!` (`10×` slower in loops unless manually `.lock()`ed!) | **`FDStream.writeAll` (`EINTR` + partial-write safe) + explicit stack-backed `BufWriter` (zero-alloc, zero-mutex hot path) + first-class `Console.println` / `Console.eprintln` + `isTTY`/`supportsColor`** |
| **Zig** | `std.io.GenericWriter` / `std.io.BufferedWriter(4096, ...)` (comptime-specialized, zero-alloc!) | Zero vtable overhead, caller/stack-owned buffer (`4 KiB`), composable across `stdout`, files, sockets, and in-memory byte buffers! | Verbose `const stdout = std.io.getStdOut().writer(); var bw = std.io.bufferedWriter(stdout);` ceremony for a 1-line print | **Zig's zero-alloc stack-buffered `BufWriter` engine UNDER a 1-line `Console.println` / `Console.eprintln` ergonomic facade** |
| **Go** | `io.Reader` / `io.Writer` + `bufio.Writer` / `bufio.Scanner` + `fmt.Println` | Tiny 1-method interface makes every stream composable (files, TCP, pipes, test buffers) | Interface boxing allocates on escape; `bufio.Scanner` fails silently at 64 KiB token cap unless configured | **Unified `ByteWriter`/`ByteReader` seam (works on stdout, stderr, files, TCP, and `InMemoryBuffer` for tests) + explicit `maxLineBytes` DoS cap** |
| **Swift** | `print(..., to: &stream)` + `FileHandle.standardOutput` + `TextOutputStream` | Super readable `print()` / `TextOutputStream` | `FileHandle` uses Foundation ObjC/NSData overhead; no standard buffered reader in stdlib | **Clean `TextOutputStream` / `Console.println` ergonomics backed by pure POSIX `BufWriter`** |

---

### 6.3 Unsafe Pointer Ergonomics (`*T` vs `UnsafePointer<T>` vs `UnsafeRawBuffer`)
| Language | Syntax | Strengths | Traps to Avoid | What `al` Should Adopt |
|---|---|---|---|---|
| **Zig** | `*T` (single-item, non-null), `[*]T` (many-item), `[*c]T` (C FFI), `?*T` (nullable!), `ptr.*`, `ptr[i]` | **Best pointer type system in existence:** distinguishes single-item (`*T`) vs array (`[*]T`) vs nullable (`?*T`); `ptr[i]` infers `T` cleanly; impossible to accidentally dereference null! | `ptr.*` postfix syntax feels unfamiliar to C/Swift/Rust devs | **Typed `*T` / `*mut T` (non-null by default, `(*T)?` for nullable!) with `p[i]` / `*p` inferring `T` inside `unsafe { ... }`** |
| **Odin** | `^T` (single), `[^]T` (multi-pointer), `rawptr`, `p^`, `p[i]` | Clean `rawptr` vs `[^]T`, `p[i]` indexing with zero cast noise | Non-standard `^` caret syntax | **Clear `RawPtr` (`*void`) vs typed `*T` with `p[i]` element indexing** |
| **Rust** | `*const T` / `*mut T`, `NonNull<T>`, `ptr.add(i)` | Mandatory `unsafe {}` block boundary; explicit mutability (`*const` vs `*mut`) | No `p[i]` indexing on raw pointers (`*p.add(i)` is clunky!) | **Rust's mandatory `unsafe {}` boundary + mutability (`*T` vs `*mut T`), upgraded with `p[i]` indexing!** |
| **Swift** | `UnsafePointer<T>`, `UnsafeMutablePointer<T>`, `UnsafeBufferPointer<T>`, `p[i]`, `p.pointee` | Familiar `p[i]` indexing & `UnsafeBufferPointer` (`Span<T>`!) | `UnsafeMutableRawBufferPointer.assumingMemoryBound(to:)` is famously verbose — similar to `al`'s current `UnsafeRawBuffer.load<T>` pain! | **Keep `Span<T>` as the safe default, use concise `*T` / `*mut T` (not 30-char names!) for raw FFI/arena internals** |

---

### 6.4 Declarative CLI Frameworks (`swift-argument-parser`, Rust `clap`, Go `cobra`/`kong`, Zig `zig-clap`)
| Language / Library | Style | Strengths | Traps to Avoid | What `al` Should Adopt |
|---|---|---|---|---|
| **Swift (`swift-argument-parser`)** | Declarative `@Flag`, `@Option`, `@Argument`, `ParsableCommand`, `CommandConfiguration` | Best DX in the industry: zero-boilerplate subcommands, auto-generated `--help`, typo suggestions (`Did you mean '--rounds'?`), shell completions (`zsh`/`bash`/`fish`), testable `parse(["..."])` | Relies on Swift property wrappers + runtime Mirror reflection (slow cold compile / metadata bloat) | **Exact `CommandConfiguration` / `Flag` / `Option` / `Argument` mental model, auto `--help`, typo hints, `--generate-completion-script`, and testable `parse(args)`** |
| **Rust (`clap` derive + builder)** | Dual API: **Builder (`Command::new`)** + **`#[derive(Parser)]` macro** on top | Builder API works with ZERO macros/reflection and fast compile times; derive macro layers cleanly on top later; handles `--key=val`, `-abc` combined short flags, `--` passthrough, value ranges, and colored errors | Heavy proc-macro compile time in Rust (~10s cold build) | **`clap`'s two-tier architecture: zero-macro pure-`al` `CommandSchema` builder NOW (0 ms macro overhead), plus `@Command`/`@Option` macro layer later!** |
| **Go (`kong` / `cobra`)** | Struct-tag / command-tree | Clean subcommand trees, `env:` fallback (`AL_TEST_JOBS`) | Stringly-typed struct tags lose compile-time type safety | **First-class env-var fallback (`env: "AL_TEST_JOBS"`) + subcommand trees** |

---

### 6.5 String `switch` Statements
| Language | Mechanism | Performance & Ergonomics | What `al` Should Adopt |
|---|---|---|---|
| **Go** | Native `switch s { case "a", "b": ... }` | Super readable, supports multi-case arms; compiler lowers to length + binary search / jump table | **Identical clean multi-pattern syntax: `case "-h", "--help" { ... }`** |
| **Swift** | Native `switch s { case "a", "b": ... }` | Exhaustive `default:` check, pattern binding, zero boilerplate | **Require `default:` (exhaustiveness), works seamlessly on `StrView`, `Str`, `String`, `Span<u8>`** |
| **Rust** | `match s { "a" \| "b" => ..., _ => ... }` | Zero-alloc static `&str` matching, works on `.as_str()` directly | **Length pre-switch + inline `i32`/`i64` word `icmp` for `<= 8`B literals, FNV-1a hash switch + exact `memcmp` guard for `> 8` arms** |
| **C# / Java 21** | Native `switch (str)` | Compiler automatically lowers `> 6` arms to hash-switch + `Equals` verification (O(1) dispatch!) | **Exact same 2-tier lowering (`<= 8` arms inline word cmp, `> 8` arms hash switch + exact `memcmp`)** |

---

### 6.6 Deterministic Auto-Release / RAII Without GC (Why Manual `deallocate()` Shouldn't Be Needed!)
| Language | Ownership & Cleanup Model | Strengths | Traps to Avoid | What `al` Should Adopt |
|---|---|---|---|---|
| **Rust** | Affine types + `Drop::drop(&mut self)` (compiler-emitted LIFO scope exit + move-tracking drop flags) | **Gold standard:** zero manual `free()`/`close()`, zero GC, zero leaks across early `return`/`?` error paths, zero double-free | `Drop` cannot return errors (can't fail on `close(fd)`), and doesn't distinguish "must-acknowledge" resources (like linear proof tokens or `commit()`/`rollback()` transactions) from "auto-close" resources | **`al`'s ALREADY-DESIGNED superior hybrid:**<br>1. **Auto-released `Releasable` linear types** (like `File`, `String`, `UIScene`, `Span(heap:)`) → compiler emits LIFO scope-exit `release()` with a 1-bit move flag (like Rust `Drop`!).<br>2. **Strict `linear struct` (without `Releasable`)** → compile-time **must-consume** obligation (like Vale/Austral — impossible to silently drop a DB transaction or zeroized crypto key!). |
| **Swift 6 (`~Copyable`)** | Noncopyable value types + `deinit` + `consuming func` (`discard self` suppresses `deinit`!) | **`consuming fun releaseZeroized()` + `discard self` pattern is brilliant:** normally `deinit`/`release()` runs automatically at scope exit, OR you can call an explicit consuming method (e.g. `file.syncAndClose()` / `secret.releaseZeroized()`) that suppresses the default auto-release! | Still evolving across generics & collections in Swift 6 | **Adopt Swift's `discard self` / move-flag semantics:** calling `secret.releaseZeroized()` or returning/consuming a value clears its 1-bit live flag so auto-`release()` does NOT run a second time! |
| **Zig** | Explicit allocators + `defer` / `errdefer` (no hidden destructors) | 100% explicit control, `errdefer` shines for partial-init cleanup | Easy to forget `defer` in non-test code without a leak-checking GPA; noisy in everyday app code | **Keep `defer` / `errdefer` for ad-hoc cleanup & partial-init (like `MarkupDocument.freePartial`), NOT for every single `Span` or `String`!** |
| **C++23** | RAII destructors (`std::unique_ptr`, `std::vector`) | Zero manual `delete` in idiomatic code | Silent copies, moved-from zombie objects (use-after-move compiles!), exception-unwinding bloat | **Zero silent copies, compile-time use-after-move rejection (already in `compiler/verify/ownership_linear.al`!), zero unwinding tables** |

---

## 8. Deep Audit: Multiline Strings (`"""`), Raw Strings (`#"..."#`) & String Interpolation (`"\(expr)"`)

Auditing `compiler/lexer/scanners.al`, `compiler/emit/llvm_expr_p4.al`, `compiler/emit/llvm_render_names.al`, and `compiler/driver/al_pure_capi_decl.al` exposed **why constructing large multi-line output feels painful right now — the lexer ALREADY supports all 3 features, while the pure-`al` emitter ignores them!**

| Feature | Lexer (`compiler/lexer/scanners.al`) | Formatter/Linter (`compiler/lint/`) | Pure-`al` Emitter (`llvm_expr_p4`, `al_pure_capi_decl`, `llvm_render_names`) | Actual Usage Repo-Wide |
|---|---|---|---|---|
| **Multiline `"""..."""`** | **Implemented** (`isTripleQuote`, `scanStringEnd` L158) | **Implemented** (`scanTripleQuoteInline`, `scanMultilineState`) | **BROKEN!** Strips only `1` quote (`off + 1`, `len - 2`), leaving `""` garbage at start/end, no Swift-style closing-delimiter dedent, and silently truncates at **`1024` bytes** (`var unesc = Span<u8>(stack: 1024)` in `al_pure_capi_decl.al:81`!) | **0 uses** |
| **Raw `#"..."#` / `#"""..."""#`** | **Implemented** (`hashes`, `matchesCloseDelimiter`) | Supported | **BROKEN!** Leaves `#` prefixes/suffixes in the emitted bytes and still decodes `\n` escapes | **0 uses** |
| **Interpolation `"\(expr)"` / `"""... \(expr) ..."""`** | **Implemented!** (`matchesInterp` L52, `skipInterpParens` L73 — even `#"\#(expr)"#`!) | Supported | **NOT LOWERED AT ALL!** Emits literal characters `(n)` instead of evaluating `expr`! | **0 uses** |

### Why Building Big Output Currently Hurts (Concrete Example from `std/cli/command.al` & `std/bench/report.al`)
Today, emitting a 6-line zsh completion script or a benchmark JSON record requires **15–30 imperative `c = writeBytes(&out, pos: c, ...)` calls**:
```al
// Today (15 imperative cursor-plumbing statements just for 5 lines of text!):
var c: usize = 0
c = Substring.fromSpan("#compdef ").copyInto(&out, at: c)
c = Substring.fromSpan(commandName).copyInto(&out, at: c)
c = Substring.fromSpan("\n_").copyInto(&out, at: c)
c = Substring.fromSpan(commandName).copyInto(&out, at: c)
c = Substring.fromSpan("() {\n  local -a cmds=(").copyInto(&out, at: c)
...
```

With **working multiline `"""`, raw `#"""`, and `"\(expr)"` interpolation** (lowering into a stack-or-heap `StringBuilder` / `String` with zero cursor math!):
```al
// Target (5 lines — 100% Swift ergonomics, zero manual cursor math, zero-alloc for <=16B or stack buffer!):
let script = """
    #compdef \(commandName)
    _\(commandName)() {
      local -a cmds=(\(subcommands))
      _describe 'command' cmds
    }
    compdef _\(commandName) \(commandName)
    """
```
And for JSON / Markdown / `--help`:
```al
let json = """
    {"name":"\(name)","iters":\(res.iterationsPerRound),"time_ns_median":\(res.timeMedianNs.fixed(2)),"ipc":\(res.medianIpc.fixed(2))}
    """
```

### Exact 3-Part Fix Plan (Cleanly Split Across Both Lanes!)
1. **Fix `"""` Multiline + `#"..."#` Raw String Decoding in Pure-`al` Emitter (`main` — ~55 LOC across `llvm_expr_p4.al`, `al_pure_capi_decl.al`, `llvm_render_names.al`):**
   - Detect leading `hashes` (`#` count) and `isTriple` (`"""`) identically to `compiler/lexer/scanners.al`.
   - For `"""`: implement **Swift-style closing-delimiter indentation stripping** (strip leading newline after opening `"""`, compute indent column of closing `"""`, strip that prefix from every non-blank line).
   - For `hashes > 0`: disable `\` escapes unless preceded by `hashes` `#`s (`\#n`).
   - Lift the hardcoded `1024`-byte `unesc` truncation cap in `al_pure_capi_decl.al:81` (use `Span<u8>(heap: rawLen + 1)` when `rawLen >= 1024`, auto-freed!).
2. **Implement Pure-`al` String Interpolation `"\(expr)"` & `"""...\(expr)..."""` (`main` — ~90 LOC in `compiler/ast/parse_expr.al` + `compiler/emit/llvm_lower_expr.al`):**
   - When a string token has interpolation flag (`meta[1] & 16` — already set by `scanners.al`!), split into alternating literal chunks + parsed sub-expressions (`u64`/`i64`/`f64`/`bool`/`Substring`/`String`/`Span<u8>`).
   - Lower directly into a **`StringBuilder` / `String` construction sequence** (`pushBytes`, `pushU64`, `pushI64`, `pushF64`, `pushSubstring`) — **zero format-string runtime parsing, 100% type-checked at compile time, and auto-released via P0!**
   - Bonus (like Swift `StringInterpolation` / Rust `format_args!`): support writing directly into `Console.println("median = \(res.timeMedianNs) ns/op")` with **zero heap allocation** by streaming segments directly into a stack `BufWriter`!
3. **Immediate Pure-`al` Stdlib Companion (`thread-13` — `std/text/string_builder.al`):**
   - Build a clean, chainable, zero-cursor-math **`StringBuilder`** (stack-backed or auto-growing SSO) with `.append`, `.line`, `.u64`, `.i64`, `.fixed2`, `.keyValue`, `.indented` right now so `std/bench/report.al`, `std/bench/charts.al`, `std/cli/command.al`, and `std/bench/cli_format.al` already become dramatically cleaner today — AND `StringBuilder` becomes the exact runtime target that `"\(expr)"` lowers into in Step 2!


| Priority | Initiative | Owner Lane | Status |
|---|---|---|---|
| **P0 (Urgent Correctness)** | **Pure-`al` Scope-Exit RAII Auto-Release / Auto-Free** (`compiler/emit/llvm_raii.al`) for `Span(heap:/capacity:/mapped:)`, `Releasable` linear structs, and `async let` handles | `main` (`compiler/`) | **SHIPPED & VERIFIED** (`0` leaks under `@__al_bench_alloc_stat`) |
| **P1 (Immediate DX Win)** | **`std/io/stdio.al` (`Console`, `BufWriter`, `BufReader`, `FDStream`)**, **`std/text/substring.al` (`Substring`)**, **`std/text/string_builder.al` (`StringBuilder`)**, **`std/cli/` (`ArgParser`, `CommandSchema`, auto `--help`, completions)** | `thread-13` (`std/`) | **SHIPPED & VERIFIED** (`Waves B1–B3`) |
| **P2A/P2B (String Ergonomics)** | Char literals `'a'`/`'\n'`, Swift-dedent `"""..."""` & raw `#"..."#` (`>1024`B lifted), `"\(expr)"` / `\(v, fixed: 2)` / `\(obj.method())`, native `==`/`!=` + `switch` on `Str`/`Span<u8>`/`Substring`, `+`/`+=`, general **`ExpressibleByStringLiteral`** protocol dispatch | `main` + `thread-13` | **SHIPPED & VERIFIED** (`d27b452..a7f759a`, `Waves B1–B2B-3`) |
| **P3 (Unsafe Pointer Ergonomics)** | **Final settled syntax: `*T + let / var / inout`** (retired `*inout T` / `*mut T` completely!): `let p: *T` (read-only), `var p: *T` (writable), `_ p: inout *T` (writable param), `*void`, `span.rawPtr`, `*u8`/`*i8`/`*u16`/`*i16`/`*u32`/`*i32`/`*u64`/`*i64`/`*f32`/`*f64` + compile-time read-only enforcement in `fun` & `test` + **type/cast coalescing** (`redundant_type_cast` lint `mask=64`) | `main` + `thread-13` | **SHIPPED & VERIFIED** (`49dee75b`, `59a996fb`, `7c8f67e6`, `Waves B3–B10`) |
| **P4 (Full Adoption Sweep)** | Full repo-wide adoption across `std/` + `examples/` (`Waves B1–B12`, `t340–t353`) | `thread-13` (`std/`, `examples/`) | **100% COMPLETE (disjoint lane)** — **`0`** `UnsafeRawBuffer.{load,store,pointerToU64,stringByte}` calls across ALL **328/328** disjoint `std/` + `examples/` files (including `std/text/string.al`), **`0`** `writeWord(0x...)` calls, **`0`** lint violations (`328` files), **`0`** files `>480`L, **`114/114`** `proven mod` files RUP-verified across `std/`. |
