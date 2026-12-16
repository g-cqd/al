# 4-pass research: static properties, target conditions, documentation from source

Scope: three language and tooling gaps, plus a handover brief for symbol- and shape-aware UI transitions (owned
by thread-8). Measured on `main` at `d5fcd83`.

Evidence labels: **OBSERVED** was run or read in this repository. **DOCS** was checked against Apple's
documentation index. **RECALLED** is other languages' behaviour stated from memory and not re-verified here.

## Summary

| Topic | Today | Proposed |
|---|---|---|
| Static properties | `const` exists, is a hidden zero-argument function, works for scalars only, and is used nowhere. The stdlib declares 344 zero-argument functions instead. | `static let` in types and `let` at module level, evaluated at compile time and substituted at each use. No lazy initialisation, no address. |
| Target conditions | None. `#if` is a parse error. Darwin and Linux code live in separate modules. The deployment version is hardcoded. | No preprocessor. `Target.os`, `Target.arch`, `Target.minimumOS` are constants; `if` and `switch` on constants select code, also at declaration level. Every supported target is checked. OS availability is a `requires`. |
| Documentation | `al doc` already builds a symbol graph from `///` comments. The site is produced outside the repository and covers 34 of 144 modules. 334 public symbols and all 693 members have no summary. | One source of truth: comments. Member comments, compiled examples, intrinsics documented in source, a missing-doc rule ratcheted per directory, and a CI drift check. |
| UI transitions | Scalar springs, an SDF shape family, no transition or symbol model. | Handed to thread-8 with the findings in the last section. |

---

## Pass 1: what exists (OBSERVED)

### 1.1 Static properties

- `const name: T = expr` parses at module level (`Parser+Decl.swift:49`) and inside a struct
  (`Parser+StructAndEnum.swift:239`). It becomes a function `__const_name` with `ensures result == expr`.
- It is emitted as `define … @__const_limit() … alwaysinline { ret i32 64 }` and every use is a `call`.
- A struct-valued constant fails verification:
  `const red: Color = Color(r: 255, g: 0, b: 0)` gives
  `verify error [Color.__const_red]: typeError("'=' operand sort mismatch")`.
- `.red` where a `Color` is expected does not resolve to a constant
  (`cannot resolve '.red': no type is expected here, or the expected type has no such member`).
- A constant is not accepted where the language needs one:
  - `Span<u8>(stack: size)` with `const size: usize = 16` gives `a stack span needs a constant element count`;
  - `case Kind.ping { … }` gives `ParseError: expected pattern, found 'Kind'`.
- `static let x: u8 = 6` in a struct and `let x: u8 = 6` at module level are parse errors.
- `const` occurs 0 times in `stdlib/`, `examples/` and `bootstrap/`.
- The stdlib has 344 zero-argument functions without `self` in type bodies (http 133, ui 93, net 45, io 19,
  crypto 13, testing 12, gpu 8, others 21). Typical:
  `pub fun data() -> u8 spec { ensures result == 0 } { 0 }` (`stdlib/http/h2.al:21`),
  `pub fun rect() -> u32 { 1 }` (`stdlib/ui/render.al:14`).
- Cost of that pattern:
  - tests link at `-O0` (`AlTestRunner.swift:132`); a plain zero-argument `fun` gets `inlinehint`, not
    `alwaysinline` (`LLVMEmitter+Concurrency.swift:66-71`), so each read is a real call there;
  - release builds run `-O3` (`InProcessLLVM.swift:223`), where the calls are expected to inline. Not measured;
  - every such function is one proof obligation and one call summary per use for the verifier.

### 1.2 Target conditions

- `#if os(macOS)` is a parse error (`expected comptime parameter name, found 'if'`). `#{ … }` comptime blocks
  parse and are skipped by the checker (`Checker.swift:370`).
- Targets are a closed set in the emitter: `darwinArm64`, `iosArm64`, `iosArm64Simulator`, `linuxX86_64`
  (`LLVMEmitter.swift:9`). `Checker.check(_:)` takes no target.
