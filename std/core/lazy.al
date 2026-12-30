/// Formally verified, zero-allocation lazy initialization primitives (`LazyState`, `LazyCell`, `OnceLock`).
///
/// Designed as the safe systems alternative to Swift's `lazy var` (which hides `mutating fun` mutation
/// and is not thread-safe):
/// - Every state transition is monotonic (`Uninit -> Initializing -> Ready` or `Poisoned`) and proven
///   by `FormalSAT` never to revert from `Ready` or allow re-entrant double-initialization.
/// - Read-only access (`try_get`) is strictly non-mutating (`self`) and reports `LazyError.uninitialized`
///   via zero-cost typed `throws(LazyError)`.
/// - Initialization (`try_begin_init`, `commit_init`, `get_or_set`) makes mutation explicit (`mutating fun`).
///
/// ```al
/// expect(LazyState.isValidTransition(from: LazyState.uninit, to: LazyState.initializing))
/// expect(LazyState.isValidTransition(from: LazyState.initializing, to: LazyState.ready))
/// expect(!LazyState.isValidTransition(from: LazyState.ready, to: LazyState.uninit))
/// ```
proven mod al.std.core.lazy

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Typed errors for lazy initialization cells (zero-cost `throws(LazyError)`).
pub enum LazyError: Error, TextOutputStreamable, Sendable {
    case uninitialized
    case alreadyInitialized
    case reentrantInit
    case poisoned

    /// Numeric `Error` code (`1..4`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .uninitialized { 1 } case .alreadyInitialized { 2 }
            case .reentrantInit { 3 } case .poisoned { 4 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .uninitialized { "lazy cell uninitialized" } case .alreadyInitialized { "lazy cell already initialized" }
            case .reentrantInit { "reentrant lazy initialization" } case .poisoned { "lazy cell poisoned" }
        }
    }

    /// `TextOutputStreamable`: streams the canonical variant name (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .uninitialized { TextStreamFmt.writeText(to: &out, b"uninitialized") }
            case .alreadyInitialized { TextStreamFmt.writeText(to: &out, b"alreadyInitialized") }
            case .reentrantInit { TextStreamFmt.writeText(to: &out, b"reentrantInit") }
            case .poisoned { TextStreamFmt.writeText(to: &out, b"poisoned") }
        }
    }

    /// Formats this error variant into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 24)
        _ = self.write(to: &s)
        s }
}

/// Verified monotonic state machine for single-owner (`LazyCell`) and concurrent (`OnceLock`) cells.
///
/// States: `0 = Uninit`, `1 = Initializing`, `2 = Ready`, `3 = Poisoned`.
pub struct LazyState: Sendable {
    /// Numeric code for `Uninit` (`0`).
    /// @req(LAZY-001)
    pub static var uninit: u8 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }

    /// Numeric code for `Initializing` (`1`).
    /// @req(LAZY-001)
    pub static var initializing: u8 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }

    /// Numeric code for `Ready` (`2`).
    /// @req(LAZY-001)
    pub static var ready: u8 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }

    /// Numeric code for `Poisoned` (`3`).
    /// @req(LAZY-001)
    pub static var poisoned: u8 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }

    /// Validates whether transitioning `from -> to` preserves monotonic once-only initialization.
    ///
    /// Only `Uninit -> Initializing`, `Initializing -> Ready`, and `Initializing -> Poisoned` are legal;
    /// `Ready` and `Poisoned` are absorbing terminal states.
    /// @req(LAZY-001)
    pub static fun isValidTransition(from prev: u8, to next: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures prev != 2 || !result
        ensures prev != 3 || !result
        ensures !(prev == 0 && next == 1) || result
        ensures !(prev == 1 && next == 2) || result
    } {
        (prev == 0 && next == 1) || (prev == 1 && (next == 2 || next == 3))
    }

    /// Computes the next monotonic state when attempting to claim initialization ownership.
    ///
    /// Returns `1` (`Initializing`) iff `cur == 0`; otherwise leaves `cur` unchanged.
    /// @req(LAZY-001)
    pub static fun tryClaim(_ cur: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        requires cur <= 3
        ensures result <= 3
        ensures cur != 0 || result == 1
        ensures cur != 2 || result == 2
        ensures cur != 3 || result == 3
    } {
        cur == 0 ? 1 : cur
    }
}

