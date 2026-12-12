# Data: Structs & Enums · al

> Define structs with defaults and methods, algebraic enums, Option<T> (T?), raw/packed wire enums, and exhaustive switches.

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

1. [Structs, Defaults & .() Construction](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#structs-defaults-construction)
2. [Enums & Curly-Brace switch](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#enums-curly-brace-switch)
3. [Optional Values (Option\<T> / T?)](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#optional-values-option-t-t)
4. [Raw-Value & Bit-Packed Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#raw-value-bit-packed-enums)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Data: Structs & Enums

Basics · 2 min de lecture

## Data: Structs & Enums

Define structs with defaults and methods, algebraic enums, Option\<T> (T?), raw/packed wire enums, and exhaustive switches.

Programs spend most of their time transforming structured data. `al` provides two core data shapes: `struct` (groups of named fields) and `enum` (a fixed set of named choices).

## Structs, Defaults & `.()` Construction

Fields on separate lines inside `struct { ... }` need no commas or semicolons. Methods taking `self` read data; methods taking `mut self` modify it in place.

When the expected type is known, construct it cleanly with `.()` (contextual construction):

```al
mod app.geometry

pub struct Rect {
    var width: u32 = 0
    var height: u32 = 0

    pub fun area(self) -> u64
    spec { effects total } {
        (self.width as u64) * (self.height as u64)
    }

    pub fun scale(mut self, by factor: u32)
    spec {
        effects  total
        requires factor <= 1_000
    } {
        self.width  = self.width *| factor
        self.height = self.height *| factor
    }
}

pub fun example() -> u64
spec { effects total } {
    var box: Rect = .(width: 10, height: 20)
    let empty: Rect = .()             // width: 0, height: 0
    box.scale(by: 2)
    box.area() + empty.area()         // 800
}
```

## Enums & Curly-Brace `switch`

An `enum` lists every valid variant with `case` (no commas between separate `case` lines). Cases can carry typed payloads and methods can live right inside the enum:

```al
pub enum TaskStatus {
    case todo
    case in_progress(owner: Str, percent: u8)
    case blocked(reason: Str)
    case done

    pub fun is_finished(self) -> bool
    spec { effects total } {
        switch self {
            case .done { true }
            default    { false }
        }
    }
}
```

`switch` is exhaustive, uses curly-brace `case { ... }` arms, never falls through implicitly, and returns a value directly:

```al
pub fun summary(_ status: TaskStatus) -> Str
spec { effects alloc } {
    switch status {
        case .todo { "Not started" }
        case .in_progress(let owner, let pct) if pct >= 90 {
            "\(owner) is almost finished (\(pct)%)"
        }
        case .in_progress(let owner, let pct) {
            "\(owner) is at \(pct)%"
        }
        case .blocked(let reason) { "Blocked: \(reason)" }
        case .done { "Complete" }
    }
}

pub fun log_if_blocked(_ status: TaskStatus, io: ConsoleCap)
spec { effects io<ConsoleCap>, alloc } {
    if status is .blocked(let reason) {
        io.print("Waiting on: \(reason)")
    }
}
```

## Optional Values (`Option<T>` / `T?`)

`al` has no null-pointer crashes. Any value that might be absent has type `Option<T>` — written `T?`:

```al
pub enum Option<T> {
    case none
    case some(T)
}

pub fun find_first_even(_ nums: Span<i32>) -> i32?
spec { effects total } {
    for n in nums {
        if n % 2 == 0 { return .some(n) }
    }
    .none
}

pub fun first_even_or_zero(_ nums: Span<i32>) -> i32
spec { effects total } {
    let fallback = find_first_even(nums) ?? 0
    if let hit = find_first_even(nums) {
        return hit
    }
    fallback
}
```

## Raw-Value & Bit-Packed Enums

Give an enum an exact underlying integer representation for wire formats, C FFI, and WebAssembly:

```al
pub enum HttpStatus: u16 {
    case ok             = 200
    case created        = 201
    case bad_request    = 400
    case not_found      = 404
    case internal_error = 500
}

pub fun decode_status(_ raw_code: u16) -> HttpStatus
spec { effects total } {
    // Auto-generated `from_raw` returns `HttpStatus?` — invalid bytes never cause UB
    HttpStatus.from_raw(raw_code) ?? .internal_error
}

// Occupies literally 2 bits inside a `packed struct`:
pub packed enum ExtentType: u2 {
    case inline_data = 0
    case regular     = 1
    case prealloc    = 2
    case reserved    = 3
}
```

[← Précédent First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started) [Suivant → Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Structs, Defaults & .() Construction](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#structs-defaults-construction)
2. [Enums & Curly-Brace switch](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#enums-curly-brace-switch)
3. [Optional Values (Option\<T> / T?)](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#optional-values-option-t-t)
4. [Raw-Value & Bit-Packed Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums#raw-value-bit-packed-enums)
