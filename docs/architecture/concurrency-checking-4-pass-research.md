# 4-pass research: concurrency checking and safe static state

Question: how can mutable statics, including the `unsafe` ones, be made safe, and what does al need to check
concurrency as a language. Measured on `main` at `7466b79`.

Evidence labels: **OBSERVED** was run or read in this repository (probes in `/tmp/cc`). **DOCS** was checked
against the Swift Evolution index. **RECALLED** is other systems' behaviour stated from memory, not re-verified.

## Summary

- al checks three things today: a concurrent closure may not capture a mutable outer binding, an isolated
  function needs `await`, and actor fields are private to the actor. That is sound for the simple cases and has
  three holes, one of which is a data race in code with no `unsafe` in its signature (lost updates, reproduced).
- The missing piece is one predicate, *may this value be used from two tasks at once*, checked at every place a
  value crosses between tasks. al can compute it from a type's structure, because al has no reference types.
- With that predicate, almost every use of a mutable static has a safe form: a constant, a self-synchronising
  type, actor isolation, a lock named in the declaration, or thread-local storage. `unsafe static var` remains
  for the rest, private to its module, never stamped proven, listed by the audit, and checked at run time in
  debug and test builds.

---

## Pass 1: what exists (OBSERVED)

### 1.1 Where concurrency enters a program

| Construct | Meaning |
|---|---|
| `TaskGroup<T>.run(workers: n) { wid in … }` | runs the closure on `n` workers, joins before returning |
| `async let x: T = expr` | runs `expr` concurrently; joined at `await x` or at scope exit |
| `actor A { … }`, `global actor G { }` | state private to the actor; calls from outside need `await` |
| `isolated(G) fun`, `nonisolated fun`, `concurrent async fun` | isolation of one function |
| `Atomic<T>`, `Mutex<T>`, `Semaphore` | synchronised types; a `Mutex` guard is linear |
| raw threads through `native fun` | `effects unsafe`, outside every check |

Use in `stdlib/` and `examples/`: 2 `TaskGroup.run`, 10 `async let`, 0 `actor`, 1 `global actor`, 2
`isolated(…)`, 3 `nonisolated`, 0 `concurrent`, 35 `Atomic<`, 14 `Mutex<`. The model is barely exercised yet,
which is the cheap moment to fix it.

### 1.2 What the checker enforces

`Checker+Concurrency.swift` (86 lines) and `Checker+Await.swift` (247 lines):

1. A closure given to `TaskGroup.run` or an `async let` initialiser may not capture a mutable outer binding or
   a `local struct`, unless its type is `Atomic`, `Mutex`, `Semaphore` or an actor. The list is by type *name*.
2. Calling a function isolated to another actor requires `await`.
3. Actor fields cannot be read or written outside the actor.
4. A linear lock guard cannot be held across `await`. `await` is only allowed in an `async` function.

### 1.3 Probes

| # | Program | Result | Verdict |
|---|---|---|---|
| p01 | worker writes captured `var total` | rejected | correct |
| p03 | workers write the same span element | rejected | correct |
| p02 | each worker writes its own span element | rejected | sound but forces `unsafe` for parallel fills |
| p10 | actor field written from outside | rejected | correct |
| p12 | isolated function called without `await` | rejected | correct |
| r03 | span given to an `async let` with `move` | accepted | correct: the sender can no longer use it |
| **q01** | a struct holding an address in a `u64`, with `add(self)` using an `unsafe { }` block, captured by 8 workers | accepted; the test **fails** (lost updates) | **hole H1** |
| **q07** | `nonisolated` method of an actor writes `self.count` | accepted and runs | **hole H2** |
| **q08** | an `isolated(Db)` function passed as a plain function value and called without `await` | accepted and runs | **hole H3** |
| q03 | actor method checks `balance`, awaits, then subtracts | accepted | hazard H4 (reentrancy) |
| r01 | `await actor.method()` inside a `TaskGroup` closure or a `test` | rejected: not `async` | gap H5: actors and task groups do not compose |
| — | a `global actor` holding a `var` | fields unreachable | gap H6 (found earlier) |

H1 is the important one. The address is an integer, so the capture rule sees an immutable `u64` field, and the
`unsafe` block is hidden inside a method whose signature is safe. Nothing tells the compiler that two tasks
must not use the same `Cell`. In `stdlib/` 65 of 406 structs have `unsafe` in a method; 19 of them also hold
an address-like `u64` field.

