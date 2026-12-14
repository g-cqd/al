internal import Contracts

/// Formally verified type-system, IFC security-lattice, linear-ownership, heap-ownership,
/// concurrency-capture, and static-effect invariants for `AlCheck`.
///
/// Every kernel is verified with `fcheck verify` (`AemiFormal` QF_ABV SMT) and wired directly
/// into `AlType`, `Checker+LinearBranches`, `HeapOwnership`, `Checker+Effects`, and `Checker+Concurrency`.
public enum AlCheckContracts {
    /// Encodes an IFC security label as a 2-bit mask (`bit 0 = secret`, `bit 1 = untrusted`).
    @Pure
    @Proof(.realizes, .smt2("encodeSecurityMask"))
    @Spec(
        ensures: [
            "result >= 0 && result <= 3",
            "((result & 1) != 0) == isSecret",
            "((result & 2) != 0) == isUntrusted"
        ]
    )
    public static func encodeSecurityMask(isSecret: Bool, isUntrusted: Bool) -> UInt8 {
        let s: UInt8 = isSecret ? 1 : 0
        let u: UInt8 = isUntrusted ? 2 : 0
        return s | u
    }

    /// Lattice join `lhs ⊔ rhs` for information-flow security qualifiers (`secret` / `untrusted`).
    /// Proves monotonicity, idempotence, and commutativity: neither confidentiality nor taint can be dropped.
    @Pure
    @Proof(.realizes, .smt2("joinSecurityMask"))
    @Spec(
        requires: ["lhs <= 3", "rhs <= 3"],
        ensures: [
            "result <= 3",
            "result == (lhs | rhs)",
            "implies((lhs & 1) != 0 || (rhs & 1) != 0, (result & 1) != 0)",
            "implies((lhs & 2) != 0 || (rhs & 2) != 0, (result & 2) != 0)"
        ]
    )
    public static func joinSecurityMask(_ lhs: UInt8, _ rhs: UInt8) -> UInt8 {
        lhs | rhs
    }

    /// Non-interference flow relation `source ⊑ target` on 2-bit security masks:
    /// - `secret` values (`bit 0`) can only flow into `secret` destinations;
    /// - `untrusted` values (`bit 1`) can only flow into `untrusted` destinations.
    @Pure
    @Proof(.realizes, .smt2("securityCanFlowTo"))
    @Spec(
        requires: ["source <= 3", "target <= 3"],
        ensures: [
            "result == ((source & ~target) == 0)",
            "implies((source & 1) != 0 && (target & 1) == 0, !result)",
            "implies((source & 2) != 0 && (target & 2) == 0, !result)",
            "implies(source == target, result)"
        ]
    )
    public static func securityCanFlowTo(source: UInt8, target: UInt8) -> Bool {
        (source & ~target) == 0
    }

    /// Endorsement (`reflect.endorse`): clears untrusted integrity taint (`bit 1`) while strictly preserving
    /// confidentiality (`bit 0 = secret`) — endorsing untrusted input must never leak a secret!
    @Pure
    @Proof(.realizes, .smt2("endorseSecurityMask"))
    @Spec(
        requires: ["mask <= 3"],
        ensures: [
            "result <= 1",
            "(result & 2) == 0",
            "(result & 1) == (mask & 1)"
        ]
    )
    public static func endorseSecurityMask(_ mask: UInt8) -> UInt8 {
        mask & 1
    }

    /// Sound integer widening predicate between fixed-width scalar types (`8`, `16`, `32`, `64` bits).
    /// - Signed → unsigned is never lossless (`false`);
    /// - Unsigned → signed requires strictly more target bits (`toBits > fromBits`);
    /// - Same signedness requires `toBits >= fromBits`.
    @Pure
    @Proof(.realizes, .smt2("canWidenIntegerLosslessly"))
    @Spec(
        requires: [
            "fromBits == 8 || fromBits == 16 || fromBits == 32 || fromBits == 64",
            "toBits == 8 || toBits == 16 || toBits == 32 || toBits == 64"
        ],
        ensures: [
            "implies(fromSigned && !toSigned, !result)",
            "implies(!fromSigned && toSigned, result == (toBits > fromBits))",
            "implies(fromSigned == toSigned, result == (toBits >= fromBits))",
            "implies(result, toBits >= fromBits)"
        ]
    )
    public static func canWidenIntegerLosslessly(
        fromBits: Int,
        fromSigned: Bool,
        toBits: Int,
        toSigned: Bool
    ) -> Bool {
        if fromSigned && !toSigned { return false }
        if !fromSigned && toSigned { return toBits > fromBits }
        return toBits >= fromBits
    }

