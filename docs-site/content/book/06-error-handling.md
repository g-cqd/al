---
title: "Error Handling"
summary: "Zero-cost typed throws(E), throw, try, do/catch, and defer(on_error) rollback without stack unwinding."
order: 6
part: "Language Guide"
---

Error handling in `al` is **explicit, statically typed, and zero-overhead**. There is no C++-style exception table or dynamic stack unwinding — throwing functions compile to compact tagged return values that LLVM optimizes into branch-predicted register returns.

## Declaring Domain Error Enums

Model failure modes with a strongly-typed `enum` so callers handle every failure case exhaustively:

<!-- al:snippet docs/snippets/book_06_errors.al#math_error -->
```al
pub enum MathError {
    case divisionByZero
    case outOfBounds(usize)

    pub fun code() -> i32 {
        switch self {
            case .divisionByZero { 1 }
            case .outOfBounds(_) { 2 }
        }
    }
}
```

## Throwing & Propagating with `throws(E)`, `throw`, and `try`

Declare the exact error type in the function signature with `throws(E)`. Inside the body, raise errors with `throw` and propagate calls to other throwing functions with `try`:

<!-- al:snippet docs/snippets/book_06_errors.al#divide_throws -->
```al
pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {
    if b == 0 {
        throw .divisionByZero
    }
    a / b
}

pub fun divideTwice(_ a: u64, by b: u64, then c: u64) throws(MathError) -> u64 {
    let q1: u64 = try divide(a, by: b)
    try divide(q1, by: c)
}
```

Because `al` tracks every throwing call statically, forgetting `try` is a compile-time error.

## Handling Errors with `do { ... } catch`

`do { ... } catch e { ... }` is an expression that catches the typed error `e` (or ignores it with `catch _`):

<!-- al:snippet docs/snippets/book_06_errors.al#safe_ratio -->
```al
pub fun safeRatio(_ a: u64, _ b: u64) -> u64 {
    do {
        try divide(a, by: b)
    } catch e {
        let _code: i32 = e.code()
        0
    }
}
```

## Cleanup & Rollback with `defer` and `defer(on_error)`

`al` gives you clean, deterministic cleanup and rollback on scope exit:

1. **`defer { ... }`** — executes in reverse LIFO order on **every** exit (normal return or `throw`).
2. **`defer(on_error) { ... }`** (also accepted as `defer on_error { ... }`) — executes **only** when the enclosing scope exits via `throw`.
3. **`defer { err in ... }`** — executes on error exit and binds `err` to the exact thrown error value:

<!-- al:snippet docs/snippets/book_06_errors.al#tracked_divide -->
```al
pub fun trackedDivide(_ a: u64, by b: u64, counters: inout Span<u64>) throws(MathError) -> u64
spec {
    requires counters.count >= 2
} {
    defer { counters[0] = counters[0] +% 1 }          // Runs on every exit
    defer(on_error) { counters[1] = counters[1] +% 1 } // Runs ONLY on throw
    try divide(a, by: b)
}
```

## Testing Throwing Code

Mark tests with `throws test` so `try` can be used directly inside test bodies — an unexpected throw automatically fails the test:

<!-- al:snippet docs/snippets/book_06_errors.al#error_suite -->
```al
suite "typed error propagation" {
    throws test "divide succeeds on non-zero divisor" {
        let q: u64 = try divide(42, by: 6)
        expect(q == 7)
    }

    test "divide catches divisionByZero cleanly" {
        let code: i32 = do {
            let _q: u64 = try divide(42, by: 0)
            0
        } catch e {
            e.code()
        }
        expect(code == 1)
    }
}
```
