/// ```al
/// let a = Decimal64(units: 12, fracTicks: 3456)
/// let b = Decimal64(units: 0, fracTicks: 6544)
/// let s: Decimal64 = a + b
/// expect(s.rawTicks == 130_000)
/// ```
proven mod al.std.math.decimal

use al.std.core.literals
use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Rounding discipline for exact base-10 financial arithmetic (ISO 20022 / IEEE 754-2008).
pub enum RoundingMode {
    case floor
    case ceil
    case halfUp
    case halfEven
}

/// Typed financial arithmetic failure mode (zero-cost register return, zero float NaN/Inf).
pub enum FinanceError: Error, Sendable {
    case overflow
    case insufficientFunds
    case invalidDivisor
    case invalidBasisPoints

    /// Numeric `Error` code (`1..4`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .overflow { 1 } case .insufficientFunds { 2 }
            case .invalidDivisor { 3 } case .invalidBasisPoints { 4 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .overflow { "decimal overflow" } case .insufficientFunds { "insufficient funds" }
            case .invalidDivisor { "invalid divisor" } case .invalidBasisPoints { "invalid basis points" }
        }
    }
}

/// Exact base-10 fixed-point financial amount scaled by `10_000` (4 fractional decimal digits:
/// `$1.0000` == `10_000` ticks, `$0.01` == `100` ticks). Zero IEEE-754 binary rounding error.
pub struct Decimal64: Comparable, Hashable, TextOutputStreamable, ExpressibleByIntegerLiteral, Sendable {
    let ticks: i64

    /// Initializes [[Decimal64]] directly from a whole currency unit literal (`let d: Decimal64 = 12`).
    ///
    /// @req(FIN-001)
    pub init(integerLiteral units: i64)
    spec {
        effects no_alloc, no_recursion
        requires units >= -100_000_000_000 && units <= 100_000_000_000
        ensures result.ticks == units * 10_000
    } { Decimal64(ticks: units * 10_000) }

    /// Feeds `ticks` into `hasher` (`Hashable`).
    ///
    /// @req(FIN-001)
    pub fun hash(into hasher: inout Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.ticks) }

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
        ensures result.ticks == self.ticks + other.ticks
    } { Decimal64(ticks: self.ticks + other.ticks) }

    /// Exact checked subtraction operator (`a - b`).
    ///
    /// @req(FIN-002)
    pub operator fun -(self, _ other: Decimal64) -> Decimal64
    spec {
        effects no_alloc, no_recursion
        requires self.ticks >= -1_000_000_000_000_000 && self.ticks <= 1_000_000_000_000_000
        requires other.ticks >= -1_000_000_000_000_000 && other.ticks <= 1_000_000_000_000_000
        ensures result.ticks == self.ticks - other.ticks
    } { Decimal64(ticks: self.ticks - other.ticks) }

    /// Decimal scale factor (`10_000` ticks per whole currency unit).
    ///
    /// @req(FIN-001)
    pub static fun scale() -> i64
    spec {
        effects no_alloc, no_recursion
        ensures result == 10_000
    } { 10_000 }

    /// Constructs a [[Decimal64]] from whole units and fractional ticks (`0..9_999`).
    ///
    /// @req(FIN-001)
    pub init(units: i64, fracTicks: i64)
    spec {
        effects no_alloc, no_recursion
        requires units >= -100_000_000_000 && units <= 100_000_000_000
        requires fracTicks >= 0 && fracTicks < 10_000
        ensures result.ticks == units * 10_000 + fracTicks
    } {
        Decimal64(ticks: units * 10_000 + fracTicks)
    }

    /// Returns the raw scaled integer tick value.
    ///
    /// @req(FIN-001)
    pub var rawTicks: i64 spec { effects no_alloc, no_recursion; ensures result == self.ticks } { self.ticks }

    /// Exact checked addition; throws `FinanceError.overflow` instead of wrapping.
    ///
    /// @req(FIN-002)
    pub static fun add(_ a: i64, _ b: i64) throws(FinanceError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires a >= -1_000_000_000_000_000 && a <= 1_000_000_000_000_000
        requires b >= -1_000_000_000_000_000 && b <= 1_000_000_000_000_000
        ensures result == a + b
    } {
        if a > 1_000_000_000_000_000 || a < -1_000_000_000_000_000 {
            throw .overflow
        }
        if b > 1_000_000_000_000_000 || b < -1_000_000_000_000_000 {
            throw .overflow
        }
        a + b
    }

    /// Exact checked subtraction; throws `FinanceError.overflow` on out-of-range inputs.
    ///
    /// @req(FIN-002)
    pub static fun sub(_ a: i64, _ b: i64) throws(FinanceError) -> i64
    spec {
        effects no_alloc, no_recursion
        requires a >= -1_000_000_000_000_000 && a <= 1_000_000_000_000_000
        requires b >= -1_000_000_000_000_000 && b <= 1_000_000_000_000_000
        ensures result == a - b
    } {
        if a > 1_000_000_000_000_000 || a < -1_000_000_000_000_000 {
            throw .overflow
        }
        if b > 1_000_000_000_000_000 || b < -1_000_000_000_000_000 {
            throw .overflow
        }
        a - b
    }

    /// Applies a basis-point rate (`bps` in `0..10_000`, where `100 bps == 1.00%`) using
    /// exact banker's rounding (`half_even`: ties round to the nearest even tick).
    ///
    /// @req(FIN-003)
    pub static fun multiplyBasisPointsHalfEven(_ amountTicks: u32, bps: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires amountTicks <= 200_000
        requires bps <= 10_000
    } {
        let prod: u32 = amountTicks * bps
        let q: u32 = prod / 10_000
        let rem: u32 = prod % 10_000
        if rem > 5_000 {
            return q +% 1
        }
        if rem == 5_000 && (q & 1) == 1 {
            return q +% 1
        }
        q
    }

    /// Applies a basis-point rate (`bps` in `0..10_000`) using exact floor rounding.
    ///
    /// @req(FIN-003)
    pub static fun multiplyBasisPointsFloor(_ amountTicks: u32, bps: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires amountTicks <= 200_000
        requires bps <= 10_000
    } {
        (amountTicks * bps) / 10_000
    }

    /// Penny-exact allocation share when splitting `total_ticks` across `parts` recipients;
    /// returns the base share (`total_ticks / parts`).
    ///
    /// @req(FIN-004)
    pub static fun splitShare(_ totalTicks: u32, parts: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires parts >= 1 && parts <= 1_000
        requires totalTicks <= 1_000_000
        ensures result <= totalTicks
    } {
        totalTicks / parts
    }

    /// Penny-exact remainder (`total_ticks % parts`) guaranteed strictly less than `parts`.
    ///
    /// @req(FIN-004)
    pub static fun splitRemainder(_ totalTicks: u32, parts: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires parts >= 1 && parts <= 1_000
        requires totalTicks <= 1_000_000
        ensures result < parts
    } {
        totalTicks % parts
    }

    /// `TextOutputStreamable`: formats exact base-10 fixed-point value (`[-]whole.dddd`, 4 fractional digits, 0 heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let neg: bool = self.ticks < 0
        let zero: u64 = 0
        let mag: u64 = neg ? (zero -% (self.ticks as u64)) : (self.ticks as u64)
        let whole: u64 = mag / 10_000
        let frac: u64 = mag % 10_000
        var wBuf = Span<u8>(stack: 24)
        let wLen: usize = TextFormatBuf.formatU64(whole, into: &wBuf)
        var fBuf = Span<u8>(stack: 5)
        fBuf[0] = '.'
        fBuf[1] = '0' +% (((frac / 1000) % 10) as u8)
        fBuf[2] = '0' +% (((frac / 100) % 10) as u8)
        fBuf[3] = '0' +% (((frac / 10) % 10) as u8)
        fBuf[4] = '0' +% ((frac % 10) as u8)
        if neg { guard out.write(text: b"-") else { return false } }
        out.write(text: wBuf[0..wLen]) && out.write(text: fBuf)
    }

    /// Formats exact base-10 fixed-point value (`[-]whole.dddd`) into an owned `String` (inline SSO for `<= 16 B`).
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// Double-entry accounting ledger pair with statically proven value conservation.
pub struct LedgerPair: Sendable {
    var fromBalance: u64
    var toBalance: u64