---

## Pass 2: prior art

### 2.1 Languages

- **Swift.** `Sendable` marks types safe to share (SE-0302, DOCS: exists). Actors isolate state; calls across
  need `await` (SE-0306, DOCS: exists). Globals: "require every global variable to either be isolated to a
  global actor or be both: 1. immutable 2. of `Sendable` type", and `nonisolated(unsafe)` "will disable static
  checking of data isolation for the global variable" (SE-0412, DOCS: quoted). Region-based isolation lets a
  non-`Sendable` value cross when nothing else can still reach it (SE-0414), made explicit by `sending`
  parameters and results (SE-0430) (DOCS: both exist; content RECALLED).
- **Rust** (RECALLED). `Send` and `Sync` are derived from a type's fields; a raw pointer is neither, so a type
  wrapping one must say `unsafe impl Sync`. A `static` must be `Sync`; `static mut` needs `unsafe` at every
  access. Disjoint mutable access is offered by library functions (`split_at_mut`, `chunks_mut`) written once
  with `unsafe` inside. `thread_local!` gives per-thread statics.
- **Pony** (RECALLED). Every reference carries a capability (`iso`, `val`, `ref`, `tag`, …) stating who else may
  read or write. Sound and expressive, at a learning cost its users report as the main obstacle.
- **Clang Thread Safety Analysis** (RECALLED). `GUARDED_BY(lock)` on a variable and `REQUIRES(lock)` on a
  function; the compiler checks each access happens with the lock held. A static lockset discipline, in use on
  large C++ code bases.

### 2.2 Verification

RECALLED. Sequential proofs stay valid for state only one thread can reach; that is exactly what data-race
freedom buys. For shared state, tools that scale (VCC, Chalice, VeriFast) use *monitor invariants*: a lock owns
an invariant; acquiring it gives the invariant, releasing it requires the invariant. Full concurrent
separation logic (Iris, VST) proves more and needs interactive proof. Rely-guarantee and Owicki-Gries need
interference annotations on every step.

### 2.3 Dynamic checking

RECALLED. ThreadSanitizer instruments memory accesses in LLVM IR (function attribute `sanitize_thread`) and
reports races that occur in a run. Swift enforces exclusive access to variables dynamically where it cannot
do so statically. Both find only what a run exercises.

### 2.4 What transfers to al

al has no classes and no shared references. Memory is reachable in four ways: by value, through a `Span`
(a borrow the checker already tracks), through a raw address in `unsafe` code, and through a function value's
captures. So:

- Swift's `Sendable` can be *computed* for almost every type, as in Rust, with no annotation.
- Swift needed region analysis because class references alias. al already has `move` and linear types, and a
  moved value has no other owner (r03). Transfer is nearly free.
- The one thing structure cannot see is an address stored in an integer (H1). Rust solves the same problem by
  making the pointer type itself unshareable.

---

## Pass 3: design

### 3.1 One predicate: `Sendable`

A type is `Sendable` when using one value from two tasks at once cannot race. The compiler derives it:

| Type | `Sendable` |
|---|---|
| integers, floats, `bool`, `Str`, enums and structs of `Sendable` fields | yes |
| `Atomic<T>`, `Mutex<T>`, `Semaphore`, actors | yes (they synchronise) |
| `Span<T>`, `local struct` | no (a borrow of storage someone else owns) |
| linear types | no, but may be transferred (3.3) |
| a function value | yes when it captures only `Sendable` values, immutably, and is not isolated |
| **a type with an `unsafe` block or `effects unsafe` in any method** | **no, unless declared** |

The last row closes H1 without a new pointer type: `unsafe` inside a method is where an integer becomes an
address, so such a type is not shareable by default. Its author can assert otherwise, and takes responsibility:

```al
pub struct Cell: unsafe Sendable { … }      // "my methods synchronise; I checked"
```

That assertion is an `unsafe` capability: the audit lists it and functions relying on it are not stamped
proven by it alone. An opaque address type distinct from `u64` is the cleaner long-term fix and can follow.

### 3.2 Where it is checked

Every place a value passes between tasks:

1. Captures of a `TaskGroup.run` closure and of an `async let` initialiser (replaces the type-name list).
2. Arguments and results of a call that crosses isolation (`await` into an actor, a `concurrent` function).
3. The type of a static with storage (3.5).
4. Function values: the isolation is part of the function type. Converting an isolated function to a
   non-isolated type is an error (H3). A `nonisolated` method cannot touch its actor's state (H2).

