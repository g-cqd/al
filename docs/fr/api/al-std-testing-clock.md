# al.std.testing.clock · API · al

> API documentation for al.std.testing.clock (24 symbols) in testing/clock.al.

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

1. [Instant](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#instant)
2. [ClockSource](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clocksource)
3. [ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#controllableclock)
4. [Nanoseconds](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds)
5. [Nanoseconds.zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-zero)
6. [SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock)
7. [SystemClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock-is_deterministic)
8. [Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock)
9. [Clock.advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance)
10. [Clock.advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance_to)
11. [Clock.deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-deadline_reached)
12. [Clock.remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-remaining)
13. [TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock)
14. [TestClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-is_deterministic)
15. [TestClock.note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-note_registration)
16. [TestClock.sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-sleeper_count)
17. [TestClock.rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-rendezvous_met)
18. [TestClock.registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-registrations_met)
19. [TestClock.run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-run_to_last_sleeper)
20. [TestClock.create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-create)
21. [TestClock.now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-now)
22. [TestClock.advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-advance_by)
23. [TestClock.park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-park_sleeper)
24. [TestClock.active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-active_sleepers)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.clock

TESTING · safe · 24 SYMBOLS

## al.std.testing.clock

Source: [`testing/clock.al`](https://g-cqd.github.io/al/fr/api/source/testing-clock-al) · [View testing/clock.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al)

**Imports:** [`al.std.concurrency.atomic`](/fr/api/al-std-concurrency-atomic), [`al.std.concurrency.sync`](/fr/api/al-std-concurrency-sync)

## Instant {#instant}

`protocol`

```al
protocol Instant
```

**Definition:** [`testing/clock.al:8`](/fr/api/source/testing-clock-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L8)

Protocol describing a monotonic instant unit for `Clock<T: Instant>`. Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!

**Referenced by (2):**

- [`testing/clock.al:26`](/fr/api/source/testing-clock-al#L26) — `pub struct Nanoseconds: Instant {`
- [`testing/clock.al:49`](/fr/api/source/testing-clock-al#L49) — `pub struct Clock<T: Instant> {`

---

## ClockSource {#clocksource}

`protocol`

```al
protocol ClockSource
```

**Definition:** [`testing/clock.al:16`](/fr/api/source/testing-clock-al#L16) · [GitHub `L16`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L16)

Protocol seam separating real wall-clock time ([`SystemClock`](#systemclock)) from deterministic virtual time ([`TestClock`](#testclock)).

**Referenced by (2):**

- [`testing/clock.al:21`](/fr/api/source/testing-clock-al#L21) — `pub protocol ControllableClock: ClockSource {`
- [`testing/clock.al:44`](/fr/api/source/testing-clock-al#L44) — `pub struct SystemClock: ClockSource {`

---

## ControllableClock {#controllableclock}

`protocol`

```al
protocol ControllableClock
```

**Definition:** [`testing/clock.al:21`](/fr/api/source/testing-clock-al#L21) · [GitHub `L21`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L21)

Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).

**Referenced by (1):**

- [`testing/clock.al:89`](/fr/api/source/testing-clock-al#L89) — `pub struct TestClock: ControllableClock {`

---

## Nanoseconds {#nanoseconds}

`struct`

```al
public struct Nanoseconds: named(name: "Instant", args: [])
```

**Definition:** [`testing/clock.al:26`](/fr/api/source/testing-clock-al#L26) · [GitHub `L26`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L26)

Monotonic nanosecond instant unit conforming to [`Instant`](#instant).

**Referenced by (8):**

- [`testing/clock.al:33`](/fr/api/source/testing-clock-al#L33) — `extend Nanoseconds {`
- [`testing/clock.al:137`](/fr/api/source/testing-clock-al#L137) — `Clock<Nanoseconds>.advance_to(now_ns, target: furthest_deadline_ns)`
- [`testing/clock.al:150`](/fr/api/source/testing-clock-al#L150) — `self.now_ns = Clock<Nanoseconds>.advance(self.now_ns, by: delta_ns)`
- [`testing/clock.al:176`](/fr/api/source/testing-clock-al#L176) — `let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)`
- [`testing/clock.al:177`](/fr/api/source/testing-clock-al#L177) — `let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)`
- [`testing/clock.al:186`](/fr/api/source/testing-clock-al#L186) — `let two_ms: u64 = Nanoseconds.from_ms(2)`
- [`testing/clock.al:187`](/fr/api/source/testing-clock-al#L187) — `Nanoseconds.zero() == 0`
- [`testing/clock.al:206`](/fr/api/source/testing-clock-al#L206) — `let prev: u64 = virtual_now.fetch_add(Nanoseconds.from_ms(5))`

---

### Nanoseconds.zero {#nanoseconds-zero}

`method` · **☑ FormalSAT PROVEN (1)**

```al
fun Nanoseconds.zero() -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:9`](/fr/api/source/testing-clock-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L9)

**Referenced by (1):**

- [`testing/clock.al:187`](/fr/api/source/testing-clock-al#L187) — `Nanoseconds.zero() == 0`

---

## SystemClock {#systemclock}

`struct`

```al
public struct SystemClock: named(name: "ClockSource", args: [])
```

**Definition:** [`testing/clock.al:44`](/fr/api/source/testing-clock-al#L44) · [GitHub `L44`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L44)

Live monotonic OS clock seam (`SystemClock: ClockSource`).

**Referenced by (1):**

- [`testing/clock.al:172`](/fr/api/source/testing-clock-al#L172) — `!SystemClock.is_deterministic() && TestClock.is_deterministic()`

---

### SystemClock.is_deterministic {#systemclock-is_deterministic}

`method` · **☑ FormalSAT VERIFIED**

```al
fun SystemClock.is_deterministic() -> named(name: "bool", args: [])
```

**Definition:** [`testing/clock.al:17`](/fr/api/source/testing-clock-al#L17) · [GitHub `L17`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L17)

**Referenced by (1):**

- [`testing/clock.al:172`](/fr/api/source/testing-clock-al#L172) — `!SystemClock.is_deterministic() && TestClock.is_deterministic()`

---

## Clock {#clock}

`struct`

```al
public struct Clock
```

**Definition:** [`testing/clock.al:49`](/fr/api/source/testing-clock-al#L49) · [GitHub `L49`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L49)

Generic clock operations parameterized by an [`Instant`](#instant) unit (`Clock<Nanoseconds>`).

**Referenced by (4):**

- [`testing/clock.al:137`](/fr/api/source/testing-clock-al#L137) — `Clock<Nanoseconds>.advance_to(now_ns, target: furthest_deadline_ns)`
- [`testing/clock.al:150`](/fr/api/source/testing-clock-al#L150) — `self.now_ns = Clock<Nanoseconds>.advance(self.now_ns, by: delta_ns)`
- [`testing/clock.al:176`](/fr/api/source/testing-clock-al#L176) — `let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)`
- [`testing/clock.al:177`](/fr/api/source/testing-clock-al#L177) — `let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)`

---

### Clock.advance {#clock-advance}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Clock.advance(now_ns: named(name: "u64", args: []), delta_ns: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:53`](/fr/api/source/testing-clock-al#L53) · [GitHub `L53`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L53)

Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.

---

### Clock.advance_to {#clock-advance_to}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Clock.advance_to(now_ns: named(name: "u64", args: []), target_ns: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:61`](/fr/api/source/testing-clock-al#L61) · [GitHub `L61`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L61)

Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.

---

### Clock.deadline_reached {#clock-deadline_reached}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Clock.deadline_reached(now_ns: named(name: "u64", args: []), deadline_ns: named(name: "u64", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/clock.al:70`](/fr/api/source/testing-clock-al#L70) · [GitHub `L70`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L70)

Returns `true` when `now_ns` has reached or passed `deadline_ns`.

---

### Clock.remaining {#clock-remaining}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Clock.remaining(now_ns: named(name: "u64", args: []), deadline_ns: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:78`](/fr/api/source/testing-clock-al#L78) · [GitHub `L78`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L78)

Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).

---

## TestClock {#testclock}

`struct`

```al
public struct TestClock: named(name: "ControllableClock", args: [])
```

**Definition:** [`testing/clock.al:89`](/fr/api/source/testing-clock-al#L89) · [GitHub `L89`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L89)

Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks, untracked harness timers, and [`run_to_last_sleeper`](#run_to_last_sleeper).

**Referenced by (7):**

- [`testing/clock.al:141`](/fr/api/source/testing-clock-al#L141) — `pub fun create(now_ns initial_ns: u64) -> TestClock {`
- [`testing/clock.al:142`](/fr/api/source/testing-clock-al#L142) — `TestClock(now_ns: initial_ns, registrations: 0, live_sleepers: 0, untracked_sleepers: 0)`
- [`testing/clock.al:160`](/fr/api/source/testing-clock-al#L160) — `self.registrations = TestClock.note_registration(self.registrations, counted: counted)`
- [`testing/clock.al:166`](/fr/api/source/testing-clock-al#L166) — `TestClock.sleeper_count(self.live_sleepers, untracked: self.untracked_sleepers)`
- [`testing/clock.al:172`](/fr/api/source/testing-clock-al#L172) — `!SystemClock.is_deterministic() && TestClock.is_deterministic()`
- [`testing/clock.al:182`](/fr/api/source/testing-clock-al#L182) — `var clk: TestClock = TestClock.create(now_ns: 1_000_000)`
- [`testing/clock.al:193`](/fr/api/source/testing-clock-al#L193) — `&& TestClock.run_to_last_sleeper(clk.now(), furthest_deadline_ns: two_ms) == two_ms`

---

### TestClock.is_deterministic {#testclock-is_deterministic}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TestClock.is_deterministic() -> named(name: "bool", args: [])
```

**Definition:** [`testing/clock.al:17`](/fr/api/source/testing-clock-al#L17) · [GitHub `L17`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L17)

**Referenced by (1):**

- [`testing/clock.al:172`](/fr/api/source/testing-clock-al#L172) — `!SystemClock.is_deterministic() && TestClock.is_deterministic()`

---

### TestClock.note_registration {#testclock-note_registration}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun TestClock.note_registration(registrations: named(name: "u64", args: []), counted: named(name: "bool", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:98`](/fr/api/source/testing-clock-al#L98) · [GitHub `L98`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L98)

Records a sleeper registration; untracked harness timeouts do not increment `registrations`.

**Referenced by (1):**

- [`testing/clock.al:160`](/fr/api/source/testing-clock-al#L160) — `self.registrations = TestClock.note_registration(self.registrations, counted: counted)`

---

### TestClock.sleeper_count {#testclock-sleeper_count}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun TestClock.sleeper_count(live_total: named(name: "usize", args: []), untracked: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`testing/clock.al:22`](/fr/api/source/testing-clock-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L22)

**Referenced by (1):**

- [`testing/clock.al:166`](/fr/api/source/testing-clock-al#L166) — `TestClock.sleeper_count(self.live_sleepers, untracked: self.untracked_sleepers)`

---

### TestClock.rendezvous_met {#testclock-rendezvous_met}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun TestClock.rendezvous_met(live_sleepers: named(name: "usize", args: []), target: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/clock.al:115`](/fr/api/source/testing-clock-al#L115) · [GitHub `L115`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L115)

Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.

---

### TestClock.registrations_met {#testclock-registrations_met}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun TestClock.registrations_met(current: named(name: "u64", args: []), mark: named(name: "u64", args: []), count: named(name: "u64", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/clock.al:123`](/fr/api/source/testing-clock-al#L123) · [GitHub `L123`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L123)

Checks whether `count` new sleepers have registered since `mark`.

---

### TestClock.run_to_last_sleeper {#testclock-run_to_last_sleeper}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun TestClock.run_to_last_sleeper(now_ns: named(name: "u64", args: []), furthest_deadline_ns: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:132`](/fr/api/source/testing-clock-al#L132) · [GitHub `L132`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L132)

Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.

**Referenced by (1):**

- [`testing/clock.al:193`](/fr/api/source/testing-clock-al#L193) — `&& TestClock.run_to_last_sleeper(clk.now(), furthest_deadline_ns: two_ms) == two_ms`

---

### TestClock.create {#testclock-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TestClock.create(initial_ns: named(name: "u64", args: [])) -> named(name: "TestClock", args: [])
```

**Definition:** [`testing/clock.al:141`](/fr/api/source/testing-clock-al#L141) · [GitHub `L141`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L141)

Constructs a fresh [`TestClock`](#testclock) starting at `initial_ns`.

**Referenced by (1):**

- [`testing/clock.al:182`](/fr/api/source/testing-clock-al#L182) — `var clk: TestClock = TestClock.create(now_ns: 1_000_000)`

---

### TestClock.now {#testclock-now}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TestClock.now(self) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:146`](/fr/api/source/testing-clock-al#L146) · [GitHub `L146`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L146)

Instance method: returns the current virtual timestamp (`self.now_ns`).

---

### TestClock.advance_by {#testclock-advance_by}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TestClock.advance_by(mut self, delta_ns: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:149`](/fr/api/source/testing-clock-al#L149) · [GitHub `L149`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L149)

Instance method: advances this clock in place by `delta_ns`.

---

### TestClock.park_sleeper {#testclock-park_sleeper}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TestClock.park_sleeper(mut self, counted: named(name: "bool", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/clock.al:155`](/fr/api/source/testing-clock-al#L155) · [GitHub `L155`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L155)

Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).

---

### TestClock.active_sleepers {#testclock-active_sleepers}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TestClock.active_sleepers(self) -> named(name: "usize", args: [])
```

**Definition:** [`testing/clock.al:165`](/fr/api/source/testing-clock-al#L165) · [GitHub `L165`](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L165)

Instance method: returns the number of counted sleepers currently parked.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Instant](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#instant)
2. [ClockSource](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clocksource)
3. [ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#controllableclock)
4. [Nanoseconds](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds)
5. [Nanoseconds.zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-zero)
6. [SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock)
7. [SystemClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock-is_deterministic)
8. [Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock)
9. [Clock.advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance)
10. [Clock.advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance_to)
11. [Clock.deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-deadline_reached)
12. [Clock.remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-remaining)
13. [TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock)
14. [TestClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-is_deterministic)
15. [TestClock.note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-note_registration)
16. [TestClock.sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-sleeper_count)
17. [TestClock.rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-rendezvous_met)
18. [TestClock.registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-registrations_met)
19. [TestClock.run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-run_to_last_sleeper)
20. [TestClock.create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-create)
21. [TestClock.now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-now)
22. [TestClock.advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-advance_by)
23. [TestClock.park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-park_sleeper)
24. [TestClock.active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-active_sleepers)
