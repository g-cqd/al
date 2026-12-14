internal import Contracts

/// Formally verified timeout, exit-status, and output-cap invariants for `AlProcess`.
public enum AlProcessContracts {
    /// Clamps a subprocess timeout in seconds to `[1, 3600]` so timers never underflow or overflow.
    @Pure
    @Proof(.realizes, .smt2("clampTimeoutSeconds"))
    @Spec(
        ensures: [
            "result >= 1",
            "result <= 3600",
            "implies(seconds >= 1 && seconds <= 3600, result == seconds)"
        ]
    )
    public static func clampTimeoutSeconds(_ seconds: Int) -> Int {
        if seconds < 1 { return 1 }
        return seconds <= 3600 ? seconds : 3600
    }

    /// Computes remaining capture headroom (`max(0, limitBytes - capturedBytes)`) without underflow.
    @Pure
    @Proof(.realizes, .smt2("remainingCaptureBytes"))
    @Spec(
        requires: ["limitBytes >= 0", "capturedBytes >= 0"],
        ensures: [
            "result >= 0",
            "implies(capturedBytes >= limitBytes, result == 0)",
            "implies(capturedBytes < limitBytes, result == limitBytes - capturedBytes)"
        ]
    )
    public static func remainingCaptureBytes(limitBytes: Int, capturedBytes: Int) -> Int {
        capturedBytes < limitBytes ? (limitBytes - capturedBytes) : 0
    }

    /// Strict subprocess success predicate (`status == 0 && !timedOut`).
    @Pure
    @Proof(.realizes, .smt2("isProcessSuccess"))
    @Spec(
        ensures: [
            "result == (status == 0 && !timedOut)",
            "implies(timedOut, !result)",
            "implies(status != 0, !result)"
        ]
    )
    public static func isProcessSuccess(status: Int32, timedOut: Bool) -> Bool {
        status == 0 && !timedOut
    }
}
