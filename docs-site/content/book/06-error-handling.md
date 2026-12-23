---
title: "Error Handling"
summary: "Typed throws(ErrorType), explicit try propagation, do/catch recovery, defer(on_error) rollback, and throwing tests in VeriGate."
order: 10
part: "Safety & Correctness"
---

`al` uses **explicit, statically typed errors** (`throws(ErrorType)`). There are no unchecked exceptions, no hidden stack unwinding tables, and no silent nil-pointer dereferences.

## Defining `VeriGate` Domain Errors

Model packet validation errors as a closed `enum`, optionally carrying structured payload fields and helper methods. `try` propagates errors to throwing callers, `do { ... } catch e { ... }` recovers locally, `defer(on_error)` runs rollback logic exclusively on thrown exits, and `throws test` verifies happy paths cleanly:

<!-- al:snippet docs/snippets/verigate_06_errors.al#gateway_errors -->
```al
proven mod verigate.errors

pub enum GatewayError {
    case emptyFrame
    case payloadTooLarge(usize)

    pub fun code() -> i32 {
        switch self {
            case .emptyFrame { 1 }
            case .payloadTooLarge(_) { 2 }
        }
    }
}

pub fun parsePayload(_ bytes: u64, limitBytes: u64) throws(GatewayError) -> u64 {
    if bytes == 0 {
        throw .emptyFrame
    }
    if bytes > limitBytes {
        throw .payloadTooLarge(bytes as usize)
    }
    bytes
}

pub fun parseOrZero(_ bytes: u64) -> u64 {
    do {
        try parsePayload(bytes, limitBytes: 1500)
    } catch e {
        let _code: i32 = e.code()
        0
    }
}

pub fun trackedParse(_ bytes: u64, limitBytes: u64, counters: inout Span<u64>) throws(GatewayError) -> u64
spec {
    requires counters.count >= 2
} {
    defer { counters[0] = counters[0] +% 1 }          // Runs on every exit
    defer(on_error) { counters[1] = counters[1] +% 1 } // Runs ONLY on throw
    try parsePayload(bytes, limitBytes: limitBytes)
}

suite "VeriGate error propagation" {
    throws test "parsePayload accepts valid frames" {
        let n: u64 = try parsePayload(512, limitBytes: 1500)
        expect(n == 512)
    }

    test "parsePayload catches emptyFrame cleanly" {
        let code: i32 = do {
            let _n: u64 = try parsePayload(0, limitBytes: 1500)
            0
        } catch e {
            e.code()
        }
        expect(code == 1)
    }

    test "trackedParse runs defer and defer(on_error)" {
        var counters = Span<u64>(stack: 2)
        let failed: bool = do {
            let _ = try trackedParse(9000, limitBytes: 1500, &counters)
            false
        } catch _ {
            true
        }
        expect(failed && counters[0] == 1 && counters[1] == 1 && parseOrZero(0) == 0)
    }
}
```

## Error Design Guidelines

- **Typed errors for recoverable failures:** malformed frames, oversized payloads, timeouts, and permission denials belong in `throws(GatewayError)`.
- **`spec { requires ... }` for programmer invariants:** non-zero divisors, valid indices, and power-of-two ring capacities belong in formal contracts proven at compile time (Chapter 7).
- **Zero-cost codegen:** typed `throws` lowers directly to a tagged return value in registers — zero RTTI, zero heap allocation on the happy path.
