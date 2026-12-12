# al.std.testing.probe · API · al

> API documentation for al.std.testing.probe (14 symbols) in testing/probe.al.

[Retour](https://g-cqd.github.io/al/fr/api)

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

1. [EventProbe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe)
2. [EventProbe.max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-max_listed_events)
3. [EventProbe.threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-threshold_met)
4. [EventProbe.prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-prefix_len)
5. [EventProbe.recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-recent_window_start)
6. [EventProbe.omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-omitted_events)
7. [AsyncGate](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate)
8. [AsyncGate.open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate-open)
9. [AsyncLatch](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch)
10. [AsyncLatch.count_down](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-count_down)
11. [AsyncLatch.is_released](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-is_released)
12. [AsyncLatch.create](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-create)
13. [AsyncLatch.arrive](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-arrive)
14. [AsyncLatch.done](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-done)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.probe

TESTING · safe · 14 SYMBOLS

## al.std.testing.probe

Source: [`testing/probe.al`](https://g-cqd.github.io/al/fr/api/source/testing-probe-al) · [View testing/probe.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al)

**Imports:** [`al.std.concurrency.atomic`](/fr/api/al-std-concurrency-atomic), [`al.std.concurrency.sync`](/fr/api/al-std-concurrency-sync)

## EventProbe {#eventprobe}

`struct`

```al
public struct EventProbe
```

**Definition:** [`testing/probe.al:11`](/fr/api/source/testing-probe-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L11)

Suspend-until-count / suspend-until-predicate event probe (`EventProbe<Event>`).

Supports arbitrary payload events (`EventProbe<MyEvent>`) and count-only probes (`EventProbe<Never>`),
fast-path return when already satisfied (zero timer/TaskGroup overhead), exact prefix snapshots,
and bounded diagnostic windows for timeout messages (listing at most 10 recent events).

**Referenced by (3):**

- [`testing/probe.al:111`](/fr/api/source/testing-probe-al#L111) — `let start: usize = EventProbe<u32>.recent_window_start(n as usize, max_listed: 10)`
- [`testing/probe.al:114`](/fr/api/source/testing-probe-al#L114) — `&& EventProbe<u32>.omitted_events(n as usize, listed: listed) == start`
- [`testing/probe.al:115`](/fr/api/source/testing-probe-al#L115) — `&& EventProbe<u32>.prefix_len(n as usize, requested: 3, exact_prefix: true) <= (n as usize)`

---

### EventProbe.max_listed_events {#eventprobe-max_listed_events}

`method` · **☑ FormalSAT VERIFIED**

```al
fun EventProbe.max_listed_events() -> named(name: "usize", args: [])
```

**Definition:** [`testing/probe.al:16`](/fr/api/source/testing-probe-al#L16) · [GitHub `L16`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L16)

Maximum number of recent recorded events included in a timeout diagnostic message.

---

### EventProbe.threshold_met {#eventprobe-threshold_met}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun EventProbe.threshold_met(recorded: named(name: "usize", args: []), requested: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/probe.al:19`](/fr/api/source/testing-probe-al#L19) · [GitHub `L19`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L19)

Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).

---

### EventProbe.prefix_len {#eventprobe-prefix_len}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun EventProbe.prefix_len(recorded: named(name: "usize", args: []), requested: named(name: "usize", args: []), exact_prefix: named(name: "bool", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`testing/probe.al:30`](/fr/api/source/testing-probe-al#L30) · [GitHub `L30`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L30)

Computes exact snapshot slice length at wake time: never exceeds `recorded`.

When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits
observe every prefix deterministically regardless of producer/waiter interleaving.

---

### EventProbe.recent_window_start {#eventprobe-recent_window_start}

`method` · `3 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun EventProbe.recent_window_start(recorded: named(name: "usize", args: []), max_listed: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`testing/probe.al:39`](/fr/api/source/testing-probe-al#L39) · [GitHub `L39`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L39)

Computes the starting index of the bounded recent-events diagnostic tail.

---

### EventProbe.omitted_events {#eventprobe-omitted_events}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun EventProbe.omitted_events(recorded: named(name: "usize", args: []), listed: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`testing/probe.al:49`](/fr/api/source/testing-probe-al#L49) · [GitHub `L49`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L49)

Computes how many earlier events were omitted from a bounded timeout message.

---

## AsyncGate {#asyncgate}

`struct`

```al
public struct AsyncGate
```

**Definition:** [`testing/probe.al:59`](/fr/api/source/testing-probe-al#L59) · [GitHub `L59`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L59)

One-shot async gate ([`AsyncGate`](#asyncgate)): starts closed (`0`), opens permanently (`1`), waking all waiters.

**Referenced by (1):**

- [`testing/probe.al:122`](/fr/api/source/testing-probe-al#L122) — `AsyncGate.open(false)`

---

### AsyncGate.open {#asyncgate-open}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun AsyncGate.open(currently_open: named(name: "bool", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/probe.al:63`](/fr/api/source/testing-probe-al#L63) · [GitHub `L63`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L63)

Opens the gate monotonically (`false -> true`, idempotent once open).

**Referenced by (1):**

- [`testing/probe.al:122`](/fr/api/source/testing-probe-al#L122) — `AsyncGate.open(false)`

---

## AsyncLatch {#asynclatch}

`struct`

```al
public struct AsyncLatch
```

**Definition:** [`testing/probe.al:72`](/fr/api/source/testing-probe-al#L72) · [GitHub `L72`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L72)

Countdown synchronization latch ([`AsyncLatch`](#asynclatch)): releases once `remaining` reaches `0`.

**Referenced by (4):**

- [`testing/probe.al:93`](/fr/api/source/testing-probe-al#L93) — `pub fun create(_ count: u32) -> AsyncLatch {`
- [`testing/probe.al:94`](/fr/api/source/testing-probe-al#L94) — `AsyncLatch(remaining: count)`
- [`testing/probe.al:99`](/fr/api/source/testing-probe-al#L99) — `self.remaining = AsyncLatch.count_down(self.remaining)`
- [`testing/probe.al:119`](/fr/api/source/testing-probe-al#L119) — `var latch: AsyncLatch = AsyncLatch.create(2)`

---

### AsyncLatch.count_down {#asynclatch-count_down}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun AsyncLatch.count_down(remaining: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`testing/probe.al:76`](/fr/api/source/testing-probe-al#L76) · [GitHub `L76`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L76)

Decrements remaining count without underflow.

**Referenced by (1):**

- [`testing/probe.al:99`](/fr/api/source/testing-probe-al#L99) — `self.remaining = AsyncLatch.count_down(self.remaining)`

---

### AsyncLatch.is_released {#asynclatch-is_released}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun AsyncLatch.is_released(remaining: named(name: "u32", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/probe.al:85`](/fr/api/source/testing-probe-al#L85) · [GitHub `L85`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L85)

Returns `true` once all expected arrivals have counted down.

---

### AsyncLatch.create {#asynclatch-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun AsyncLatch.create(count: named(name: "u32", args: [])) -> named(name: "AsyncLatch", args: [])
```

**Definition:** [`testing/probe.al:93`](/fr/api/source/testing-probe-al#L93) · [GitHub `L93`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L93)

Constructs a stateful countdown latch with `count` initial arrivals.

**Referenced by (1):**

- [`testing/probe.al:119`](/fr/api/source/testing-probe-al#L119) — `var latch: AsyncLatch = AsyncLatch.create(2)`

---

### AsyncLatch.arrive {#asynclatch-arrive}

`method` · **☑ FormalSAT VERIFIED**

```al
fun AsyncLatch.arrive(mut self) -> named(name: "u32", args: [])
```

**Definition:** [`testing/probe.al:98`](/fr/api/source/testing-probe-al#L98) · [GitHub `L98`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L98)

Instance method: decrements `self.remaining` in place without underflow.

---

### AsyncLatch.done {#asynclatch-done}

`method` · **☑ FormalSAT VERIFIED**

```al
fun AsyncLatch.done(self) -> named(name: "bool", args: [])
```

**Definition:** [`testing/probe.al:104`](/fr/api/source/testing-probe-al#L104) · [GitHub `L104`](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L104)

Instance method: returns `true` when `self.remaining == 0`.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [EventProbe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe)
2. [EventProbe.max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-max_listed_events)
3. [EventProbe.threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-threshold_met)
4. [EventProbe.prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-prefix_len)
5. [EventProbe.recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-recent_window_start)
6. [EventProbe.omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-omitted_events)
7. [AsyncGate](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate)
8. [AsyncGate.open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate-open)
9. [AsyncLatch](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch)
10. [AsyncLatch.count_down](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-count_down)
11. [AsyncLatch.is_released](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-is_released)
12. [AsyncLatch.create](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-create)
13. [AsyncLatch.arrive](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-arrive)
14. [AsyncLatch.done](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-done)
