# Memory Without Headaches · al

> Values, Span<T>, branded Arenas with Rooted<T>, immutable Shared<T>, and Free vs Linear kinds — zero classes, cycles, or <'a>.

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

1. [Two Type Kinds: Free vs Linear](https://g-cqd.github.io/al/fr/guides/04-memory-model#two-type-kinds-free-vs-linear)
2. [The 4 Everyday Tools](https://g-cqd.github.io/al/fr/guides/04-memory-model#the-4-everyday-tools)
3. [1. Plain Values (Your Daily Default)](https://g-cqd.github.io/al/fr/guides/04-memory-model#1-plain-values-your-daily-default)
4. [2. Cyclic Graphs With Branded Arenas & Rooted\<T>](https://g-cqd.github.io/al/fr/guides/04-memory-model#2-cyclic-graphs-with-branded-arenas-rooted-t)
5. [3. Sharing Read-Only Data With Shared\<T>](https://g-cqd.github.io/al/fr/guides/04-memory-model#3-sharing-read-only-data-with-shared-t)
6. [4. Must-Consume linear Resources & Fault Safety](https://g-cqd.github.io/al/fr/guides/04-memory-model#4-must-consume-linear-resources-fault-safety)
7. [Linear Resource Handles, BumpArena & Strict LIFO defer](https://g-cqd.github.io/al/fr/guides/04-memory-model#linear-resource-handles-bumparena-strict-lifo-defer)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Memory Without Headaches

Core Concepts · 3 min de lecture

## Memory Without Headaches

Values, Span\<T>, branded Arenas with Rooted\<T>, immutable Shared\<T>, and Free vs Linear kinds — zero classes, cycles, or \<'a>.

Every program needs memory to store data and a safe way to reclaim it. `al` has **no `class`es**, **no garbage-collector pauses**, **no retain-cycle leaks**, and **no `<'a>` lifetime annotations**.

## Two Type Kinds: `Free` vs `Linear`

Every type in `al` belongs to one of two kinds:

- **`Free` (the default):** Ordinary values (`struct`, `enum`, `Array`, `Str`, `Shared<T>`) that can be copied or dropped automatically at their exact last use.
- **`Linear` (`linear struct` / `linear enum`):** Must-consume handles (`Socket`, `SecretKey`, `Arena`, proof tokens) that the compiler forces you to close, erase, or move on every path.

Keeping `Free` and `Linear` distinct makes memory soundness airtight: **`Arena.alloc<T: Free>`** and **`Shared<T: Free>`** statically reject `Linear` types so a bulk-freed arena or cloned shared handle can never silently drop or duplicate a single-use resource!

## The 4 Everyday Tools

| Tool | Use It For | How Memory Is Freed |
| --- | --- | --- |
| **Values** (`struct`, `enum`, `Array`, `Str`) | 90% of your code | Exact last-use drop; non-atomic local Perceus reuse in place when unique |
| **`Span<T>`** | Non-escaping read-only slices | Borrows existing memory for a call — zero allocation |
| **`Arena` + `Ref<arena.Id, T>`** | Cyclic graphs, DOMs, ASTs, UI trees | Whole arena freed together in `O(1)` — cycles never leak |
| **`Shared<T: Free>`** | Read-only caches shared across actors | Strictly immutable (cycle-free), wait-free deferred counting |
| **`linear` types** | Files, sockets, secret keys, witnesses | Explicitly consumed (`defer on_err` + actor `on_fault`) |

## 1. Plain Values (Your Daily Default)

```al
mod app.memory

pub fun append_tag(mut tags: Array<Str>, _ tag: Str)
spec { effects alloc } {
    // When `tags` has a single owner, `al` updates its buffer in place —
    // no atomic refcount locks and no hidden copies.
    tags.push(tag)
}
```

## 2. Cyclic Graphs With Branded `Arena`s & `Rooted<T>`

An `Arena` is a lightweight 24-byte `linear struct` (not a `class`). Each `var dom = Arena.new()` mints a **unique compile-time brand `dom.Id`**, so every reference has type `Ref<dom.Id, DomNode<dom.Id>>`:

- Nodes inside `dom` can point to each other freely — even in parent/child cycles, with zero `weak self`!
- Passing a reference from one arena into a different arena (`a1[ref_from_a2]`) is a **compile-time type error**!
- When moving an arena plus its entry node to another actor, `dom.into_rooted(root)` packages both into a single `Rooted<DomNode>` so the handle can never dangle.

```al
pub struct DomNode<Id> {
    var tag: Str
    var parent: Ref<Id, DomNode<Id>>?          // cyclic back-pointer — 100% leak-free!
    var children: Array<Ref<Id, DomNode<Id>>>
}

pub actor Renderer {
    pub fun render(mut self, _ page: move Rooted<DomNode>)
    spec { effects alloc } {
        let (arena, root) = page.open()
        let title = arena[root].tag
        // When `arena` leaves scope here, EVERY node frees together in O(1)!
        arena.free()
    }
}

pub fun build_and_send(to renderer: Renderer)
spec { effects alloc, async } {
    var dom  = Arena.new()
    let html = dom.alloc(DomNode { tag: "html", parent: .none, children: [] })
    let body = dom.alloc(DomNode { tag: "body", parent: .some(html), children: [] })
    dom[html].children.push(body)

    // O(1) zero-copy transfer of the entire cyclic graph:
    renderer.render(move dom.into_rooted(html))
}
```

## 3. Sharing Read-Only Data With `Shared<T>`

```al
pub struct SearchIndex {
    let doc_count: u64
    let terms: Map<Str, Array<u32>>
}

pub fun publish_index(_ index: move SearchIndex) -> Shared<SearchIndex>
spec { effects alloc } {
    // Strictly immutable (`T: Free`): zero cycles, zero atomic read contention
    Shared.new(move index)
}
```

## 4. Must-Consume `linear` Resources & Fault Safety

```al
pub linear struct SecretKey<#N: usize> {
    let bytes: secret Array<N, u8>

    // Guaranteed cleanup even if an owning actor crashes;
    // secret buffers also live in zero-on-free slabs.
    on_fault(move self)
    spec { effects total, constant_time } {
        self.erase()
    }

    pub fun erase(move self)
    spec { effects total, constant_time } {
        isa.secure_zero(mut self.bytes)
        linear.discharge(move self)
    }
}
```

## Linear Resource Handles, `BumpArena` & Strict LIFO `defer`

`AlCheck` tracks `linear struct` values across every branch, `return`, `throw`, and `defer` scope:
- Declaring a consuming method with `move self` (such as `File.release(move self)`, `MetalBuffer.release(move self)`, `MetalQueue.release(move self)`, `MetalPipeline.release(move self)`) marks the binding as consumed.
- Writing `defer { handle.release() }` proves at compile time that the handle is released in strict LIFO order on **every** exit path (normal return, early return, and `throw`) while rejecting both leaks (`never consumed`) and double-releases (`cannot be moved more than once`).
- `stdlib/memory/arena.al` implements `BumpArena` (cache-line-aligned `mmap` bump allocation + `O(1)` reset + `defer { HeapBuf.munmap_u64(backing) }`) and `Rooted<T>`.

[← Précédent Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections) [Suivant → Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Two Type Kinds: Free vs Linear](https://g-cqd.github.io/al/fr/guides/04-memory-model#two-type-kinds-free-vs-linear)
2. [The 4 Everyday Tools](https://g-cqd.github.io/al/fr/guides/04-memory-model#the-4-everyday-tools)
3. [1. Plain Values (Your Daily Default)](https://g-cqd.github.io/al/fr/guides/04-memory-model#1-plain-values-your-daily-default)
4. [2. Cyclic Graphs With Branded Arenas & Rooted\<T>](https://g-cqd.github.io/al/fr/guides/04-memory-model#2-cyclic-graphs-with-branded-arenas-rooted-t)
5. [3. Sharing Read-Only Data With Shared\<T>](https://g-cqd.github.io/al/fr/guides/04-memory-model#3-sharing-read-only-data-with-shared-t)
6. [4. Must-Consume linear Resources & Fault Safety](https://g-cqd.github.io/al/fr/guides/04-memory-model#4-must-consume-linear-resources-fault-safety)
7. [Linear Resource Handles, BumpArena & Strict LIFO defer](https://g-cqd.github.io/al/fr/guides/04-memory-model#linear-resource-handles-bumparena-strict-lifo-defer)
