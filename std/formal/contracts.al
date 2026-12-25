/// `al.std.formal.contracts` — Zero-runtime-cost refinement types and capability-gated proof witnesses
/// (`proven`, `no_alloc`, `no_recursion`), providing `Contracts` (`Refined`, `ContractWitness`, `Snapshot`) parity.
///
/// ```al
/// let port: RefinedRangeU64 = RefinedRangeU64.validate(443, minVal: 1, maxVal: 65_535)
/// let bad: RefinedRangeU64 = RefinedRangeU64.validate(70_000, minVal: 1, maxVal: 65_535)
/// expect(port.ok && port.value == 443 && !bad.ok)
/// ```
proven mod al.std.formal.contracts

/// Capability-gated witness minting proof that a predicate identified by `claimTag` holds for `subjectHash`.
/// Can only be produced through `ContractWitness.certify` once the caller's check succeeds (`valid == true`).
pub struct ContractWitness: Sendable {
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
}

/// Value-semantic bounded `u64` refinement type carrying compile-time invariant `minVal <= value <= maxVal`.
pub struct RefinedRangeU64: Sendable {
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
}

/// Value-semantic non-zero `u64` divisor witness (`value >= 1`), preventing division-by-zero traps.
pub struct NonZeroU64: Sendable {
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

    /// Canonical `std/` constructor alias for `make(_:)`.
    pub static fun create(_ raw: u64) -> NonZeroU64
    spec {
        effects no_alloc, no_recursion
        ensures result.ok == (raw > 0) && result.value >= 1
    } {
        NonZeroU64.make(raw)
    }
}

/// Pre-state snapshot value (`@Snapshot` / `old(...)` parity) for explicit postcondition assertions.
pub struct SnapshotU64: Sendable {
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