- The deployment version is hardcoded: `-platform_version macos 14.0.0 14.0.0` (`LinkerDriver.swift:127`) and
  `arm64-apple-ios18.0` (`LLVMEmitter.swift:148`). No flag or manifest key sets it.
- Platform differences are handled by separate modules with no selection: `stdlib/net/reactor.al` (Darwin
  `kqueue`) and `stdlib/net/epoll.al` (Linux), or inside the compiler's runtime header.
- `target(neon|avx2|metal|ane|…) fun` exists as a hardware-specialisation tag read by the IR lowering and the
  Metal and Neural Engine emitters. It is a different axis (CPU and GPU features) and is left as it is.

### 1.3 Documentation

- `al doc <dir> -o api-index.json` builds a graph of modules, symbols, signatures, spec summaries, proof status,
  definition lines and references from `///` comments (`Sources/AlDoc`, 1106 lines). The comment format has
  Markdown, `[[Symbol]]` links and `@param`, `@returns`, `@throws`, `@effects`, `@requires`, `@ensures`,
  `@see`, `@note`, `@warning`.
- `al doc stdlib` today: 144 modules, 1897 symbols. Of 1869 public symbols, 334 have no summary:

  | Area | Public | Undocumented |
  |---|---|---|
  | http | 386 | 147 (38%) |
  | ui | 655 | 98 (14%) |
  | net | 141 | 73 (51%) |
  | collections | 104 | 10 |
  | crypto | 111 | 3 |
  | time | 22 | 2 |
  | encoding | 19 | 1 |
  | core, testing, concurrency, gpu, io, text, finance, reactive, memory, simd | 431 | 0 |

  By kind: 316 methods, 15 initialisers, 3 structs.
- Members (fields, enum cases, protocol requirements) never carry a summary: the generator writes `summary: nil`
  (`AlDocGraph+Symbols.swift:93, 137, 172, 202, 238`). A line scan finds 2 of 320 `pub let`/`pub var` fields
  with a `///` comment above them.