### 3.3 Transfer

A non-`Sendable` value may cross once when the sender gives it up: `async let r = work(move buffer)`. The
checker already rejects later uses of a moved binding and invalidates spans borrowed from it. This is the al
equivalent of Swift's `sending`, and it is how a heap span or a linear handle reaches a worker.

### 3.4 Composition gaps

- H5: closures given to `TaskGroup.run`, and `test` bodies, may `await`. Without that, an actor cannot be used
  from workers at all.
- p02: a library operation hands each worker an exclusive part of a span, written once with `unsafe` inside:

  ```al
  Parallel.forEachChunk(of: mut pixels, workers: 8) { chunk, wid in … }   // chunk is a private sub-span
  ```

  This removes the main honest reason to write `unsafe` for parallel work.

### 3.5 Static state, from safest to least

| Form | Storage | Access | Proof |
|---|---|---|---|
| `static let x: T = constant` | none | everywhere | exact value (landed) |
| `static let hits: Atomic<u64> = Atomic(0)` (also `Mutex<T>`, `Semaphore`) | yes | everywhere, through the type's operations | value unknown, type invariant known |
| `static var x: T = constant` inside a global actor, or `isolated(G)` | yes | direct inside `G`, `await` outside | actor state |
| `static var x: T = constant guarded(by: lock)` | yes | only inside `lock.withLock { }` or a function that `requires holds(lock)` | known while held |
| `threadlocal static var x: T = constant` | one per thread | everywhere, no synchronisation | ordinary variable |
| `unsafe static var x: T = constant` | yes | only from `effects unsafe` code | none |

All initialisers are constant expressions, so there is no lazy initialisation and no initialisation order.
A global actor gains stored state, which closes H6.

### 3.6 Making the `unsafe` form as safe as it can be

`unsafe static var` exists for interoperability and for hot paths with a discipline the compiler cannot see.
Six measures confine it:

1. **Private only.** It cannot be `pub`. Every access is in one module, behind functions that are the API.
2. **Unsafe at every access.** Reading or writing needs `effects unsafe` or an `unsafe { }` block, as raw
   memory does.
3. **Contagious non-`Sendable`.** A type whose methods touch it is not `Sendable` (the rule of 3.1), so it
   cannot silently be shared across tasks.
4. **Honest receipts.** A function that touches it is never stamped proven. Its receipt names the static it
   assumes about, and `al audit` lists every such static with its accessors.
5. **Run-time detection in debug and test builds.** Each `unsafe static var` gets a shadow word recording the
   accessing thread and whether a write is in progress; a conflicting access traps with both locations. Cost:
   two atomic operations per access, in non-release builds only. Separately, `--sanitize=thread` sets LLVM's
   `sanitize_thread` attribute and links the ThreadSanitizer runtime, which also covers raw memory.
6. **A path out.** Most uses fit a safe form once it is named: a lock (`guarded(by:)`), a thread
   (`threadlocal`), an actor, an atomic. The diagnostic for an unisolated `static var` lists them, and the lint
   flags an `unsafe static var` whose accesses all sit inside one lock's `withLock`.

### 3.7 What proofs mean with concurrency

- **Unshared state: unchanged.** The `Sendable` and isolation checks guarantee no other task can reach it, so
  the sequential proof is the proof.
- **Shared state is unknown except for its invariant.** A value read from an `Atomic`, from actor state, or
  from a static with storage is havocked under the invariant its type declares. Two reads are two values.
- **Locks are monitors.** Inside `withLock` the guarded value is tracked like a local; the invariant is assumed
  at entry and must be proven at exit.
- **Actors.** State is havocked at every `await` inside the actor (reentrancy, H4), and the actor's invariant
  must hold before each `await`. A lint flags a condition tested before an `await` and relied on after it.
- **Deadlock.** `Lockable.canAcquire(held:next:)` already models lock ranks. A static rank on each lock lets the
  checker require nested acquisitions to ascend. Later.

Not proposed: capabilities on every reference (Pony), or interference annotations (rely-guarantee). al's lack of
shared references makes the simpler model sufficient.

---

## Pass 4: risks, decisions, slices

### 4.1 What can go wrong (brief for adversarial review)

