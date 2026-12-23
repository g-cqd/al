---
title: "Tour 3: Data & Non-Class Object Model"
summary: "Guided Tour Part 3 of 5 — packed structs, enums, -> some Protocol, why al has no class, linear struct, local struct, Box<T>, and generational ObjectPool<T> / ObjectHandle."
order: 4
part: "Guided Tour"
---

`al` delivers high-level object modeling with **zero garbage collection, zero ARC reference-counting cycles, and zero `class` keyword**. Every pattern that other languages solve with reference-counted classes maps to a sharper, compiler-checked primitive:

| Need | `al` Primitive | Compile-Time / Runtime Guarantee |
| --- | --- | --- |
| Wire layouts & state | `struct` / `packed struct` | Zero-overhead value semantics, exact byte layout (`alignOf == 1` when `packed`) |
| Static & dynamic polymorphism | `protocol` + `-> some Protocol` / `any Protocol` | Statically monomorphized (`some`) or explicit zero-vtable existential (`any`) dispatch |
| Exact-once resource handles | `linear struct` + `consuming fun` | Compiler proves exact-once consumption on every exit path |
| Non-escaping borrowed cursors | `local struct` (with `Span<T>` fields) | Statically forbidden to escape its lexical scope (`rc=4`) |
| Single-owner heap object | `Box<T>` (`al.std.core.box`) | Linear unique heap slot freed via `take()` or `release()` |
| Shared identities, graphs & trees | `ObjectPool<T>` + `ObjectHandle` (`al.std.core.object_pool`) | O(1) generational handles preventing ABA & use-after-free with zero retain cycles |
| Cycle-free atomic sharing | `Shared<T>` (`al.std.core.shared`) | Linear atomic refcounted sharing (`clone()`/`strongCount()`/`release()`, `0` leaks) |

## Live `VeriGate` Example

<!-- al:snippet docs/snippets/verigate_tour_03_objects.al#tour3_objects -->
```al
proven mod verigate.tour.objects

use al.std.core.box
use al.std.core.object_pool
use al.std.core.shared

/// Zero-padding wire header (6 bytes, 1-byte aligned).
pub packed struct PacketFrame {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
}

pub protocol Metered {
    fun weight() -> u64
}

pub struct IngressRule: Metered {
    pub let cost: u64
    pub fun weight() -> u64 { self.cost }
}

pub struct BurstRule: Metered {
    pub let base: u64
    pub fun weight() -> u64 { self.base +% 10 }
}

/// Opaque return type (`-> some Protocol`): zero boxing, statically monomorphized dispatch.
pub fun defaultRule(cost: u64) -> some Metered {
    IngressRule(cost: cost)
}

/// Explicit zero-vtable `any Protocol` existential container for runtime-polymorphic rules.
pub fun combinedWeight(_ first: any Metered, _ second: any Metered) -> u64 {
    first.weight() +% second.weight()
}

/// Linear handle: compiler proves exact-once consumption via `release()`.
pub linear struct SessionLease {
    pub let id: u64
    pub consuming fun release() { let _ = self.id }
}

/// Non-escaping stack-bound view over a `Span<u8>`.
pub local struct PacketCursor {
    pub let bytes: Span<u8>
    pub var offset: usize

    pub fun remaining() -> usize {
        self.offset <= self.bytes.count ? (self.bytes.count - self.offset) : 0
    }
}

test "Tour 3: non-class object model — struct, -> some Protocol, linear, local, Box<T> & ObjectPool<T>" {
    let hdr = PacketFrame(version: 1, flags: 0b0011, streamId: 42)
    expect(hdr.streamId == 42)

    let rule = defaultRule(cost: 15)
    expect(rule.weight() == 15)

    // Zero-vtable runtime polymorphism via `any Metered`
    let r1: any Metered = any Metered(IngressRule(cost: 15))
    let r2: any Metered = any Metered(BurstRule(base: 20))
    expect(combinedWeight(r1, r2) == 45)

    let lease = SessionLease(id: 9)
    expect(lease.id == 9)
    lease.release()

    let data: Span<u8> = b"VG01"
    let cursor = PacketCursor(bytes: data, offset: 1)
    expect(cursor.remaining() == 3)

    // Single-owner heap allocation without `class` or GC: `Box<T>`
    var boxed = Box<u64>.create(77)
    expect(boxed.isValid() && boxed.get() == 77)
    boxed.set(88)
    expect(boxed.take() == 88)

    // Shared ABA-safe object identity without ARC cycles: `ObjectPool<T>` + `ObjectHandle`
    var pool = ObjectPool<u64>.create(capacity: 4)
    let h1: ObjectHandle = pool.insert(101)
    let h2: ObjectHandle = pool.insert(202)
    expect(pool.isLive(h1) && pool.getOr(h1, fallback: 0) == 101 && pool.getOr(h2, fallback: 0) == 202)
    expect(pool.remove(h1) && !pool.isLive(h1))
    let h3: ObjectHandle = pool.insert(303)
    expect(!pool.isLive(h1) && pool.isLive(h3) && pool.getOr(h3, fallback: 0) == 303)
    pool.release()

    // Cycle-free atomic refcounted sharing without `class` (Tier-5 `Shared<T>`, 0 leaks)
    let cfg1: Shared<u64> = Shared<u64>.create(42)
    let cfg2: Shared<u64> = cfg1.clone()
    expect(cfg1.strongCount() == 2 && cfg2.get() == 42)
    cfg2.release()
    cfg1.release()
}
```

## Key Takeaways

- **Stale handle protection without GC:** after `pool.remove(h1)` and reusing slot 0 for `h3`, `pool.isLive(h1)` stays `false` because the slot's generation counter incremented — closing ABA bugs in `O(1)`.
- **Deterministic teardown:** `Box<T>`, `ObjectPool<T>`, and `SessionLease` are all `linear struct` types — forgetting `.take()` or `.release()` is caught at compile time.
- **Continue to [Tour 4: Contracts, Reflection, Effects & Budgets](/book/02d-tour-contracts-and-reflection/)** (or explore [Structs, Enums, Ownership & Metaprogramming](/book/05-structs-enums-and-protocols/)).
