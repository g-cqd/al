/// `al.std.formal.contracts` — Zero-runtime-cost refinement types and capability-gated proof witnesses
/// (`proven`, `no_alloc`, `no_recursion`), providing `Contracts` (`Refined`, `ContractWitness`, `Snapshot`) parity.
///
/// ```al
/// let port: RefinedRangeU64 = RefinedRangeU64.validate(443, minVal: 1, maxVal: 65_535)
/// let bad: RefinedRangeU64 = RefinedRangeU64.validate(70_000, minVal: 1, maxVal: 65_535)
/// expect(port.ok && port.value == 443 && !bad.ok)
/// ```
proven mod al.std.formal.contracts

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Capability-gated witness minting proof that a predicate identified by `claimTag` holds for `subjectHash`.
/// Can only be produced through `ContractWitness.certify` once the caller's check succeeds (`valid == true`).
pub struct ContractWitness: TextOutputStreamable, Sendable {
    /// Caller-defined claim domain identifier (e.g., `1 = nonEmpty`, `2 = sorted`, `3 = inRange`).
    pub let claimTag: u32
    /// Digest or identity of the subject value/slice certified.
    pub let subjectHash: u64
    /// `true` iff the predicate was checked and satisfied at mint time.
    pub let valid: bool

    /// Mints a `ContractWitness` iff `predicateHolds` is `true` (fails closed with `valid: false` otherwise).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun certify(claimTag: u32, subjectHash: u64, predicateHolds: bool) -> ContractWitness
    spec {
        effects no_alloc, no_recursion
        ensures result.valid == predicateHolds && result.claimTag == claimTag
    } {
        ContractWitness(claimTag: claimTag, subjectHash: subjectHash, valid: predicateHolds)
    }

    /// `TextOutputStreamable`: streams `"ContractWitness(tag=<t>, hash=0x<hex>, valid=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ContractWitness(tag=")
            && TextStreamFmt.writeU64(to: &out, self.claimTag as u64)
            && TextStreamFmt.writeText(to: &out, b", hash=0x")
            && TextStreamFmt.writeHex(to: &out, self.subjectHash)
            && TextStreamFmt.writeText(to: &out, self.valid ? b", valid=true)" : b", valid=false)")
    }

    /// Formats this witness into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Value-semantic bounded `u64` refinement type carrying compile-time invariant `minVal <= value <= maxVal`.
pub struct RefinedRangeU64: TextOutputStreamable, Sendable {
    /// Certified value guaranteed to lie in `[minVal, maxVal]`.
    pub let value: u64
    /// Inclusive lower bound.
    pub let minVal: u64
    /// Inclusive upper bound.
    pub let maxVal: u64
    /// `true` iff the input satisfied `[minVal, maxVal]` without clamping.
    pub let ok: bool

    /// Validates `raw` against `[minVal, maxVal]`. When valid, returns `ok: true` with exact `raw`;
    /// otherwise fails closed with `ok: false` and `value: minVal`.
    pub static fun validate(_ raw: u64, minVal: u64, maxVal: u64) -> RefinedRangeU64
    spec {
        effects no_alloc, no_recursion
        requires minVal <= maxVal
        ensures result.ok == (raw >= minVal && raw <= maxVal)
        ensures result.value >= minVal && result.value <= maxVal
    } {
        if raw >= minVal && raw <= maxVal {
            return RefinedRangeU64(value: raw, minVal: minVal, maxVal: maxVal, ok: true)
        }
        RefinedRangeU64(value: minVal, minVal: minVal, maxVal: maxVal, ok: false)
    }

    /// `TextOutputStreamable`: streams `"RefinedRangeU64(value=<v>, min=<lo>, max=<hi>, ok=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"RefinedRangeU64(value=")
            && TextStreamFmt.writeU64(to: &out, self.value)
            && TextStreamFmt.writeText(to: &out, b", min=")
            && TextStreamFmt.writeU64(to: &out, self.minVal)
            && TextStreamFmt.writeText(to: &out, b", max=")
            && TextStreamFmt.writeU64(to: &out, self.maxVal)
            && TextStreamFmt.writeText(to: &out, self.ok ? b", ok=true)" : b", ok=false)")
    }

    /// Formats this refined range into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 72)
        _ = self.write(to: &s)
        s
    }
}

