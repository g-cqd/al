---
title: "Control Flow & Functions"
summary: "Conditionals, guard, switch with if-guards, bounded limit loops, labeled functions, inout parameters, and defer cleanup in VeriGate."
order: 8
part: "Language Fundamentals"
---

Control flow in `al` is structured, expression-friendly, and designed so both readers and `al verify` can reason about every packet-handling path.

## `if`, `else`, and Ternary Selection

Conditions must be strictly `bool`. An `if / else` chain can return a value directly as the final expression of a function, or use `cond ? a : b` for compact selection:

<!-- al:snippet docs/snippets/verigate_04_control.al#conditionals -->
```al
pub fun classifyLatency(_ ms: u32) -> u32 {
    if ms <= 10 {
        3
    } else if ms <= 50 {
        2
    } else {
        1
    }
}

pub fun maxPort(_ a: u32, _ b: u32) -> u32 {
    a >= b ? a : b
}
```

## Early Exit with `guard`

Use `guard` to check frame preconditions up front and keep the happy path flat:

<!-- al:snippet docs/snippets/verigate_04_control.al#guard_early -->
```al
pub fun firstHeaderByte(_ frame: Span<u8>) -> u8 {
    guard frame.count > 0 else { return 0 }
    frame[0]
}
```

## Exhaustive `switch` & `if`-Guards

`switch` matches integers, strings, and enum variants without implicit fallthrough. Enum payload bindings can attach an `if`-guard (`case .data(let bytes) if bytes >= 1024`) to refine dispatch cleanly:

<!-- al:snippet docs/snippets/verigate_04_control.al#switch_enum -->
```al
pub enum FrameKind {
    case handshake
    case data(u32)
    case heartbeat
    case close
}

pub fun framePriority(_ kind: FrameKind) -> u32 {
    switch kind {
        case .close { 4 }
        case .handshake { 3 }
        case .data(let bytes) if bytes >= 1024 { 2 }
        case .data(_) { 1 }
        case .heartbeat { 0 }
    }
}
```

## Loops & Termination Bounds (`limit`)

- **`for i in start..end`** iterates over the half-open range `[start, end)`.
- **`while cond { ... }`** repeats while `cond` is `true`.
- **`while cond limit N { ... }`** attaches an explicit iteration upper bound that prevents runaway loops on untrusted packet buffers and aids formal termination proofs:

<!-- al:snippet docs/snippets/verigate_04_control.al#bounded_loop -->
```al
pub fun findDelimiter(_ frame: Span<u8>, target: u8) -> usize {
    var idx: usize = 0
    while idx < frame.count limit 65_536 {
        if frame[idx] == target { return idx }
        idx += 1
    }
    frame.count
}
```

## Functions, Argument Labels & Parameter Modes

Each parameter can specify an external label and internal name (`min lower: i32`), suppress the label with `_`, provide a default value, or declare an explicit ownership mode:

| Mode | Syntax | Meaning |
| --- | --- | --- |
| Borrowed *(default)* | `_ x: T` or `_ x: borrowing T` | Read-only borrow; zero copy |
| Mutable exclusive | `_ x: inout T` | Exclusive mutable borrow; caller writes `&x` |
| Consuming | `_ x: consuming T` | Transfers ownership; caller writes `consume x` |

<!-- al:snippet docs/snippets/verigate_04_control.al#endpoint_init -->
```al
pub struct RouteWindow {
    pub let minBytes: u32
    pub let maxBytes: u32
    pub let burstLimit: u32

    pub init(minBytes: u32, maxBytes: u32, burstLimit: u32 = 64) {
        Self(minBytes: minBytes, maxBytes: maxBytes, burstLimit: burstLimit)
    }

    pub fun spanBytes() -> u32 {
        self.maxBytes >= self.minBytes ? (self.maxBytes -% self.minBytes) : 0
    }
}
```

## Deterministic Cleanup with `defer`

`defer` schedules cleanup to run in LIFO order when the enclosing scope exits (normal return or thrown error). `defer(on_error)` runs **only** when exiting via `throw`:

<!-- al:snippet docs/snippets/verigate_04_control.al#defer_buffer -->
```al
pub fun scratchFrame(bytes: usize) spec { effects unsafe } {
    let raw: u64 = UnsafeRawBuffer.alloc(bytes: bytes)
    if raw == 0 { return }
    defer { UnsafeRawBuffer.free(raw) }
    // Use `raw` safely; freed automatically on every exit path.
}
```

<!-- al:snippet docs/snippets/verigate_04_control.al#defer_on_error -->
```al
pub enum ForwardError {
    case dropped
}

pub fun forwardFrame(_ shouldDrop: bool, log: inout Span<u32>) throws(ForwardError) {
    defer { log[0] = 1 }            // Runs on every exit
    defer(on_error) { log[1] = 1 }  // Runs ONLY when throwing
    if shouldDrop { throw .dropped }
}
```