- **`Sendable` derivation.** Generic types (`Box<T>` is `Sendable` when `T` is); recursion through enums;
  `some P` and protocol values; closures whose captures are inferred late; a type made non-`Sendable` by a
  method added in an `extend` in another module.
- **The `unsafe`-in-a-method rule.** It must also see `unsafe` reached through a called free function that takes
  a field as an address. A type with only `effects unsafe` methods and one safe forwarding method.
- **Transfer.** A span borrowed from a value before the `move`; a moved value captured by an earlier closure;
  moving out of a loop.
- **Function types.** Isolation erased through generics, `some`/protocol witnesses, or stored fields.
- **Statics.** Initialiser evaluated per use instead of once for storage forms; a `guarded(by:)` static read
  through a function value created while the lock was held; `threadlocal` on a target without TLS; two modules
  each defining the "same" static; hot reload.
- **The run-time detector** must not itself race, and must not be the only line of defence.
- **Proof cache.** A receipt for a function that reads shared state must not be reused as if the read were
  a constant.
- **Existing code.** 65 stdlib structs have `unsafe` in a method. They become non-`Sendable`. Only values that
  are actually captured by a concurrent closure are affected (2 `TaskGroup.run`, 10 `async let` today).

### 4.1b Corrections from the adversarial design review (thread-6)

The review broke three parts of Pass 3. These replace them.

1. **The `unsafe`-in-a-method rule does not close H1.** A struct with an address in a `u64` and *no* methods
   derives `Sendable`; a free function, or an `extend` in another module, then does the unsafe access. The fix
   is the one 3.1 called long-term: **an address type distinct from `u64`** (`RawAddress`), which is not
   `Sendable`. Converting an integer to an address is an `unsafe` operation, and the `UnsafeRawBuffer`
   intrinsics take addresses. Any type holding one is then non-`Sendable` by structure, wherever the unsafe
   code lives. `unsafe Sendable` remains the explicit assertion. The method rule is dropped.
2. **Transfer by `move` is only sound for values that cannot be copied.** An ordinary struct is copied by
   value, so `let copy = cell` followed by `work(move cell)` leaves `copy` with the same address. Rule: a
   non-`Sendable` value crosses only if its type is `linear`, or it is a uniquely owned heap `Span`. A
   copyable non-`Sendable` struct never crosses. In addition, `move x` is rejected while a span or closure
   still borrows `x`, and inside a closure that runs more than once (`TaskGroup.run`, a loop).
3. **`guarded(by:)`.** The lock must be an immutable static. A closure that touches a guarded static cannot
   leave the `withLock` it was created in. Acquiring a lock already held is an error (the lock is not
   recursive), and so is `await` while any lock is held.
4. **Sequential proofs** also need every concurrent child joined on every exit path, including `throw`, so no
   task outlives a stack span. Inside an actor the invariant is checked before each `await`, `throw` and early
   `return`.
5. **Proof cache and receipts.** The initialiser of a static with storage is never read as its value. The
   invariants of every shared static, monitor and actor a function reads are part of its cache key. The
   "assumes an unsafe static" mark is inherited by callers, so it cannot be laundered into `proven`.
6. **Run-time detector.** One 64-bit atomic word per static: a writer bit, a reader count, and the writer's
   thread, with enter and exit around the whole load or store, so concurrent readers are legal and a torn
   multi-word read is caught.

Found by the review of C1 (round 30), fixed in code:

7. **Isolation is per instance.** A method of an actor holds `self`'s isolation only. The `var` fields of
   another instance of the same actor are rejected; its `let` fields can be read.
8. **A function value carries no isolation.** `AlType`'s function type does not record it, so an isolated
   function is never a plain function value, inside its actor either, and a closure body is checked as code
   with no isolation, whatever function it is written in. A brace block in argument position counts as a
   closure. This is stricter than needed: a closure that provably stays on the caller's task could keep the
   caller's isolation. That needs either isolation in function types or the `Sendable` check on function
   values (C2), and is lifted then.

Found by the review of the round-30 fixes (round 31), fixed in code:

9. **The per-instance rule covers calls.** Calling a method on another instance of the same actor requires
   `await`, as a field access is rejected. Only calls on `self` are direct.
10. **An `async let` initializer holds no isolation.** It runs on another task while its function goes on, so
    it is checked like a closure body: no actor state, and isolated calls are the awaited kind.
