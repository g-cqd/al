/// Unbounded session-typed actor state machines (`ConnectionSession`, `TaskLifecycleSession`) proven by `AemiFormal.Symbolic` IC3/PDR.
///
/// ```al
/// let okVal: Outcome = .ok(42)
/// let emptyVal: Outcome = .empty
/// expect(Outcome.unwrapOr(okVal, fallback: 0) == 42)
/// expect(Outcome.unwrapOr(emptyVal, fallback: 99) == 99)
/// ```
proven mod al.std.concurrency.session

/// Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).
///
/// IC3 proves unboundedly that `ConnectionSession` stays within valid states and
/// can NEVER reach the `forbid`den `corrupted` state from `idle`.
pub session ConnectionSession {
    state idle -> open | closed
    state open -> authed | closed
    state authed -> closed
    state closed
    forbid corrupted
}

/// Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`)
/// with compile-time exhaustive `switch` checking in `AlCheck`.
pub enum Outcome: Sendable {
    case empty
    case ok(i64)
    case failed(i32)

    /// Evaluates an `Outcome` exhaustively via tagged payload pattern matching.
    pub static fun unwrapOr(_ outcome: Outcome, fallback: i64) -> i64 {
        switch outcome {
            case .empty { fallback }
            case .ok(val) { val }
            case .failed(e) { -(e as i64) }
        }
    }
}

suite "Session IC3 & Tagged Algebraic Enum" {
    test "Outcome constructs unit and payload cases and extracts payloads in exhaustive switch" {
        let a: Outcome = .empty
        let b: Outcome = .ok(42)
        let c: Outcome = .failed(7)
        expect(Outcome.unwrapOr(a, fallback: 99) == 99)
        expect(Outcome.unwrapOr(b, fallback: 0) == 42)
        expect(Outcome.unwrapOr(c, fallback: 0) == -7)
    }
}
