proven mod al.std.finance.decimal

use al.std.core.ops
use al.std.core.literals

/// Rounding discipline for exact base-10 financial arithmetic (ISO 20022 / IEEE 754-2008).
pub enum RoundingMode {
    case floor
    case ceil
    case half_up
    case half_even
}

/// Typed financial arithmetic failure mode (zero-cost register return, zero float NaN/Inf).
pub enum FinanceError {
    case overflow
    case insufficient_funds
    case invalid_divisor
    case invalid_bps
}

/// Exact base-10 fixed-point financial amount scaled by `10_000` (4 fractional decimal digits:
/// `$1.0000` == `10_000` ticks, `$0.01` == `100` ticks). Zero IEEE-754 binary rounding error.
pub struct Decimal64: Comparable, Hashable, Additive, ExpressibleByIntegerLiteral {
    let ticks: i64

    /// Initializes [[Decimal64]] directly from a whole currency unit literal (`let d: Decimal64 = 12`).
    ///
    /// @req(FIN-001)
    pub fun from_integer_literal(_ units: i64) -> Decimal64
    spec {
        effects no_alloc, no_recursion
        requires units >= -100_000_000_000 && units <= 100_000_000_000
        ensures  result.ticks == units * 10_000
    } { Decimal64(ticks: units * 10_000) }

    /// Deterministic 64-bit hash (`Hashable`).
    ///
    /// @req(FIN-001)
    pub fun hash_u64(self) -> u64
    spec { effects no_alloc, no_recursion } { self.ticks as u64 }

    /// Exact value equality (`a == b`, derived `a != b`).
    ///
    /// @req(FIN-001)
    pub operator fun ==(self, _ other: Decimal64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.ticks == other.ticks)
    } { self.ticks == other.ticks }

    /// Strict total ordering (`a < b`, derived `<=`, `>`, `>=`).
    ///
    /// @req(FIN-001)
    pub operator fun <(self, _ other: Decimal64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.ticks < other.ticks)
    } { self.ticks < other.ticks }

    /// Exact checked addition operator (`a + b`).
    ///
    /// @req(FIN-002)
    pub operator fun +(self, _ other: Decimal64) -> Decimal64
    spec {
        effects no_alloc, no_recursion
        requires self.ticks >= -1_000_000_000_000_000 && self.ticks <= 1_000_000_000_000_000
        requires other.ticks >= -1_000_000_000_000_000 && other.ticks <= 1_000_000_000_000_000
        ensures  result.ticks == self.ticks + other.ticks
    } { Decimal64(ticks: self.ticks + other.ticks) }

    /// Exact checked subtraction operator (`a - b`).
    ///
    /// @req(FIN-002)
    pub operator fun -(self, _ other: Decimal64) -> Decimal64
    spec {
        effects no_alloc, no_recursion
        requires self.ticks >= -1_000_000_000_000_000 && self.ticks <= 1_000_000_000_000_000
        requires other.ticks >= -1_000_000_000_000_000 && other.ticks <= 1_000_000_000_000_000
        ensures  result.ticks == self.ticks - other.ticks
    } { Decimal64(ticks: self.ticks - other.ticks) }

    /// Decimal scale factor (`10_000` ticks per whole currency unit).
    ///
    /// @req(FIN-001)
    pub fun scale() -> i64
    spec {
        effects no_alloc, no_recursion
        ensures result == 10_000
    } { 10_000 }

    /// Constructs a [[Decimal64]] from whole units and fractional ticks (`0..9_999`).
    ///
    /// @req(FIN-001)
    pub fun from_parts(units: i64, frac_ticks: i64) -> Decimal64
    spec {
        effects no_alloc, no_recursion
        requires units >= -100_000_000_000 && units <= 100_000_000_000
        requires frac_ticks >= 0 && frac_ticks < 10_000
        ensures  result.ticks == units * 10_000 + frac_ticks
    } {
        Decimal64(ticks: units * 10_000 + frac_ticks)
    }

    /// Returns the raw scaled integer tick value.
    ///
    /// @req(FIN-001)
    pub fun raw_ticks(self) -> i64
    spec {
        effects no_alloc, no_recursion
        ensures result == self.ticks
    } { self.ticks }

    /// Exact checked addition; throws `FinanceError.overflow` instead of wrapping.
    ///
    /// @req(FIN-002)
    pub fun add(_ a: i64, _ b: i64) throws(FinanceError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires a >= -1_000_000_000_000_000 && a <= 1_000_000_000_000_000
        requires b >= -1_000_000_000_000_000 && b <= 1_000_000_000_000_000
        ensures  result == a + b
    } {
        if a > 1_000_000_000_000_000 || a < -1_000_000_000_000_000 { throw FinanceError.overflow }
        if b > 1_000_000_000_000_000 || b < -1_000_000_000_000_000 { throw FinanceError.overflow }
        a + b
    }

    /// Exact checked subtraction; throws `FinanceError.overflow` on out-of-range inputs.
    ///
    /// @req(FIN-002)
    pub fun sub(_ a: i64, _ b: i64) throws(FinanceError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires a >= -1_000_000_000_000_000 && a <= 1_000_000_000_000_000
        requires b >= -1_000_000_000_000_000 && b <= 1_000_000_000_000_000
        ensures  result == a - b
    } {
        if a > 1_000_000_000_000_000 || a < -1_000_000_000_000_000 { throw FinanceError.overflow }
        if b > 1_000_000_000_000_000 || b < -1_000_000_000_000_000 { throw FinanceError.overflow }
        a - b
    }

    /// Applies a basis-point rate (`bps` in `0..10_000`, where `100 bps == 1.00%`) using
    /// exact banker's rounding (`half_even`: ties round to the nearest even tick).
    ///
    /// @req(FIN-003)
    pub fun mul_bps_half_even(_ amount_ticks: u32, bps: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires amount_ticks <= 200_000
        requires bps <= 10_000
    } {
        let prod: u32 = amount_ticks * bps
        let q: u32 = prod / 10_000
        let rem: u32 = prod % 10_000
        if rem > 5_000 { return q +% 1 }
        if rem == 5_000 && (q & 1) == 1 { return q +% 1 }
        q
    }

    /// Applies a basis-point rate (`bps` in `0..10_000`) using exact floor rounding.
    ///
    /// @req(FIN-003)
    pub fun mul_bps_floor(_ amount_ticks: u32, bps: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires amount_ticks <= 200_000
        requires bps <= 10_000
    } {
        (amount_ticks * bps) / 10_000
    }

    /// Penny-exact allocation share when splitting `total_ticks` across `parts` recipients;
    /// returns the base share (`total_ticks / parts`).
    ///
    /// @req(FIN-004)
    pub fun split_share(_ total_ticks: u32, parts: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires parts >= 1 && parts <= 1_000
        requires total_ticks <= 1_000_000
        ensures  result <= total_ticks
    } {
        total_ticks / parts
    }

    /// Penny-exact remainder (`total_ticks % parts`) guaranteed strictly less than `parts`.
    ///
    /// @req(FIN-004)
    pub fun split_remainder(_ total_ticks: u32, parts: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires parts >= 1 && parts <= 1_000
        requires total_ticks <= 1_000_000
        ensures  result < parts
    } {
        total_ticks % parts
    }
}