- No stdlib comment contains a fenced `al` example (0 occurrences of `/// ```al`), and nothing compiles examples.
- The site generator is outside the repository (`family/Esperluette/DocsSite`). `docs/` is its committed output:
  34 module pages for 144 modules. CI has no documentation step.
- Compiler intrinsics (`Span`, `UnsafeRawBuffer`, `ConstantTime`, `Atomic`, `ObjC`, SIMD) are documented in a
  hand-written Swift table for the language server (`Sources/AlLSP/AlBuiltinDocs*.swift`). It had drifted: it
  still described `StackBuf.alloc` and `with_lock` until `d5fcd83`.
- A `missing_doc_comment` rule exists in the style linter and is off (`require_public_docs = false` in
  `.al-style.toml`).

---

## Pass 2: prior art

### 2.1 Constants

- **Swift** (RECALLED): `static let` is lazily initialised behind a once-guard unless the optimiser can make it
  static data. SE-0359 proposes `@const` for values known at build time; SE-0492 defines "constant expression"
  for statically initialised globals (DOCS: both proposals exist in the Swift Evolution index).
- **Rust** (RECALLED): `const` items and associated consts are evaluated at compile time and inlined at each
  use, with no address. `static` has an address. `const fn` extends what can be evaluated.
- **Zig** (RECALLED): every `const` at container level is evaluated at compile time; there is no other kind.

For a verified language without a runtime, the Rust `const` semantics under the Swift spelling fit: no hidden
once-guard, no initialisation order, no effect at first use.

### 2.2 Conditional code

| Language | Mechanism | Inactive code checked? |
|---|---|---|
| C | preprocessor | no |
| Swift | `#if os()`, `arch()`, `canImport()`; `@available` and `if #available` for OS versions | parsed, not type-checked |
| Rust | `#[cfg(...)]` attributes, `cfg!()` expression; unknown names linted by `check-cfg` | attributes: no; `cfg!()`: yes |
| Go | file-level build tags and file suffixes; `runtime.GOOS` constants | per file: no; constants: yes |
| D | `version(...)`, `static if` | no |
| Zig | `builtin.os.tag`, `builtin.cpu.arch` are constants; ordinary `if` and `switch` | not analysed |
| Kotlin Multiplatform | `expect` declarations with one `actual` per target | compiler requires every target to provide one |

(RECALLED.) Three lessons:

1. A separate condition language (`os(macOS)`, `target_os = "linux"`) duplicates the expression language. Zig
   shows constants and ordinary control flow suffice.
2. Unchecked inactive code rots, and a misspelt condition silently disables code. Rust added `check-cfg` for
   that reason.
3. OS version is two questions. The deployment minimum is known at build time. The running version is known at
   run time. Swift answers the second with a syntactic scope (`if #available`).

### 2.3 Documentation from source

RECALLED: rustdoc compiles and runs the examples in comments and can deny missing docs (`#![deny(missing_docs)]`);
DocC builds from `///` comments plus a catalogue of articles; Go's `go doc` and Zig's autodoc read comments
only. The common core: comments are the single source, examples are tests, and missing documentation is a
build diagnostic.

---

## Pass 3: design for al

### 3.1 Static properties

```al
let maximumHeaders: usize = 64                 // module level

pub struct FrameType {
    pub static let data: u8 = 0
    pub static let headers: u8 = 1
}

pub struct Color {
    pub let r: u8
    pub let g: u8
    pub let b: u8
    pub static let red: Color = Color(r: 255, g: 0, b: 0)
}
```

- **Meaning.** The initialiser is a constant expression, evaluated once by the compiler. There is no storage
  with an address and no initialisation at run time.
- **Constant expression (first version).** Literals; other constants; unary and binary operators on them, with
  checked arithmetic evaluated exactly (an overflow is a compile error); numeric `as` casts; conditional
  expressions on constants; memberwise struct construction and enum cases with constant arguments; array
  literals of constants; the `Target` facts of 3.2. Calls to arbitrary functions are a later extension.
- **Lowering.**
  - Scalars and payload-free enum values are substituted as literals after type checking. The verifier then
    sees a literal, the code generators an immediate, at every optimisation level.
  - Structs and arrays become LLVM constant aggregates (a `private unnamed_addr constant` for large arrays).
    The verifier reads a field of a constant as that field's literal, which removes the sort mismatch of 1.1.
- **Where a constant is accepted.** Stack span counts, `switch` case patterns (`case FrameType.data`), default
  arguments, generic value arguments, other constants, and `spec` clauses.
- **Lookup.** `Type.name`, `name` inside the type, and `.name` where the type is expected.
- **Errors.** A cycle between constants; a non-constant initialiser (the message names the offending
  sub-expression); an unisolated `static var`.
- **Static storage (approved, after the constants).** Following SE-0412, a static is either immutable and safe to
  share, or isolated:
  - `static let x: Atomic<u64> = Atomic(0)` (also `Mutex<T>`): real storage with an address, statically
    initialised; the type synchronises itself.
  - `static var x: T = constant` isolated to a global actor: direct access from code isolated to that actor,
    `await` from outside, under the actor's existing lock. OBSERVED: a `global actor` holds no state today.
  - An unisolated `static var` stays an error whose message offers the two forms above.
  al has no `Sendable`; "safe to share" is computed structurally (no span, raw address or linear resource), plus
  the synchronised runtime types.
- **Status.** The constants landed in `0d52fdc` and `995e00f`. The implementation has no separate compile-time
  evaluator: a use reads the initialiser in place (the verifier lowers it at the use, the code generator calls
  an always-inlined carrier), so compile-time and run-time semantics cannot diverge.
- **Protocols (later).** `static let name: T` as a requirement, read through a generic parameter. Generics are
  monomorphised, so the value stays a constant.
- **Migration.** `const` becomes an obsolete spelling reported with its replacement, like the old intrinsic
  names. The zero-argument functions whose body is a constant expression become `static let`, and their call
  sites lose the parentheses. A script does both; functions that allocate or return linear values stay.

### 3.2 Target conditions

**Facts are constants.** A compiler-provided namespace:

```al
Target.os            // .macOS, .iOS, .linux
Target.arch          // .arm64, .x86_64
Target.environment   // .device, .simulator
Target.pointerBits   // 64
Target.minimumOS     // the deployment version, a constant
Target.isDebug
```

**Selection is ordinary control flow.** An `if`, `switch` or conditional expression whose condition is a
constant expression is decided by the compiler:

```al
pub fun pageSize() -> usize {
    if Target.os == .macOS && Target.arch == .arm64 { 16384 } else { 4096 }
}
```

**The same `if` works at declaration level**, in a module and in a type body, around functions, types,
constants and `use`:

```al
if Target.os == .linux {
    use al.std.net.epoll
    native fun epoll_create1(_ flags: i32) -> i32
    pub struct Reactor { … }
} else {
    native fun kqueue() -> i32
    pub struct Reactor { … }
}
```

The condition must be a constant expression. There is no `#`, no attribute and no second expression language,
so the formatter, the linter, the language server and the documentation generator need no special case.

**Every target is checked.** The target set is closed and small, so `al check` type-checks the module once per
supported target and reports a diagnostic with the target it occurs on
(`on linuxX86_64: use of undeclared type 'Reactor'`). `al verify` proves a function once when it reads no
target fact, and once per distinct valuation of the facts it reads. This is the property the other designs lack:
code for another platform cannot rot, and a proof holds on every platform that ships.

**OS availability is a contract.** The running version is a run-time value that never changes during an
execution and is at least the deployment minimum:

```al
pub fun enableGlass(_ view: u64)
spec {
    requires OS.version >= .macOS(26)
    effects unsafe
} { … }

if OS.version >= .macOS(26) { enableGlass(view) } else { fallback(view) }
```

- The verifier already proves `requires` at call sites along paths. With the axiom
  `OS.version >= Target.minimumOS`, the check folds away when the deployment minimum is high enough, and a
  missing check is an unproven obligation that names the callee.
- This is path-sensitive (early returns, a stored `let supported = OS.version >= …`), which a syntactic
  `#available` scope is not.
- A shorter spelling (`spec { available macOS 26, iOS 26 }`) can desugar to the `requires`.
- A platform that is not listed is not available. Swift's `*` ("assume yes elsewhere") is not adopted.

**Build inputs.** `--min-os macos=15.0` and a manifest key replace the hardcoded versions. Custom flags come
later and must be declared in the manifest: an undeclared flag is an error, never silently false.

**Consequences to carry through.** The proof cache and receipts are keyed by the facts a function reads. Dead
code, clone and coverage analyses must treat another target's branch as live. `al doc` shows the condition a
declaration sits under.

### 3.3 Documentation from source

1. **Comments are the only source.** The site's API section is generated from `api-index.json` and nothing
   else. Guides stay hand-written but include symbol summaries and examples by reference, not by copy.
2. **Members.** The generator attaches the `///` comment above a field, an enum case, a protocol requirement
   and a session transition (today it writes `nil`).
3. **Intrinsics in source.** The built-in namespaces are declared and documented in `.al` declaration files
   (signatures without bodies) that the language server and `al doc` both read. The Swift table goes away, and
   with it the drift seen in 1.3.
4. **Examples are tests.** A fenced `al` block in a comment is extracted, checked, and run when it ends in an
   expression, by `al test`. A block marked `al no-run` is only checked.
5. **Missing documentation is a diagnostic.** `require_public_docs` is turned on per directory once the
   directory is clean, starting with the ten areas that are already at zero, so coverage cannot regress.
6. **Contracts are documentation.** `spec` clauses, effects, typed errors, availability (3.2) and proof status
   are rendered from the declaration. A comment explains intent; it does not restate the contract.
7. **CI.** A job runs `al doc stdlib`, fails on a missing public summary in an enforced directory and on an
   example that does not compile, and publishes the index. Rebuilding the committed `docs/` needs the external
   generator; whether that generator moves into this repository is an open decision.
8. **The initiative.** 334 public symbols, about 440 fields and enum cases, and one module-level overview with
   an example per module. Order: net (73), http (147), ui (98), the 16 remaining symbols, then members once
   item 2 lands.

---

## Pass 4: risks, open decisions, slices

### 4.1 What can go wrong (the brief for adversarial review)

**Static properties**
- Evaluation must equal run-time semantics exactly: integer width at the use site, wrapping and saturating
  operators, float rounding, casts. A constant folded one way and computed another is a soundness bug.
- A substituted literal must keep the constant's declared type (a `u8` constant used where `u64` is expected
  must not be re-read at the wider type before a wrapping operator).
