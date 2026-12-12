# Actors & Native Hot Reload · al

> Isolated non-reentrant actors, linear on_fault cleanup, monomorphic seam boundaries, and proof-carrying migrate lenses.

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

1. [Isolated, Non-Reentrant Actors](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload#isolated-non-reentrant-actors)
2. [Live Compiled Hot Reload (seam + migrate)](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload#live-compiled-hot-reload-seam-migrate)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Actors & Native Hot Reload

Concurrency & Runtime · 2 min de lecture

## Actors & Native Hot Reload

Isolated non-reentrant actors, linear on_fault cleanup, monomorphic seam boundaries, and proof-carrying migrate lenses.

When two threads edit the same memory simultaneously, programs suffer data races. `al` isolates concurrent work into **actors** — lightweight workers that each own their own private `Arena` and process messages one bounded step at a time.

## Isolated, Non-Reentrant Actors

- `atomic` methods finish completely without suspending, structurally preventing actor reentrancy bugs.
- A `session` declares every valid actor state transition, checked statically and by the embedded `IC3` verifier (keeping `protocol` cleanly dedicated to type interfaces!).
- Any `linear` resource stored inside an actor (such as `Socket`) defines a total `on_fault(move self)` hook so even an unexpected actor crash cleans up OS handles before the actor's `Arena` frees in `O(1)`.

```al
proven seam mod aemi.runtime.session

pub linear ghost struct HandshakeProof {}

pub linear struct Socket {
    let fd: i32

    on_fault(move self) {
        isa.os_close_fd(self.fd)
        linear.discharge(move self)
    }
}

pub session SessionProto {
    idle       -> start    => connecting | closed
    connecting -> verified => running
    connecting -> failed   => closed
    running    -> stop     => closed
}

pub linear enum SessionState {
    case idle
    case connecting(epoch: u64)
    case running(
        conn_id: u64,
        socket: Socket,
        proof: HandshakeProof,
    )
    case closed
}

pub actor Session : SessionProto {
    var state: SessionState = .idle
    var retries: u32 = 3

    invariant self.retries <= 10

    pub atomic fun complete(
        mut self,
        connection id: u64,
        socket: move Socket,
        with proof: move HandshakeProof,
    )
    spec {
        effects  total
        requires self.state is .connecting
        ensures  self.state is .running
    } {
        self.state = .running(
            conn_id: id,
            socket: move socket,
            proof: move proof,
        )
    }
}
```

## Live Compiled Hot Reload (`seam` + `migrate`)

Marking a module `seam mod` creates a sound, hot-swappable compilation boundary:

1. **Inside the `seam`:** Full LLVM/Exo inlining, generics, SIMD, and `KeyPath`s run unrestricted.
2. **Across the `seam` boundary (for live soundness):** Exported functions are monomorphic (concrete types or `any Proto`); actor state stays private to the seam (external `KeyPath` offsets cannot pierce it); cross-seam shared data uses content-hashed immutable DTOs (`Config#v1` stays safe until reclaimed while `Config#v2` takes over).
3. **Zero cost in locked releases:** Compiling with `--freeze` collapses seam tables into direct static calls (`0` cycles overhead).
4. **Fast live patching on Native & WASM:** Copy-and-Patch updates Apple Silicon `MAP_JIT` code in `<15 ms` (or flips a WebAssembly `call_indirect` slot), switching each actor cleanly at its quiescent turn boundary.
5. **Proof-carrying `migrate`:** Whenever state layout or invariants evolve (`Session#v1` → `Session#v2`), the compiler verifies your migration function preserves `v2`'s invariants *before* activating the live patch:

```al
// v2 adds `ping_ms: u64` and tightens the retry invariant from 10 to 5:
pub migrate Session#v1 -> Session#v2 (from old: move Session#v1)
spec {
    effects  total
    requires old.invariant()
    ensures  result.invariant()
} {
    Session#v2 {
        state:   move old.state,
        retries: old.retries.min(5),
        ping_ms: 0,
    }
}
```

[← Précédent SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm) [Suivant → Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Isolated, Non-Reentrant Actors](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload#isolated-non-reentrant-actors)
2. [Live Compiled Hot Reload (seam + migrate)](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload#live-compiled-hot-reload-seam-migrate)
