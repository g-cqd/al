/// Formally verified Alien-Signals / Reactively 4-color push-pull reactive engine (`SignalFlags`, `ReactiveEngine`).
///
/// Implements the zero-allocation, non-recursive 4-state propagation discipline (`Clean | Check | Dirty | Recursed`)
/// designed to pair with `observable struct` dirty masks and declarative UI subtree skipping:
/// - **Push phase:** marks direct dependents `Dirty` and transitive dependents `Check` with zero user recomputation.
/// - **Pull phase:** verifies `Check` ancestors bottom-up; if an upstream derived node recomputes to an equal value
///   (equality cutoff), downstream subscribers transition back to `Clean` and skip re-evaluation entirely.
proven mod al.std.reactive.signal

/// Typed errors for reactive graph construction and cycle rejection.
pub enum ReactiveError {
    case CapacityExceeded
    case InvalidNode
    case CycleDetected
}

/// Verified 4-color node state algebra (`0 = Clean`, `1 = Check`, `2 = Dirty`, `3 = Recursed`).
pub struct SignalFlags {
    /// Clean state (`0`): cached value is valid at current epoch.
    /// @req(REACT-001)
    pub fun clean() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }

    /// Check state (`1`): an upstream ancestor changed; pull must verify whether inputs changed.
    /// @req(REACT-001)
    pub fun check() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }

    /// Dirty state (`2`): direct dependency changed; node MUST recompute on next pull.
    /// @req(REACT-001)
    pub fun dirty() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }

    /// Recursed state (`3`): node is currently on the active evaluation stack (cycle guard).
    /// @req(REACT-001)
    pub fun recursed() -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }

    /// Push-phase transition: direct dependents become `Dirty (2)`; indirect dependents escalate `Clean (0) -> Check (1)`.
    /// Total over all `u8` states (saturates `>= 3` to `Recursed (3)`).
    /// @req(REACT-001)
    pub fun push_mark(_ cur: u8, is_direct: bool) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 3
        ensures !is_direct || cur >= 3 || result == 2
        ensures cur < 3 || result == 3
    } {
        cur >= 3 ? 3 : (is_direct ? 2 : (cur == 0 ? 1 : cur))
    }

    /// Equality-cutoff transition: after recomputing a node, returns `Clean (0)` and reports whether downstream must escalate.
    /// @req(REACT-001)
    pub fun should_propagate(old_val: i64, new_val: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (old_val != new_val)
    } {
        old_val != new_val
    }
}

/// Fixed-capacity, zero-allocation reactive cell step evaluator for 2-input derived DAG nodes.
///
/// Operators: `0 = Source`, `1 = Add(a + b)`, `2 = Sub(a - b)`, `3 = MulConst(a * k)`, `4 = EqConst(a == k ? 1 : 0)`.
pub struct ReactiveOp {
    /// Evaluates a derived node deterministically with wrapping 64-bit semantics (zero overflow UB).
    /// @req(REACT-002)
    pub fun eval(_ op: u8, _ a: i64, _ b: i64, k: i64) -> i64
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
    pub fun is_acyclic_dep(node_id: usize, dep_id: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (dep_id < node_id)
    } {
        dep_id < node_id
    }
}

/// Zero-allocation push-pull reactive engine operating over caller-owned flat SoA `Span`s.
pub struct ReactiveEngine {
    /// Marks direct dependents of `changed_id` as `Dirty` in topological suffix `changed_id + 1 .. count`.
    private fun escalate_dependents(
        changed_id: usize,
        count: usize,
        _ ops: Span<u8>,
        _ dep_a: Span<usize>,
        _ dep_b: Span<usize>,
        mut states: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires count <= ops.len && count <= dep_a.len && count <= dep_b.len
        requires count <= states.len && changed_id < count && count <= 1024
    } {
        var j: usize = changed_id + 1
        for j < count
        invariant j <= count
        limit count - j {
            if ops[j] != 0 && (dep_a[j] == changed_id || dep_b[j] == changed_id) {
                states[j] = SignalFlags.push_mark(states[j], is_direct: true)
            }
            j += 1
        }
    }

