# al.std.testing.probe · API · al

> Concurrent async test synchronization primitives (`EventProbe`, `AsyncGate`, `AsyncLatch`) for zero-sleep deterministic rendezvous. (14 symbols in testing/probe.al).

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
2. [EventProbe.max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-max-listed-events)
3. [EventProbe.threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-threshold-met)
4. [EventProbe.prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-prefix-len)
5. [EventProbe.recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-recent-window-start)
6. [EventProbe.omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-omitted-events)
7. [AsyncGate](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate)
8. [AsyncGate.open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate-open)
9. [AsyncLatch](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch)
10. [AsyncLatch.count_down](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-count-down)
11. [AsyncLatch.is_released](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-is-released)
12. [AsyncLatch.create](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-create)
13. [AsyncLatch.arrive](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-arrive)
14. [AsyncLatch.done](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-done)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.probe

TESTING · safe · 14 SYMBOLS · ☑ 11 VERIFIED

## al.std.testing.probe

Concurrent async test synchronization primitives (\`EventProbe\`, \`AsyncGate\`, \`AsyncLatch\`) for zero-sleep deterministic rendezvous.

Source: [`testing/probe.al`](https://g-cqd.github.io/al/fr/api/source/testing-probe-al)· [View testing/probe.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al)· Imports: [`al.std.concurrency.atomic`](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) [`al.std.concurrency.sync`](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync)

Symbols in al.std.testing.probe

[EventProbe (struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe) [AsyncGate (struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate) [AsyncLatch (struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch)

## [EventProbe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe)

struct

```al
pub struct EventProbe<Event>
```

Definition: [testing/probe.al:12](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L12)· [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L12)

Suspend-until-count / suspend-until-predicate event probe (`EventProbe<Event>`).

Supports arbitrary payload events (`EventProbe<MyEvent>`) and count-only probes (`EventProbe<Never>`),
fast-path return when already satisfied (zero timer/TaskGroup overhead), exact prefix snapshots,
and bounded diagnostic windows for timeout messages (listing at most 10 recent events).

Fields

`var recorded: usize`

`var waiters: usize`

Referenced by (3)

- [testing/probe.al:112](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L112) — `let start: usize = EventProbe\<u32>.recent_window_start(n as usize, max_listed: 10)`
- [testing/probe.al:115](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L115) — `&& EventProbe\<u32>.omitted_events(n as usize, listed: listed) == start`
- [testing/probe.al:116](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L116) — `&& EventProbe\<u32>.prefix_len(n as usize, requested: 3, exact_prefix: true) \<= (n as usize)`

### [EventProbe.max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-max-listed-events)

method ☑ FormalSAT VERIFIED

```al
pub fun max_listed_events() -> usize
```

Definition: [testing/probe.al:17](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L17)· [GitHub L17](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L17)

Maximum number of recent recorded events included in a timeout diagnostic message.

### [EventProbe.threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-threshold-met)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun threshold_met(_ recorded: usize, at_least requested: usize) -> bool
```

Definition: [testing/probe.al:20](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L20)· [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L20)

Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).

### [EventProbe.prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-prefix-len)

method 2 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun prefix_len(_ recorded: usize, requested: usize, exact_prefix: bool) -> usize
```

Definition: [testing/probe.al:31](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L31)· [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L31)

Computes exact snapshot slice length at wake time: never exceeds `recorded`.

When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits
observe every prefix deterministically regardless of producer/waiter interleaving.

### [EventProbe.recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-recent-window-start)

method 3 ensures ☑ FormalSAT PROVEN (4)

```al
pub fun recent_window_start(_ recorded: usize, max_listed: usize) -> usize
```

Definition: [testing/probe.al:40](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L40)· [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L40)

Computes the starting index of the bounded recent-events diagnostic tail.

### [EventProbe.omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-omitted-events)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun omitted_events(_ recorded: usize, listed: usize) -> usize
```

Definition: [testing/probe.al:50](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L50)· [GitHub L50](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L50)

