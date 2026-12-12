/// Unbounded session-typed actor state machines (`ConnectionSession`, `TaskLifecycleSession`) proven by `AemiFormal.Symbolic` IC3/PDR.
mod al.std.concurrency.session

/// Formally verified actor session state machine (`AemiFormal.Symbolic` IC3/PDR).
///
/// IC3 proves unboundedly that `ConnectionSession` stays within valid states and
/// can NEVER reach the `forbid`den `corrupted` state from `idle`.
pub session ConnectionSession {
    state idle   -> open | closed
    state open   -> authed | closed
    state authed -> closed
    state closed
    forbid corrupted
}

/// Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`)
/// with compile-time exhaustive `switch` checking in `AlCheck`.
pub enum Outcome {
    case empty
    case ok(i64)
    case failed(i32)

    /// Evaluates an `Outcome` exhaustively via tagged payload pattern matching.
    pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64 {
        switch outcome {
            case .empty     { fallback }
            case .ok(val)   { val }
            case .failed(e) { -(e as i64) }
        }
    }
}

suite "Session IC3 & Tagged Algebraic Enum" {
    test "Outcome constructs unit and payload cases and extracts payloads in exhaustive switch" {
        let a: Outcome = Outcome.empty
        let b: Outcome = Outcome.ok(42)
        let c: Outcome = Outcome.failed(7)
        Outcome.unwrap_or(a, fallback: 99) == 99
            && Outcome.unwrap_or(b, fallback: 0) == 42
            && Outcome.unwrap_or(c, fallback: 0) == -7
    }
}
