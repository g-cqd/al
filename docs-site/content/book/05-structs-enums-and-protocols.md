---
title: "Structs, Enums, Ownership & Metaprogramming"
summary: "Value structs, why al has no class, linear PacketLease, local FrameView, enums, protocol synthesis, macro-only @derive(Codable, Observable), @propertyWrapper, and #macro in VeriGate."
order: 9
part: "Data Modeling & Ownership"
---

`al` models gateway data with value `struct`s, algebraic `enum`s, compile-time `protocol`s, and linear/local ownership qualifiers — achieving deterministic memory safety with **zero garbage collection and zero hidden reference counting**.

## Why `al` Has No `class`

In `al`, you never fight reference-counting cycles, inheritance hierarchies, or shared-mutable-pointer aliasing bugs because **`al` intentionally omits `class`**. Every use case that traditionally reached for `class` maps to a sharper, zero-overhead primitive:

| Traditional `class` pattern | Idiomatic `al` replacement | Guarantee |
| --- | --- | --- |
| Plain data & state machines | `struct` + `mutating fun` + `inout` | Copy/value semantics, cache-contiguous, zero heap allocation |
| Owned OS/heap handles (sockets, buffers, files) | `linear struct` + `consuming fun release()` | Compiler proves **exact-once** disposal on every exit path |
| Non-escaping borrowed views & parsers | `local struct` (with `Span<T>` fields) | Statically forbidden to escape the lexical scope (`rc=4`) |
| Shared mutable state across threads | `actor` + `await` | Mailbox-isolated, statically data-race free |
| Polymorphism & code reuse | `protocol` + `extend` + generics (`-> some Protocol`) | Statically monomorphized, zero vtable/boxing overhead |
| Recursive trees / graph nodes | `Box<T>` / `ObjectPool<T>` handle-based arena | Deterministic bulk release, zero GC pauses |

## Value Structs & Implicit `self`

Member functions receive `self` implicitly and never write `self` in the parameter list:

- **`fun`** borrows `self` read-only.
- **`mutating fun`** takes exclusive mutable access to `self` (requires a `var` binding).
- **`consuming fun`** takes ownership of `self`.
- **`static fun`** belongs to the type itself (`TokenBucket.default()`).

<!-- al:snippet docs/snippets/verigate_05_model.al#token_bucket -->
```al
pub struct TokenBucket {
    pub var tokens: f32
    pub var refillRate: f32

    pub init(tokens: f32 = 0.0, refillRate: f32 = 10.0) {
        Self(tokens: tokens, refillRate: refillRate)
    }

    pub mutating fun step(dt: f32) {
        self.tokens = self.tokens + self.refillRate * dt
    }
}
```

## Linear Types (`linear struct` & `linear enum`)

A `linear` type **must be consumed exactly once** along every control-flow path. Dropping a `linear` value without calling a `consuming fun` — or using it twice — is a compile-time error. `VeriGate` uses `linear struct PacketLease` to guarantee zero leaked packet buffers:

<!-- al:snippet docs/snippets/verigate_05_model.al#packet_lease -->
```al
pub linear struct PacketLease {
    let address: u64
    pub let capacity: usize

    pub init(capacity: usize) {
        let cap: usize = capacity == 0 ? 64 : capacity
        let raw: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: cap as u64) }
        Self(address: raw, capacity: cap)
    }

    pub consuming fun release() {
        if self.address != 0 {
            unsafe { UnsafeRawBuffer.free(self.address) }
        }
    }
}
```

## Scoped Non-Escaping Views (`local struct`)

Use `local struct` for stack-bound cursors and zero-copy views that must never outlive their backing `Span<u8>`. The ownership checker statically rejects returning a `local struct`, embedding it in a non-`local` struct, or wrapping it in an `enum` payload:

<!-- al:snippet docs/snippets/verigate_05_model.al#frame_view -->
```al
pub local struct FrameView {
    pub let data: Span<u8>
    pub var offset: usize

    pub fun remaining() -> usize {
        self.offset <= self.data.count ? (self.data.count - self.offset) : 0
    }
}
```

## Enums with Associated Values

Enums represent closed algebraic sums and can define methods just like structs:

<!-- al:snippet docs/snippets/verigate_05_model.al#wire_token -->
```al
pub enum WireToken {
    case eof
    case streamId(i64)
    case payloadSlice(usize, usize)

    pub fun isEOF() -> bool {
        switch self {
            case .eof { true }
            default { false }
        }
    }
}
```

## Protocols, Extensions & Generics

`protocol` defines a capability contract, `extend` adds default implementations or conformances, and generics + opaque return types (`-> some Protocol`) monomorphize at compile time:

<!-- al:snippet docs/snippets/verigate_05_model.al#protocols_generics -->
```al
pub protocol Inspectable {
    fun label() -> Str
}

extend Inspectable {
    pub fun isNonEmpty() -> bool { true }
}

pub struct RoutePair<A, B> {
    pub let ingress: A
    pub let egress: B

    pub init(_ ingress: A, _ egress: B) {
        Self(ingress: ingress, egress: egress)
    }
}
```

## Protocol Synthesis, Macro-Only `@derive(Codable, Observable)`, `@propertyWrapper`, `@threadLocal` & `#macro(...)`

`al` separates **protocols** (`Equatable`, `Hashable`, `Identifiable`, `Sendable` via Tier-0 inference, and `CaseIterable` `allCases`/`for-in`, fail-closed `RawRepresentable` `var rawValue`+`init?(rawValue:)`, and Beyond-SOTA `OptionSet: SetAlgebra` via Tier-1 `: Protocol` synthesis) from **macros** — a fail-closed `lowerCamelCase` attribute registry where **`@derive(...)` is strictly macro-only (`@derive(Codable, Observable)`)**, alongside `@field(N)`, `@ignored`, `@threadLocal`, `@propertyWrapper`, `@budget`, `@export("C")`, and a single **`#name(...)` sigil** for declarative and procedural macros (`al expand <file.al>` shows the full expanded pure-`al` source):

<!-- al:snippet docs/snippets/verigate_05_model.al#unified_meta -->
```al
use al.std.io.stdio
use al.std.ui.core.observation

macro tagHash(x) = x *% 0x9E37_79B9

macro makeScaleFn(name, factor) -> Code {
    Code.quote("pub fun #name(_ v: i64) -> i64 { v *% #factor }")
}

#makeScaleFn(scaleBurstBy4, 4)

@threadLocal var workerPacketSeq: i64 = 10

pub enum GateStage: CaseIterable {
    case ingress
    case decode
    case verify
    case forward
}

pub struct GateCaps: OptionSet {
    pub let rawValue: u64
}

@derive(Observable)
pub struct GatewayTelemetry {
    pub var activeFlows: u64
    @ignored pub var scratchSeq: u64
}

@propertyWrapper
pub struct ClampedWindow {
    pub var storage: i64
    pub let lo: i64
    pub let hi: i64

    pub init(wrappedValue: i64, lo: i64, hi: i64) {
        let v: i64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        ClampedWindow(storage: v, lo: lo, hi: hi)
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

pub fun announceReady()
spec {
    effects io.stdio
} {
    IO.println("VeriGate online")
}
```
