# al · Programming Language

> Documentation for al — a clean, compiled, formally verified language for native systems and WebAssembly.

[al language](https://g-cqd.github.io/al/)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Compiled · Verified · Native & WASM

## al

A compiled language that reads cleanly from day one and scales all the way to verified cryptography, NEON/AVX2/WASM128 SIMD, and live hot-reloaded services.

[Start Learning](https://g-cqd.github.io/al/guides) [Architecture](https://g-cqd.github.io/al/architecture)

```al
mod app.greeter

pub enum Role {
    case guest
    case member(name: Str, level: u8)
}

pub fun welcome(_ role: Role) -> Str
spec { effects alloc } {
    switch role {
        case .guest { "Welcome! Sign in to save your work." }
        case .member(let name, let level) if level >= 10 {
            "Welcome back, \(name) (pro tier)"
        }
        case .member(let name, _) { "Hello, \(name)!" }
    }
}

// Compile-time check: runs while building, zero runtime cost
#{
    assert(reflect.policy(welcome) >= .safe)
}
```

## Learn al

[Basics First Steps Primitive types, variables, operators, strings, functions, loops, spacing rules, and # compile-time checks. 5 min read](https://g-cqd.github.io/al/guides/01-getting-started) [Basics Data: Structs & Enums Define structs with defaults and methods, algebraic enums, Option\<T> (T?), raw/packed wire enums, and exhaustive switches. 3 min read](https://g-cqd.github.io/al/guides/02-structs-and-enums) [Basics Collections & Errors Work with Arrays, Maps, zero-copy Spans, exclusive yield accessors, typed errors, ?, catch, and defer on_err cleanup. 5 min read](https://g-cqd.github.io/al/guides/03-errors-and-collections) [Core Concepts Memory Without Headaches Values, Span\<T>, branded Arenas with Rooted\<T>, immutable Shared\<T>, and Free vs Linear kinds — zero classes, cycles, or \<'a>. 4 min read](https://g-cqd.github.io/al/guides/04-memory-model) [Core Concepts Protocols & Functional Style Swift-style protocols with #derive-proven laws, fused .iter() chains with { x in ... }, FBIP trees, and protocol-bound custom operators. 4 min read](https://g-cqd.github.io/al/guides/05-protocols-and-fp) [Expressiveness KeyPaths, Builders & Metaprogramming Contextual .() construction, zero-cost \\.keypaths, 2-phase # metaprogramming, Callable, DynamicKeyPath/DynamicMember, and inline streaming builders. 5 min read](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls) [Assurance Contracts, Proofs & Reflection Verify bounds, overflow, 32-bit-portable usize, module policies (draft/safe/proven/sealed), and compile/runtime reflect.\* manifests. 4 min read](https://g-cqd.github.io/al/guides/07-verification-and-reflection) [Performance & Security SIMD, Constant-Time & WebAssembly Write one scalar reference and specialize NEON, AVX2, and WASM SIMD128 with proven equivalence, honest constant-time, and WIT components. 5 min read](https://g-cqd.github.io/al/guides/08-simd-and-wasm) [Concurrency & Runtime Actors & Native Hot Reload Isolated non-reentrant actors, linear on_fault cleanup, monomorphic seam boundaries, and proof-carrying migrate lenses. 3 min read](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload) [Tooling Backends, Linking & Packages Three parallel compilation lanes (Direct Silicon/WASM, LLVM IR, FFI), Mach-O/ELF linking, and capability-sandboxed al.toml packages. 5 min read](https://g-cqd.github.io/al/guides/10-backends-linking-packages) [Tooling Syntax Highlighting & Tooling How al code is highlighted across this site, AemiLexers, VS Code (TextMate), and Neovim/Helix/Zed (Tree-sitter). 3 min read](https://g-cqd.github.io/al/guides/11-syntax-highlighting) [Concurrency & Runtime Concurrency, Sync, Native FFI & Testing Global actors with isolated(main)/concurrent, async let, Lock\<T> & Semaphore, native OS syscalls, type-scoped stdlib, FormalSAT verification, and parameterized test suites. 14 min read](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing) [Tooling & Documentation Documentation Format & API Site Generation Structured /// Markdown doc comments, @param/@returns/@throws/@see directives, \[\[Symbol\]\] cross-links, cross-file reference graphs, and Esperluette API website generation. 3 min read](https://g-cqd.github.io/al/guides/13-documentation-format)

## Why al

- SIMPLE 22 keywords, clear code Curly braces, implicit `return`, no semicolons, no `\<'a>` lifetimes, and zero retain cycles.
- SAFE Built-in proofs & reflection Catch bounds errors, overflows, and protocol bugs at compile time via `spec` and `reflect.\*`.
- FAST Native SIMD & WebAssembly One language for `scalar`, `neon`, `avx2`, and `wasm128` — proven bit-identical.
- LIVE Safe native hot reload Update running native or WASM `seam` modules in \<15 ms with compiler-checked `migrate` functions.

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