    /// Writes `new_val` to source `src_id` with equality cutoff; marks direct dependents `Dirty` and transitive `Check`.
    /// Returns `true` iff the source value actually changed.
    /// @req(REACT-003)
    pub fun push_source(
        src_id: usize,
        new_val: i64,
        count: usize,
        _ ops: Span<u8>,
        _ dep_a: Span<usize>,
        _ dep_b: Span<usize>,
        mut vals: Span<i64>,
        mut states: Span<u8>
    ) throws(ReactiveError) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= ops.len && count <= dep_a.len && count <= dep_b.len
        requires count <= vals.len && count <= states.len && count <= 1024
    } {
        if src_id >= count || ops[src_id] != 0 { throw ReactiveError.InvalidNode }
        if !SignalFlags.should_propagate(old_val: vals[src_id], new_val: new_val) {
            return false
        }
        vals[src_id] = new_val
        states[src_id] = 0
        var i: usize = src_id + 1
        for i < count
        invariant i <= count
        limit count - i {
            if ops[i] != 0 {
                let da: usize = dep_a[i]
                let db: usize = dep_b[i]
                let is_dir: bool = da == src_id || db == src_id
                let up_dirty: bool = (da < i && states[da] != 0) || (db < i && states[db] != 0)
                if is_dir || up_dirty {
                    states[i] = SignalFlags.push_mark(states[i], is_direct: is_dir)
                }
            }
            i += 1
        }
        true
    }

    /// Pulls and reconciles all `Check`/`Dirty` nodes in one linear topological pass with equality cutoff!
    /// Returns the exact count of derived nodes that actually recomputed (glitch-free: each node runs at most once).
    /// @req(REACT-003)
    pub fun flush(
        count: usize,
        _ ops: Span<u8>,
        _ dep_a: Span<usize>,
        _ dep_b: Span<usize>,
        _ ks: Span<i64>,
        mut vals: Span<i64>,
        mut states: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= ops.len && count <= dep_a.len && count <= dep_b.len
        requires count <= ks.len && count <= vals.len && count <= states.len && count <= 1024
        ensures  result <= count
    } {
        var evals: usize = 0
        var i: usize = 0
        for i < count
        invariant i <= count && evals <= i
        limit count - i {
            let st: u8 = states[i]
            if ops[i] != 0 && st == 2 {
                let a: i64 = dep_a[i] < count ? vals[dep_a[i]] : 0
                let b: i64 = dep_b[i] < count ? vals[dep_b[i]] : 0
                let old_v: i64 = vals[i]
                let next_v: i64 = ReactiveOp.eval(ops[i], a, b, k: ks[i])
                vals[i] = next_v
                states[i] = 0
                evals += 1
                if SignalFlags.should_propagate(old_val: old_v, new_val: next_v) {
                    ReactiveEngine.escalate_dependents(
                        changed_id: i, count: count, ops, dep_a, dep_b, mut states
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
        SignalFlags.clean() == 0 && SignalFlags.check() == 1
            && SignalFlags.dirty() == 2 && SignalFlags.recursed() == 3
            && SignalFlags.push_mark(0, is_direct: true) == 2
            && SignalFlags.push_mark(0, is_direct: false) == 1
            && SignalFlags.push_mark(3, is_direct: true) == 3
            && SignalFlags.should_propagate(old_val: 1, new_val: 2)
            && !SignalFlags.should_propagate(old_val: 5, new_val: 5)
            && ReactiveOp.eval(1, 10, 32, k: 0) == 42
            && ReactiveOp.eval(2, 50, 8, k: 0) == 42
            && ReactiveOp.eval(3, 21, 0, k: 2) == 42
            && ReactiveOp.eval(4, 7, 0, k: 7) == 1
            && ReactiveOp.is_acyclic_dep(node_id: 2, dep_id: 0)
            && !ReactiveOp.is_acyclic_dep(node_id: 1, dep_id: 1)
    }

    throws test "diamond push-pull is glitch-free and equality cutoff skips downstream recomputation" {
        // DAG:
        // 0: source x = 2
        // 1: derived is_even = (x == 0) [op=4, k=0]  -> initially 0
        // 2: derived scaled  = is_even * 100 [op=3, k=100] -> initially 0
        // 3: derived sum     = x + scaled [op=1] -> initially 2
        var ops: Span<u8> = StackBuf.alloc(4)
        var dep_a: Span<usize> = StackBuf.alloc_u64(4)
        var dep_b: Span<usize> = StackBuf.alloc_u64(4)
        var ks: Span<i64> = StackBuf.alloc_u64(4)
        var vals: Span<i64> = StackBuf.alloc_u64(4)
        var states: Span<u8> = StackBuf.alloc(4)

        ops[0] = 0; dep_a[0] = 0; dep_b[0] = 0; ks[0] = 0; vals[0] = 2; states[0] = 0
        ops[1] = 4; dep_a[1] = 0; dep_b[1] = 0; ks[1] = 0; vals[1] = 0; states[1] = 0
        ops[2] = 3; dep_a[2] = 1; dep_b[2] = 1; ks[2] = 100; vals[2] = 0; states[2] = 0
        ops[3] = 1; dep_a[3] = 0; dep_b[3] = 2; ks[3] = 0; vals[3] = 2; states[3] = 0

        // 1. No-op write (x = 2 -> 2): equality cutoff triggers 0 propagations & 0 evals!
        let ch0: bool = try ReactiveEngine.push_source(src_id: 0, new_val: 2, count: 4, ops, dep_a, dep_b, mut vals, mut states)
        let ev0: usize = ReactiveEngine.flush(count: 4, ops, dep_a, dep_b, ks, mut vals, mut states)

        // 2. Write x = 3: node 1 recomputes (still 0!), EQUALITY CUTOFF skips node 2! Only nodes 1 & 3 eval (2 evals, NOT 3!)
        let ch1: bool = try ReactiveEngine.push_source(src_id: 0, new_val: 3, count: 4, ops, dep_a, dep_b, mut vals, mut states)
        let ev1: usize = ReactiveEngine.flush(count: 4, ops, dep_a, dep_b, ks, mut vals, mut states)
        let v3_after_3: i64 = vals[3]

        // 3. Write x = 0: node 1 flips 0 -> 1, escalates node 2 (0 -> 100), node 3 computes 0 + 100 = 100 (3 evals, glitch-free!)
        let ch2: bool = try ReactiveEngine.push_source(src_id: 0, new_val: 0, count: 4, ops, dep_a, dep_b, mut vals, mut states)
        let ev2: usize = ReactiveEngine.flush(count: 4, ops, dep_a, dep_b, ks, mut vals, mut states)

        !ch0 && ev0 == 0
            && ch1 && ev1 == 2 && v3_after_3 == 3
            && ch2 && ev2 == 3 && vals[1] == 1 && vals[2] == 100 && vals[3] == 100
            && states[0] == 0 && states[1] == 0 && states[2] == 0 && states[3] == 0
    }
}