/// Double-entry accounting ledger pair with statically proven value conservation.
pub struct LedgerPair {
    var from_balance: u64
    var to_balance: u64

    /// Creates a two-account ledger snapshot.
    ///
    /// @req(FIN-005)
    pub fun create(from_balance: u64, to_balance: u64) -> LedgerPair
    spec {
        effects no_alloc, no_recursion
        ensures result.from_balance == from_balance
        ensures result.to_balance == to_balance
    } {
        LedgerPair(from_balance: from_balance, to_balance: to_balance)
    }

    /// Transfers `amount` from `from_balance` to `to_balance`, returning total conserved funds.
    ///
    /// @req(FIN-005)
    pub fun transfer_conserved(mut self, amount: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires amount <= self.from_balance
        requires self.from_balance <= 1_000_000_000_000
        requires self.to_balance <= 1_000_000_000_000
        ensures  result == self.from_balance + self.to_balance
    } {
        self.from_balance -= amount
        self.to_balance += amount
        self.from_balance + self.to_balance
    }
}

suite "Exact Financial Decimal64 & Double-Entry Ledger Conservation" {
    throws test "Decimal64 exact addition, subtraction, banker's rounding & penny-exact split" {
        let d: Decimal64 = Decimal64.from_parts(units: 12, frac_ticks: 3456)
        let d2: Decimal64 = Decimal64.from_parts(units: 0, frac_ticks: 6544)
        let d_sum: Decimal64 = d + d2
        let s: i64 = try Decimal64.add(d.raw_ticks(), 6544)
        let diff: i64 = try Decimal64.sub(s, 10_000)
        // Banker's rounding (half_even): 1.5 ticks -> 2 (odd tie rounds up), 2.5 -> 2 (even tie stays)
        let tie_odd: u32 = Decimal64.mul_bps_half_even(3, bps: 5_000)
        let tie_even: u32 = Decimal64.mul_bps_half_even(5, bps: 5_000)
        let floored: u32 = Decimal64.mul_bps_floor(5, bps: 5_000)
        let q: u32 = Decimal64.split_share(100_00, parts: 3)
        let r: u32 = Decimal64.split_remainder(100_00, parts: 3)
        Decimal64.scale() == 10_000
            && s == 130_000
            && d_sum == 13
            && (d_sum - d2) == d
            && d.hash_u64() == 123_456
            && d2 < d && d > d2 && d != d2
            && diff == 120_000
            && tie_odd == 2
            && tie_even == 2
            && floored == 2
            && q * 3 + r == 100_00
    }

    test "LedgerPair transfer strictly conserves total balance across accounts" {
        var pair: LedgerPair = LedgerPair.create(from_balance: 500_0000, to_balance: 250_0000)
        let total: u64 = pair.transfer_conserved(amount: 125_0000)
        total == 750_0000 && pair.from_balance == 375_0000 && pair.to_balance == 375_0000
    }
}
