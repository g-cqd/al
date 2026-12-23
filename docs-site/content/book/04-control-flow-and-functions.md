---
title: "Control Flow and Functions"
summary: "Branches, exhaustive switch expressions, bounded loops with limit, parameter labels, implicit returns, initializers, and unified defer."
order: 4
part: "Language Guide"
---

Control flow in `al` is expression-oriented, statically bounded for verification, and designed to eliminate uninitialized state and resource leaks.

## Conditionals & Ternary Expressions

`if` / `else` works as both a statement and an expression, and ternary `cond ? a : b` is available for concise selections:

<!-- al:snippet docs/snippets/book_04_control.al#conditionals -->
```al
pub fun classify(_ score: u32) -> u32 {
    if score >= 90 {
        3
    } else if score >= 70 {
        2
    } else {
        1
    }
}

pub fun maxU32(_ a: u32, _ b: u32) -> u32 {
    a >= b ? a : b
}
```

Use `guard ... else { ... }` for early-exit preconditions that keep the happy path flat:

<!-- al:snippet docs/snippets/book_04_control.al#guard_early -->
```al
pub fun firstNonZero(_ xs: Span<u32>) -> u32 {
    guard xs.count > 0 else { return 0 }
    xs[0]
}
```

## Exhaustive `switch` Expressions

`switch` enforces exhaustiveness over enums and supports `default` for integer/open domains:

<!-- al:snippet docs/snippets/book_04_control.al#switch_enum -->
```al
pub enum LogLevel {
    case debug
    case info
    case warn
    case error
}

pub fun severityCode(_ level: LogLevel) -> u32 {
    switch level {
        case .debug { 0 }
        case .info { 1 }
        case .warn { 2 }
        case .error { 3 }
    }
}
```

## Loops and Static Termination (`limit`)

`al` provides half-open range loops (`for i in 0..n`) and condition loops (`for cond limit N` / `while cond limit N`).

Adding `limit N` bounds loop iteration count explicitly, preventing unbounded loops in parsers and network handlers:

<!-- al:snippet docs/snippets/book_04_control.al#bounded_loop -->
```al
pub fun findByte(_ data: Span<u8>, target: u8) -> usize {
    var idx: usize = 0
    while idx < data.count limit 65_536 {
        if data[idx] == target { return idx }
        idx += 1
    }
    data.count
}
```

Use `break` and `continue` to exit or advance loops cleanly. The ownership checker verifies no unconsumed linear locals leak across `break` or `continue`.

## Functions, Labels, Default Arguments & Initializers

- External parameter labels clarify call sites (`copy(from: src, to: dst)`), while `_` suppresses the label (`clamp(_ x: f32)`).
- Trailing parameters can declare default values (which must reference only symbols visible to callers).
- Omit `-> void` on functions with no return value.
- Structs and actors define constructors with `pub init(...)` returning `Self(...)`.

<!-- al:snippet docs/snippets/book_04_control.al#rect_init -->
```al
pub struct Rect {
    pub let width: f32
    pub let height: f32
    pub let x: f32
    pub let y: f32

    pub init(width: f32, height: f32, x: f32 = 0.0, y: f32 = 0.0) {
        Self(width: width, height: height, x: x, y: y)
    }

    pub fun area() -> f32 {
        self.width * self.height
    }
}
```

## Unified `defer`, Error-Aware `defer`, and Auto-Release

`defer { ... }` runs in strict **reverse (LIFO)** order whenever the enclosing lexical scope exits — via normal fallthrough, `return`, `break`, `continue`, or `throw`.

1. **Standard `defer { ... }`** — runs on every exit (and can `await` inside `async` functions!):

<!-- al:snippet docs/snippets/book_04_control.al#defer_buffer -->
```al
pub fun processBuffer(bytes: usize) spec { effects unsafe } {
    let raw: u64 = UnsafeRawBuffer.alloc(bytes: bytes)
    if raw == 0 { return }
    defer { UnsafeRawBuffer.free(raw) }
    // Use `raw` safely; freed automatically on every exit path.
}
```

2. **Error-only `defer(on_error) { ... }` and error-inspecting `defer { err in ... }`** — execute rollback logic only when the enclosing throwing scope exits via `throw` (with `defer { err in ... }` binding the exact thrown error value):

<!-- al:snippet docs/snippets/book_04_control.al#defer_on_error -->
```al
pub enum StepError {
    case aborted
}

pub fun commitStep(_ shouldFail: bool, log: inout Span<u32>) throws(StepError) {
    defer { log[0] = 1 }            // Runs on every exit
    defer(on_error) { log[1] = 1 }  // Runs ONLY when throwing
    if shouldFail { throw .aborted }
}
```

3. **Automatic Linear Auto-Release:** Any `linear struct` implementing `pub consuming fun release()` (or `pub async consuming fun release()`) is released automatically in reverse LIFO order at scope exit — you do **not** need manual `defer { x.release() }` boilerplate!
