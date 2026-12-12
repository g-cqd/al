# EventProbe · al.std.testing.probe · al

> Suspend-until-count / suspend-until-predicate event probe (EventProbe<Event>). — struct in al.std.testing.probe.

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

1. [max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#max-listed-events)
2. [threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#threshold-met)
3. [prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#prefix-len)
4. [recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#recent-window-start)
5. [omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#omitted-events)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.probe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) / EventProbe

STRUCT · al.std.testing.probe

## EventProbe

[testing/probe.al:12](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L12) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L12)

```al
pub struct EventProbe<Event>
```

Suspend-until-count / suspend-until-predicate event probe (`EventProbe<Event>`).

Supports arbitrary payload events (`EventProbe<MyEvent>`) and count-only probes (`EventProbe<Never>`),
fast-path return when already satisfied (zero timer/TaskGroup overhead), exact prefix snapshots,
and bounded diagnostic windows for timeout messages (listing at most 10 recent events).

Fields

`var recorded: usize`

`var waiters: usize`

Methods (5)

[max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#max-listed-events)

Maximum number of recent recorded events included in a timeout diagnostic message.

[threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#threshold-met)

Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).

[prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#prefix-len)

Computes exact snapshot slice length at wake time: never exceeds `recorded`.

[recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#recent-window-start)

Computes the starting index of the bounded recent-events diagnostic tail.

[omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#omitted-events)

Computes how many earlier events were omitted from a bounded timeout message.

## [max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#max-listed-events)

 FormalSAT VERIFIED

[L17](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L17) [GitHub L17](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L17)

```al
pub fun max_listed_events() -> usize
```

Maximum number of recent recorded events included in a timeout diagnostic message.

## [threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#threshold-met)

1 ensures FormalSAT PROVEN (1)

[L20](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L20)

```al
pub fun threshold_met(_ recorded: usize, at_least requested: usize) -> bool
```

Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).

## [prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#prefix-len)

2 ensures FormalSAT PROVEN (2)

[L31](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L31)

```al
pub fun prefix_len(_ recorded: usize, requested: usize, exact_prefix: bool) -> usize
```

Computes exact snapshot slice length at wake time: never exceeds `recorded`.

When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits
observe every prefix deterministically regardless of producer/waiter interleaving.

## [recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#recent-window-start)

3 ensures FormalSAT PROVEN (4)

[L40](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L40)

```al
pub fun recent_window_start(_ recorded: usize, max_listed: usize) -> usize
```

Computes the starting index of the bounded recent-events diagnostic tail.

## [omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#omitted-events)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L50](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L50) [GitHub L50](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L50)

```al
pub fun omitted_events(_ recorded: usize, listed: usize) -> usize
```

Computes how many earlier events were omitted from a bounded timeout message.

[Back to Module al.std.testing.probe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) [Next in al.std.testing.probe AsyncGate](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/asyncgate)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [max_listed_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#max-listed-events)
2. [threshold_met](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#threshold-met)
3. [prefix_len](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#prefix-len)
4. [recent_window_start](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#recent-window-start)
5. [omitted_events](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe#omitted-events)