11. **Actor isolation is a lock taken by the callee** (`emitFunctionPrologueGuards`), recursive per thread and
    held until the function returns, including across `await`. Two consequences. `await` is a marker for the
    reader and the checker; the mutual exclusion comes from the lock. And an `async let` started from actor
    code that calls back into the same actor never finishes: the parent holds the lock until it has joined the
    child (OBSERVED: the test hangs). The direct case is now a compile error. The indirect case (the child
    calls a plain function that calls into the actor) is not caught, and is one more reason the lock must be
    released at `await` (H4), which is code generation.

C3 as built (closes H5):

12. **Where `await` is allowed.** In an `async` function, in a test body, in the closure given to
    `TaskGroup.run`, and in an `async let` initializer. Not in any other closure: the function that calls it
    does not expect to be suspended. A test may also start `async let` children. An actor shared by eight
    workers through `await counter.bump()` now compiles and counts correctly (OBSERVED: 800 000 of 800 000).
13. **The actor's lock is released while waiting** (thread-9, `9a3a9c8`, `73f6f5d`): at every `await` and at
    the join of an `async let`, on the error path too. A child task may therefore call back into the actor
    that started it, and two actors may await each other. The release is lexical: only a wait written in the
    actor's own method, or in a method of the same actor that it calls, releases the actor; a plain function
    called from actor code never does (confirmed against the code generator).
13b. **A wait is always written** (round 36, agreed by threads 6 and 9). Calling an `async` function requires
    `await`, from anywhere. A `TaskGroup.run` whose tasks wait (their closure uses `await` or `async let`)
    must itself be written `await TaskGroup.run`, which makes the function that runs it `async` and its
    callers `await` it. A group whose tasks only compute needs no `await`: its tasks cannot enter any actor,
    since doing so takes an `await`. So no code can wait, or start tasks that enter an actor, behind a call
    that does not say `await`, and the hang through a plain helper is a compile error.
14. **The verifier forgets an actor's state at every `await`** in the actor's methods, directly or through a
    method that awaits. Within one expression that contains an `await`, each read of a field of `self` is a
    separate unknown, since the wait may fall between two reads. The state is forgotten before any statement
    that waits (which covers a wait in the condition of an `if`, a loop or a `switch`), at each iteration of a
    loop whose condition waits, and where the children of an `async let` are joined: the end of their block,
    and any `return`, `throw`, `break` or `continue` that leaves it. An awaited `TaskGroup.run` is a wait like any `await` (a compute-only group keeps the
    actor held, thread-9 `4e0ff77`, and is not one), and so is a call on `self` to a
    method of the actor that waits, directly or through other methods, whether or not it takes `mut self`. What
    is written after the last wait is still known.

C2, first part, as built (`Sources/AlCheck/Checker+Sendable.swift`):

15. **`Sendable` is derived.** Numbers, `bool`, `Str`, and structs and enums made only of `Sendable` parts are;
    `Atomic`, `Mutex`, `Semaphore` and actors are; a span, a `local struct`, a linear value and `RawAddress`
    are not, nor is anything that holds one. Generic types are judged per instantiation. Nothing has to be
    written. `struct X: Sendable` is an optional promise, checked against what the type holds.
    `struct X: unsafe Sendable` is the author's assertion that the type synchronises itself.
16. **Where it is checked today.** The tasks of a `TaskGroup` cannot use an outer value whose type is not
    `Sendable` (this replaces nothing: the rules for mutable bindings and for spans stay). An `async let` may
    be *given* such a value with `move`, or *lent* it: the code that starts the child then cannot use the
    value until it has awaited that child in the same block. Lending to two children, or using the value
    while one holds it, is an error.
17. **Not built yet.** `RawAddress` is recognised by name but std does not declare or use it, so H1 (an
    address kept in a `u64`) is still open until the std migration. Function values are not checked: a
    closure passed to a function that runs it concurrently is covered only by the rules of C1 (no isolation,
    no consumption of outer linear values). Arguments and results of calls that cross isolation are not
    checked. `unsafe Sendable` is not yet listed by the audit nor reflected in receipts.

Round 44, fixed in code:

18. **Only a linear value can be lent** to an `async let` child. A value that can be copied may have been
    copied, or captured by a closure, before the child started; it is not lent, only refused.
