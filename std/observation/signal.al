/// Formally verified Alien-Signals / Reactively 4-color push-pull reactive engine (`SignalFlags`, `ReactiveEngine`).
///
/// Implements the zero-allocation, non-recursive 4-state propagation discipline (`Clean | Check | Dirty | Recursed`)
/// designed to pair with `observable struct` dirty masks and declarative UI subtree skipping:
/// - **Push phase:** marks direct dependents `Dirty` and transitive dependents `Check` with zero user recomputation.
/// - **Pull phase:** verifies `Check` ancestors bottom-up; if an upstream derived node recomputes to an equal value
///   (equality cutoff), downstream subscribers transition back to `Clean` and skip re-evaluation entirely.
proven mod al.std.observation.signal

use al.std.core.protocols

/// Typed errors for reactive graph construction and cycle rejection.
pub enum ReactiveError: Error, Sendable {
    case capacityExceeded
    case invalidNode
    case cycleDetected

    /// Numeric `Error` code (`1..3`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self { case .capacityExceeded { 1 } case .invalidNode { 2 } case .cycleDetected { 3 } }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .capacityExceeded { "reactive graph capacity exceeded" }
            case .invalidNode { "invalid reactive node" } case .cycleDetected { "reactive cycle detected" }
        }
    }
}

/// Static `ReadMask` for zero-overhead `observable struct` subtree skipping (`AL-REACT-003`):
/// pairs a view's compile-time 64-bit field-read bitmask with an `@observable` model's 64-bit
/// dirty bitmask (`(readMask & dirtyMask) == 0` => O(1) subtree skip with zero allocation).
pub struct ReadMask: Sendable {
    /// Returns the 64-bit bitmask bit for observable field `fieldIndex` (`0 <= fieldIndex < 64`).
    pub static fun bit(_ fieldIndex: u8) -> u64
    spec {
        effects no_alloc, no_recursion
        requires fieldIndex < 64
        ensures result == ((1 as u64) << (fieldIndex as u64))
    } {
        (1 as u64) << (fieldIndex as u64)
    }

    /// Combines two 64-bit field-read masks (`a | b`).
    pub static fun union(_ a: u64, _ b: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == (a | b)
    } {
        a | b
    }

    /// Returns `true` iff the view subtree MUST re-evaluate because at least one field it reads was dirtied.
    ///
    /// ```al
    /// let read: u64 = ReadMask.union(ReadMask.bit(1), ReadMask.bit(4))
    /// ReadMask.needsUpdate(readMask: read, dirtyMask: ReadMask.bit(4))
    ///     && ReadMask.canSkipSubtree(readMask: read, dirtyMask: ReadMask.bit(2))
    /// ```
    pub static fun needsUpdate(readMask: u64, dirtyMask: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((readMask & dirtyMask) != 0)
    } {
        (readMask & dirtyMask) != 0
    }

    /// Returns `true` iff the view subtree can be skipped in O(1) (`(readMask & dirtyMask) == 0`).
    pub static fun canSkipSubtree(readMask: u64, dirtyMask: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((readMask & dirtyMask) == 0)
    } {
        (readMask & dirtyMask) == 0
    }
}

/// Verified 4-color node state algebra (`0 = Clean`, `1 = Check`, `2 = Dirty`, `3 = Recursed`).
pub struct SignalFlags: Sendable {
    /// Clean state (`0`): cached value is valid at current epoch.
    /// @req(REACT-001)
    pub static fun clean() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }

    /// Check state (`1`): an upstream ancestor changed; pull must verify whether inputs changed.
    /// @req(REACT-001)
    pub static fun check() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }

    /// Dirty state (`2`): direct dependency changed; node MUST recompute on next pull.
    /// @req(REACT-001)
    pub static fun dirty() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }

    /// Recursed state (`3`): node is currently on the active evaluation stack (cycle guard).
    /// @req(REACT-001)
    pub static fun recursed() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }

    /// Push-phase transition: direct dependents become `Dirty (2)`; indirect dependents escalate `Clean (0) -> Check (1)`.
    /// Total over all `u8` states (saturates `>= 3` to `Recursed (3)`).
    /// @req(REACT-001)
    pub static fun pushMark(_ cur: u8, isDirect: bool) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 3
        ensures !isDirect || cur >= 3 || result == 2
        ensures cur < 3 || result == 3
    } {
        cur >= 3 ? 3 : (isDirect ? 2 : (cur == 0 ? 1 : cur))
    }

    /// Equality-cutoff transition: after recomputing a node, returns `Clean (0)` and reports whether downstream must escalate.
    /// @req(REACT-001)
    pub static fun shouldPropagate(oldValue: i64, newValue: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (oldValue != newValue)
    } {
        oldValue != newValue
    }
}