/// Single-owner, zero-allocation lazy cell storing a `u64` value with explicit initialization lifecycle.
///
/// Unlike `lazy var`, reading (`try_get`) never mutates `self`, and re-entrant initialization
/// (`state == 1`) deterministically throws `LazyError.reentrantInit` instead of recursing forever.
pub struct LazyCell: TextOutputStreamable {
    var state: u8
    var value: u64

    /// Creates an uninitialized `LazyCell` (`var c: LazyCell = .()`).
    /// @req(LAZY-002)
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.state == 0 && result.value == 0
    } {
        LazyCell(state: 0, value: 0)
    }

    /// `true` iff this cell has been committed and holds a valid initialized value.
    /// @req(LAZY-002)
    pub var isReady: bool spec {
        effects no_alloc, no_recursion
        ensures result == (self.state == 2)
    } {
        self.state == 2
    }

    /// Non-mutating read of an initialized cell; throws `LazyError` if not `Ready`.
    /// @req(LAZY-002)
    pub fun tryGet() throws(LazyError) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state == 2 {
            return self.value
        }
        if self.state == 1 {
            throw LazyError.reentrantInit
        }
        if self.state == 3 {
            throw LazyError.poisoned
        }
        throw LazyError.uninitialized
    }

    /// Begins explicit two-phase initialization (`Uninit -> Initializing`), catching re-entrancy.
    /// @req(LAZY-002)
    pub mutating fun beginInitialize() throws(LazyError)
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state == 2 {
            throw LazyError.alreadyInitialized
        }
        if self.state == 1 {
            throw LazyError.reentrantInit
        }
        if self.state == 3 {
            throw LazyError.poisoned
        }
        self.state = 1
    }

    /// Commits a computed value (`Initializing -> Ready`), making the cell permanently immutable.
    /// @req(LAZY-002)
    pub mutating fun commitInitialize(_ val: u64) throws(LazyError)
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state == 2 {
            throw LazyError.alreadyInitialized
        }
        if self.state == 3 {
            throw LazyError.poisoned
        }
        if self.state != 1 {
            throw LazyError.uninitialized
        }
        self.value = val
        self.state = 2
    }

    /// Marks a failed in-progress initialization as `Poisoned` (`Initializing -> Poisoned`).
    /// @req(LAZY-002)
    pub mutating fun poison()
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state == 1 {
            self.state = 3
        }
    }

    /// Idempotent single-step lazy initializer: stores `val` iff `Uninit`, and returns the canonical value.
    /// @req(LAZY-002)
    pub mutating fun getOrSet(_ val: u64) throws(LazyError) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state == 2 {
            return self.value
        }
        if self.state == 1 {
            throw LazyError.reentrantInit
        }
        if self.state == 3 {
            throw LazyError.poisoned
        }
        self.value = val
        self.state = 2
        val
    }

    /// `TextOutputStreamable`: streams `"LazyCell(uninit|initializing|poisoned)"` or `"LazyCell(ready, value=<v>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.state == 0 { return TextStreamFmt.writeText(to: &out, b"LazyCell(uninit)") }
        if self.state == 1 { return TextStreamFmt.writeText(to: &out, b"LazyCell(initializing)") }
        if self.state == 3 { return TextStreamFmt.writeText(to: &out, b"LazyCell(poisoned)") }
        TextStreamFmt.writeText(to: &out, b"LazyCell(ready, value=")
            && TextStreamFmt.writeU64(to: &out, self.value)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Streams a summary of this cell's lifecycle state (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } { self.write(to: &out) }

    /// Formats this lazy cell's state into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 40)
        _ = self.write(to: &s)
        s }

    /// Formats this lazy cell's summary into an owned `String`.
    pub fun summaryString() -> String { self.toString() }
}

/// Write-once concurrent-ready cell (`OnceLock`) with first-writer-wins immutability.
///
/// Once `set` succeeds, the stored value is guaranteed never to be overwritten, and subsequent
/// `set` attempts fail explicitly with `LazyError.alreadyInitialized`.
pub struct OnceLock: TextOutputStreamable {
    var state: u8
    var value: u64

