/// Canonical 3-state fail-closed proof & solver verdicts (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Prevents conflating `UNSAT` (proven) with budget exhaustion, capacity overflow, or arithmetic overflow:
/// every solver and tactic MUST return a 3-state verdict (`proven`, `refuted`, or `unknown`), never a raw `bool`.
///
/// ```al
/// let p: ProofVerdict = ProofVerdict.proven()
/// let u: ProofVerdict = ProofVerdict.unknown(UnknownReason.budgetExhausted)
/// expect(p.isProven && !p.isRefuted && !u.isProven && u.isUnknown)
/// ```
proven mod al.std.formal.verdict

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Fail-closed reason why a proof engine could not produce a certified `proven` or `refuted` verdict.
pub enum UnknownReason: CaseIterable, RawRepresentable, Equatable, Hashable, TextOutputStreamable, Sendable {
    /// No unknown reason (reserved for `proven` / `refuted` verdicts).
    case none
    /// Search, pivot, branch-and-bound, or conflict budget was exhausted.
    case budgetExhausted
    /// Fixed scratch, clause, trail, or table buffer reached capacity.
    case capacityOverflow
    /// Exact integer/rational arithmetic exceeded 64-bit representable bounds.
    case arithmeticOverflow
    /// Input contained an unsupported construct, width, opcode, or sort.
    case unsupportedConstruct
    /// Malformed or out-of-range input parameters.
    case invalidInput
    /// Post-solve self-check (`ModelEval` or certificate replay) rejected the candidate.
    case selfCheckFailed

    /// `TextOutputStreamable`: streams the canonical reason name (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .none { TextStreamFmt.writeText(to: &out, b"none") }
            case .budgetExhausted { TextStreamFmt.writeText(to: &out, b"budgetExhausted") }
            case .capacityOverflow { TextStreamFmt.writeText(to: &out, b"capacityOverflow") }
            case .arithmeticOverflow { TextStreamFmt.writeText(to: &out, b"arithmeticOverflow") }
            case .unsupportedConstruct { TextStreamFmt.writeText(to: &out, b"unsupportedConstruct") }
            case .invalidInput { TextStreamFmt.writeText(to: &out, b"invalidInput") }
            case .selfCheckFailed { TextStreamFmt.writeText(to: &out, b"selfCheckFailed") }
        }
    }

    /// Formats this reason into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// Canonical 3-state verdict code (`0 = proven/UNSAT`, `1 = refuted/SAT`, `2 = unknown/fail-closed`).
pub struct VerdictCode: Sendable {
    /// Unsatisfiable / property proven (`0`).
    pub static let proven: u32 = 0
    /// Satisfiable / counterexample found (`1`).
    pub static let refuted: u32 = 1
    /// Unknown / budget, overflow, or unsupported construct (`2`, fail-closed).
    pub static let unknown: u32 = 2
}

/// 3-state fail-closed verdict carrying an explicit [[UnknownReason]] on `unknown` outcomes.
/// `Equatable` and `Hashable` are compiler-synthesized directly from protocol conformance.
pub struct ProofVerdict: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Raw 3-state verdict code (`0` = proven/UNSAT, `1` = refuted/SAT, `2` = unknown).
    pub let code: u32
    /// Structured reason when `code == VerdictCode.unknown` (`UnknownReason.none` otherwise).
    pub let reason: UnknownReason

    invariant { self.code <= 2 }

    /// Constructs a `proven` (`UNSAT`) verdict.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun proven() -> ProofVerdict
    spec {
        effects no_alloc, no_recursion
        ensures result.code == 0
    } {
        ProofVerdict(code: 0, reason: .none)
    }

    /// Constructs a `refuted` (`SAT` / counterexample) verdict.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun refuted() -> ProofVerdict
    spec {
        effects no_alloc, no_recursion
        ensures result.code == 1
    } {
        ProofVerdict(code: 1, reason: .none)
    }

    /// Constructs a fail-closed `unknown` verdict with an explicit `reason`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun unknown(_ reason: UnknownReason) -> ProofVerdict
    spec {
        effects no_alloc, no_recursion
        ensures result.code == 2
    } {
        ProofVerdict(code: 2, reason: reason)
    }

    /// `true` iff the verdict is certified `proven` (`UNSAT`).
    pub var isProven: bool { self.code == 0 }
    /// `true` iff the verdict is `refuted` (`SAT` / counterexample).
    pub var isRefuted: bool { self.code == 1 }
    /// `true` iff the verdict failed closed as `unknown`.
    pub var isUnknown: bool { self.code == 2 }

    /// `TextOutputStreamable`: streams `"PROVEN"`, `"REFUTED"`, or `"UNKNOWN(<reason>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if self.code == 0 { return TextStreamFmt.writeText(to: &out, b"PROVEN") }
        if self.code == 1 { return TextStreamFmt.writeText(to: &out, b"REFUTED") }
        if self.reason == .none { return TextStreamFmt.writeText(to: &out, b"UNKNOWN") }
        TextStreamFmt.writeText(to: &out, b"UNKNOWN(")
            && self.reason.write(to: &out)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this verdict into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Canonical 3-state insertion result for bounded hash sets (prevents silent slot-0 eviction on full tables).
pub enum InsertStatus: CaseIterable, RawRepresentable, Equatable, Hashable, TextOutputStreamable, Sendable {
    /// Key was newly inserted.
    case inserted
    /// Key was already present (no table mutation).
    case duplicate
    /// Table is full; key was NOT inserted (fail-closed, zero corruption).
    case full

    /// `TextOutputStreamable`: streams `"inserted"`, `"duplicate"`, or `"full"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .inserted { TextStreamFmt.writeText(to: &out, b"inserted") }
            case .duplicate { TextStreamFmt.writeText(to: &out, b"duplicate") }
            case .full { TextStreamFmt.writeText(to: &out, b"full") }
        }
    }

    /// Formats this status into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 16)
        _ = self.write(to: &s)
        s
    }
}

#assert(reflect.sizeOf(ProofVerdict) == 16)
#assert(reflect.alignOf(ProofVerdict) == 8)
#assert(reflect.hasField(ProofVerdict, "code"))
#assert(reflect.hasField(ProofVerdict, "reason"))
#assert(reflect.isValueType(ProofVerdict))
#assert(!reflect.isLinear(ProofVerdict))

suite "al.std.formal.verdict — Canonical 3-State Fail-Closed ProofVerdict & InsertStatus" {
    test "ProofVerdict cleanly separates proven, refuted, and unknown reasons" {
        let p: ProofVerdict = ProofVerdict.proven()
        let r: ProofVerdict = ProofVerdict.refuted()
        let u1: ProofVerdict = ProofVerdict.unknown(.budgetExhausted)
        let u2: ProofVerdict = ProofVerdict.unknown(.arithmeticOverflow)
        expect(p.isProven && !p.isRefuted && !p.isUnknown && p.code == VerdictCode.proven)
        expect(r.isRefuted && !r.isProven && !r.isUnknown && r.code == VerdictCode.refuted)
        expect(u1.isUnknown && !u1.isProven && !u1.isRefuted && u1.code == VerdictCode.unknown)
        expect(u1 != u2 && u1.reason == .budgetExhausted && u2.reason == .arithmeticOverflow)
        expect(UnknownReason.allCases.count == 7 && InsertStatus.allCases.count == 3)
    }
}