    /// Creates a two-account ledger snapshot.
    ///
    /// @req(FIN-005)
    pub init(fromBalance: u64, toBalance: u64)
    spec {
        effects no_alloc, no_recursion
        ensures result.fromBalance == fromBalance
        ensures result.toBalance == toBalance
    } {
        LedgerPair(fromBalance: fromBalance, toBalance: toBalance)
    }

    /// Transfers `amount` from `from_balance` to `to_balance`, returning total conserved funds.
    ///
    /// @req(FIN-005)
    pub mutating fun transferConserved(amount: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires amount <= self.fromBalance
        requires self.fromBalance <= 1_000_000_000_000
        requires self.toBalance <= 1_000_000_000_000
        ensures result == self.fromBalance + self.toBalance
    } {
        self.fromBalance -= amount
        self.toBalance += amount
        self.fromBalance + self.toBalance
    }
}

suite "Exact Financial Decimal64 & Double-Entry Ledger Conservation" {
    throws test "Decimal64 exact addition, subtraction, banker's rounding & penny-exact split" {
        let d = Decimal64(units: 12, fracTicks: 3456)
        let d2 = Decimal64(units: 0, fracTicks: 6544)
        let decimalSum: Decimal64 = d + d2
        let s: i64 = try Decimal64.add(d.rawTicks, 6544)
        let diff: i64 = try Decimal64.sub(s, 10_000)
        // Banker's rounding (half_even): 1.5 ticks -> 2 (odd tie rounds up), 2.5 -> 2 (even tie stays)
        let tieOdd: u32 = Decimal64.multiplyBasisPointsHalfEven(3, bps: 5_000)
        let tieEven: u32 = Decimal64.multiplyBasisPointsHalfEven(5, bps: 5_000)
        let floored: u32 = Decimal64.multiplyBasisPointsFloor(5, bps: 5_000)
        let q: u32 = Decimal64.splitShare(100_00, parts: 3)
        let r: u32 = Decimal64.splitRemainder(100_00, parts: 3)
        var hd1 = Hasher(k0: 7, k1: 9)
        d.hash(into: &hd1)
        var hd2 = Hasher(k0: 7, k1: 9)
        d.hash(into: &hd2)
        expect(Decimal64.scale() == 10_000)
        expect(s == 130_000)
        expect(decimalSum == 13)
        expect((decimalSum - d2) == d)
        expect(hd1.finalize() == hd2.finalize())
        expect(d2 < d)
        expect(d > d2)
        expect(d != d2)
        expect(diff == 120_000)
        expect(tieOdd == 2)
        expect(tieEven == 2)
        expect(floored == 2)
        expect(q * 3 + r == 100_00)
    }

    test "LedgerPair transfer strictly conserves total balance across accounts" {
        var pair = LedgerPair(fromBalance: 500_0000, toBalance: 250_0000)
        let total: u64 = pair.transferConserved(amount: 125_0000)
        expect(total == 750_0000)
        expect(pair.fromBalance == 375_0000)
        expect(pair.toBalance == 375_0000)
    }
}
