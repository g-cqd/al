/// ```al
/// let m: Meters = 1200
/// let total: Meters = m + 300
/// expect(total.toMillimeters().raw == 1_500_000)
/// ```
proven mod al.std.core.units

use al.std.core.literals
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Ada/SPARK-style type-safe physical & constrained domain units (`Meters`, `Millimeters`,
/// `Microseconds`, `BasisPoints`, `PortNumber`) preventing dimensional mixups at compile time
/// while feeding exact range invariants directly into `FormalSAT`.

/// Distance in whole millimeters (`0..1_000_000_000` mm = 1,000 km).
pub struct Millimeters: Equatable, Comparable, Hashable, ExpressibleByIntegerLiteral, TextOutputStreamable, Sendable {
    let value: u64

    invariant { self.value <= 1_000_000_000 }

    /// Initializes [[Millimeters]] directly from a non-negative integer literal (`let d: Millimeters = 500`).
    /// @req(AVIONICS-001)
    pub init(integerLiteral raw: i64)
    spec {
        effects no_alloc, no_recursion
        requires raw >= 0 && raw <= 1_000_000_000
        ensures result.value == raw as u64
    } {
        Millimeters(value: raw as u64)
    }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized.
    /// @req(AVIONICS-001)
    pub operator fun <(self, _ other: Millimeters) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Canonical zero distance (`0 mm`).
    pub static let zero: Millimeters = Millimeters(value: 0)

    /// `true` iff this distance is zero.
    pub var isZero: bool { self.value == 0 }

    /// Constructs a range-checked [[Millimeters]] quantity.
    ///
    /// @req(AVIONICS-001)
    pub init(_ mm: u64)
    spec {
        effects no_alloc, no_recursion
        requires mm <= 1_000_000_000
        ensures result.value == mm
    } {
        Millimeters(value: mm)
    }

    /// Raw millimeters.
    ///
    /// @req(AVIONICS-001)
    pub var raw: u64 spec {
        effects no_alloc, no_recursion
        ensures result == self.value
    } { self.value }

    /// `TextOutputStreamable`: writes `"<value> mm"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, self.value) && TextStreamFmt.writeText(to: &stream, b" mm")
    }

    /// Formats `"<value> mm"` into a 100% inline SSO `String` (`<= 13 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Altitude / distance in whole meters (`0..1_000_000` m = 1,000 km).
pub struct Meters: Equatable, Comparable, Hashable, ExpressibleByIntegerLiteral, TextOutputStreamable, Sendable {
    let value: u64

    /// Initializes [[Meters]] directly from a non-negative integer literal (`let alt: Meters = 250`).
    /// @req(AVIONICS-001)
    pub init(integerLiteral raw: i64)
    spec {
        effects no_alloc, no_recursion
        requires raw >= 0 && raw <= 1_000_000
        ensures result.value == raw as u64
    } {
        Meters(value: raw as u64)
    }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized.
    /// @req(AVIONICS-001)
    pub operator fun <(self, _ other: Meters) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Canonical zero distance (`0 m`).
    pub static let zero: Meters = Meters(value: 0)

    /// `true` iff this distance is zero.
    pub var isZero: bool { self.value == 0 }

    /// Checked addition operator (`a + b`).
    ///
    /// @req(AVIONICS-002)
    pub operator fun +(self, _ other: Meters) -> Meters
    spec {
        effects no_alloc, no_recursion
        requires self.value <= 500_000 && other.value <= 500_000
        ensures result.value == self.value + other.value
    } { Meters(value: self.value + other.value) }

    /// Constructs a range-checked [[Meters]] quantity.
    ///
    /// @req(AVIONICS-001)
    pub init(_ m: u64)
    spec {
        effects no_alloc, no_recursion
        requires m <= 1_000_000
        ensures result.value == m
    } {
        Meters(value: m)
    }

    /// Exact zero-loss conversion from [[Meters]] to [[Millimeters]] (`m * 1000`).
    ///
    /// @req(AVIONICS-001)
    pub fun toMillimeters() -> Millimeters
    spec {
        effects no_alloc, no_recursion
        requires self.value <= 1_000_000
        ensures result.value == self.value * 1_000
    } {
        Millimeters(self.value * 1_000)
    }

    /// Checked addition of two [[Meters]] quantities (cannot accidentally add [[Microseconds]]).
    ///
    /// @req(AVIONICS-002)
    pub fun plus(_ other: Meters) -> Meters
    spec {
        effects no_alloc, no_recursion
        requires self.value <= 500_000 && other.value <= 500_000
        ensures result.value == self.value + other.value
    } {
        Meters(value: self.value + other.value)
    }

    /// `TextOutputStreamable`: writes `"<value> m"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, self.value) && TextStreamFmt.writeText(to: &stream, b" m")
    }

    /// Formats `"<value> m"` into a 100% inline SSO `String` (`<= 9 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Duration in whole microseconds (`0..86_400_000_000` = 24h bounded mission window).
pub struct Microseconds: Equatable, Comparable, Hashable, ExpressibleByIntegerLiteral, TextOutputStreamable, Sendable {
    let value: u64

    /// Initializes [[Microseconds]] directly from a non-negative integer literal (`let us: Microseconds = 5_000`).
    /// @req(AVIONICS-002)
    pub init(integerLiteral raw: i64)
    spec {
        effects no_alloc, no_recursion
        requires raw >= 0 && raw <= 86_400_000_000
        ensures result.value == raw as u64
    } {
        Microseconds(value: raw as u64)
    }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized.
    /// @req(AVIONICS-002)
    pub operator fun <(self, _ other: Microseconds) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Canonical zero duration (`0 us`).
    pub static let zero: Microseconds = Microseconds(value: 0)

    /// `true` iff this duration is zero.
    pub var isZero: bool { self.value == 0 }

    /// Constructs a [[Microseconds]] duration.
    ///
    /// @req(AVIONICS-002)
    pub init(_ us: u64)
    spec {
        effects no_alloc, no_recursion
        requires us <= 86_400_000_000
        ensures result.value == us
    } {
        Microseconds(value: us)
    }

    /// Converts whole milliseconds to [[Microseconds]] without overflow.
    ///
    /// @req(AVIONICS-002)
    pub init(milliseconds ms: u64)
    spec {
        effects no_alloc, no_recursion
        requires ms <= 86_400_000
        ensures result.value == ms * 1_000
    } {
        Microseconds(value: ms * 1_000)
    }

    /// `TextOutputStreamable`: writes `"<value> us"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, self.value) && TextStreamFmt.writeText(to: &stream, b" us")
    }

    /// Formats `"<value> us"` into a 100% inline SSO `String` (`<= 14 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Constrained financial / telemetry ratio in basis points (`0..10_000`, `100 bps == 1%`).
pub struct BasisPoints: Equatable, Comparable, Hashable, ExpressibleByIntegerLiteral, TextOutputStreamable, Sendable {
    let value: u16

    invariant { self.value <= 10_000 }

    /// Initializes [[BasisPoints]] directly from a bounded integer literal (`let fee: BasisPoints = 2500`).
    /// @req(AVIONICS-003)
    pub init(integerLiteral raw: i64)
    spec {
        effects no_alloc, no_recursion
        requires raw >= 0 && raw <= 10_000
        ensures result.value == raw as u16
    } {
        BasisPoints(value: raw as u16)
    }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized.
    /// @req(AVIONICS-003)
    pub operator fun <(self, _ other: BasisPoints) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Canonical `0%` (`0 bps`).
    pub static let zero: BasisPoints = BasisPoints(value: 0)

    /// Canonical `100%` (`10_000 bps`).
    pub static let full: BasisPoints = BasisPoints(value: 10_000)

    /// `true` iff this ratio is zero.
    pub var isZero: bool { self.value == 0 }

    /// Clamps any raw `u16` into the valid `[0, 10_000]` basis-point range.
    ///
    /// @req(AVIONICS-003)
    pub static fun clamped(_ raw: u16) -> BasisPoints
    spec {
        effects no_alloc, no_recursion
        ensures result.value <= 10_000
    } {
        BasisPoints(value: raw > 10_000 ? 10_000 : raw)
    }

    /// Complement (`10_000 - self.value`) guaranteed never to underflow.
    ///
    /// @req(AVIONICS-003)
    pub var complement: u16 spec {
        effects no_alloc, no_recursion
        requires self.value <= 10_000
        ensures result + self.value == 10_000
    } {
        10_000 - self.value
    }

    /// `TextOutputStreamable`: writes `"<value> bps"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, self.value as u64) && TextStreamFmt.writeText(to: &stream, b" bps")
    }

    /// Formats `"<value> bps"` into a 100% inline SSO `String` (`<= 9 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Non-zero TCP/UDP port number (`1..65_535`).
pub struct PortNumber: Equatable, Comparable, Hashable, ExpressibleByIntegerLiteral, TextOutputStreamable, Sendable {
    let value: u16

    invariant { self.value >= 1 }

    /// Initializes [[PortNumber]] directly from a valid port literal (`let https: PortNumber = 443`).
    /// @req(AVIONICS-004)
    pub init(integerLiteral raw: i64)
    spec {
        effects no_alloc, no_recursion
        requires raw >= 1 && raw <= 65_535
        ensures result.value == raw as u16
    } {
        PortNumber(value: raw as u16)
    }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// `Equatable` (`==`) and `Hashable` (`hash(into:)`) are compiler-synthesized.
    /// @req(AVIONICS-004)
    pub operator fun <(self, _ other: PortNumber) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Canonical HTTP port (`80`).
    pub static let http: PortNumber = PortNumber(value: 80)

    /// Canonical HTTPS port (`443`).
    pub static let https: PortNumber = PortNumber(value: 443)

    /// Returns `true` if `port` is a valid non-zero transport port (`>= 1`).
    ///
    /// @req(AVIONICS-004)
    pub static fun isValid(_ port: u16) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (port >= 1)
    } {
        port >= 1
    }

    /// `true` for IANA privileged ports (`1..1023`).
    ///
    /// @req(AVIONICS-004)
    pub var isPrivileged: bool spec {
        effects no_alloc, no_recursion
        requires self.value >= 1
        ensures result == (self.value < 1024)
    } {
        self.value < 1024
    }

    /// Constructs a non-zero [[PortNumber]].
    ///
    /// @req(AVIONICS-004)
    pub init(_ port: u16)
    spec {
        effects no_alloc, no_recursion
        requires port >= 1
        ensures result.value == port
    } {
        PortNumber(value: port)
    }

    /// `TextOutputStreamable`: writes `"<port>"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, self.value as u64)
    }

    /// Formats `"<port>"` into a 100% inline SSO `String` (`<= 5 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

