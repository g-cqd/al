/// `al` exact reduced rational arithmetic (`Rational`) and `QF_UF` congruence closure (`EufSolver`).
///
/// Shared foundation for `al.std.formal.cdcl_t` (Exact Rational Simplex `QF_LRA`/`QF_LIA` and `CDCL(T)`).
///
/// ```al
/// let a: Rational = Rational.make(1, 2)
/// let b: Rational = Rational.make(1, 3)
/// let s: Rational = Rational.add(a, b)
/// expect(s.num == 5 && s.den == 6)
/// ```
proven mod al.std.formal.euf

use al.std.core.ops
use al.std.formal.checked_math

/// Exact reduced rational number `num / den` (`den > 0`, `gcd(|num|, den) == 1`; `den == 0` denotes overflow sentinel).
pub struct Rational: Equatable, Hashable, Sendable {
    /// Signed numerator.
    pub let num: i64
    /// Strictly positive denominator (`>= 1` for valid rationals; `0` denotes arithmetic overflow).
    pub let den: i64

    /// `true` iff this rational did not overflow (`den > 0`).
    pub var isValid: bool { self.den > 0 }

    /// Overflow sentinel (`0 / 0`).
    pub static fun overflow() -> Rational { Rational(num: 0, den: 0) }

    private static fun absI64(_ x: i64) -> u64 {
        x < 0 ? (0 -% (x as u64)) : (x as u64)
    }

    private static fun gcdU64(_ a0: u64, _ b0: u64) -> u64 {
        var a: u64 = a0
        var b: u64 = b0
        for _step in 0..128 {
            if b == 0 {
                return a == 0 ? 1 : a
            }
            let r: u64 = a % b
            a = b
            b = r
        }
        1
    }

    /// Constructs a normalized [[Rational]] with `den > 0` and `gcd(|num|, den) == 1`.
    pub static fun make(_ n0: i64, _ d0: i64) -> Rational {
        if d0 == 0 || d0 == -9223372036854775807 -% 1 {
            return Rational(num: 0, den: 1)
        }
        let n1: i64 = d0 < 0 ? (0 -% n0) : n0
        let d1: i64 = d0 < 0 ? (0 -% d0) : d0
        if n1 == 0 || d1 <= 0 {
            return Rational(num: 0, den: 1)
        }
        let g: u64 = Rational.gcdU64(Rational.absI64(n1), d1 as u64)
        let gn = g as i64
        if gn <= 0 {
            return Rational(num: n1, den: d1)
        }
        Rational(num: n1 / gn, den: d1 / gn)
    }

    /// Canonical `std/` constructor alias for `make(_:_:)`.
    pub static fun create(_ n0: i64, _ d0: i64) -> Rational {
        Rational.make(n0, d0)
    }

    /// Returns the integer rational `v / 1`.
    pub static fun fromInt(_ v: i64) -> Rational { Rational(num: v, den: 1) }

    /// Exact checked rational addition `a + b` (returns `Rational.overflow()` on `i64` overflow).
    pub static fun addChecked(_ a: Rational, _ b: Rational) -> Rational {
        if a.den <= 0 || b.den <= 0 {
            return Rational.overflow()
        }
        let g: u64 = Rational.gcdU64(a.den as u64, b.den as u64)
        let ad: i64 = a.den / (g as i64)
        let bd: i64 = b.den / (g as i64)
        let p1: CheckedI64 = CheckedI64.mul(a.num, bd)
        let p2: CheckedI64 = CheckedI64.mul(b.num, ad)
        let den: CheckedI64 = CheckedI64.mul(a.den, bd)
        if !p1.valid || !p2.valid || !den.valid {
            return Rational.overflow()
        }
        let sum: CheckedI64 = CheckedI64.add(p1.value, p2.value)
        if !sum.valid {
            return Rational.overflow()
        }
        Rational.make(sum.value, den.value)
    }

    /// Exact checked rational subtraction `a - b` (returns `Rational.overflow()` on `i64` overflow).
    pub static fun subChecked(_ a: Rational, _ b: Rational) -> Rational {
        let nb: CheckedI64 = CheckedI64.neg(b.num)
        if !nb.valid {
            return Rational.overflow()
        }
        Rational.addChecked(a, Rational(num: nb.value, den: b.den))
    }

