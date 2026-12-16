---
title: "A Tour of al"
summary: "A 10-minute walkthrough of al's syntax, fixed-width types, linear ownership, typed errors, formal proofs, actors, and built-in tests."
order: 2
part: "Welcome to al"
---

This tour walks through a complete slice of `al` in one sitting. Every example uses current `al` syntax and highlights how `al` blends expressive Swift-inspired ergonomics with zero-overhead systems control and compile-time verification.

## Values, Types & Overflow-Safe Math

Bindings are immutable by default (`let`) and explicitly mutable with `var`. All integers are fixed-width (`u8`..`u64`, `i8`..`i64`, `usize`, `isize`) with **checked** arithmetic by default (`+`, `-`, `*`) and explicit **wrapping** operators (`+%`, `-%`, `*%`) when modular math is intentional:

```al
mod tour.basics

pub fun demo() -> u64 {
    let port: u16 = 8080
    var retries: u32 = 3
    retries += 1

    let hashSeed: u64 = 0x9E37_79B9_7F4A_7C15
    let mixed: u64 = (hashSeed *% (port as u64)) +% (retries as u64)
    mixed
}
```

Conversions between numeric widths are always explicit with `as` — `al` never silently truncates or sign-extends values.

## Functions, Labels & Implicit Returns

Like Swift, parameters can declare an external label (or `_` to omit it at call sites). The final expression of a function body is returned implicitly, and void functions omit `-> void`:

```al
pub fun clampF32(_ value: f32, lower: f32, upper: f32) -> f32 {
    if value < lower { return lower }
    if value > upper { return upper }
    value
}

pub fun byteCount(_ data: Span<u8>) -> usize {
    data.count
}
```

## Structs, `mut self`, `static let` & Enums

`struct` types are value types by default. Methods that mutate fields declare `mut self`, and compile-time constants live on types via `pub static let`:

```al
pub struct Counter {
    pub static let maxStep: u32 = 100
    pub var value: u64

    pub init(initial: u64 = 0) {
        Self(value: initial)
    }

    pub fun add(mut self, _ delta: u32) {
        let safeDelta: u32 = delta <= Counter.maxStep ? delta : Counter.maxStep
        self.value = self.value +% (safeDelta as u64)
    }
}

pub enum ParseState {
    case idle
    case reading(usize)
    case failed(i32)
}
```

## Deterministic Linear Ownership (`linear struct`)

Resources that must never leak — heap arenas, sockets, file descriptors, GPU buffers — are modeled as `linear struct` types. The compiler proves every linear value is consumed exactly once on every path, and automatically synthesizes deterministic LIFO `release(move self)` calls at scope exit:

```al
pub linear struct ScratchBuffer {
    let ptr: u64
    pub let bytes: usize

    pub init(bytes: usize) {
        let clamped: usize = bytes == 0 ? 64 : bytes
        let raw: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: clamped as u64) }
        Self(ptr: raw, bytes: clamped)
    }

    pub fun release(move self) {
        if self.ptr != 0 {
            unsafe { UnsafeRawBuffer.free(self.ptr) }
        }
    }
}
```

When a function creates `let buf: ScratchBuffer = ScratchBuffer(bytes: 256)`, `al` automatically inserts `buf.release()` on normal return, early return, and thrown errors — no garbage collector and no forgotten `defer`.

## Zero-Cost Typed Error Handling

Functions declare exact error types with `throws(E)` and propagate them with `try` — compiled as tagged returns with zero stack-unwinding overhead:

```al
pub enum BudgetError {
    case zeroLimit
    case exceeded(u64)
}

pub fun allocate(_ amount: u64, limit maxBudget: u64) throws(BudgetError) -> u64 {
    if maxBudget == 0 { throw .zeroLimit }
    if amount > maxBudget { throw .exceeded(amount - maxBudget) }
    maxBudget - amount
}

pub fun remainingOrZero(_ amount: u64, limit maxBudget: u64) -> u64 {
    do {
        try allocate(amount, limit: maxBudget)
    } catch _ {
        0
    }
}
```

## Formal Specifications (`spec`)

Attach `spec` contracts directly to functions to mathematically prove absence of overflow, out-of-bounds access, or contract violations across all possible inputs:

```al
proven mod tour.verified

pub fun percent(_ part: u64, of total: u64) -> u64
spec {
    requires total > 0 && part <= total && total <= 10_000_000_000
    ensures  result <= 100
} {
    (part * 100) / total
}
```

## Actors & Structured Concurrency

Data-race freedom is enforced statically through `actor` isolation, `async`/`await`, `async let`, and structured `TaskGroup.run`:

```al
pub actor Metrics {
    var requests: u64

    pub fun record(mut self) -> u64 {
        self.requests = self.requests +% 1
        self.requests
    }
}

pub async fun recordOne() -> u64 {
    let metrics: Metrics = Metrics(requests: 0)
    await metrics.record()
}
```

## Built-In Tests & Runnable Doc Examples

Write `suite`/`test` blocks directly in any module and run them via `al test`:

```al
suite "tour verification" {
    test "counter clamps delta and percent stays within 0..100" {
        var c: Counter = Counter(initial: 10)
        c.add(250)
        expect(c.value == 110)
        expect(percent(25, of: 100) == 25)
    }
}
```

Ready to dive deeper? Continue to [Basics and Types](/book/03-basics-and-types).
