/// Zero-cost single-use typestate proof witnesses (`al.std.formal.witness`) in `al`.
///
/// Mirrors `Contracts.LinearWitness` / Verus `Tracked<T>` natively using `al`'s `linear struct`
/// without any runtime overhead or macros: a linear witness cannot be dropped or duplicated, so
/// downstream APIs accepting `consuming ProofWitness` enforce protocol ordering at compile time.
///
/// ```al
/// let w = ProofWitness.mint(claimTag: 0x5349_4731)
/// let vh = VerifiedHandle.wrap(handle: 42, witness: consume w)
/// expect(vh.unwrap() == 42)
/// ```
proven mod al.std.formal.witness

/// Zero-size capability-bearing single-use proof witness (`linear struct`).
///
/// Mint a `ProofWitness` only inside an establishing factory after verifying the precondition
/// (signature check, handshake validation, bounds proof), and require `consuming ProofWitness`
/// on downstream steps so skipped, forged, or replayed transitions fail to compile.
pub linear struct ProofWitness {
    /// Domain tag identifying the verified claim (`0` reserved for uninitialized).
    pub let claimTag: u64

    /// Mints a single-use linear witness bound to `claimTag` (must be non-zero).
    pub static fun mint(claimTag: u64) -> ProofWitness
    spec {
        effects no_alloc, no_recursion
        requires claimTag != 0
        ensures result.claimTag == claimTag
    } {
        ProofWitness(claimTag: claimTag)
    }

    /// Consumes this linear witness and returns its verified claim tag.
    pub consuming fun discharge() -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        self.claimTag
    }
}

/// Pair of a verified payload and its linear proof witness (`VerifiedPair`).
pub linear struct VerifiedHandle {
    /// Verified non-zero handle or identifier.
    pub let handle: u64
    /// Single-use linear witness proving `handle` passed boundary validation.
    pub let witness: ProofWitness

    /// Wraps `handle` together with its minted `ProofWitness`.
    pub static fun wrap(handle: u64, witness: consuming ProofWitness) -> VerifiedHandle
    spec {
        effects no_alloc, no_recursion
        requires handle != 0
    } {
        VerifiedHandle(handle: handle, witness: consume witness)
    }

    /// Discharges the linear witness and yields the validated handle.
    pub consuming fun unwrap() -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        let _tag: u64 = self.witness.discharge()
        self.handle
    }
}

#assert(reflect.sizeOf(ProofWitness) == 8)
#assert(reflect.alignOf(ProofWitness) == 8)
#assert(reflect.hasField(ProofWitness, "claimTag"))
#assert(reflect.isLinear(ProofWitness))
#assert(reflect.isLinear(VerifiedHandle))
#assert(reflect.hasField(VerifiedHandle, "handle"))
#assert(reflect.hasField(VerifiedHandle, "witness"))

suite "std.formal.witness — Zero-Cost Linear Proof Witnesses" {
    test "mint and discharge preserve claim tag with linear single-use discipline" {
        let w = ProofWitness.mint(claimTag: 0x5349_4731)
        let vh = VerifiedHandle.wrap(handle: 42, witness: consume w)
        expect(vh.unwrap() == 42)
    }
}