19. **A function value carries what it captured.** The checker records what each local closure captured, and
    computes, across the whole program, which function-typed parameters are run on other tasks (used in a
    task body or an `async let`, or handed on to such a parameter). A closure that reaches one, as an
    argument or through a local, may only have captured immutable `Sendable` values; and a closure that
    captured a lent value cannot be used until the loan ends. This is the inference of what a `sendable`
    function type would state; a function value that arrives through a field, a return value or a `native`
    function is not followed.
20. **The promise is checked on enums and generic types** (every instantiation, and the fields that do not
    depend on the parameters). `unsafe Sendable` is refused on a linear type and on a `local struct`.

Decided by the user, and built (`33811e0`, `02b91bb`):

21. **A public type states `Sendable`.** A `pub struct`, or a `pub enum` with a payload, is `Sendable` only if
    its declaration (or an extension) says `: Sendable`, which is checked against what it holds, or
    `: unsafe Sendable`. A type that is not public is still judged by what it holds. Adding a field to a
    public type can therefore never silently change what its users may do with it.
22. **`sendable` on a function-typed parameter** (`f: sendable (A) -> B`). Only such a parameter may be run on
    other tasks: used in a task body or an `async let`, handed to another `sendable` parameter, or passed into
    another isolation. A closure given for it may only have captured immutable `Sendable` values. A plain
    function-typed parameter can be called and handed on to another plain parameter. This replaces the
    whole-program inference of item 19; what a local closure captured is still recorded when it is made.
23. **`T: Sendable`** on a generic parameter of a function, a method or a type. An instantiation with a type
    that is not `Sendable` is an error that names the requirement. A generic type that promises `Sendable`
    must bound the parameters its fields use.

State of H1 (an address kept in an integer): the original program is rejected, because its type is public
and does not state `Sendable`; the same type holding a `RawAddress` (`std/core/raw_address.al`, thread-9
`48ee9aa`) is rejected whatever its visibility. A type that is not public and keeps the address in a `u64`
is still accepted: that closes only as std and user code move their address fields to `RawAddress`.

Code-generation notes from thread-9: LLVM `thread_local` globals cover `threadlocal` on macOS and Linux with
no custom slot; statics with constant initialisers are plain `internal global` definitions with no static
constructor; `--sanitize=thread` must link the ThreadSanitizer runtime explicitly, because the direct `ld`
invocation does not add it.

### 4.2 Open decisions (defaults in force until changed)

1. The predicate is named `Sendable`, as in Swift.
2. Addresses get their own non-`Sendable` type; a type holding one is `Sendable` only by `unsafe Sendable`.
3. `unsafe static var` cannot be public.
4. The run-time detector is on in debug and test builds and off in release builds.
5. `guarded(by:)` and `threadlocal` are added as safe forms, not left to convention.
6. Actor state is forgotten by the verifier at every `await` inside the actor.

### 4.3 Slices and owners

| # | Slice | Owner | Depends on |
|---|---|---|---|
| C1 | Close H2 and H3: `nonisolated` cannot touch actor state; an isolated function is not a plain function value (**landed**) | thread-4 | — |
| C2 | `RawAddress` type; `Sendable` derivation, `unsafe Sendable`, checks at captures and isolation crossings; transfer only for linear values and owned heap spans (closes H1) | thread-4, with each stdlib area's owner for the `u64` to `RawAddress` migration | — |
| C3 | `await` in `TaskGroup` closures and in `test` bodies (H5) (**landed**) | thread-4 | — |
| C4 | Statics with storage: synchronised `static let`; stored state in global actors and isolated `static var` (H6) | thread-4 (checker, verifier), thread-9 (code generation), thread-1 (self-hosted compiler) | C2 |
| C5 | `guarded(by:)` with the lockset check; `threadlocal static var` | thread-4, thread-9 | C4 |
| C6 | `unsafe static var`: private, unsafe access, receipts, audit listing | thread-4 | C4 |
| C7 | Run-time race detector for unsafe statics; `--sanitize=thread` | thread-9 | C6 |
| C8 | Verifier: shared reads havocked under invariants, monitor invariants for `Mutex`, actor state across `await` | thread-4 | C2, C4 |
| C9 | `Parallel.forEachChunk` and friends; audit which stdlib types need `unsafe Sendable` | thread-9, owners of each area | C2 |
| R | Adversarial review of this document, then of every slice | thread-6 | each |

C1 to C3 fix what is wrong today and are independent of statics. They come first.