Computes how many earlier events were omitted from a bounded timeout message.

## [AsyncGate](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate)

struct

```al
pub struct AsyncGate
```

Definition: [testing/probe.al:60](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L60)· [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L60)

One-shot async gate ([`AsyncGate`](#asyncgate)): starts closed (`0`), opens permanently (`1`), waking all waiters.

Fields

`var is_open: bool`

Referenced by (1)

- [testing/probe.al:123](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L123) — `AsyncGate.open(false)`

### [AsyncGate.open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate-open)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun open(_ currently_open: bool) -> bool
```

Definition: [testing/probe.al:64](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L64)· [GitHub L64](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L64)

Opens the gate monotonically (`false -> true`, idempotent once open).

Referenced by (1)

- [testing/probe.al:123](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L123) — `AsyncGate.open(false)`

## [AsyncLatch](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch)

struct

```al
pub struct AsyncLatch
```

Definition: [testing/probe.al:73](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L73)· [GitHub L73](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L73)

Countdown synchronization latch ([`AsyncLatch`](#asynclatch)): releases once `remaining` reaches `0`.

Fields

`var remaining: u32`

Referenced by (4)

- [testing/probe.al:94](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L94) — `pub fun create(_ count: u32) -> AsyncLatch {`
- [testing/probe.al:95](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L95) — `AsyncLatch(remaining: count)`
- [testing/probe.al:100](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L100) — `self.remaining = AsyncLatch.count_down(self.remaining)`
- [testing/probe.al:120](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L120) — `var latch: AsyncLatch = AsyncLatch.create(2)`

### [AsyncLatch.count_down](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-count-down)

method 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun count_down(_ remaining: u32) -> u32
```

Definition: [testing/probe.al:77](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L77)· [GitHub L77](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L77)

Decrements remaining count without underflow.

Referenced by (1)

- [testing/probe.al:100](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L100) — `self.remaining = AsyncLatch.count_down(self.remaining)`

### [AsyncLatch.is_released](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-is-released)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun is_released(_ remaining: u32) -> bool
```

Definition: [testing/probe.al:86](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L86)· [GitHub L86](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L86)

Returns `true` once all expected arrivals have counted down.

### [AsyncLatch.create](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create(_ count: u32) -> AsyncLatch
```

Definition: [testing/probe.al:94](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L94)· [GitHub L94](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L94)

Constructs a stateful countdown latch with `count` initial arrivals.

Referenced by (1)

- [testing/probe.al:120](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L120) — `var latch: AsyncLatch = AsyncLatch.create(2)`

### [AsyncLatch.arrive](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-arrive)

method ☑ FormalSAT VERIFIED

```al
pub fun arrive(mut self) -> u32
```

Definition: [testing/probe.al:99](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L99)· [GitHub L99](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L99)

Instance method: decrements `self.remaining` in place without underflow.

### [AsyncLatch.done](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-done)

method ☑ FormalSAT VERIFIED

```al
pub fun done(self) -> bool
```

Definition: [testing/probe.al:105](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L105)· [GitHub L105](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L105)

Instance method: returns `true` when `self.remaining == 0`.

[Previous Module al.std.testing.clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) [Next Module al.std.testing.property](https://g-cqd.github.io/al/fr/api/al-std-testing-property)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [EventProbe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe)
2. [EventProbe.max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-max-listed-events)
3. [EventProbe.threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-threshold-met)
4. [EventProbe.prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-prefix-len)
5. [EventProbe.recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-recent-window-start)
6. [EventProbe.omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#eventprobe-omitted-events)
7. [AsyncGate](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate)
8. [AsyncGate.open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asyncgate-open)
9. [AsyncLatch](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch)
10. [AsyncLatch.count_down](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-count-down)
11. [AsyncLatch.is_released](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-is-released)
12. [AsyncLatch.create](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-create)
13. [AsyncLatch.arrive](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-arrive)
14. [AsyncLatch.done](https://g-cqd.github.io/al/fr/api/al-std-testing-probe#asynclatch-done)