- Constants of `Secret<T>` type, linear types, and types with `Releasable`: reject.
- `.name` lookup must not shadow enum cases or zero-argument factory functions, or resolve differently in
  `spec` clauses than in bodies.
- Cycles through struct defaults and through `Target` facts.
- Private constants read from another module through an inlined default argument.

**Target conditions**
- A condition that is constant on one target and not on another.
- Declarations that exist on no target, on two branches of one target, or that differ in signature between
  targets while generic code is instantiated across them.
- A proof receipt or cache entry reused across targets for a function whose body differs.
- `OS.version` treated as constant: it must be unforgeable (no user declaration can shadow `OS` or `Target`),
  and the axiom must be true (on Linux there is no loader guarantee: versions are Apple-only at first).
- Availability in `draft` modules, where proofs are skipped: the `requires` must still be enforced.
- Capability and trust-boundary audits must see the code of every target, not just the host's.
- Mutation testing, dead code and clone detection across branches.

**Documentation**
- Examples run arbitrary code during `al test`: they obey the same effect and capability rules as tests.
- Declaration files for intrinsics must not become a second place where signatures can disagree with the
  checker: the checker reads them, or a test compares them.

### 4.1b Rules adopted from the adversarial design review (thread-6, round 26)

1. A substituted constant keeps its declared type: it is a typed literal, never a bare one that the use site
   could re-read at another width or signedness.