suite "Constrained Scalar Domains & Dimensional Physical Units" {
    test "Meters, Millimeters, Microseconds, BasisPoints & PortNumber enforce exact invariants" {
        let alt1: Meters = 1200
        let sum: Meters = alt1 + 300
        let mm: Millimeters = sum.toMillimeters()
        let us1: Microseconds = 5_000
        let us2 = Microseconds(milliseconds: 5)
        let bps: BasisPoints = 2500
        let p443: PortNumber = 443
        let p8080: PortNumber = 8080
        expect(mm == 1_500_000)
        expect(us1 == us2)
        expect(bps.complement == 7500)
        expect(PortNumber.isValid(443))
        expect(!PortNumber.isValid(0))
        let httpsPort: PortNumber = .https
        let httpPort: PortNumber = .http
        let zeroM: Meters = .zero
        let zeroBps: BasisPoints = .zero
        let fullBps: BasisPoints = .full
        expect(p443.isPrivileged)
        expect(!p8080.isPrivileged)
        expect(p443 < p8080 && p443 == httpsPort && httpPort == 80)
        expect(zeroM.isZero && zeroBps.isZero && fullBps.complement == 0)
        var hu1 = Hasher(k0: 1, k1: 2)
        var hu2 = Hasher(k0: 1, k1: 2)
        p443.hash(into: &hu1)
        httpsPort.hash(into: &hu2)
        expect(hu1.finalize() == hu2.finalize())
    }
}
