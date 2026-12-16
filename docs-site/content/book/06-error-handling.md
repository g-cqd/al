---
title: "Error Handling"
summary: "Zero-cost typed throws(E), throw, try, do/catch, defer(on_error), and error-inspecting defer without stack unwinding."
order: 6
part: "Language Guide"
---

Error handling in `al` is **explicit, statically typed, and zero-overhead**. There is no C++-style exception table or dynamic stack unwinding — throwing functions compile to compact tagged return values that LLVM optimizes into branch-predicted register returns.

## Declaring Domain Error Enums

Model failure modes with a strongly-typed `enum` so callers handle every failure case exhaustively:

```al
pub enum MathError {
    case divisionByZero
    case outOfBounds(usize)

    pub fun code(self) -> i32 {
        switch self {
            case .divisionByZero { 1 }
            case .outOfBounds(_) { 2 }
        }
    }
}
```

## Throwing & Propagating with `throws(E)`, `throw`, and `try`

Declare the exact error type in the function signature with `throws(E)`. Inside the body, raise errors with `throw` and propagate calls to other throwing functions with `try`:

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

## Cleanup & Rollback: `defer(on_error)` and `defer { error in ... }`

`al` gives you two surgical ways to run rollback logic only when a scope exits via `throw`:

1. **`defer(on_error) { ... }`** — executes **only** when the enclosing scope throws:

```al
pub fun trackedDivide(_ a: u64, by b: u64, mut counters: Span<u64>) throws(MathError) -> u64
spec {
    requires counters.count >= 2
} {
    defer { counters[0] = counters[0] +% 1 }          // Runs on every exit
    defer(on_error) { counters[1] = counters[1] +% 1 } // Runs ONLY on throw
    try divide(a, by: b)
}
```

2. **Unified `defer { error in ... }`** — binds an optional error value so a single cleanup block can branch on success vs. failure (and works in `async` functions too):

```al
pub fun writeTransaction(_ ok: bool, mut committed: Span<u32>) throws(MathError)
spec {
    requires committed.count >= 2
} {
    defer { error in
        if let error {
            let _c: i32 = error.code()
            committed[1] = 1
        } else {
            committed[0] = 1
        }
    }
    if !ok { throw .divisionByZero }
}
```

Using `defer { error in ... }` in a non-throwing function is cleanly rejected at compile time.

## Testing Throwing Code

Mark tests with `throws test` so `try` can be used directly inside test bodies — an unexpected throw automatically fails the test:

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

Next: [Policies and Formal Verification](/book/07-policies-and-verification).