2. `f32` constants are evaluated in binary32 and `f64` in binary64, operation by operation. A constant
   expression that yields NaN or an infinity is rejected.
3. Each constant is evaluated once and memoised (no exponential re-expansion). A private constant used in a
   public default argument is substituted before the declaration is exported.
4. Enum cases, `static let` and zero-argument static functions share one namespace per type: a duplicate name
   is an error at the declaration, so `.name` has one meaning everywhere.
5. A version comparison names its operating system and is false on every other one. It is never a bare number.
6. Availability is enforced by the checker under every policy, `draft` included; it does not depend on the
   prover running.
7. A `native fun` available only above the deployment minimum is emitted as a weak import, or the loader
   refuses to start the program on the older system.
8. `Target` and `OS` are reserved names. The target valuation is part of the proof-cache key and of the receipt.
9. A package states the targets it supports; all-target checking covers that list, not every target the
   compiler knows.
10. Examples in comments run under the `safe` policy with no file, network or process effects unless the block
    opts in, and untrusted runs can skip those. A test asserts that the intrinsic declaration files and the
    compiler's intrinsic tables agree one to one.

### 4.2 Decisions

Decided by the user: unlisted platforms in an availability clause are unavailable (no `*`); a constant's type
may be left out wherever its value makes it evident (landed in `0936f46`); `al check` checks the host target by
default and `--all-targets` checks the others; the documentation site is built in this repository's CI; an
`unsafe static var` exists, designed in `concurrency-checking-4-pass-research.md`.

Earlier defaults, kept for the record:


1. Type annotation on `static let`: required on public constants, inferred on private ones.
2. `const` is removed, not kept as an alias. `static var` follows SE-0412 (decided, see 3.1).
3. Declaration-level selection uses plain `if`, not a new keyword such as `when`.
4. Unlisted platforms in an availability clause are unavailable.
5. All targets are checked by default; a flag restricts to one for speed.
6. The site generator stays outside this repository for now; CI checks the index only.