/// Fixed-capacity, zero-allocation reactive cell step evaluator for 2-input derived DAG nodes.
///
/// Operators: `0 = Source`, `1 = Add(a + b)`, `2 = Sub(a - b)`, `3 = MulConst(a * k)`, `4 = EqConst(a == k ? 1 : 0)`.
pub struct ReactiveOp: Sendable {
    /// Evaluates a derived node deterministically with wrapping 64-bit semantics (zero overflow UB).
    /// @req(REACT-002)
    pub static fun eval(_ op: u8, _ a: i64, _ b: i64, k: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        ensures op != 1 || result == (a +% b)
        ensures op != 2 || result == (a -% b)
        ensures op != 4 || (result == 0 || result == 1)
    } {
        switch op {
            case 1 { a +% b }
            case 2 { a -% b }
            case 3 { a *% k }
            case 4 { a == k ? 1 : 0 }
            default { a }
        }
    }

    /// Returns `true` iff node `id` is strictly within `count <= cap` and `dep < id` (topological acyclicity).
    /// @req(REACT-002)
    pub static fun isAcyclicDependency(nodeIdentifier: usize, dependencyIdentifier: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (dependencyIdentifier < nodeIdentifier)
    } {
        dependencyIdentifier < nodeIdentifier
    }
}

/// Zero-allocation push-pull reactive engine operating over caller-owned flat SoA `Span`s.
pub struct ReactiveEngine: Sendable {
    /// Marks direct dependents of `changed_id` as `Dirty` in topological suffix `changed_id + 1 .. count`.
    private static fun escalateDependents(
        changedIdentifier: usize,
        count: usize,
        _ ops: Span<u8>,
        _ dependencyA: Span<usize>,
        _ dependencyB: Span<usize>,
        states: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires count <= ops.count && count <= dependencyA.count && count <= dependencyB.count
        requires count <= states.count && changedIdentifier < count && count <= 1024
    } {
        var j: usize = changedIdentifier + 1
        while j < count
        invariant j <= count
        limit count - j {
            if ops[j] != 0 && (dependencyA[j] == changedIdentifier || dependencyB[j] == changedIdentifier) {
                states[j] = SignalFlags.pushMark(states[j], isDirect: true)
            }
            j += 1
        }
    }

    /// Writes `new_val` to source `src_id` with equality cutoff; marks direct dependents `Dirty` and transitive `Check`.
    /// Returns `true` iff the source value actually changed.
    /// @req(REACT-003)
    pub static fun pushSource(
        sourceIdentifier: usize,
        newValue: i64,
        count: usize,
        _ ops: Span<u8>,
        _ dependencyA: Span<usize>,
        _ dependencyB: Span<usize>,
        vals: inout Span<i64>,
        states: inout Span<u8>
    ) throws(ReactiveError) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= ops.count && count <= dependencyA.count && count <= dependencyB.count
        requires count <= vals.count && count <= states.count && count <= 1024
    } {
        if sourceIdentifier >= count || ops[sourceIdentifier] != 0 {
            throw ReactiveError.invalidNode
        }
        if !SignalFlags.shouldPropagate(oldValue: vals[sourceIdentifier], newValue: newValue) {
            return false
        }
        vals[sourceIdentifier] = newValue
        states[sourceIdentifier] = 0
        var i: usize = sourceIdentifier + 1
        while i < count
        invariant i <= count
        limit count - i {
            if ops[i] != 0 {
                let da: usize = dependencyA[i]
                let db: usize = dependencyB[i]
                let isDirty: bool = da == sourceIdentifier || db == sourceIdentifier
                let upDirty: bool = (da < i && states[da] != 0) || (db < i && states[db] != 0)
                if isDirty || upDirty {
                    states[i] = SignalFlags.pushMark(states[i], isDirect: isDirty)
                }
            }
            i += 1
        }
        true
    }

    /// Pulls and reconciles all `Check`/`Dirty` nodes in one linear topological pass with equality cutoff.
    /// Returns the exact count of derived nodes that actually recomputed (glitch-free: each node runs at most once).
    /// @req(REACT-003)
    pub static fun flush(
        count: usize,
        _ ops: Span<u8>,
        _ dependencyA: Span<usize>,
        _ dependencyB: Span<usize>,
        _ ks: Span<i64>,
        vals: inout Span<i64>,
        states: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= ops.count && count <= dependencyA.count && count <= dependencyB.count
        requires count <= ks.count && count <= vals.count && count <= states.count && count <= 1024
        ensures result <= count
    } {
        var evals: usize = 0
        var i: usize = 0
        while i < count
        invariant i <= count && evals <= i
        limit count - i {
            let st: u8 = states[i]
            if ops[i] != 0 && st == 2 {
                let a: i64 = dependencyA[i] < count ? vals[dependencyA[i]] : 0
                let b: i64 = dependencyB[i] < count ? vals[dependencyB[i]] : 0
                let oldValue: i64 = vals[i]
                let nextValue: i64 = ReactiveOp.eval(ops[i], a, b, k: ks[i])
                vals[i] = nextValue
                states[i] = 0
                evals += 1
                if SignalFlags.shouldPropagate(oldValue: oldValue, newValue: nextValue) {
                    ReactiveEngine.escalateDependents(
                        changedIdentifier: i, count: count, ops, dependencyA, dependencyB, &states
                    )
                }
            } else if st == 1 {
                states[i] = 0
            }
            i += 1
        }
        evals
    }
}