    /// Exact checked rational multiplication `a * b` (returns `Rational.overflow()` on `i64` overflow).
    pub static fun mulChecked(_ a: Rational, _ b: Rational) -> Rational {
        if a.den <= 0 || b.den <= 0 {
            return Rational.overflow()
        }
        if a.num == 0 || b.num == 0 {
            return Rational(num: 0, den: 1)
        }
        let g1: u64 = Rational.gcdU64(Rational.absI64(a.num), b.den as u64)
        let g2: u64 = Rational.gcdU64(Rational.absI64(b.num), a.den as u64)
        let num: CheckedI64 = CheckedI64.mul(a.num / (g1 as i64), b.num / (g2 as i64))
        let den: CheckedI64 = CheckedI64.mul(a.den / (g2 as i64), b.den / (g1 as i64))
        if !num.valid || !den.valid {
            return Rational.overflow()
        }
        Rational.make(num.value, den.value)
    }

    /// Exact checked rational division `a / b` (returns `Rational.overflow()` on division by 0 or `i64` overflow).
    pub static fun divChecked(_ a: Rational, _ b: Rational) -> Rational {
        if b.num == 0 || a.den <= 0 || b.den <= 0 {
            return Rational.overflow()
        }
        if b.num == CheckedI64.minVal {
            return Rational.overflow()
        }
        let inv: Rational = b.num < 0 ? Rational(num: 0 -% b.den, den: 0 -% b.num) : Rational(num: b.den, den: b.num)
        Rational.mulChecked(a, inv)
    }

    /// Exact rational addition `a + b`.
    pub static fun add(_ a: Rational, _ b: Rational) -> Rational {
        let r: Rational = Rational.addChecked(a, b)
        r.isValid ? r : Rational(num: 0, den: 1)
    }

    /// Exact rational subtraction `a - b`.
    pub static fun sub(_ a: Rational, _ b: Rational) -> Rational {
        let r: Rational = Rational.subChecked(a, b)
        r.isValid ? r : Rational(num: 0, den: 1)
    }

    /// Exact rational multiplication `a * b`.
    pub static fun mul(_ a: Rational, _ b: Rational) -> Rational {
        let r: Rational = Rational.mulChecked(a, b)
        r.isValid ? r : Rational(num: 0, den: 1)
    }

    /// Exact rational division `a / b` (returns `0/1` if `b.num == 0`).
    pub static fun div(_ a: Rational, _ b: Rational) -> Rational {
        let r: Rational = Rational.divChecked(a, b)
        r.isValid ? r : Rational(num: 0, den: 1)
    }

    /// Overflow-free exact comparison over `ℚ`: `-1` if `a < b`, `0` if `a == b`, `1` if `a > b`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun cmp(_ a: Rational, _ b: Rational) -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result >= -1 && result <= 1
    } {
        if a.den <= 0 || b.den <= 0 {
            return 0
        }
        CheckedI64.cmpSignedPosProducts(a.num, b.den, b.num, a.den)
    }

    /// Returns `true` iff `r` is an exact integer (`den == 1`).
    pub static fun isInteger(_ r: Rational) -> bool { r.den == 1 }

    /// Exact mathematical floor `⌊num / den⌋`.
    pub static fun floorInt(_ r: Rational) -> i64 {
        if r.den <= 0 {
            return 0
        }
        let q: i64 = r.num / r.den
        let rem: i64 = r.num % r.den
        (rem < 0) ? (q -% 1) : q
    }

    /// Exact mathematical ceiling `⌈num / den⌉`.
    pub static fun ceilInt(_ r: Rational) -> i64 {
        if r.den <= 0 {
            return 0
        }
        let q: i64 = r.num / r.den
        let rem: i64 = r.num % r.den
        (rem > 0) ? (q +% 1) : q
    }
}

/// Congruence-closure decision procedure for Equality with Uninterpreted Functions (`QF_UF`).
pub struct EufSolver: Sendable {
    private static fun find(_ parent: Span<u32>, _ x0: u32) -> u32 {
        var x: u32 = x0
        for _step in 0..256 {
            let p: u32 = parent[x as usize]
            if p == x {
                return x
            }
            x = p
        }
        x
    }

    private static fun merge(
        _ a: u32,
        _ b: u32,
        parent: inout Span<u32>,
        undoChild: inout Span<u32>,
        undoLen: inout Span<usize>
    ) -> bool {
        let ra: u32 = EufSolver.find(parent, a)
        let rb: u32 = EufSolver.find(parent, b)
        if ra == rb {
            return false
        }
        let child: u32 = ra > rb ? ra : rb
        let root: u32 = ra > rb ? rb : ra
        parent[child as usize] = root
        let u: usize = undoLen[0]
        if u < undoChild.count {
            undoChild[u] = child
            undoLen[0] = u +% 1
        }
        true
    }

