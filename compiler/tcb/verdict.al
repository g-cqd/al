/// C11-Seed-Safe Shared Formal TCB: Canonical 3-State Fail-Closed Proof Verdicts (`proven mod`).
///
/// Strictly C11-seed-safe (`pub static fun` constants, zero `use al.std.*`, zero `Span=[...]` literals,
/// `no_alloc`, `no_recursion`). Shared by `compiler/verify/` and future `AlCertKernel` checks.
proven mod compiler.tcb.verdict

/// Canonical 3-state fail-closed verdict codes (`0` = proven/UNSAT, `1` = refuted/SAT, `2` = unknown, `3` = rupFailed).
pub struct TcbVerdict {
    /// Unsatisfiable / property proven (`0`).
    pub static fun proven() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }

    /// Satisfiable / counterexample found (`1`).
    pub static fun refuted() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }

    /// Unknown / fail-closed budget, capacity, overflow, or unsupported construct (`2`).
    pub static fun unknown() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }

    /// Independent RUP/LRAT proof checker rejected a malformed or forged proof (`3`).
    pub static fun rupFailed() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }

    /// Unknown reason codes (`0..6`).
    pub static fun reasonNone() -> u32
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun reasonBudgetExhausted() -> u32
    spec { effects no_alloc, no_recursion } { 1 }

    pub static fun reasonCapacityOverflow() -> u32
    spec { effects no_alloc, no_recursion } { 2 }

    pub static fun reasonArithmeticOverflow() -> u32
    spec { effects no_alloc, no_recursion } { 3 }

    pub static fun reasonUnsupportedConstruct() -> u32
    spec { effects no_alloc, no_recursion } { 4 }

    pub static fun reasonInvalidInput() -> u32
    spec { effects no_alloc, no_recursion } { 5 }

    pub static fun reasonSelfCheckFailed() -> u32
    spec { effects no_alloc, no_recursion } { 6 }

    /// Returns `true` iff `code == proven()` (fail-closed: `unknown` and `rupFailed` return `false`).
    pub static fun isProven(_ code: u32) -> bool
    spec { effects no_alloc, no_recursion } { code == 0 }
}

test "TcbVerdict enforces canonical fail-closed verdict codes" {
    expect(TcbVerdict.isProven(TcbVerdict.proven()))
    expect(!TcbVerdict.isProven(TcbVerdict.refuted()))
    expect(!TcbVerdict.isProven(TcbVerdict.unknown()))
    expect(!TcbVerdict.isProven(TcbVerdict.rupFailed()))
    expect(TcbVerdict.reasonSelfCheckFailed() == 6)
}