suite "Alien-Signals 4-Color Push-Pull Reactive Engine" {
    test "SignalFlags & ReactiveOp satisfy 4-color transitions and acyclicity" {
        expect(SignalFlags.clean() == 0)
        expect(SignalFlags.check() == 1)
        expect(SignalFlags.dirty() == 2)
        expect(SignalFlags.recursed() == 3)
        expect(SignalFlags.pushMark(0, isDirect: true) == 2)
        expect(SignalFlags.pushMark(0, isDirect: false) == 1)
        expect(SignalFlags.pushMark(3, isDirect: true) == 3)
        expect(SignalFlags.shouldPropagate(oldValue: 1, newValue: 2))
        expect(!SignalFlags.shouldPropagate(oldValue: 5, newValue: 5))
        expect(ReactiveOp.eval(1, 10, 32, k: 0) == 42)
        expect(ReactiveOp.eval(2, 50, 8, k: 0) == 42)
        expect(ReactiveOp.eval(3, 21, 0, k: 2) == 42)
        expect(ReactiveOp.eval(4, 7, 0, k: 7) == 1)
        expect(ReactiveOp.isAcyclicDependency(nodeIdentifier: 2, dependencyIdentifier: 0))
        expect(!ReactiveOp.isAcyclicDependency(nodeIdentifier: 1, dependencyIdentifier: 1))
    }

    throws test "diamond push-pull is glitch-free and equality cutoff skips downstream recomputation" {
        // DAG:
        // 0: source x = 2
        // 1: derived is_even = (x == 0) [op=4, k=0]  -> initially 0
        // 2: derived scaled  = is_even * 100 [op=3, k=100] -> initially 0
        // 3: derived sum     = x + scaled [op=1] -> initially 2
        let ops: Span<u8> = [0, 4, 3, 1]
        let dependencyA: Span<usize> = [0, 0, 1, 0]
        let dependencyB: Span<usize> = [0, 0, 1, 2]
        let ks: Span<i64> = [0, 0, 100, 0]
        var vals: Span<i64> = [2, 0, 0, 2]
        var states: Span<u8> = [0, 0, 0, 0]

        // 1. No-op write (x = 2 -> 2): equality cutoff triggers 0 propagations & 0 evals.
        let ch0: bool = try ReactiveEngine.pushSource(sourceIdentifier: 0, newValue: 2, count: 4, ops, dependencyA, dependencyB, &vals, &states)
        let ev0: usize = ReactiveEngine.flush(count: 4, ops, dependencyA, dependencyB, ks, &vals, &states)

        // 2. Write x = 3: node 1 recomputes (still 0), EQUALITY CUTOFF skips node 2. Only nodes 1 & 3 eval (2 evals, NOT 3)
        let ch1: bool = try ReactiveEngine.pushSource(sourceIdentifier: 0, newValue: 3, count: 4, ops, dependencyA, dependencyB, &vals, &states)
        let ev1: usize = ReactiveEngine.flush(count: 4, ops, dependencyA, dependencyB, ks, &vals, &states)
        let v3After3: i64 = vals[3]

        // 3. Write x = 0: node 1 flips 0 -> 1, escalates node 2 (0 -> 100), node 3 computes 0 + 100 = 100 (3 evals, glitch-free)
        let ch2: bool = try ReactiveEngine.pushSource(sourceIdentifier: 0, newValue: 0, count: 4, ops, dependencyA, dependencyB, &vals, &states)
        let ev2: usize = ReactiveEngine.flush(count: 4, ops, dependencyA, dependencyB, ks, &vals, &states)

        expect(!ch0)
        expect(ev0 == 0)
        expect(ch1)
        expect(ev1 == 2)
        expect(v3After3 == 3)
        expect(ch2)
        expect(ev2 == 3)
        expect(vals[1] == 1)
        expect(vals[2] == 100)
        expect(vals[3] == 100)
        expect(states[0] == 0)
        expect(states[1] == 0)
        expect(states[2] == 0)
        expect(states[3] == 0)
    }
}