    /// Backtracks all union-find merges down to saved undo-trail length `mark`.
    pub static fun backtrack(parent: inout Span<u32>, _ undoChild: Span<u32>, undoLen: inout Span<usize>, to mark: usize) {
        for _step in 0..1024 {
            if undoLen[0] <= mark {
                break
            }
            undoLen[0] -%= 1
            let c: u32 = undoChild[undoLen[0]]
            if (c as usize) < parent.count {
                parent[c as usize] = c
            }
        }
    }

    private static fun runCongruencePass(
        _ apps: Span<u32>,
        numApps: usize,
        parent: inout Span<u32>,
        undoChild: inout Span<u32>,
        undoLen: inout Span<usize>
    ) -> bool {
        var changed = false
        for i in 0..numApps {
            let fnI: u32 = apps[i *% 4 +% 1]
            let a0I: u32 = EufSolver.find(parent, apps[i *% 4 +% 2])
            let rawA1I: u32 = apps[i *% 4 +% 3]
            let a1I: u32 = rawA1I == 0xFFFF_FFFF ? 0xFFFF_FFFF : EufSolver.find(parent, rawA1I)
            for j in (i +% 1)..numApps {
                if apps[j *% 4 +% 1] != fnI {
                    continue
                }
                let a0J: u32 = EufSolver.find(parent, apps[j *% 4 +% 2])
                let rawA1J: u32 = apps[j *% 4 +% 3]
                let a1J: u32 = rawA1J == 0xFFFF_FFFF ? 0xFFFF_FFFF : EufSolver.find(parent, rawA1J)
                if a0I == a0J && a1I == a1J && EufSolver.merge(apps[i *% 4], apps[j *% 4], &parent, &undoChild, &undoLen) {
                    changed = true
                }
            }
        }
        changed
    }

    private static fun propagateCongruences(
        _ apps: Span<u32>,
        numApps: usize,
        parent: inout Span<u32>,
        undoChild: inout Span<u32>,
        undoLen: inout Span<usize>
    ) {
        for _round in 0..256 {
            if !EufSolver.runCongruencePass(apps, numApps: numApps, &parent, &undoChild, &undoLen) {
                break
            }
        }
    }

    /// Checks satisfiability of a `QF_UF` conjunction (`eqs`, `neqs`, `apps`).
    /// Returns `true` if consistent (SAT), `false` if a disequality is violated by congruence closure (UNSAT).
    pub static fun checkSatisfiable(
        numTerms: usize,
        _ apps: Span<u32>,
        numApps: usize,
        _ eqs: Span<u32>,
        numEqs: usize,
        _ neqs: Span<u32>,
        numNeqs: usize
    ) -> bool {
        if numTerms == 0 || numTerms > 256 || numApps *% 4 > apps.count || numEqs *% 2 > eqs.count || numNeqs *% 2 > neqs.count {
            return false
        }
        var parent = Span<u32>(stack: 256)
        var undoChild = Span<u32>(stack: 256)
        var undoLen: Span<usize> = [0]
        for i in 0..numTerms {
            parent[i] = i as u32
        }
        for i in 0..numEqs {
            let _m: bool = EufSolver.merge(eqs[i *% 2], eqs[i *% 2 +% 1], &parent, &undoChild, &undoLen)
        }
        EufSolver.propagateCongruences(apps, numApps: numApps, &parent, &undoChild, &undoLen)
        for i in 0..numNeqs {
            if EufSolver.find(parent, neqs[i *% 2]) == EufSolver.find(parent, neqs[i *% 2 +% 1]) {
                return false
            }
        }
        true
    }
}

#assert(reflect.sizeOf(Rational) == 16)
#assert(reflect.alignOf(Rational) == 8)
#assert(reflect.hasField(Rational, "num"))
#assert(reflect.hasField(Rational, "den"))
#assert(reflect.isValueType(Rational))

suite "std.formal.euf — Rational Arithmetic & EUF Congruence Closure" {
    test "EUF congruence closure proves a==b => f(f(a))==f(f(b)) and detects disequality conflict" {
        let apps: Span<u32> = [
            2, 1, 0, 0xFFFF_FFFF,
            3, 1, 1, 0xFFFF_FFFF,
            4, 1, 2, 0xFFFF_FFFF,
            5, 1, 3, 0xFFFF_FFFF
        ]
        let eqs: Span<u32> = [0, 1]
        let neqConflict: Span<u32> = [4, 5]
        let neqOk: Span<u32> = [0, 4]
        expect(!EufSolver.checkSatisfiable(numTerms: 6, apps, numApps: 4, eqs, numEqs: 1, neqConflict, numNeqs: 1))
        expect(EufSolver.checkSatisfiable(numTerms: 6, apps, numApps: 4, eqs, numEqs: 1, neqOk, numNeqs: 1))
    }
}
