---
title: "A Tour of al"
summary: "A fast, end-to-end walkthrough of al's core features through the VeriGate packet gateway: values, functions, structs, enums, typed errors, formal specs, and actors."
order: 2
part: "Getting Started"
---

This chapter tours the entire `al` language in ten minutes using **`VeriGate`** — a zero-trust packet and telemetry gateway — before each topic is unpacked in depth in Chapters 3–10.

## Values & Mutability

Bindings are immutable by default with `let`. Use `var` when a binding needs reassignment. Explicit types make interfaces crystal clear:

<!-- al:snippet docs/snippets/verigate_02_tour.al#values -->
```al
pub fun computeFrameBytes() -> i32 {
    let headerBytes: i32 = 16
    var chunkCount: i32 = 3
    chunkCount += 1

    let totalBytes: i32 = headerBytes * chunkCount
    totalBytes
}
```

## Functions & Argument Labels

Functions declare explicit parameter types, return types, and optional Swift-style argument labels (`_` suppresses the label at call sites):

<!-- al:snippet docs/snippets/verigate_02_tour.al#functions -->
```al
pub fun clampPayload(_ bytes: i32, min lower: i32, max upper: i32) -> i32 {
    if bytes < lower { return lower }
    if bytes > upper { return upper }
    bytes
}

test "VeriGate clampPayload stays within MTU bounds" {
    expect(clampPayload(-4, min: 0, max: 1500) == 0)
    expect(clampPayload(512, min: 0, max: 1500) == 512)
    expect(clampPayload(9000, min: 0, max: 1500) == 1500)
}
```

## Control Flow

`if`, `while`, `for i in 0..n`, and exhaustive `switch` form the core control-flow constructs. Wrapping arithmetic (`+%`, `-%`, `*%`) makes modular operations explicit:

<!-- al:snippet docs/snippets/verigate_02_tour.al#control -->
```al
pub fun sumOffsets(_ count: usize) -> usize {
    var total: usize = 0
    for i in 0..count {
        total = total +% i
    }
    total
}

pub fun portClass(_ port: i32) -> i32 {
    switch port {
        case 80 { 1 }
        case 443 { 2 }
        default { 0 }
    }
}
```

## Value Structs & Methods

`struct` types are value types by default. Methods receive `self` implicitly (read-only unless marked `mutating` or `consuming`):

<!-- al:snippet docs/snippets/verigate_02_tour.al#structs -->
```al
pub struct PacketCounter {
    pub static let maxBurst: u32 = 100
    pub var accepted: u32

    pub init(start: u32 = 0) {
        Self(accepted: start)
    }

    pub mutating fun record(packets: u32 = 1) {
        let next: u32 = self.accepted +% packets
        self.accepted = next <= PacketCounter.maxBurst ? next : PacketCounter.maxBurst
    }
}

test "VeriGate PacketCounter caps at maxBurst" {
    var c = PacketCounter(start: 95)
    c.record(packets: 10)
    expect(c.accepted == 100)
}
```

## Algebraic Enums

`enum` cases can carry typed payloads and are matched exhaustively with `switch`:

<!-- al:snippet docs/snippets/verigate_02_tour.al#enums -->
```al
pub enum FrameDecision {
    case allow
    case throttle(u32)
    case drop(i32)
}

pub fun decisionCode(_ decision: FrameDecision) -> i32 {
    switch decision {
        case .allow { 0 }
        case .throttle(delayMs) { delayMs as i32 }
        case .drop(errCode) { errCode }
    }
}
```

## Typed Errors

Functions that can fail declare `throws(ErrorType)`. Callers propagate failures with `try` or handle them explicitly with `do { ... } catch e { ... }`:

<!-- al:snippet docs/snippets/verigate_02_tour.al#errors -->
```al
pub enum IngressError {
    case emptyFrame
    case oversized(u32)
}

pub fun checkPayload(_ bytes: u32, max: u32) throws(IngressError) -> u32 {
    if bytes == 0 { throw .emptyFrame }
    if bytes > max { throw .oversized(bytes) }
    bytes
}

pub fun payloadOrZero(_ bytes: u32) -> u32 {
    do {
        try checkPayload(bytes, max: 1500)
    } catch _ {
        0
    }
}
```

## Formal Specifications

In `proven mod` files, attach `requires` and `ensures` contracts directly to `VeriGate`'s sequence-number arithmetic and prove them statically with `al verify`:

<!-- al:snippet docs/snippets/verigate_02_tour.al#verified -->
```al
pub fun midpointSeq(_ lo: u32, _ hi: u32) -> u32
spec {
    requires lo <= hi
    ensures  result >= lo && result <= hi
} {
    lo + ((hi - lo) / 2)
}
```

## Actors & Structured Concurrency

`actor` types isolate mutable gateway telemetry state without manual locks. External calls across an actor boundary use `await`:

<!-- al:snippet docs/snippets/verigate_02_tour.al#actors -->
```al
pub actor IngressStats {
    var hits: u64

    pub mutating fun hit() -> u64 {
        self.hits = self.hits +% 1
        self.hits
    }
}

pub async fun recordTwoPackets() -> u64 {
    var stats = IngressStats(hits: 0)
    let _ = await stats.hit()
    await stats.hit()
}
```

Every feature introduced in this tour is explored in full detail across the remaining chapters.
