# Protocols & Functional Style · al

> Swift-style protocols with #derive-proven laws, fused .iter() chains with { x in ... }, FBIP trees, and protocol-bound custom operators.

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

1. [Defining & Extending Protocols](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#defining-extending-protocols)
2. [How Protocol Laws Stay Fast (Zero SMT Timeouts!)](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#how-protocol-laws-stay-fast-zero-smt-timeouts)
3. [Fused .iter() Chains & { x in ... } Closures](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#fused-iter-chains-x-in-closures)
4. [Functional-But-In-Place (FBIP) Trees](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#functional-but-in-place-fbip-trees)
5. [Protocol-Bound Custom Operators](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#protocol-bound-custom-operators)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Protocols & Functional Style

Core Concepts · 3 min de lecture

## Protocols & Functional Style

Swift-style protocols with #derive-proven laws, fused .iter() chains with { x in ... }, FBIP trees, and protocol-bound custom operators.

Instead of class inheritance, `al` composes behavior with **protocols** and **pure functional chains** that compile down to single zero-allocation loops.

## Defining & Extending Protocols

A `protocol` declares required methods and optional associated types. Use `extend` to provide default methods or retroactive conformances.

- Generic functions (`<T: Hashable>`) compile with **static dispatch** (zero vtable overhead).
- Explicit dynamic dispatch uses **`any Printable`** (a compact 2-word `(data, vtable)` fat pointer).

```al
proven mod app.proto

pub protocol Hasher {
    fun write_u64(mut self, _ value: u64) spec { effects total }
    fun finish(move self) -> u64          spec { effects total }
}

pub struct FnvHasher {
    var state: u64 = 0xcbf29ce484222325
}

extend FnvHasher : Hasher {
    pub fun write_u64(mut self, _ value: u64) spec { effects total } {
        self.state = (self.state ^ value) *% 0x100000001b3
    }
    pub fun finish(move self) -> u64 spec { effects total } {
        self.state
    }
}

pub protocol Equatable {
    fun eq(self, _ other: Self) -> bool
    spec {
        effects total
        proves forall a: Self: eq(a, a)
        proves forall a, b: Self: eq(a, b) == eq(b, a)
        proves forall a, b, c: Self: (eq(a, b) && eq(b, c)) ==> eq(a, c)
    }
}

pub protocol Hashable : Equatable {
    fun hash<H: Hasher>(self, into hasher: mut H)
    spec {
        effects total
        proves forall a, b: Self: eq(a, b) ==> hash_u64(a) == hash_u64(b)
    }
}

extend Hashable {
    pub fun hash_u64(self) -> u64
    spec { effects total } {
        var h: FnvHasher = .()
        self.hash(into: mut h)
        h.finish()
    }
}
```

### How Protocol Laws Stay Fast (Zero SMT Timeouts!)

Unbounded quantified laws over recursive types are **never** dumped blindly into an SMT solver:

1. **`#derive(Equatable, Hashable)`** emits canonical structural conformances whose laws are **proven once generically by structural induction in the stdlib proof kernel** — zero proof effort for your structs and enums!
2. Hand-written conformances in `proven`/`sealed` modules attach an explicit `proof { ... }` lemma checked by the proof kernel (while `safe` modules run fast bounded property checks).

```al
// Zero boilerplate — Equatable & Hashable laws are automatically kernel-proven!
#derive(Equatable, Hashable)
pub struct Point {
    let x: i32
    let y: i32
}
```

## Fused `.iter()` Chains & `{ x in ... }` Closures

Iterator chains are **lazy and fused by default** — `.filter`, `.map`, and `.fold` compile into one single loop with zero intermediate heap arrays. Default closures are non-escaping stack closures:

```al
pub struct Row {
    let active: bool
    let score: i32
}

pub fun total_active_score(_ rows: Span<Row>) -> u64
spec { effects total } {
    rows.iter()
        .filter { r in r.active && r.score > 0 }
        .map    { r in r.score as u64 }
        .fold(0) { acc, x in acc +| x }
}

// Effect-polymorphic helper: works seamlessly with `total`, `throws(E)`, or `alloc` closures!
pub fun for_each<T, effects E>(
    _ items: Span<T>,
    do body: fun(T) / E,
)
spec { effects E } {
    for item in items {
        body(item)
    }
}
```

## Functional-But-In-Place (FBIP) Trees

`Box<T>` is a uniquely-owned heap cell for acyclic recursive trees (using non-atomic Perceus reuse — zero retain cycles possible). When a tree node has `rc == 1`, pure functional updates automatically mutate the cell in place:

```al
pub enum Tree<T> {
    case empty
    case node(left: Box<Tree<T>>, value: T, right: Box<Tree<T>>)
}

pub fun map_tree<T, U, effects E>(
    move _ tree: Tree<T>,
    using f: fun(T) -> U / E,
) -> Tree<U>
spec {
    effects   E, alloc
    limit tree.size()
} {
    switch move tree {
        case .empty { .empty }
        case .node(move l, move v, move r) {
            .node(
                left:  Box.new(map_tree(move *l, using: f)),
                value: f(move v),
                right: Box.new(map_tree(move *r, using: f)),
            )
        }
    }
}
```

## Protocol-Bound Custom Operators

Custom operators bind to **one protocol** with an explicit `precedence` group. Because the parser emits flat operator sequences in parallel and folds imported precedences in Stage 3, custom operators stay both fast to parse and `O(N)` to type-check:

```al
precedence vector_lut {
    associativity left
    higher_than multiplicative
}

pub protocol LaneLookup {
    fun shuffle(self, table: Self) -> Self spec { effects total }
}

pub operator infix <@> : vector_lut = LaneLookup.shuffle

pub fun classify_nibbles(
    _ lo_nibbles: Vec<16, u8>,
    _ hi_nibbles: Vec<16, u8>,
    lo_lut: Vec<16, u8>,
    hi_lut: Vec<16, u8>,
) -> Vec<16, u8>
spec { effects total } {
    (lo_nibbles <@> lo_lut) & (hi_nibbles <@> hi_lut)
}
```

[← Précédent Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model) [Suivant → KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Defining & Extending Protocols](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#defining-extending-protocols)
2. [How Protocol Laws Stay Fast (Zero SMT Timeouts!)](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#how-protocol-laws-stay-fast-zero-smt-timeouts)
3. [Fused .iter() Chains & { x in ... } Closures](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#fused-iter-chains-x-in-closures)
4. [Functional-But-In-Place (FBIP) Trees](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#functional-but-in-place-fbip-trees)
5. [Protocol-Bound Custom Operators](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp#protocol-bound-custom-operators)