/// Value-semantic non-zero `u64` divisor witness (`value >= 1`), preventing division-by-zero traps.
pub struct NonZeroU64: TextOutputStreamable, Sendable {
    /// Divisor value (`>= 1` when `ok == true`, `1` fallback when `ok == false`).
    pub let value: u64
    /// `true` iff the original input was strictly greater than zero.
    pub let ok: bool

    /// Constructs a `NonZeroU64` refinement from `raw`, failing closed with `ok: false` when `raw == 0`.
    pub static fun make(_ raw: u64) -> NonZeroU64
    spec {
        effects no_alloc, no_recursion
        ensures result.ok == (raw > 0) && result.value >= 1
    } {
        if raw > 0 {
            return NonZeroU64(value: raw, ok: true)
        }
        NonZeroU64(value: 1, ok: false)
    }

    /// Canonical overloaded `init` constructor (`ok == (raw > 0)`).
    pub init(_ raw: u64)
    spec {
        effects no_alloc, no_recursion
        ensures result.ok == (raw > 0) && result.value >= 1
    } {
        NonZeroU64.make(raw)
    }

    /// `TextOutputStreamable`: streams `"NonZeroU64(value=<v>, ok=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"NonZeroU64(value=")
            && TextStreamFmt.writeU64(to: &out, self.value)
            && TextStreamFmt.writeText(to: &out, self.ok ? b", ok=true)" : b", ok=false)")
    }

    /// Formats this non-zero divisor into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// Pre-state snapshot value (`@Snapshot` / `old(...)` parity) for explicit postcondition assertions.
pub struct SnapshotU64: TextOutputStreamable, Sendable {
    /// Captured pre-state value.
    pub let before: u64

    /// Captures `value` prior to mutation.
    pub static fun capture(_ value: u64) -> SnapshotU64
    spec {
        effects no_alloc, no_recursion
        ensures result.before == value
    } {
        SnapshotU64(before: value)
    }

    /// Returns `true` when `after` strictly increased relative to `before`.
    pub fun increased(_ after: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (after > self.before)
    } {
        after > self.before
    }

    /// Returns `true` when `after == before +% delta`.
    pub fun advancedBy(_ after: u64, delta: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        after == self.before +% delta
    }

    /// `TextOutputStreamable`: streams `"SnapshotU64(before=<b>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"SnapshotU64(before=")
            && TextStreamFmt.writeU64(to: &out, self.before)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this snapshot into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

#assert(reflect.sizeOf(ContractWitness) == 24)
#assert(reflect.alignOf(ContractWitness) == 8)
#assert(reflect.hasField(ContractWitness, "valid"))
#assert(reflect.isValueType(ContractWitness))
#assert(!reflect.isLinear(ContractWitness))
#assert(reflect.sizeOf(RefinedRangeU64) == 32)
#assert(reflect.hasField(RefinedRangeU64, "ok"))
#assert(reflect.isValueType(RefinedRangeU64))
#assert(reflect.sizeOf(NonZeroU64) == 16)
#assert(reflect.hasField(NonZeroU64, "value"))
#assert(reflect.isValueType(NonZeroU64))
#assert(reflect.sizeOf(SnapshotU64) == 8)
#assert(reflect.isValueType(SnapshotU64))

suite "al.std.formal.contracts — ContractWitness, RefinedRangeU64, NonZeroU64 & SnapshotU64" {
    test "validates bounded refinements, non-zero divisors, witnesses & pre-state snapshots" {
        let portOk: RefinedRangeU64 = RefinedRangeU64.validate(443, minVal: 1, maxVal: 65_535)
        let portBad: RefinedRangeU64 = RefinedRangeU64.validate(70_000, minVal: 1, maxVal: 65_535)
        expect(portOk.ok && portOk.value == 443 && !portBad.ok && portBad.value == 1)

        let nzOk: NonZeroU64 = NonZeroU64.make(8)
        let nzZero: NonZeroU64 = NonZeroU64.make(0)
        expect(nzOk.ok && nzOk.value == 8 && !nzZero.ok && nzZero.value == 1)

        let wOk: ContractWitness = ContractWitness.certify(claimTag: 7, subjectHash: 0xCAFE, predicateHolds: true)
        let wNo: ContractWitness = ContractWitness.certify(claimTag: 7, subjectHash: 0xCAFE, predicateHolds: false)
        expect(wOk.valid && !wNo.valid)

        let snap: SnapshotU64 = SnapshotU64.capture(10)
        expect(snap.increased(15) && snap.advancedBy(15, delta: 5) && !snap.increased(10))
    }
}
