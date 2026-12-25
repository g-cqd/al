/// Poison-latched bounded buffer writers and scratch zeroing helpers for formal proof engines (`proven mod`, `no_alloc`).
///
/// Eliminates silent truncation bugs (`QfBvBlaster`, `SmtSolver`, `EufSolver`, `LratChecker`):
/// every push latches `poisoned = true` on overflow instead of silently dropping clauses or axioms,
/// and `zeroUsize`/`zeroU8`/`zeroU32` enforce clean scratch initialization on entry.
///
/// ```al
/// var buf = Span<u32>(stack: 2)
/// var w = CheckedU32Writer()
/// expect(w.push(&buf, 10) && w.push(&buf, 20) && !w.push(&buf, 30) && w.poisoned && w.len == 2)
/// ```
proven mod al.std.formal.checked_buf

use al.std.core.ops

/// Poison-latched cursor for writing `u32` streams (CNF literals, clauses, proof hints) into a fixed `Span<u32>`.
pub struct CheckedU32Writer: Equatable, Hashable, Sendable {
    /// Number of valid `u32` words written so far.
    pub var len: usize
    /// Sticky overflow latch: once `true`, the stream is truncated and callers MUST fail closed to `unknown`.
    pub var poisoned: bool

    /// Creates a fresh writer at position `0` with `poisoned == false`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.len == 0 && !result.poisoned
    } {
        CheckedU32Writer(len: 0, poisoned: false)
    }

    /// Appends one `u32` word; latches `poisoned = true` and returns `false` if `buf` is full.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun push(_ buf: inout Span<u32>, _ value: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned || self.len >= buf.count {
            self.poisoned = true
            return false
        }
        buf[self.len] = value
        self.len = self.len +% 1
        true
    }

    /// Appends a 0-terminated unit clause `[a, 0]`; latches `poisoned = true` if space is insufficient.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun pushClause1(_ buf: inout Span<u32>, _ a: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned || self.len +% 2 > buf.count || self.len > buf.count {
            self.poisoned = true
            return false
        }
        buf[self.len] = a
        buf[self.len +% 1] = 0
        self.len = self.len +% 2
        true
    }

    /// Appends a 0-terminated binary clause `[a, b, 0]`; latches `poisoned = true` if space is insufficient.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub mutating fun pushClause2(_ buf: inout Span<u32>, _ a: u32, _ b: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.poisoned || self.len +% 3 > buf.count || self.len > buf.count {
            self.poisoned = true
            return false
        }
        buf[self.len] = a
        buf[self.len +% 1] = b
        buf[self.len +% 2] = 0
        self.len = self.len +% 3
        true
    }

    /// `true` iff no overflow has occurred.
    pub var isHealthy: bool { !self.poisoned }
}

/// Zero-initialization helpers guaranteeing reused scratch spans never leak stale entries across solver runs.
pub struct FreshScratch: Sendable {
    /// Zeroes every element of `buf`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun zeroUsize(_ buf: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..buf.count {
            buf[i] = 0
        }
    }

    /// Zeroes every element of `buf`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun zeroU32(_ buf: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..buf.count {
            buf[i] = 0
        }
    }

    /// Zeroes every element of `buf`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun zeroU8(_ buf: inout Span<u8>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..buf.count {
            buf[i] = 0
        }
    }
}

#assert(reflect.sizeOf(CheckedU32Writer) == 16)
#assert(reflect.alignOf(CheckedU32Writer) == 8)
#assert(reflect.hasField(CheckedU32Writer, "len"))
#assert(reflect.hasField(CheckedU32Writer, "poisoned"))
#assert(reflect.isValueType(CheckedU32Writer))
#assert(!reflect.isLinear(CheckedU32Writer))

suite "al.std.formal.checked_buf — Poison-Latched CheckedU32Writer & FreshScratch" {
    test "CheckedU32Writer latches poisoned permanently on overflow and never drops silently" {
        var cnf = Span<u32>(stack: 4)
        var w = CheckedU32Writer()
        expect(w.pushClause1(&cnf, 2) && w.pushClause1(&cnf, 4) && w.isHealthy && w.len == 4)
        expect(!w.pushClause1(&cnf, 3) && w.poisoned && !w.isHealthy && w.len == 4)
        // Once poisoned, subsequent writes stay poisoned even if a larger buffer were passed
        var big = Span<u32>(stack: 16)
        expect(!w.push(&big, 99) && w.poisoned)
    }

    test "FreshScratch zeroes dirty reused spans completely" {
        var offs: Span<usize> = [9, 8, 7, 6]
        FreshScratch.zeroUsize(&offs)
        expect(offs[0] == 0 && offs[1] == 0 && offs[2] == 0 && offs[3] == 0)
    }
}
