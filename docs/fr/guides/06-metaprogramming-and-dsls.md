# KeyPaths, Builders & Metaprogramming · al

> Contextual .() construction, zero-cost \.keypaths, 2-phase # metaprogramming, Callable, DynamicKeyPath/DynamicMember, and inline streaming builders.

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

1. [Contextual .() Construction & .properties](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#contextual-construction-properties)
2. [Zero-Cost KeyPaths (\\.field)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#zero-cost-keypaths-field)
3. [Two-Phase # Metaprogramming & Metatypes](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#two-phase-metaprogramming-metatypes)
4. [Callable Values (Callable)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#callable-values-callable)
5. [Dynamic Member Lookup (DynamicKeyPath & DynamicMember)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#dynamic-member-lookup-dynamickeypath-dynamicmember)
6. [Inline Streaming DSL Builders (builder)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#inline-streaming-dsl-builders-builder)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. KeyPaths, Builders & Metaprogramming

Expressiveness · 4 min de lecture

## KeyPaths, Builders & Metaprogramming

Contextual .() construction, zero-cost \\.keypaths, 2-phase # metaprogramming, Callable, DynamicKeyPath/DynamicMember, and inline streaming builders.

`al` delivers Swift's best ergonomic features with **linear `O(N)` bidirectional type checking**, zero runtime metadata overhead, and no external macro compiler.

## Contextual `.()` Construction & `.properties`

Whenever the expected type is known top-down (variable type, parameter, return type, array element), you can omit the type name:

- **`.(...)`** constructs the expected type directly (shorter than `.init(...)`).
- **`.property` / `.factory(...)`** resolves static values, enum cases, or factories — including chained calls.

```al
mod app.ergonomics

pub struct Rect {
    let width: u32 = 0
    let height: u32 = 0
}

pub struct Duration {
    let millis: u64
    pub fun seconds(_ n: u64) -> Duration spec { effects total } { .(millis: n *| 1_000) }
}

pub struct Color {
    let r: u8
    let g: u8
    let b: u8
    let a: f32 = 1.0

    pub let blue: Color = .(r: 30, g: 110, b: 240)
    pub fun with_alpha(self, _ alpha: f32) -> Color spec { effects total } {
        .(r: self.r, g: self.g, b: self.b, a: alpha)
    }
}

pub fun examples() {
    let box: Rect         = .(width: 120, height: 80)
    let empty: Rect       = .()
    let timeout: Duration = .seconds(5)
    let tint: Color       = .blue.with_alpha(0.5)
}
```

## Zero-Cost KeyPaths (`\.field`)

A `KeyPath<Root, Value>` in `al` is a **compile-time field projection** (byte offset + type), not a heap-allocated class. `.map(\.score)` compiles to the exact same machine code as `{ r in r.score }`:

```al
pub struct User {
    var name: Str
    var active: bool
    var score: u32
}

pub fun top_score(_ users: Span<User>) -> u32
spec { effects total } {
    users.iter()
        .filter(\.active)
        .map(\.score)
        .fold(0) { best, s in best.max(s) }
}

pub fun activate(mut user: User)
spec { effects total } {
    user[key: \.active] = true
}

pub fun pluck<T, V>(_ items: Span<T>, _ path: KeyPath<T, V>) -> Array<V>
spec { effects alloc } {
    items.iter().map(path).collect()
}
```

## Two-Phase `#` Metaprogramming & Metatypes

Types are first-class `#` compile-time values (`Type`). To keep compilation 100% acyclic and sound, `#` runs in **two strictly separated phases**:

1. **Pre-Check Expansion (`#derive`, `#if target(...)`, `#N`, `#fun`):** Generates code and specializations before verification; cannot inspect current-module verification results.
2. **Post-Verify Gates (`#{ assert(reflect....) }`):** Runs *after* verification on frozen receipts; read-only (can only pass or fail the build).

```al
// Pre-check phase: generates verified conformances with zero external macro plugin
#derive(Equatable, Hashable, JsonCodec)
pub struct Account {
    let id: u64
    let email: Str
}

// Compile-time metatype inspection (`Account.meta` gives compact runtime `TypeMeta`)
pub fun field_count<#T: Type>() -> usize
spec { effects total } {
    #{ reflect.fields(T).len }
}
```

## Callable Values (`Callable`)

Any type can be called like a function by conforming to the `Callable` protocol — composing cleanly with generics, `spec`, and effects:

```al
pub struct Scale {
    let factor: f32
    let offset: f32
}

extend Scale : Callable {
    pub fun call(self, _ x: f32) -> f32
    spec { effects total } {
        self.factor * x + self.offset
    }
}

pub fun boiling_fahrenheit() -> f32
spec { effects total } {
    let to_f: Scale = .(factor: 1.8, offset: 32.0)
    to_f(100.0) // 212.0 — statically inlined
}
```

## Dynamic Member Lookup (`DynamicKeyPath` & `DynamicMember`)

Both trigger strictly as a **fallback** when normal field/method lookup finds no match (keeping type checking linear `O(N)`):

1. **`DynamicKeyPath` (100% statically typed):** Forwards `wrapper.field` directly through `KeyPath<T, V>`.
2. **`DynamicMember` (compile-time `#Str`):** Ideal for untyped JSON or JS/WASM interop.

```al
extend<T: Free> Shared<T> : DynamicKeyPath {
    pub fun member<V>(self, _ path: KeyPath<T, V>) -> V
    spec { effects total } {
        self.get()[key: path]
    }
}

pub struct JsonValue {
    pub fun field(self, _ name: Str) -> JsonValue? spec { effects total } { ... }
}

extend JsonValue : DynamicMember {
    pub fun member(self, _ name: #Str) -> JsonValue?
    spec { effects total } {
        self.field(name)
    }
}
```

## Inline Streaming DSL Builders (`builder`)

Declarative HTML and UI DSLs use a single **`builder` protocol**. Unlike Swift's `@resultBuilder`, a `builder` block desugars **inline inside the enclosing function** — streaming straight into a sink buffer with **zero intermediate arrays**, while `return`, `?`, and `defer on_err` work transparently with the enclosing function:

```al
pub struct Guide {
    let title: Str
    let is_new: bool
}

pub enum HtmlNode {
    case text(Str)
    case element(tag: Str, class: Str, children: Array<HtmlNode>)
}

pub protocol HtmlBuilder {
    fun emit(mut self, _ node: HtmlNode) spec { effects alloc }
}

pub struct HtmlSink : HtmlBuilder {
    var nodes: Array<HtmlNode> = []
    pub fun emit(mut self, _ node: HtmlNode) spec { effects alloc } {
        self.nodes.push(node)
    }
}

pub fun tag(
    _ name: Str,
    class: Str = "",
    _ body: builder HtmlBuilder,
) -> HtmlNode
spec { effects alloc } {
    var sink: HtmlSink = .()
    body(into: mut sink)
    .element(tag: name, class: class, children: move sink.nodes)
}

pub fun render_guides(_ guides: Span<Guide>) -> HtmlNode
spec { effects alloc } {
    tag("section", class: "guides") {
        tag("h2") { HtmlNode.text("Guides") }
        for g in guides {
            tag("article") {
                tag("h3") { HtmlNode.text(g.title) }
                if g.is_new { tag("span", class: "badge") { HtmlNode.text("New") } }
            }
        }
    }
}
```

[← Précédent Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp) [Suivant → Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Contextual .() Construction & .properties](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#contextual-construction-properties)
2. [Zero-Cost KeyPaths (\\.field)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#zero-cost-keypaths-field)
3. [Two-Phase # Metaprogramming & Metatypes](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#two-phase-metaprogramming-metatypes)
4. [Callable Values (Callable)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#callable-values-callable)
5. [Dynamic Member Lookup (DynamicKeyPath & DynamicMember)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#dynamic-member-lookup-dynamickeypath-dynamicmember)
6. [Inline Streaming DSL Builders (builder)](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls#inline-streaming-dsl-builders-builder)