### 4.3 Slices and owners

| # | Slice | Owner | Depends on | Gate |
|---|---|---|---|---|
| S1 | `static let` and module `let`: parser, constant evaluator, substitution, struct constants, `.name` lookup | thread-4 | — | new tests; stdlib 229/229; self-host |
| S2 | Constants accepted in stack counts, `switch` patterns, defaults; `const` obsolete; stdlib migration script | thread-4 | S1 | corpus check; `al lint` |
| S3 | `Target` facts; constant `if`/`switch` selection in bodies and at declaration level | thread-4 | S1 | per-target tests |
| S4 | All-target checking, proof cache and receipts keyed by facts | thread-4 | S3 | cross-target tests |
| S5 | `--min-os`, manifest key, triple and linker version from it; `OS.version` run-time read; availability `requires` | thread-9 (plumbing), thread-4 (verifier) | S3 | Darwin and Linux emit tests |
| B1 | Bootstrap sources to the current intrinsic spellings; `al_pure` accepts them | thread-1 | — | `selfhost_verify.sh`; `SelfHostTests` |
| B2 | `al_pure` parity for `static let` and constant selection | thread-1 | S1, S3 | same |
| D1 | Member comments in `AlDoc`; missing-doc rule on for the ten clean areas | thread-9 | — | `AlDocTests`; lint |
| D2 | Examples in comments compiled by `al test`; CI job | thread-9 | D1 | CI |
| D3 | Intrinsics documented in declaration files, Swift table removed | thread-9 | D1 | LSP tests |
| D4 | Write the missing documentation: net and http (thread-9), ui (thread-8), the rest (thread-4) | per area | D1 for members | rule on per directory |
| U1 | Symbol- and shape-aware transitions | thread-8 | — | see below |
| R | Adversarial review of this document, then of every slice | thread-6 | each | — |

---

### 4.4 Target conditions as built (first slice)

`Checker.check(_:target:)` checks a module for one target, the host unless given. In code
(`Sources/AlCheck/Checker+TargetFacts.swift`):

- **Facts.** `Target.pointerBits` and `Target.isDebug` are values. `Target.os`, `Target.arch` and
  `Target.environment` have no run-time value yet: they can be compared with `==` or `!=` against a case
  (`.macOS`, `.iOS`, `.linux`; `.arm64`, `.x86_64`, `.wasm32`; `.device`, `.simulator`) or be the subject of a
  `switch`. An unknown case or fact is an error. `Target` is a reserved name.
- **Deciding.** Facts are replaced before the constants pass, so a constant can be initialised from one.
  `&&`, `||`, `!` and comparisons over decided operands are folded. `switch Target.os` becomes a chain of
  decided `if`s; it must name every case or have a `default`.
- **Both branches are checked, one is kept.** The checker sees the whole `if`. After checking, an `if` whose
  condition is `true` or `false` is replaced by its chosen branch, and `false && x` and `true || x` lose `x`.
  The verifier and the code generators only see the code of the target. This holds for every decided
  condition, not only those that read a fact.
- **Emitting for another target is refused.** The checked module records its target and whether it read a
  fact (`CheckedModule.targetMismatch(with:)`); `al build --target llvm-linux` on a host-checked module that
  reads `Target` stops with an error instead of shipping the host's branches.

- **Through a constant.** `static let isApple = Target.os != .linux`, then `if isApple { … }`, is decided the
  same way: an `if` whose condition is built from boolean constants (with `!`, `&&`, `||`, `==`, `!=`), each
  known at compile time, keeps only its chosen branch. A name that a local hides is a run-time value; if the
  same condition is a constant in one place of a function and a local in another, both stay run-time branches.
  Not yet for `switch`, loops, test bodies, or non-boolean constants.

- **Stack span counts.** `Span<u8>(stack: Limits.small * 2)` is accepted: a count that is an integer
  expression over literals and constants is replaced by its value before stack spans are laid out. Nothing
  is folded where the arithmetic would trap, for wrapping operators, for operands of different integer
  types, for a private constant of an imported module, or when the function binds a local of that name.