    /// Linear resource exact-once consumption rule:
    /// a `move` or `release` is valid iff the resource is currently live and not yet consumed.
    @Pure
    @Proof(.realizes, .smt2("canConsumeLinear"))
    @Spec(
        ensures: [
            "result == (currentlyLive && !alreadyConsumed)",
            "implies(alreadyConsumed, !result)",
            "implies(!currentlyLive, !result)"
        ]
    )
    public static func canConsumeLinear(currentlyLive: Bool, alreadyConsumed: Bool) -> Bool {
        currentlyLive && !alreadyConsumed
    }

    /// Linear branch join soundness: two falling-through control-flow branches join cleanly iff
    /// they agree on whether a linear binding remains unconsumed.
    @Pure
    @Proof(.realizes, .smt2("linearBranchJoinConsistent"))
    @Spec(
        ensures: [
            "implies(!leftFallsThrough || !rightFallsThrough, result)",
            "implies(leftFallsThrough && rightFallsThrough, result == (leftUnconsumed == rightUnconsumed))"
        ]
    )
    public static func linearBranchJoinConsistent(
        leftFallsThrough: Bool,
        leftUnconsumed: Bool,
        rightFallsThrough: Bool,
        rightUnconsumed: Bool
    ) -> Bool {
        if !leftFallsThrough || !rightFallsThrough { return true }
        return leftUnconsumed == rightUnconsumed
    }

    /// `HeapOwnership` bitmask predicate (`bit 0 = live`, `bit 1 = freed`, `bit 2 = freedInLoop`):
    /// use is safe iff the allocation is strictly live (`stateMask == 1`, no freed bit set).
    @Pure
    @Proof(.realizes, .smt2("heapStateAllowsUse"))
    @Spec(
        requires: ["stateMask >= 0", "stateMask <= 7"],
        ensures: [
            "result == (stateMask == 1)",
            "implies((stateMask & 2) != 0, !result)",
            "implies((stateMask & 4) != 0, !result)"
        ]
    )
    public static func heapStateAllowsUse(_ stateMask: Int) -> Bool {
        stateMask == 1
    }

    /// `HeapOwnership` free soundness: releasing is safe iff the allocation is strictly live
    /// (`stateMask == 1`) and not freed inside a loop deeper than its allocation site.
    @Pure
    @Proof(.realizes, .smt2("heapStateAllowsFree"))
    @Spec(
        requires: ["stateMask >= 0", "stateMask <= 7"],
        ensures: [
            "implies(inDeeperLoop, !result)",
            "implies((stateMask & 2) != 0 || (stateMask & 4) != 0, !result)",
            "implies(stateMask == 1 && !inDeeperLoop, result)"
        ]
    )
    public static func heapStateAllowsFree(_ stateMask: Int, inDeeperLoop: Bool) -> Bool {
        !inDeeperLoop && stateMask == 1
    }

    /// `HeapOwnership` scope-exit leak predicate: a tracked allocation leaks iff bit 0 (`live`) is still set.
    @Pure
    @Proof(.realizes, .smt2("heapStateLeaksOnExit"))
    @Spec(
        requires: ["stateMask >= 0", "stateMask <= 7"],
        ensures: [
            "result == ((stateMask & 1) != 0)",
            "implies(stateMask == 2, !result)"
        ]
    )
    public static func heapStateLeaksOnExit(_ stateMask: Int) -> Bool {
        (stateMask & 1) != 0
    }

    /// Structured concurrency (`async let` / `TaskGroup`) data-race-free capture rule:
    /// forbids capturing mutable locals (`var`), non-owning `Span` views, or unmoved `linear` values.
    @Pure
    @Proof(.realizes, .smt2("canCaptureInConcurrentTask"))
    @Spec(
        ensures: [
            "implies(isMutable, !result)",
            "implies(isSpan, !result)",
            "implies(isLinear, !result)",
            "implies(!isMutable && !isSpan && !isLinear, result)"
        ]
    )
    public static func canCaptureInConcurrentTask(isMutable: Bool, isSpan: Bool, isLinear: Bool) -> Bool {
        !isMutable && !isSpan && !isLinear
    }

    /// Observable struct dirty-mask bit helper (`@observable` enforces `<= 64` fields, zero shift UB).
    @Pure
    @Proof(.realizes, .smt2("observableFieldBit"))
    @Spec(
        requires: ["fieldIndex >= 0", "fieldIndex < 64"],
        ensures: ["result != 0"]
    )
    public static func observableFieldBit(fieldIndex: Int) -> UInt64 {
        UInt64(1) << UInt64(fieldIndex)
    }

