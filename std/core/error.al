/// Zero-cost typed error handling (`MathError`, `CheckedMath`) demonstrating `throws(E)`, `throw`, `try`, `do/catch`, and `defer(on_error)`.
proven mod al.std.core.error

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in `al`.
pub enum MathError: Error, TextOutputStreamable, Sendable {
    case divisionByZero
    case outOfBounds(usize)
    case shapeMismatch
    case dimensionOverflow
    case aliasedOutput
    case singularMatrix
    case nonPositiveDefinite
    case nonFiniteInput

    /// Returns a compact numeric error tag (`1..8`).
    pub fun code() -> i32
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .divisionByZero { 1 }
            case .outOfBounds(_) { 2 }
            case .shapeMismatch { 3 }
            case .dimensionOverflow { 4 }
            case .aliasedOutput { 5 }
            case .singularMatrix { 6 }
            case .nonPositiveDefinite { 7 }
            case .nonFiniteInput { 8 }
        }
    }

    /// Returns the numeric `Error` code tag for this failure (`1..8`).
    pub fun errorCode() -> i32
    spec { effects no_alloc, no_recursion } { self.code() }

    /// Returns a human-readable diagnostic description of this `MathError`.
    pub fun description() -> Str
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .divisionByZero { "division by zero" }
            case .outOfBounds(_) { "index out of bounds" }
            case .shapeMismatch { "shape mismatch" }
            case .dimensionOverflow { "dimension overflow" }
            case .aliasedOutput { "aliased output buffer" }
            case .singularMatrix { "singular matrix" }
            case .nonPositiveDefinite { "matrix is not positive definite" }
            case .nonFiniteInput { "non-finite floating-point input" }
        }
    }

    /// `TextOutputStreamable`: formats this error (including exact `outOfBounds(index)` payload) straight into `out` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .divisionByZero { out.write(text: b"division by zero") }
            case .outOfBounds(idx) {
                var ib = Span<u8>(stack: 24)
                let n: usize = TextFormatBuf.formatU64(idx as u64, into: &ib)
                out.write(text: b"index out of bounds (") && out.write(text: ib[0..n]) && out.write(text: b")")
            }
            case .shapeMismatch { out.write(text: b"shape mismatch") }
            case .dimensionOverflow { out.write(text: b"dimension overflow") }
            case .aliasedOutput { out.write(text: b"aliased output buffer") }
            case .singularMatrix { out.write(text: b"singular matrix") }
            case .nonPositiveDefinite { out.write(text: b"matrix is not positive definite") }
            case .nonFiniteInput { out.write(text: b"non-finite floating-point input") }
        }
    }

    /// Formats this error into an owned `String` (inline SSO for short descriptions).
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// `al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`,
/// `defer`, and `defer(on_error)` with zero stack-unwinding overhead.
pub struct CheckedMath: Sendable {
    /// Divides `a` by `b`, throwing [[MathError]] when `b == 0`.
    ///
    /// `FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.
    ///
    /// ```al
    /// let q: u64 = do { try CheckedMath.divide(42, by: 6) } catch _ { 0 }
    /// let fallback: u64 = do { try CheckedMath.divide(42, by: 0) } catch e { e.code() as u64 }
    /// q == 7 && fallback == 1
    /// ```
    ///
    /// @param a Unsigned 64-bit dividend.
    /// @param b Unsigned 64-bit divisor; zero throws instead of trapping.
    /// @returns Exact integer quotient `a / b`.
    /// @throws MathError [[MathError.divisionByZero]] when `b == 0`.
    /// @see CheckedMath.divideTwice
    pub static fun divide(_ a: u64, by b: u64) throws(MathError) -> u64
    spec {
        ensures result == a / b
    } {
        if b == 0 {
            throw .divisionByZero
        }
        a / b
    }

    /// Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.
    pub static fun divideTwice(_ a: u64, by b: u64, then c: u64, stats: inout Span<u64>) throws(MathError) -> u64
    spec {
        requires stats.count >= 2
    } {
        defer {
            stats[0] +%= 1
        }
        defer(on_error) {
            stats[1] +%= 1
        }
        if b == 0 || c == 0 {
            throw .divisionByZero
        }
        let q1: u64 = try CheckedMath.divide(a, by: b)
        let q2: u64 = try CheckedMath.divide(q1, by: c)
        q2
    }

    /// Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.
    pub static fun elementAt(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64
    spec { effects no_alloc, no_recursion } {
        if idx >= xs.count {
            throw .outOfBounds(idx)
        }
        xs[idx]
    }

    /// Sums two elements using `try` propagation.
    pub static fun sumPair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64
    spec { effects no_alloc, no_recursion } {
        let a: u64 = try CheckedMath.elementAt(xs, at: i)
        let b: u64 = try CheckedMath.elementAt(xs, at: j)
        a +% b
    }
}

suite "Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)" {
    throws test "Typed throws(MathError) happy path propagates cleanly without firing defer(on_error)" {
        var stats: Span<u64> = [0, 0]
        let q: u64 = try CheckedMath.divideTwice(100, by: 5, then: 2, &stats)
        expect(q == 10)
        expect(stats[0] == 1)
        expect(stats[1] == 0)
    }

    test "do { ... } catch err catches typed MathError payloads and triggers defer(on_error)" {
        var stats: Span<u64> = [0, 0]
        let divideErrorCode: i32 = do {
            let _v: u64 = try CheckedMath.divideTwice(100, by: 0, then: 2, &stats)
            0
        } catch err {
            err.code()
        }

        let xs: Span<u64> = [10, 20, 30]
        let badIndex: usize = do {
            let _s: u64 = try CheckedMath.sumPair(xs, 0, 99)
            0
        } catch err {
            switch err {
                case .divisionByZero { 0 }
                case .outOfBounds(i) { i }
                default { 0 }
            }
        }
        expect(divideErrorCode == 1)
        expect(stats[0] == 1)
        expect(stats[1] == 1)
        expect(badIndex == 99)
    }
}