Not in this slice:

- `if` at declaration level, `Target.minimumOS` and availability, `--all-targets`, and checking with the
  target given on the command line (the CLI still checks for the host).
- Since both branches are checked on every target, a branch cannot yet use a declaration that exists on one
  target only. That comes with declaration-level conditions, and is when `--all-targets` becomes necessary.
- The target is not yet part of a receipt or of the proof cache key. The code that is proven is the selected
  code, so a proof is of the right program; a cache shared between targets is the open question.
- A local or a parameter named `Target` is not rejected and would be read as the namespace.

## Handover: symbol- and shape-aware transitions (thread-8)

**OBSERVED in `stdlib/ui`.** `animation.al` has an analytic scalar `Spring` with `retarget(to:)` and
`isSettled`. `sdf.al` has `CornerCurve` and `CornerSDF` (circular, superellipse, Apple continuous). The display
list is flat `DrawOp` commands evaluated by the CPU rasteriser and the Metal `UIShader`. Glyphs come from
TrueType quadratic outlines (`font_outline.al`: `ContourFlattener`, `TrueTypeOutline.extractEdges`) into a
coverage atlas at 1:1. Views carry a caller-supplied `id: u32` that defaults to 0. There is no transition
type, no interpolation protocol, no path type and no symbol asset.

**Apple's model (DOCS, with first availability).**
- `matchedGeometryEffect(id:in:properties:anchor:isSource:)`: frame interpolation between views sharing an
  identifier (iOS 14, macOS 11).
- `Animatable` and `animatableData`: a shape interpolates its own parameters (iOS 13).
- Content transitions with symbol effects; `ReplaceSymbolEffect` with `downUp`, `upUp`, `offUp`, scoped
  `byLayer` or `wholeSymbol` (iOS 17, macOS 14).
- `ReplaceSymbolEffect.magic(fallback:)`: "preferring MagicReplace and a configured Replace if MagicReplace is
  not possible" (iOS 18, macOS 15).
- `DrawOnSymbolEffect` and `DrawOffSymbolEffect`: reveal "as a whole, or one motion group at a time, animating
  parts of the symbol with draw data" (26.0).
- `GlassEffectContainer` "combines multiple Liquid Glass shapes into a single shape that can morph individual
  shapes into one another"; `GlassEffectTransition` has `identity`, `matchedGeometry`, `materialize` (26.0).

**What the two words require.**
- *Shape-aware*: the transition interpolates the shape, not two bitmaps. With an SDF renderer this is direct:
  same-family shapes interpolate parameters (size, radii, corner exponent); different shapes blend fields
  (`mix(dA, dB, t)`), and merges and splits use a smooth minimum whose radius animates to zero.
- *Symbol-aware*: a symbol is a set of layers with identity. A replace animates per layer; a magic replace
  keeps or morphs the layers both symbols share and animates only the rest; draw-on needs authored stroke
  centrelines.

**Questions thread-8 has to settle.**
1. Identity: `id: u32 = 0` cannot match views across frames. Structural identity, explicit identifiers, or both.
2. Where the previous frame's geometry lives so that a frame still allocates nothing.
3. An interpolation protocol that is safe when a spring overshoots outside 0…1.
4. The symbol asset: its layer and identity format. **Sources (user decision):** SF Symbols, SVG files, and
   type characters including variable fonts. One internal layered-outline model has to be fed by all three.
   OBSERVED: the font code reads `glyf` outlines only; there is no `fvar`/`gvar`/`avar` (variable-font axes
   and deltas), no CFF, and no SVG parser. SF Symbols' layer annotations are in a private format and its
   licence limits use to Apple platforms, so that source has to be conditional on the target (3.2).
5. Glyph-to-glyph morphing needs a distance field per glyph during the transition, while text at rest keeps
   the exact coverage atlas.
6. Reduced motion, interruption with preserved velocity, and return to 0% CPU once settled.
