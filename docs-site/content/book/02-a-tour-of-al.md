---
title: "A Tour of al"
summary: "A gentle walkthrough of al's core building blocks: values, functions, control flow, structs, enums, error handling, contracts, and actors."
order: 2
part: "Welcome to al"
---

This tour introduces the core building blocks of `al`, starting with simple values and functions and stepping gradually up to structs, error handling, contracts, and actors. Every snippet is valid, runnable `al` code.

## Values and Types

Use `let` for values that never change and `var` for values you update. Numeric types state their exact bit width (`i32`, `u64`, `f64`), and conversions between widths are always explicit with `as`:

<!-- al:snippet docs/snippets/book_02_tour.al#values -->
```al
pub fun computeTotal() -> i32 {
    let unitPrice: i32 = 15
    var quantity: i32 = 3
    quantity += 1

    let subtotal: i32 = unitPrice * quantity
    subtotal
}
```

Standard arithmetic (`+`, `-`, `*`) checks for overflow by default. When you intentionally want modular wrap-around arithmetic, write `+%`, `-%`, or `*%`.

## Functions and Parameter Labels

Parameters can carry an external label for clarity at call sites, or `_` to omit the label. Functions returning nothing omit the return type completely:

<!-- al:snippet docs/snippets/book_02_tour.al#functions -->
```al
pub fun clamp(_ value: i32, min lower: i32, max upper: i32) -> i32 {
    if value < lower { return lower }
    if value > upper { return upper }
    value
}

test "clamp stays within bounds" {
    expect(clamp(-4, min: 0, max: 10) == 0)
    expect(clamp(7, min: 0, max: 10) == 7)
    expect(clamp(25, min: 0, max: 10) == 10)
}
```

## Control Flow

`if` conditions do not need parentheses, `for ... in` iterates over integer ranges (`0..n`), and `switch` handles discrete values exhaustively:

<!-- al:snippet docs/snippets/book_02_tour.al#control -->
```al
pub fun sumUpTo(_ n: usize) -> usize {
    var total: usize = 0
    for i in 0..n {
        total = total +% i
    }
    total
}

pub fun dayKind(_ day: i32) -> i32 {
    switch day {
        case 6 { 0 }
        case 7 { 0 }
        default { 1 }
    }
}
```

## Structs and Methods

`struct` types group fields and methods with clean value semantics. A method receives `self` implicitly; methods that modify fields are `mutating fun`, type-level functions are `static fun`, and shared constants use `pub static let`:

<!-- al:snippet docs/snippets/book_02_tour.al#structs -->
```al
pub struct Counter {
    pub static let maxValue: u32 = 100
    pub var value: u32

    pub init(start: u32 = 0) {
        Self(value: start)
    }

    pub mutating fun increment(by step: u32 = 1) {
        let next: u32 = self.value +% step
        self.value = next <= Counter.maxValue ? next : Counter.maxValue
    }
}

test "counter stops at maxValue" {
    var c: Counter = Counter(start: 95)
    c.increment(by: 10)
    expect(c.value == 100)
}
```

## Enums with Associated Values

Enums can carry typed data per case and are matched with `switch`:

<!-- al:snippet docs/snippets/book_02_tour.al#enums -->
```al
pub enum Status {
    case pending
    case ready(u32)
    case failed(i32)
}

pub fun statusCode(_ status: Status) -> i32 {
    switch status {
        case .pending { 0 }
        case .ready(items) { items as i32 }
        case .failed(err) { err }
    }
}
```

## Typed Error Handling

Functions that can fail declare their exact error type with `throws(E)`. Callers propagate failures with `try` or recover locally with `do { ... } catch`:

<!-- al:snippet docs/snippets/book_02_tour.al#errors -->
```al
pub enum ParseError {
    case empty
    case tooLarge(u32)
}

pub fun checkLimit(_ value: u32, max: u32) throws(ParseError) -> u32 {
    if value == 0 { throw .empty }
    if value > max { throw .tooLarge(value) }
    value
}

pub fun checkedOrDefault(_ value: u32) -> u32 {
    do {
        try checkLimit(value, max: 100)
    } catch _ {
        0
    }
}
```

## Specifications and Proofs

Add a `spec` block whenever you want the compiler's built-in RUP formal verifier to check preconditions (`requires`) and postconditions (`ensures`) at compile time:

<!-- al:snippet docs/snippets/book_02_tour.al#verified -->
```al
pub fun average(_ a: u32, _ b: u32) -> u32
spec {
    requires a <= b
    ensures  result >= a && result <= b
} {
    a + ((b - a) / 2)
}
```

You can start writing code in a normal `safe` module and upgrade critical modules to `proven` whenever you want full formal verification.

## A Glimpse of Actors

Shared mutable state across concurrent tasks is protected by `actor` types. Calling an actor from outside uses `await`, and the compiler guarantees exclusive access automatically:

<!-- al:snippet docs/snippets/book_02_tour.al#actors -->
```al
pub actor VisitCounter {
    var count: u64

    pub mutating fun hit() -> u64 {
        self.count = self.count +% 1
        self.count
    }
}

pub async fun recordTwoVisits() -> u64 {
    var counter: VisitCounter = VisitCounter(count: 0)
    let _ = await counter.hit()
    await counter.hit()
}
```

Every topic in this tour — types, ownership, errors, formal proofs, actors, SIMD, and packages — has a dedicated chapter ahead.