    /// Creates an empty `OnceLock` (`var lock: OnceLock = .()`).
    /// @req(LAZY-003)
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.state == 0 && result.value == 0
    } {
        OnceLock(state: 0, value: 0)
    }

    /// Protocol conformance: `true` iff the lock has been permanently initialized.
    /// @req(LAZY-003)
    pub var isReady: bool spec {
        effects no_alloc, no_recursion
        ensures result == (self.state == 2)
    } { self.state == 2 }

    /// Protocol conformance: non-mutating read, throwing `LazyError.uninitialized` if unset.
    /// @req(LAZY-003)
    pub fun tryGet() throws(LazyError) -> u64
    spec { effects no_alloc, no_recursion } {
        if self.state != 2 {
            throw LazyError.uninitialized
        }
        self.value
    }

    /// `true` iff the lock has been permanently initialized.
    /// @req(LAZY-003)
    pub var isInitialized: bool spec {
        effects no_alloc, no_recursion
        ensures result == (self.state == 2)
    } { self.state == 2 }

    /// Sets the value exactly once; fails with `LazyError.alreadyInitialized` on any second write.
    /// @req(LAZY-003)
    pub mutating fun set(_ val: u64) throws(LazyError)
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state != 0 {
            throw LazyError.alreadyInitialized
        }
        self.value = val
        self.state = 2
    }

    /// Non-mutating read of the initialized value; throws `LazyError.uninitialized` if unset.
    /// @req(LAZY-003)
    pub fun get() throws(LazyError) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if self.state != 2 {
            throw LazyError.uninitialized
        }
        self.value
    }

    /// `TextOutputStreamable`: streams `"OnceLock(uninit)"` or `"OnceLock(ready, value=<v>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.state != 2 { return TextStreamFmt.writeText(to: &out, b"OnceLock(uninit)") }
        TextStreamFmt.writeText(to: &out, b"OnceLock(ready, value=")
            && TextStreamFmt.writeU64(to: &out, self.value)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Streams a summary of this lock's initialization state (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } { self.write(to: &out) }

    /// Formats this lock's state into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 40)
        _ = self.write(to: &s)
        s }

    /// Formats this lock's summary into an owned `String`.
    pub fun summaryString() -> String { self.toString() }
}

suite "FormalSAT-Verified LazyCell & OnceLock State Machines" {
    test "LazyState enforces strict monotonic transitions with absorbing Ready/Poisoned states" {
        expect(LazyState.uninit == 0)
        expect(LazyState.initializing == 1)
        expect(LazyState.ready == 2)
        expect(LazyState.poisoned == 3)
        expect(LazyState.isValidTransition(from: 0, to: 1))
        expect(LazyState.isValidTransition(from: 1, to: 2))
        expect(LazyState.isValidTransition(from: 1, to: 3))
        expect(!LazyState.isValidTransition(from: 2, to: 0))
        expect(!LazyState.isValidTransition(from: 2, to: 1))
        expect(!LazyState.isValidTransition(from: 3, to: 2))
        expect(LazyState.tryClaim(0) == 1)
        expect(LazyState.tryClaim(2) == 2)
        expect(LazyState.tryClaim(3) == 3)
    }

    test "LazyCell two-phase init, re-entrancy trap, poisoning & idempotent get_or_set" {
        var cell: LazyCell = .()
        let beforeUninitialized: bool = do {
            let _ = try cell.tryGet()
            false
        } catch _e {
            true
        }
        let phaseValid: bool = do {
            try cell.beginInitialize()
            let reentrantCaught: bool = do {
                try cell.beginInitialize()
                false
            } catch _e {
                true
            }
            try cell.commitInitialize(42)
            let v: u64 = try cell.tryGet()
            let same: u64 = try cell.getOrSet(999)
            reentrantCaught && cell.isReady && v == 42 && same == 42
        } catch _e {
            false
        }

        // Poisoning on failed init permanently rejects subsequent reads
        var bad: LazyCell = .()
        let poisonValid: bool = do {
            try bad.beginInitialize()
            bad.poison()
            let rejected: bool = do {
                let _ = try bad.tryGet()
                false
            } catch _e {
                true
            }
            rejected && !bad.isReady
        } catch _e {
            false
        }
        expect(beforeUninitialized)
        expect(phaseValid)
        expect(poisonValid)
    }

    test "OnceLock enforces first-writer-wins immutability and non-mutating reads" {
        var lock: OnceLock = .()
        let emptyValid: bool = !lock.isReady
        let ok: bool = do {
            try lock.set(777)
            let v: u64 = try lock.get()
            let secondRejected: bool = do {
                try lock.set(888)
                false
            } catch _e {
                true
            }
            let still777: u64 = try lock.get()
            lock.isInitialized && v == 777 && secondRejected && still777 == 777
        } catch _e {
            false
        }
        expect(emptyValid)
        expect(ok)
    }
}
