# First Steps · al

> Primitive types, variables, operators, strings, functions, loops, spacing rules, and # compile-time checks.

[Retour](https://g-cqd.github.io/al/fr/guides)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Sur cette page

1. [Hello, World](https://g-cqd.github.io/al/fr/guides/01-getting-started#hello-world)
2. [Primitive Types](https://g-cqd.github.io/al/fr/guides/01-getting-started#primitive-types)
3. [Values (let), Variables (var) & Safe Math](https://g-cqd.github.io/al/fr/guides/01-getting-started#values-let-variables-var-safe-math)
4. [Strings, Characters & Interpolation](https://g-cqd.github.io/al/fr/guides/01-getting-started#strings-characters-interpolation)
5. [Functions, Parameter Labels, Ternary & Implicit return](https://g-cqd.github.io/al/fr/guides/01-getting-started#functions-parameter-labels-ternary-implicit-return)
6. [Clean Grammar Rules (\<T> & Conditions)](https://g-cqd.github.io/al/fr/guides/01-getting-started#clean-grammar-rules-t-conditions)
7. [Loops (for)](https://g-cqd.github.io/al/fr/guides/01-getting-started#loops-for)
8. [Compile-Time # Values & Checks](https://g-cqd.github.io/al/fr/guides/01-getting-started#compile-time-values-checks)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. First Steps

Basics · 4 min de lecture

## First Steps

Primitive types, variables, operators, strings, functions, loops, spacing rules, and # compile-time checks.

Every `al` file starts with a module name (`mod`) and contains functions (`fun`) and types. Semicolons are never required — a line break ends a statement (though `;` is allowed if you want two short statements on one line).

## Hello, World

```al
mod app.hello

// `ConsoleCap` is an explicit capability token provided by the runtime:
// a function cannot print, read files, or open sockets unless it receives a capability.
pub fun main(io: ConsoleCap)
spec { effects io<ConsoleCap> } {
    io.print("Hello, world!")
}
```

## Primitive Types

| Type | Meaning | Notes |
| --- | --- | --- |
| `u8`, `u16`, `u32`, `u64`, `u128` | Unsigned integers (`0` and positive) | Also bit-exact `u1`, `u2`, `u4`, `u7`, `u24`, `u31` for `packed` structs |
| `i8`, `i16`, `i32`, `i64`, `i128` | Signed integers (positive or negative) | Default integer literal type is `i32` |
| `usize`, `isize` | Pointer-sized index / offset | Verified at 32-bit bounds in portable modules so `wasm32` never overflows |
| `f16`, `f32`, `f64` | IEEE-754 floating-point numbers | Default float literal type is `f64` |
| `bool` | `true` or `false` | Boolean logic |
| `char` | Single Unicode scalar (`'a'`, `'λ'`) | Single ASCII bytes use `u8` (`'\n'`) |
| `Str` | Valid UTF-8 text string | Immutable value type |

## Values (`let`), Variables (`var`) & Safe Math

Use `let` for values that never change and `var` when you need to update them:

```al
let app_name = "al"          // inferred as Str
let max_users: u32 = 1_000   // underscores improve readability
var online: u32 = 0
online += 1
```

Regular `+`, `-`, `*`, `/`, `%`, `<<`, `>>` are **checked at compile time** so silent integer overflow and division by zero cannot happen. When you explicitly want wrap-around or clamping, pick the matching operator:

| Operator | Behavior | Example (`a: u8 = 200`) |
| --- | --- | --- |
| `+`, `-`, `*` | Checked (compiler proves no overflow) | `a + 50 == 250` |
| `+%`, `-%`, `*%` | Wrapping (modular arithmetic) | `a +% 100 == 44` |
| `+\|`, `-\|`, `*\|` | Saturating (clamps at min/max) | `a +\| 100 == 255` |
| `+*`, `^*` | Widening multiply / carryless multiply | `u64 -> u128` / polynomial mul |
| `<<<`, `>>>` | Bitwise rotate-left / rotate-right | Cryptographic mixing |

## Strings, Characters & Interpolation

- `""` creates a `Str`. Put `\(expression)` inside to insert values safely.
- `''` creates a single ASCII byte (`u8`) or Unicode scalar (`char`).
- `#"..."#` / `##"..."##` creates a raw string where quotes and backslashes need zero escaping (`\#(expr)` interpolates).
- `"""` and `#"""` span multiple lines and automatically strip leading indentation to match the closing delimiter column.
- `b"..."` creates a compile-time raw byte span (`Span<u8>`).

```al
let name = "Ada"
let score: u32 = 42
let summary = "Player \(name) scored \(score + 8) points"

let newline: u8 = '\n'
let quote: u8   = '"'
let greek: char = 'λ'
let prefix      = b"HTTP/1.1 200 OK\r\n"

let raw   = #"some"''thing"#
let regex = #"^[a-z0-9_]+\(\d+\)$"#

let card = #"""
    <article>
        <h2>\#(name)</h2>
        <p>Quotes "here" and 'there' stay untouched.</p>
    </article>
    """#
```

## Functions, Parameter Labels, Ternary & Implicit `return`

Every function in `al` is **pure (`total`) by default** — you never have to write `effects total`. Only declare `effects` inside `spec { ... }` when opting into side effects (`alloc`, `io<Cap>`, `throws(E)`, `constant_time`, `div`, `unsafe`).

Parameters can have an **external label** for the call site and an **internal name** inside the function (`_` omits a label). Single-expression functions omit `return`, and the ternary operator (`cond ? a : b`) keeps short branches crisp:

```al
pub fun clamp(
    _ value: i32,
    from low: i32 = 0,
    to high: i32 = 100,
) -> i32
spec {
    requires low <= high
    ensures  result >= low && result <= high
} {
    value < low ? low : (value > high ? high : value)
}

let a = clamp(150)                  // 100
let b = clamp(-5, from: -10)        // -5
let c = clamp(42, from: 0, to: 10)  // 10

// Inline unit tests run natively via `al test`:
test "clamp stays inside bounds" {
    clamp(-5, from: 0, to: 100) == 0 && clamp(150) == 100
}
```

`al` forbids ad-hoc type-based function overloading (distinct overloads differ by parameter labels or `target(...)`), keeping type checking linear `O(N)`.

## Clean Grammar Rules (`<T>` & Conditions)

Two tiny syntax rules keep `al`'s parser 100% single-pass with zero backtracking:

1. **Generics vs `<`:** Write `foo<u8>(x)` with **no space** before `<` for generic arguments, and `a < b` **with a space** for less-than comparisons.
2. **Condition headers:** Bare trailing closures `{ ... }` are not allowed directly inside `if` / `for` / `switch` headers (write `if items.any(\.active) { ... }` or `if items.any({ x in x > 0 }) { ... }`).

## Loops (`for`)

One `for` keyword handles ranges (`..` half-open, `..=` inclusive), collections, and conditional loops:

```al
var sum: u32 = 0
for i in 0..5 {        // 0, 1, 2, 3, 4
    sum += i as u32
}

for n in 1..=5 {       // 1, 2, 3, 4, 5
    sum += n as u32
}

// Conditional loop: `limit` proves the loop terminates
var step: u32 = 1
for step < 64 limit 64 - step {
    step *= 2
}
```

## Compile-Time `#` Values & Checks

`#` runs **during compilation**, never at runtime:

```al
// `#N` is a compile-time constant length
pub fun zeroed<#N: usize>() -> Array<N, u8>
spec { effects total } {
    Array.repeating(0)
}

// Post-verification compile-time assertion (fails the build if false)
#{
    assert(clamp(200, from: 0, to: 100) == 100)
}
```

[Suivant → Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Hello, World](https://g-cqd.github.io/al/fr/guides/01-getting-started#hello-world)
2. [Primitive Types](https://g-cqd.github.io/al/fr/guides/01-getting-started#primitive-types)
3. [Values (let), Variables (var) & Safe Math](https://g-cqd.github.io/al/fr/guides/01-getting-started#values-let-variables-var-safe-math)
4. [Strings, Characters & Interpolation](https://g-cqd.github.io/al/fr/guides/01-getting-started#strings-characters-interpolation)
5. [Functions, Parameter Labels, Ternary & Implicit return](https://g-cqd.github.io/al/fr/guides/01-getting-started#functions-parameter-labels-ternary-implicit-return)
6. [Clean Grammar Rules (\<T> & Conditions)](https://g-cqd.github.io/al/fr/guides/01-getting-started#clean-grammar-rules-t-conditions)
7. [Loops (for)](https://g-cqd.github.io/al/fr/guides/01-getting-started#loops-for)
8. [Compile-Time # Values & Checks](https://g-cqd.github.io/al/fr/guides/01-getting-started#compile-time-values-checks)