    /// Static hard-real-time resource effect contract (`no_alloc` and `no_recursion`).
    @Pure
    @Proof(.realizes, .smt2("resourceEffectsSatisfied"))
    @Spec(
        ensures: [
            "implies(declaresNoAlloc && allocates, !result)",
            "implies(declaresNoRecursion && inRecursionCycle, !result)",
            "implies(!allocates && !inRecursionCycle, result)"
        ]
    )
    public static func resourceEffectsSatisfied(
        declaresNoAlloc: Bool,
        allocates: Bool,
        declaresNoRecursion: Bool,
        inRecursionCycle: Bool
    ) -> Bool {
        if declaresNoAlloc && allocates { return false }
        if declaresNoRecursion && inRecursionCycle { return false }
        return true
    }

    /// Module safety-policy raw-unsafe contract (`sealed` forbids raw unsafe; user `proven` requires `effects unsafe`).
    @Pure
    @Proof(.realizes, .smt2("unsafePolicySatisfied"))
    @Spec(
        ensures: [
            "implies(isSealedModule && usesRawUnsafe, !result)",
            "implies(isUserProvenModule && usesRawUnsafe && !declaresUnsafe, !result)",
            "implies(!usesRawUnsafe, result)"
        ]
    )
    public static func unsafePolicySatisfied(
        isSealedModule: Bool,
        isUserProvenModule: Bool,
        declaresUnsafe: Bool,
        usesRawUnsafe: Bool
    ) -> Bool {
        if isSealedModule && usesRawUnsafe { return false }
        if isUserProvenModule && usesRawUnsafe && !declaresUnsafe { return false }
        return true
    }

    /// **Disjoint Slice Aliasing Premise (`mut Span<T>` noalias guarantee):**
    /// Two half-open sub-slices `[aStart, aEnd)` and `[bStart, bEnd)` of the same backing buffer
    /// are strictly non-overlapping (safe for simultaneous `mut` aliasing) iff either is empty
    /// (`aStart == aEnd || bStart == bEnd`) or they are ordered (`aEnd <= bStart || bEnd <= aStart`).
    @Pure
    @Proof(.realizes, .smt2("slicesAreDisjoint"))
    @Spec(
        requires: ["aStart <= aEnd", "bStart <= bEnd"],
        ensures: [
            "result == (aStart == aEnd || bStart == bEnd || aEnd <= bStart || bEnd <= aStart)",
            "implies(aStart == aEnd || bStart == bEnd, result)",
            "implies(result && aStart < aEnd && bStart < bEnd, aStart != bStart)"
        ]
    )
    public static func slicesAreDisjoint(
        aStart: UInt64,
        aEnd: UInt64,
        bStart: UInt64,
        bEnd: UInt64
    ) -> Bool {
        aStart == aEnd || bStart == bEnd || aEnd <= bStart || bEnd <= aStart
    }

    /// **Actor Isolation Premise (`actor` state encapsulation):**
    /// Direct mutable access to an `actor`'s field is allowed ONLY from inside a method of that
    /// exact owning actor (never from free functions or other actors!).
    @Pure
    @Proof(.realizes, .smt2("actorFieldAccessAllowed"))
    @Spec(
        ensures: [
            "implies(!inEnclosingActor, !result)",
            "implies(callerActorID != ownerActorID, !result)",
            "implies(inEnclosingActor && callerActorID == ownerActorID, result)"
        ]
    )
    public static func actorFieldAccessAllowed(
        inEnclosingActor: Bool,
        callerActorID: Int,
        ownerActorID: Int
    ) -> Bool {
        inEnclosingActor && callerActorID == ownerActorID
    }

    /// **Checked `defer` Unwind Completeness Premise (`return` / `throw` / `break` / `continue`):**
    /// Every active `defer` frame registered at scope depth `<= targetScopeDepth` MUST execute on exit!
    @Pure
    @Proof(.realizes, .smt2("deferFrameRunsOnExit"))
    @Spec(
        requires: ["frameScopeDepth >= 0", "targetScopeDepth >= 0"],
        ensures: [
            "result == (frameScopeDepth >= targetScopeDepth)",
            "implies(targetScopeDepth == 0, result)"
        ]
    )
    public static func deferFrameRunsOnExit(frameScopeDepth: Int, targetScopeDepth: Int) -> Bool {
        frameScopeDepth >= targetScopeDepth
    }

    /// **Constant-Time Secret Branch Prohibition Premise (Blade CT IFC):**
    /// Branching on a condition (`if`, `for`, `switch`, `?:`) or indexing memory with a `secret`
    /// bit (`bit 0` set) is strictly forbidden to eliminate timing & cache-line side channels!
    @Pure
    @Proof(.realizes, .smt2("canBranchOrIndexWithSecurityMask"))
    @Spec(
        requires: ["mask <= 3"],
        ensures: [
            "result == ((mask & 1) == 0)",
            "implies((mask & 1) != 0, !result)"
        ]
    )
    public static func canBranchOrIndexWithSecurityMask(_ mask: UInt8) -> Bool {
        (mask & 1) == 0
    }
}
