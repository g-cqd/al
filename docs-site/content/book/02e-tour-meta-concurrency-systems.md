---
title: "Tour 5: Metaprogramming, Concurrency & Systems"
summary: "Guided Tour Part 5 of 5 — protocol synthesis, macro-only @derive(Codable, Observable), @propertyWrapper + $projectedValue, @resultBuilder, #macro, actor + TaskGroup + @threadLocal, hardware SIMD, constant_time, @export(C) & WASM."
order: 6
part: "Guided Tour"
---

The final stop of our `VeriGate` tour brings together compile-time synthesis, data-race-free concurrency, hardware SIMD, constant-time cryptography, C FFI, and multi-target builds — all inside the same `proven mod` file.

## What This Stop Covers

- **Protocol synthesis & macro-only `@derive(Codable, Observable)`:** `Equatable`/`Hashable`/`Identifiable`/`Sendable` infer opportunistically, `CaseIterable`/`RawRepresentable`/`OptionSet` synthesize directly via `: Protocol`, and `@derive(...)` is reserved strictly for storage/wire macros (`Codable`, `Observable` + `@ignored`) — inspectable via `al expand <file.al>`.
- **`@propertyWrapper` & `@resultBuilder`:** real pure-`al` property wrappers (`wrappedValue` + `$projectedValue`) and declarative DSL builders (`buildPartialBlock`, `buildBlock`, `buildEither`, `buildOptional`).
- **Unified `#macro(...)` sigil:** both declarative expression macros (`macro mixTag(x) = ...`) and Tier-1 sandboxed procedural macros (`macro makeScaler(name, k) -> Code { ... }`) invoke cleanly as `#name(...)`.
- **Actors, `TaskGroup` & `@threadLocal`:** isolate shared mutable state in `actor QuotaGate`, fan out parallel CPU work across POSIX threads with `TaskGroup<u64>.run(workers: 4)` + `Atomic<u64>`, and keep lock-free per-worker counters in `@threadLocal var`.
- **Hardware SIMD, Constant-Time Crypto & C/WASM Targets:** hardware NEON FMA (`Simd4<f32>.fma`) & carry-less multiply (`Simd.clmul64` → `pmull.1q`), post-RA constant-time certification (`effects constant_time` + `al cert-ct`), `@export("C")` for `al build --shared` & `al bindgen`, and cross-target emission (`--target arm64|x86_64|wasm32|metal-air`).

## Live `VeriGate` Example

<!-- al:snippet docs/snippets/verigate_tour_05_meta_systems.al#tour5_meta_systems -->
```al
proven mod verigate.tour.systems

use al.std.concurrency.atomic
use al.std.concurrency.task
use al.std.intrinsics.simd
use al.std.ui.core.observation

macro mixTag(x) = x *% 0x9E37_79B9

macro makeScaler(name, k) -> Code {
    Code.quote("pub fun #name(_ v: i64) -> i64 { v *% #k }")
}

#makeScaler(scaleBy3, 3)

@threadLocal var workerCounter: u64 = 0

pub enum FlowState: CaseIterable {
    case open
    case throttled
    case closed
}

pub struct GatePerms: OptionSet {
    pub let rawValue: u64
}

@derive(Observable)
pub struct RouteSlot: Equatable, Hashable {
    pub var port: u64
    @ignored pub var cacheHint: u64
}

@propertyWrapper
pub struct ClampedBurst {
    pub var storage: i64
    pub let lo: i64
    pub let hi: i64

    pub init(wrappedValue: i64, lo: i64, hi: i64) {
        let v: i64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        ClampedBurst(storage: v, lo: lo, hi: hi)
    }

    pub var wrappedValue: i64 {
        get { self.storage }
        set {
            let v: i64 = newValue < self.lo ? self.lo : (newValue > self.hi ? self.hi : newValue)
            self.storage = v
        }
    }

    pub var projectedValue: bool {
        self.storage == self.lo || self.storage == self.hi
    }
}

@resultBuilder
pub struct WeightBuilder {
    pub static fun buildPartialBlock(first: i64) -> i64 { first }
    pub static fun buildPartialBlock(accumulated: i64, next: i64) -> i64 { accumulated +% next }
}

@WeightBuilder
pub fun defaultRouteScore() -> i64 {
    10
    20
    12
}

pub actor QuotaGate {
    var tokens: u64
    pub mutating fun take(cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }
}

pub async fun acquireOnce() -> bool {
    var gate = QuotaGate(tokens: 4)
    await gate.take(cost: 1)
}

pub fun parallelIngress() -> u64 {
    var total = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { wid in
        let _ = total.fetchAdd(((wid as u64) + 1) * 5)
    }
    total.load()
}

pub fun blendTelemetry(_ prev: Simd4<f32>, _ cur: Simd4<f32>) -> Simd4<f32> {
    cur.fma(Simd4<f32>.splat(0.5), prev.mul(Simd4<f32>.splat(0.5)))
}

pub fun ctTagEqual(_ expected: u64, _ actual: u64) -> bool
spec { effects constant_time, no_alloc, no_recursion } {
    (expected ^ actual) == 0
}

@export("C")
pub fun verigateApiVersion() -> u32 { 1 }

async test "Tour 5: meta, actors, TaskGroup, @threadLocal, SIMD, CT & @export(C)" {
    @ClampedBurst(lo: 0, hi: 100) var burst: i64 = 50
    expect(burst == 50 && !$burst)
    burst = 200
    expect(burst == 100 && $burst)

    expect(#mixTag(2) == 0x1_3C6E_F372 && scaleBy3(7) == 21)
    expect(defaultRouteScore() == 42)
    expect(FlowState.allCases.count == 3 && GatePerms(rawValue: 1).union(GatePerms(rawValue: 2)).rawValue == 3)

    workerCounter +%= 1
    expect(workerCounter == 1)
    expect(await acquireOnce())
    expect(parallelIngress() == 50)

    let avg: Simd4<f32> = blendTelemetry(Simd4<f32>.splat(2.0), Simd4<f32>.splat(6.0))
    expect(avg.lane(0) == 4.0 && Simd.clmul64(3, 3) == 5)
    expect(ctTagEqual(0xCAFE, 0xCAFE) && verigateApiVersion() == 1)
}
```

## Cross-Target & FFI Commands

```sh
al expand --auto src/systems.al                           # Inspect all synthesized @derive/@propertyWrapper/#macro code
al build --shared -O3 --auto src/systems.al -o libvg.dylib # Build C / Python ctypes shared library
al bindgen --c-header --python src/systems.al             # Generate .h and .py bindings for @export("C")
al build-obj --target wasm32 --auto src/systems.al -o vg.o # Emit WebAssembly (+simd128) object
al cert-ct vg.o                                           # Post-RA constant-time machine-code audit
```

## Next Steps

You have now toured the entire `al` language through **`VeriGate`**. Continue into the deep-dive chapters starting with [Basics & Types](/book/03-basics-and-types/), or jump straight to the [Feature Atlas](/reference/03-feature-atlas/), [Syntax Decisions & Rules](/reference/04-syntax-rules/), and [Standard Library API](/api/).
