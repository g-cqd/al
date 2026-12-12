# Concurrency, Sync, Native FFI & Testing · al

> Global actors with isolated(main)/concurrent, async let, Lock<T> & Semaphore, native OS syscalls, type-scoped stdlib, FormalSAT verification, and parameterized test suites.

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

1. [Global Actors, Struct Isolation, concurrent & nonisolated](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#global-actors-struct-isolation-concurrent-nonisolated)
2. [Protocols & Extensions (protocol + extend)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#protocols-extensions-protocol-extend)
3. [Data-Owning Synchronization (Mutex\<T>, Lock\<T>, Semaphore, Atomic\<T>)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#data-owning-synchronization-mutex-t-lock-t-semaphore-atomic-t)
4. [Direct OS / C ABI Calls with native (Zero Swift Bridge)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#direct-os-c-abi-calls-with-native-zero-swift-bridge)
5. [Self-Describing Parameterized Testing (suite, test, Clock\<T: Instant>, AsyncProbe)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#self-describing-parameterized-testing-suite-test-clock-t-instant-asyncprobe)
6. [Protocol-First Testing Seams (Live Implementation + Deterministic Fake/Spy)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#protocol-first-testing-seams-live-implementation-deterministic-fake-spy)
7. [Backtick-Escaped Identifiers](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#backtick-escaped-identifiers)
8. [Actor session Proofs (AemiFormal.Symbolic IC3) & Tagged Algebraic enums](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#actor-session-proofs-aemiformal-symbolic-ic3-tagged-algebraic-enums)
9. [Upgraded FormalSAT + AemiFormal.Symbolic Verifier & Measured Apple Silicon Scaling](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#upgraded-formalsat-aemiformal-symbolic-verifier-measured-apple-silicon-scaling)
10. [Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#zero-cost-typed-throws-e-throw-try-do-catch-defer-on-error)
11. [Value-Returning Concurrent async let & Live Test Rendezvous](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#value-returning-concurrent-async-let-live-test-rendezvous)
12. [Cross-File use Imports, TarjanSCC Cycle Detection & FormalSAT Dependency Checker](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#cross-file-use-imports-tarjanscc-cycle-detection-formalsat-dependency-checker)
13. [Pure-al Apple Silicon Metal GPU via Direct ObjC (objc_msgSend)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#pure-al-apple-silicon-metal-gpu-via-direct-objc-objc-msgsend)
14. [First-Class Portable 128-bit Hardware SIMD (stdlib/simd/simd.al)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#first-class-portable-128-bit-hardware-simd-stdlib-simd-simd-al)
15. [Hardware Timing-Safety (effects constant_time, PSTATE.DIT, CSDB, Volatile Wipe & mmap)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#hardware-timing-safety-effects-constant-time-pstate-dit-csdb-volatile-wipe-mmap)
16. [Measured Apple Silicon Benchmarks](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#measured-apple-silicon-benchmarks)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Concurrency, Sync, Native FFI & Testing

Concurrency & Runtime · 13 min de lecture

## Concurrency, Sync, Native FFI & Testing

Global actors with isolated(main)/concurrent, async let, Lock\<T> & Semaphore, native OS syscalls, type-scoped stdlib, FormalSAT verification, and parameterized test suites.

`al` unifies Swift-style structured concurrency (`Task<T>`, `TaskGroup<T>`, `async`/`await`, `async let`, `global actor`, `isolated(main)`, `concurrent`) with Rust-style zero-cost synchronization (`Atomic<T>`, `Mutex<T>` with `with_lock` and linear `Lock<T>`, `Semaphore` with linear `Permit`, `Barrier`, and 128-byte Apple Silicon cache-line-aligned `Parallel` chunks) — with **zero tracing GC**, **zero `class`es**, and **zero Swift bridge** for OS networking or threads.

## Global Actors, Struct Isolation, `concurrent` & `nonisolated`

Every method declared inside an `actor` or `global actor` is **isolated to that actor by default**. You can also apply `isolated(main)` or `isolated(CustomActor)` at the `struct` level so every method inside inherits that isolation automatically, and opt individual methods out with `concurrent` (global cooperative pool for `async`) or `nonisolated` (synchronous pure helpers):

```al
pub global actor DatabaseActor {
    let pool_id: u32

    // Isolated to DatabaseActor by default!
    pub async fun query_row(_ id: u32) -> u32 { id }

    nonisolated
    pub fun pool_tag() -> u32 { 1 }
}

isolated(main)
pub struct ViewModel {
    let version: u32

    // Inherits isolated(main) automatically
    pub fun render(_ v: u32) -> u32 { v + 1 }

    nonisolated
    pub fun pure_tag() -> u32 { 7 }

    concurrent
    pub async fun load_bg(
        _ v: u32,
        _ on_done: isolated(main) async (u32) -> u32
    ) -> u32 {
        async let row: u32 = DatabaseActor.query_row(v)
        await ViewModel.render((await row) + ViewModel.pure_tag())
    }
}
```

## Protocols & Extensions (`protocol` + `extend`)

Types conform inline (`pub struct Nanoseconds: Instant`) or retroactively/conditionally via `extend`, and every method in an `extend` block is checked by `AlCheck` and verified by `FormalSAT`:

```al
pub protocol Instant {
    fun zero() -> u64
}

pub struct Nanoseconds: Instant {
    let raw_ns: u64
    pub fun zero() -> u64 { 0 }
}

extend Nanoseconds {
    pub fun from_ms(_ ms: u64) -> u64
    spec {
        requires ms <= 1_000_000_000
        ensures  result == ms * 1_000_000
    } {
        ms * 1_000_000
    }
}
```

The static checker (`AlCheck`) enforces at compile time:
- Calling an `isolated(DatabaseActor)` function from `concurrent` (or another actor) without `await` is a **compile error**.
- Using `await` or `async let` inside a non-`async` (`total`) function is a **compile error**.
- Holding a linear lock handle (`Lock`, `ReadLock`, `WriteLock`, or `Permit`) across an `await` suspension point is a **compile error** — eliminating async lock-held-across-await deadlocks statically.

## Data-Owning Synchronization (`Mutex<T>`, `Lock<T>`, `Semaphore`, `Atomic<T>`)

Every `stdlib` primitive is organized on a proper value `struct` or `enum` (methods with `self` are instance methods; methods without `self` are type methods — no `static` keyword and no `class`es). Generic structs (`Box<T>`, `Atomic<T>`, `Mutex<T>`) are **monomorphized at compile time** (`%struct.Atomic__u64`, `%struct.Mutex__u64`) with zero boxing:

- **`Atomic<T>`** lowers directly to hardware LLVM atomics — **ARM64 LSE** (`LDAR`, `STLR`, `LDADDAL`, `CASAL`) on Apple Silicon:
  - `load()` → `load atomic acquire`
  - `store(v)` → `store atomic release`
  - `fetch_add(d)` / `fetch_sub(d)` → `atomicrmw add/sub acq_rel`
  - `compare_exchange(expected:, desired:)` → `cmpxchg acq_rel acquire`
- **`Mutex<T>`** stores `lock_word: u32` (ABI-identical to Darwin `os_unfair_lock_s`) alongside `value: T`, and lowers trailing closures `m.with_lock { val in ... }` inline between direct `@os_unfair_lock_lock` / `@os_unfair_lock_unlock` calls into `libSystem.B.dylib`.
- **`Semaphore`** lowers `Semaphore.create(initial:)` / `wait()` / `try_wait()` / `signal()` / `destroy()` directly to Darwin `dispatch_semaphore_create` / `dispatch_semaphore_wait` / `dispatch_semaphore_signal` / `dispatch_release` (`libSystem.B.dylib`, zero Swift bridge).
- **`TaskGroup<T>.run(workers: W) { wid in ... }`** synthesizes a stack-allocated capture struct and worker thunk `@__al_task_worker_N`, spawning `W` real POSIX `pthread_create` threads and joining all of them with `pthread_join` before returning (true structured concurrency, zero heap allocations, zero C harness!).
- **`global actor` / `isolated(Name)`** emits a module-level Darwin `os_unfair_lock` (`@__al_actor_lock_Name`) acquired on entry and released before every `ret`, serializing cross-thread calls at kernel-lock speed:

```al
var hits: Atomic<u64> = Atomic<u64>.create(0)
var wid_sum: Mutex<u64> = Mutex<u64>.create(0)
var sem: Semaphore = Semaphore.create(initial: 0, capacity: 8)

TaskGroup<u64>.run(workers: 8) { wid in
    for _ in 0..5000 {
        let _ = hits.fetch_add(1)         // ARM64 LSE LDADDAL
    }
    let _ = wid_sum.with_lock { acc in    // Darwin os_unfair_lock
        acc += (wid as u64) + 1
        acc
    }
    let _ = sem.signal()                  // Darwin dispatch_semaphore_signal
}
for _ in 0..8 { let _ = sem.wait() }
sem.destroy()
```

## Direct OS / C ABI Calls with `native` (Zero Swift Bridge)

Just like Rust's `libc`, `al` calls POSIX and Darwin kernel APIs directly against `libSystem.B.dylib` via `native fun` (defaulting to the platform C ABI, with optional ABI strings like `native "objc"`):

```al
native fun socket(_ domain: i32, _ kind: i32, _ proto: i32) -> i32
native fun kqueue() -> i32
native fun close(_ fd: i32) -> i32
native fun sysconf(_ name: i32) -> i64
native fun sched_yield() -> i32

pub struct Tcp {
    pub fun af_inet() -> i32     { 2 }
    pub fun sock_stream() -> i32 { 1 }
    pub fun ipproto_tcp() -> i32 { 6 }

    pub fun open_socket() -> i32 {
        socket(Tcp.af_inet(), Tcp.sock_stream(), Tcp.ipproto_tcp())
    }
}
```

## Self-Describing Parameterized Testing (`suite`, `test`, `Clock<T: Instant>`, `AsyncProbe`)

Tests run in **parallel across POSIX threads by default** (`AlTestRunner`) with microsecond timing. Traits (`serialized`, `async`, `throws`) and parameterized cases (`for x in [...]`) sit directly on the declaration so every test's execution semantics are visible at a glance:

```al
suite "Clock<Nanoseconds>" {
    test "Clock advances monotonically across arbitrary deltas"
        for delta in [0, 1, 500_000, 1_000_000]
    {
        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)
        let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)
        t1 >= 1_000_000 && t2 >= t1 && t2 >= 1_200_000
    }
}

serialized suite "Tcp & Darwin kqueue" {
    test "pure al opens real POSIX TCP socket and kqueue fd" {
        let sock_fd: i32 = Tcp.open_socket()
        let kq_fd: i32 = Tcp.open_kqueue()
        sock_fd >= 0 && kq_fd >= 0 && Tcp.close_fd(sock_fd) == 0 && Tcp.close_fd(kq_fd) == 0
    }
}
```

## Protocol-First Testing Seams (Live Implementation + Deterministic Fake/Spy)

Every side-effecting subsystem in `al` sits behind a `protocol` whose behavioral `spec` laws are **automatically proven by `FormalSAT` on every conforming type** (including inherited protocols!). Swapping production hardware/OS behavior for deterministic fault-injectable fakes takes zero disk, zero open ports, and zero wall-clock sleeps:

| Protocol Seam | Production Type | Deterministic Test Double | FormalSAT Protocol Law |
|---|---|---|---|
| `Instant` / `ClockSource` / `ControllableClock` | `Nanoseconds`, `SystemClock` | `TestClock` (sleeper rendezvous, untracked timers, `run_to_last_sleeper`) | `zero() == 0` |
| `TaskProvider` | `LiveTaskProvider` | `linear struct TaskSpy` (`.work` vs `.observation`, transitive settling, compile-time teardown) | Linear consumption enforced |
| `RandomSource` | `SplitMix64` | `FixedRandom` (exact boundary value + draw counter) | `lo <= result <= lo + mask` |
| `FileSystem` | `PosixFileSystem` (native `open`/`write`/`read`/`close`/`unlink`) | `InMemoryFileSystem` (zero-disk + `errno` fault injection) | `default_mode() == 420` (`0644`) |
| `SocketTransport` | `Tcp` (native `socket`/`kqueue`/`close`) | `FakeTransport` (zero-port + send failure injection) | `1 <= clamp_backlog(r) <= 4096` |
| `Lockable` | `Mutex<T>` (Darwin `os_unfair_lock`) | `LockSpy` (balanced lock/unlock assertions) | `can_acquire == (held < next)` |
| `ComputeDevice` | `Metal` (Apple Silicon 16 KiB Unified Memory) | `CpuReferenceDevice` (headless CI fallback) | `align_page(b) >= b` |

Companion test primitives in `stdlib/testing/`:
- `ContinuationRegistry<Key, Value>` — shared ordered-heap + `O(1)` lazy-cancel + amortized `O(1)` compaction (`floor = 32`)
- `EventProbe<Event>` (threshold fast-path, exact prefix snapshots, bounded 10-event timeout tail), `AsyncGate`, stateful `AsyncLatch`, and `Assert`

## Backtick-Escaped Identifiers

Just like Swift, any hard or contextual keyword can be used as a plain identifier when enclosed in backticks (`` `type` ``, `` `let` ``, `` `default` ``, `` `in` ``, `` `async` ``):

```al
pub struct Record {
    let `type`: i32
    let `default`: i32

    pub fun `switch`(_ `in`: i32, _ `async`: i32) -> i32 {
        let `let`: i32 = `in` + `async`
        `let`
    }
}
```

## Actor `session` Proofs (`AemiFormal.Symbolic` IC3) & Tagged Algebraic `enum`s

Actor state machines are declared with `session` and proven unboundedly via `AemiFormal`'s `TLACore` + `Symbolic.SymbolicChecker.checkIC3` (Property-Directed Reachability) — proving that `forbid`den states are unreachable across arbitrary transition depths, and surfacing live **`AemiFormal IC3 PROVEN`** hover badges in `al lsp` (built directly on `AemiLSP.LanguageServer`):

```al
pub session ConnectionSession {
    state idle   -> open | closed
    state open   -> authed | closed
    state authed -> closed
    state closed
    forbid corrupted
}

pub enum Outcome {
    case empty
    case ok(i64)
    case failed(i32)

    pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64 {
        switch outcome {
            case .empty     { fallback }
            case .ok(val)   { val }
            case .failed(e) { -(e as i64) }
        }
    }
}
```

Algebraic `enum`s lower to compact `{ i8, i64 }` LLVM aggregates with compile-time exhaustive `switch` checking in `AlCheck` and payload extraction in `LLVMEmitter`.

## Upgraded `FormalSAT` + `AemiFormal.Symbolic` Verifier & Measured Apple Silicon Scaling

`AlVerify` discharges bit-precise `QF_BV` obligations via `AemiFormal.FormalSAT` and unbounded state-machine proofs via `AemiFormal.Symbolic` (IC3/PDR) with:
- Unbounded `session` state-machine proofs (`SymbolicChecker.checkIC3` over `TLACore`)
- Automatic `Span<T>` bounds proofs (`span_index_in_bounds` across `for i in 0..buf.len` loops and `buf[i]` reads/writes)
- Inherited `protocol` behavioral law verification (every conforming `struct` / `extend` is proven against its protocol's `spec` contracts)
- Inter-procedural bounded inlining across `Type.method(...)` calls
- Short-circuit path-sensitive guards (`&&`, `||`, `==>`)
- Checked signed/unsigned `+`, `-`, `*` overflow, division/modulo-by-zero, and shift-width bounds (`shift_in_bounds`)
- Inductive loop invariants and strict `limit <expr>` termination proofs (`loop_limit_decreases`)
- Content-addressed in-memory + disk-persisted `ProofCache` (`.al-cache/proofs.json`) + deterministic `SafetyManifest` JSON proof receipts
- Live IDE hover documentation (built-ins + cross-file `use`-imported `///` docs), dot completion, signature help, go-to-definition into imported `.al` files, references, rename, semantic tokens, quick-fixes (`textDocument/codeAction`), and configurable verification display (`al.verificationDisplay`: `"badge"` checkbox default, `"codelens"`, or `"off"`) via `al lsp` (`AlLanguageService: AemiLSP.LanguageService`)

Running `al test stdlib/` verifies **394 `FormalSAT` + IC3 obligations** and executes **103 / 103 tests** across 28 stdlib files with **zero Swift runtime code** — including **zero-cost typed `throws(E)` / `throw` / `try` / `do`/`catch` + `defer(on_error)`**, **linear `File` + `MetalBuffer`/`MetalPipeline`/`MetalQueue` handles**, **IEEE-754 `f32`/`f64` + `Simd4<f32>` NEON `FMLA.4S` + 2D tiled `f32` Metal GPU GEMM**, **branded `BumpArena` + `Rooted<T>`**, **pure-`al` `VecU64`, `HashMapU64` & `Simd16<u8>` RFC 3629 `Utf8`**, **value-returning concurrent `async let` / `await` with live `EventProbe` & virtual `TestClock` sleeper rendezvous**, **cross-file `use` imports & package dependency checking built on `AemiFormal`'s iterative `TLC.TarjanSCC`, canonical shortest-cycle BFS, `FormalSAT.CDCLSolver` MUS conflict explanations & `SARIF` output**, **2-generation `MAP_JIT` `SeamDispatchTable` hot reload with schema diffing & `--freeze`**, **hardware `PSTATE.DIT` timing-safety (`ConstantTime`)**, **pure-`al` POSIX file I/O & TCP loopback (`bind`/`listen`/`connect`/`kevent`/`accept`/`send`/`recv`)**, and **timing-safe NEON+SHA3 pure-`al` RFC 9106 Argon2 (`d`, `i`, `id`) + RFC 7693 BLAKE2b**.

### Zero-Cost Typed `throws(E)`, `throw`, `try`, `do/catch` & `defer(on_error)`

Functions declare typed error domains with `throws(ErrorEnum)` (lowering directly to a register-returned `{ i8, T, E }` aggregate — zero stack-unwinding tables, zero heap allocation, compatible with `wasm32` and `effects constant_time`):

```al
pub fun create_write(path: Str) throws(IoError) -> File {
    let fd: i32 = open(path, File.write_create_flags(), File.default_mode())
    if fd < 0 { throw IoError.open_failed }
    File(fd: fd)
}

let wf: File = try File.create_write(path: "/tmp/demo.txt")
defer { wf.release() }          // runs on normal exit AND on throw (strict LIFO)
defer(on_error) { rollback() }  // runs only when exiting via throw
```

- `Checker` requires explicit `try` on every throwing call, enforces typed error compatibility, and verifies linear handles (`File`, `MetalBuffer`, `MetalQueue`, `MetalPipeline`) are released on every path.
- `Verifier` (`FormalSAT`) reasons path-sensitively across `if cond { throw ... }` guards (proving `b != 0` after `if b == 0 { throw MathError.division_by_zero }`).
- `do { ... } catch err { switch err { ... } }` catches typed errors directly with zero unwinding overhead, and `throws test` fails cleanly on any uncaught throw.

### Value-Returning Concurrent `async let` & Live Test Rendezvous

`async let x: T = expr` spawns a concurrent POSIX `pthread` carrying captured outer locals (scalars, `Span`, `Atomic`, `Mutex`, `Semaphore`) in a stack-allocated context struct, and `await x` idempotently joins via `pthread_join` returning the typed value `T`:
- `stdlib/testing/probe.al` runs a live multi-threaded `async test` synchronizing an `async let` producer (`u64`) with an `Atomic<u64>` counter and Darwin `Semaphore` wake signal.
- `stdlib/testing/clock.al` runs a deterministic zero-wall-sleep virtual `TestClock` sleeper rendezvous across concurrent `async let` threads.

### Cross-File `use` Imports, `TarjanSCC` Cycle Detection & `FormalSAT` Dependency Checker

A `mod` spans any number of `.al` files declaring the same module header, and files compose cleanly across modules via **`use`** statements resolved transitively by `ModuleLoader` using `AemiFormal`'s strictly iterative, `Budget`-bounded `TLC.TarjanSCC` + deterministic shortest-cycle BFS (`a -> b -> a`) and unresolved-import diagnostics.

At the package level, `AlPackage`'s `DependencyGraph` and `CapabilitySATSolver` provide:
- **`al pkg check <dir> [--format sarif]`:** iterative `TarjanSCC` + canonical shortest-cycle BFS across packages & modules, `FormalSAT.CDCLSolver` transitive capability & `min_policy` solving with minimal unsatisfiable conflict explanations, `al.lock` content-hash drift detection, and `SARIF` JSON output.
- **`al pkg tree <dir>`:** ASCII dependency tree with safety policies and allowed effect capabilities.
- **`al pkg init <dir> [name]`:** scaffolds a new `al.toml` + `src/lib.al` package, with `[workspace] members = [...]` support.

```al
mod al.std.crypto.argon2

use al.std.crypto.blake2b
use al.std.crypto.constant_time
```

- **`private`** declarations remain file-/type-private (LLVM `internal` linkage) and are never exported across `use` boundaries.
- **default (`internal`)** declarations are shared across `.al` files declaring the same `mod`.
- **`package`** declarations are shared across modules inside the same `al.toml` package.
- **`pub`** declarations are exported outside the package and audited by `proven` / `sealed` / `seam`.

### Pure-`al` Apple Silicon Metal GPU via Direct `ObjC` (`objc_msgSend`)

`stdlib/gpu/metal.al` drives the Apple Silicon GPU directly from pure `al` — with **zero Swift bridge** (matching Rust's `objc2-metal`):
- **`ObjC.metal_device()`**, **`ObjC.nsstring(...)`**, **`ObjC.msg0`–`msg3`**, **`ObjC.void0`/`void1`/`void3`**, **`ObjC.set_bytes_u32`**, **`ObjC.dispatch_1d`** (emitting the exact AAPCS64 indirect 24-byte `MTLSize` ABI), and zero-copy **`ObjC.load_u32` / `store_u32`** lower straight to `@MTLCreateSystemDefaultDevice`, `@objc_getClass`, `@sel_registerName`, and `@objc_msgSend`.
- `LinkerDriver` automatically links `-framework Metal -framework Foundation -lobjc` whenever emitted LLVM IR calls `@MTLCreateSystemDefaultDevice`.
- `Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)` compiles a live Metal compute shader, allocates 16 KiB-aligned `storageModeShared` Unified Memory buffers, dispatches 4,096 threadgroups × 256 threads on the GPU, and verifies outputs inside `al test stdlib/gpu/metal.al`.

### First-Class Portable 128-bit Hardware SIMD (`stdlib/simd/simd.al`)

`Simd2<u64>`, `Simd4<u32>`, and `Simd16<u8>` lower directly to native LLVM vector types (`<2 x i64>`, `<4 x i32>`, `<16 x i8>`) — emitting Apple Silicon NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`), x86-64 SSE4/AVX2, and WebAssembly `v128` with zero C intrinsics:

- **Constructors & memory:** `load(buf, at:)`, `store(mut buf, at:)`, `splat(v)`, `make(...)`, `zero()`, `lane(i)`
- **Arithmetic & bitwise:** `add`, `sub`, `mul`, `and`, `or`, `xor`, `not`, `eor3`, `mul_lo32` (`UMULL.2D`), `blamka`, `shl`, `shr`, `rotr`, `xar` (`XAR`), `min`, `max`, `eq_mask`
- **Shuffles & horizontal reductions:** `swap`, `zip_lo`, `zip_hi`, `blend_hl` (`EXT.16B`), `reduce_add`, `reduce_or`, `reduce_xor`, `any_nonzero`, `all_zero`

### Hardware Timing-Safety (`effects constant_time`, `PSTATE.DIT`, `CSDB`, Volatile Wipe & `mmap`)

- Every function marked **`effects constant_time`** automatically emits Darwin **`timingsafe_enable_if_supported()`** (ARMv8.4 `PSTATE.DIT` bit 24) on entry, an ARM64 **`csdb`** speculative barrier, and **`timingsafe_restore_if_supported(token)`** before every return.
- **`ConstantTime.wipe(mut buf)`** lowers to LLVM volatile **`@llvm.memset.p0.i64(..., i1 true)`** + compiler memory barrier (cannot be dead-store-eliminated by `-O3`).
- **`ConstantTime.barrier(x)`** inserts an inline asm optimization barrier so `-O3` cannot introduce early exits in constant-time comparisons (`ConstantTime.equal`, `Argon2.verify`).
- **`HeapBuf.mmap_u64` / `HeapBuf.munmap_u64`** allocates page-aligned anonymous memory (`MAP_PRIVATE | MAP_ANON`), wipes it with volatile `memset`, and immediately `munmap`s pages back to macOS on release.

### Measured Apple Silicon Benchmarks

1. **Multi-core NEON + `CSDB` scaling** (`./Benchmarks/bench_parallel.sh`, 64 MiB buffer):

| Threads | `al` NEON `find_byte` | `al` NEON+`CSDB` `ct_eq` |
|---:|---:|---:|
| 1 | 46.0–49.9 GB/s | 46.2–50.1 GB/s |
| 4 | 84.3–88.6 GB/s | 78.7–89.4 GB/s |
| 8 | **84.8–97.0 GB/s** | **80.3–86.4 GB/s** |

2. **Timing-safe NEON+SHA3 pure-`al` RFC 9106 Argon2id** (`./Benchmarks/argon2/bench_argon2.sh`, best of 5 runs; `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe enabled on `al` & `CAemiArgon2`; `al` emits `32 xar` + `32 umull.2d` + `eor3` + `0 shrn.2s` + `0 rev64` directly via `@llvm.aarch64.crypto.xar` / `eor3u`, bit-for-bit 32-byte tag verified):

| Workload | `al` (NEON+SHA3, timing-safe) | Rust (`-O`, no DIT/wipe) | `CAemiArgon2` scalar | `CAemiArgon2` NEON+SHA3 |
|---|---:|---:|---:|---:|
| 16 MiB, t=3, p=4 (1T) | **14.412 ms** | 14.431 ms | 19.337 ms | 15.529 ms |
| 16 MiB, t=3, p=4 (4T) | **4.129 ms** | 4.021 ms | 5.323 ms | 4.214 ms |
| 64 MiB, t=3, p=4 (4T) | **22.685 ms** | 23.118 ms | 26.415 ms | 23.263 ms |

[← Précédent Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting) [Suivant → Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Global Actors, Struct Isolation, concurrent & nonisolated](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#global-actors-struct-isolation-concurrent-nonisolated)
2. [Protocols & Extensions (protocol + extend)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#protocols-extensions-protocol-extend)
3. [Data-Owning Synchronization (Mutex\<T>, Lock\<T>, Semaphore, Atomic\<T>)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#data-owning-synchronization-mutex-t-lock-t-semaphore-atomic-t)
4. [Direct OS / C ABI Calls with native (Zero Swift Bridge)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#direct-os-c-abi-calls-with-native-zero-swift-bridge)
5. [Self-Describing Parameterized Testing (suite, test, Clock\<T: Instant>, AsyncProbe)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#self-describing-parameterized-testing-suite-test-clock-t-instant-asyncprobe)
6. [Protocol-First Testing Seams (Live Implementation + Deterministic Fake/Spy)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#protocol-first-testing-seams-live-implementation-deterministic-fake-spy)
7. [Backtick-Escaped Identifiers](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#backtick-escaped-identifiers)
8. [Actor session Proofs (AemiFormal.Symbolic IC3) & Tagged Algebraic enums](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#actor-session-proofs-aemiformal-symbolic-ic3-tagged-algebraic-enums)
9. [Upgraded FormalSAT + AemiFormal.Symbolic Verifier & Measured Apple Silicon Scaling](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#upgraded-formalsat-aemiformal-symbolic-verifier-measured-apple-silicon-scaling)
10. [Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#zero-cost-typed-throws-e-throw-try-do-catch-defer-on-error)
11. [Value-Returning Concurrent async let & Live Test Rendezvous](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#value-returning-concurrent-async-let-live-test-rendezvous)
12. [Cross-File use Imports, TarjanSCC Cycle Detection & FormalSAT Dependency Checker](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#cross-file-use-imports-tarjanscc-cycle-detection-formalsat-dependency-checker)
13. [Pure-al Apple Silicon Metal GPU via Direct ObjC (objc_msgSend)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#pure-al-apple-silicon-metal-gpu-via-direct-objc-objc-msgsend)
14. [First-Class Portable 128-bit Hardware SIMD (stdlib/simd/simd.al)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#first-class-portable-128-bit-hardware-simd-stdlib-simd-simd-al)
15. [Hardware Timing-Safety (effects constant_time, PSTATE.DIT, CSDB, Volatile Wipe & mmap)](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#hardware-timing-safety-effects-constant-time-pstate-dit-csdb-volatile-wipe-mmap)
16. [Measured Apple Silicon Benchmarks](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing#measured-apple-silicon-benchmarks)
