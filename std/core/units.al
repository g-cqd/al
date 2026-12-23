/// ```al
/// let m: Meters = 1200
/// let total: Meters = m + 300
/// expect(total.toMillimeters().raw() == 1_500_000)
/// ```
proven mod al.std.core.units

use al.std.core.literals
use al.std.core.ops

/// Ada/SPARK-style type-safe physical & constrained domain units (`Meters`, `Millimeters`,
/// `Microseconds`, `BasisPoints`, `PortNumber`) preventing dimensional mixups at compile time
/// while feeding exact range invariants directly into `FormalSAT`.

/// Distance in whole millimeters (`0..1_000_000_000` mm = 1,000 km).
pub struct Millimeters: Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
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

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(AVIONICS-001)
    pub operator fun ==(self, _ other: Millimeters) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value == other.value)
    } { self.value == other.value }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// @req(AVIONICS-001)
    pub operator fun <(self, _ other: Millimeters) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Feeds `value` into `hasher` (`Hashable`).
    /// @req(AVIONICS-001)
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.value) }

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

    /// Returns raw millimeters.
    ///
    /// @req(AVIONICS-001)
    pub fun raw() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == self.value
    } { self.value }
}

/// Altitude / distance in whole meters (`0..1_000_000` m = 1,000 km).
pub struct Meters: Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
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

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(AVIONICS-001)
    pub operator fun ==(self, _ other: Meters) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value == other.value)
    } { self.value == other.value }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// @req(AVIONICS-001)
    pub operator fun <(self, _ other: Meters) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Feeds `value` into `hasher` (`Hashable`).
    /// @req(AVIONICS-001)
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.value) }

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
}

/// Duration in whole microseconds (`0..86_400_000_000` = 24h bounded mission window).
pub struct Microseconds: Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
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

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(AVIONICS-002)
    pub operator fun ==(self, _ other: Microseconds) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value == other.value)
    } { self.value == other.value }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// @req(AVIONICS-002)
    pub operator fun <(self, _ other: Microseconds) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Feeds `value` into `hasher` (`Hashable`).
    /// @req(AVIONICS-002)
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.value) }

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
}

/// Constrained financial / telemetry ratio in basis points (`0..10_000`, `100 bps == 1%`).
pub struct BasisPoints: Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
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

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(AVIONICS-003)
    pub operator fun ==(self, _ other: BasisPoints) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value == other.value)
    } { self.value == other.value }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// @req(AVIONICS-003)
    pub operator fun <(self, _ other: BasisPoints) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Feeds `value` into `hasher` (`Hashable`).
    /// @req(AVIONICS-003)
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.value) }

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
    pub fun complement() -> u16
    spec {
        effects no_alloc, no_recursion
        requires self.value <= 10_000
        ensures result + self.value == 10_000
    } {
        10_000 - self.value
    }
}

/// Non-zero TCP/UDP port number (`1..65_535`).
pub struct PortNumber: Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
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

    /// Value equality (`a == b`, derived `a != b`).
    /// @req(AVIONICS-004)
    pub operator fun ==(self, _ other: PortNumber) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value == other.value)
    } { self.value == other.value }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    /// @req(AVIONICS-004)
    pub operator fun <(self, _ other: PortNumber) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.value < other.value)
    } { self.value < other.value }

    /// Feeds `value` into `hasher` (`Hashable`).
    /// @req(AVIONICS-004)
    pub fun hash(into hasher: mut Hasher)
    spec { effects no_alloc, no_recursion } { hasher.combine(self.value) }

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

    /// Returns `true` for IANA privileged ports (`1..1023`).
    ///
    /// @req(AVIONICS-004)
    pub fun isPrivileged() -> bool
    spec {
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
        expect(bps.complement() == 7500)
        expect(PortNumber.isValid(443))
        expect(!PortNumber.isValid(0))
        expect(p443.isPrivileged())
        expect(!p8080.isPrivileged())
        expect(p443 < p8080)
    }
}
