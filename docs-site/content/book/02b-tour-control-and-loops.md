---
title: "Tour 2: Control Flow, switch & Bounded Loops"
summary: "Guided Tour Part 2 of 5 — exhaustive switch with if-guards, guard early exits, bounded invariant/limit loops, typed throws, and defer / defer(on_error) cleanup in VeriGate."
order: 3
part: "Guided Tour"
---

Control flow in `al` is structured so both human reviewers and `al verify` can prove termination, exhaustiveness, and deterministic cleanup across every path.

## What This Stop Covers

- **Exhaustive `switch` with `if`-guards:** match enum variants and associated payloads without implicit fallthrough, refining cases cleanly with `case .inspect(let bytes) if bytes >= 1024`.
- **Flat early exits with `guard`:** validate preconditions up front (`guard frame.count > 0 else { return 0 }`) instead of deeply nested `if` blocks.
- **Bounded loops (`limit N` & `invariant`):** attach explicit iteration ceilings (`while idx < frame.count limit 65_536`) and loop invariants (`for i in 0..limitCount invariant ... limit 1024`) to prevent runaway loops on untrusted packets.
- **Deterministic cleanup (`defer` & `defer(on_error)`):** schedule scope-exit actions in LIFO order, with `defer(on_error)` firing **exclusively** on thrown exits.
- **Explicit capture-list closures & value-position `switch` / `do`:** capture locals explicitly with `{ [scale, bias] (_ x: i64) -> i64 in ... }` and embed `switch` or `do { try ... } catch` directly inside call arguments.

## Live `VeriGate` Example

<!-- al:snippet docs/snippets/verigate_tour_02_control.al#tour2_control -->
```al
proven mod verigate.tour.control

pub enum FrameAction {
    case allow
    case inspect(u32)
    case drop(i32)
}

pub enum DispatchError {
    case dropped
}

/// Exhaustive `switch` with `if`-guard refining payload priority cleanly.
pub fun routePriority(_ action: FrameAction) -> u32 {
    switch action {
        case .drop(_) { 3 }
        case .inspect(let bytes) if bytes >= 1024 { 2 }
        case .inspect(_) { 1 }
        case .allow { 0 }
    }
}

/// Bounded `while ... limit` scan with `guard` early exit.
pub fun scanUntilByte(_ frame: Span<u8>, target: u8) -> usize {
    guard frame.count > 0 else { return 0 }
    var idx: usize = 0
    while idx < frame.count limit 65_536 {
        if frame[idx] == target { return idx }
        idx += 1
    }
    frame.count
}

/// Verified bounded accumulation loop with explicit `invariant` and `limit`.
pub fun sumWindow(_ limitCount: usize) -> usize
spec {
    requires limitCount <= 1024
} {
    var total: usize = 0
    for i in 0..limitCount invariant total <= 1_048_576 limit 1024 {
        total = total +% i
    }
    total
}

/// Deterministic cleanup: `defer` runs on every exit; `defer(on_error)` runs ONLY on `throw`.
pub fun forwardChecked(_ shouldDrop: bool, counters: inout Span<u32>) throws(DispatchError)
spec {
    requires counters.count >= 2
} {
    defer { counters[0] = counters[0] +% 1 }
    defer(on_error) { counters[1] = counters[1] +% 1 }
    if shouldDrop { throw .dropped }
}

test "Tour 2: switch if-guards, bounded loops, and defer(on_error)" {
    let big: FrameAction = .inspect(2048)
    let small: FrameAction = .inspect(64)
    let dropped: FrameAction = .drop(-1)
    expect(routePriority(dropped) == 3 && routePriority(big) == 2 && routePriority(small) == 1)
    expect(scanUntilByte(b"HDR:VG", target: ':') == 3)
    expect(sumWindow(5) == 10)

    var counters = Span<u32>(stack: 2)
    let threw: bool = do {
        try forwardChecked(true, &counters)
        false
    } catch _ {
        true
    }
    expect(threw && counters[0] == 1 && counters[1] == 1)

    // Explicit capture-list closure & value-position `switch` / `do { try ... } catch`
    let scale: i64 = 3
    let bias: i64 = 7
    let weightFn = { [scale, bias] (_ x: i64) -> i64 in x *% scale +% bias }
    expect(weightFn(10) == 37)
    let tier: u32 = 2
    let padded: usize = sumWindow(switch tier { case 2 { 5 } default { 1 } })
    expect(padded == 10)
}
```

## Key Takeaways

- **Exhaustiveness catches refactors:** adding a new variant to `FrameAction` immediately flags every `switch` that forgets to handle it.
- **Zero-cost typed errors:** `throws(DispatchError)` lowers to a tagged register return — no C++ exception unwinding tables and no hidden heap allocations.
- **Continue to [Tour 3: Data & Non-Class Object Model](/book/02c-tour-data-and-objects/)** (or read [Control Flow & Functions](/book/04-control-flow-and-functions/) and [Error Handling](/book/06-error-handling/) in depth).
