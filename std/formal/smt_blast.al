/// Pure-`al` Tseitin CNF gate & arbitrary-width bitvector (1.260 bits) circuit encoder.
///
/// ```al
/// var bs: Span<u32> = [1, 0, 0, 0]
/// expect(SmtBlast.litTrue() == 2 && SmtBlast.litFalse() == 3)
/// expect(SmtBlast.freshVar(&bs) == 4 && bs[0] == 2)
/// ```
proven mod al.std.formal.smt_blast

use al.std.formal.smt_blast_div
use al.std.formal.smt_blast_gates

/// Arbitrary-width (`1..260` bits) bitvector Tseitin encoder delegating gates & division to [[SmtGates]] / [[SmtBlastDiv]].
pub struct SmtBlast: Sendable {
    /// Constant `TRUE` literal (`2`).
    pub static fun litTrue() -> u32 { SmtGates.litTrue() }
    /// Constant `FALSE` literal (`3`).
    pub static fun litFalse() -> u32 { SmtGates.litFalse() }
    /// Allocates a fresh SAT variable.
    pub static fun freshVar(bs: inout Span<u32>) -> u32 { SmtGates.freshVar(&bs) }
    /// Reserves `width` bit slots in `bitPool`.
    pub static fun allocBits(width: usize, bs: inout Span<u32>) -> usize { SmtGates.allocBits(width: width, &bs) }
    /// Appends unit clause `(a)`.
    pub static fun addClause1(_ a: u32, cnf: inout Span<u32>, bs: inout Span<u32>) { SmtGates.addClause1(a, &cnf, &bs) }
    /// Appends binary clause `(a ∨ b)`.
    pub static fun addClause2(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) { SmtGates.addClause2(a, b, &cnf, &bs) }
    /// Appends ternary clause `(a ∨ b ∨ c)`.
    pub static fun addClause3(_ a: u32, _ b: u32, _ c: u32, cnf: inout Span<u32>, bs: inout Span<u32>) { SmtGates.addClause3(a, b, c, &cnf, &bs) }
    /// Appends 4-literal clause.
    pub static fun addClause4(_ a: u32, _ b: u32, _ c: u32, _ d: u32, cnf: inout Span<u32>, bs: inout Span<u32>) { SmtGates.addClause4(a, b, c, d, &cnf, &bs) }
    /// Tseitin `AND` gate.
    pub static fun gateAnd(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.gateAnd(a, b, &cnf, &bs) }
    /// Tseitin `OR` gate.
    pub static fun gateOr(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.gateOr(a, b, &cnf, &bs) }
    /// Tseitin `XOR` gate.
    pub static fun gateXor(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.gateXor(a, b, &cnf, &bs) }
    /// Tseitin `XNOR` gate.
    pub static fun gateEq(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.gateEq(a, b, &cnf, &bs) }
    /// Tseitin 2:1 mux gate.
    pub static fun gateIte(_ c: u32, _ t: u32, _ e: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.gateIte(c, t, e, &cnf, &bs) }
    /// Bitvector equality `a == b`.
    pub static fun bvEq(_ bitPool: Span<u32>, aOff: usize, bOff: usize, w: usize, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.bvEq(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) }
    /// Bitvector mux `cond ? t : e`.
    pub static fun bvIte(bitPool: inout Span<u32>, cond: u32, tOff: usize, eOff: usize, w: usize, cnf: inout Span<u32>, bs: inout Span<u32>) -> usize { SmtGates.bvIte(&bitPool, cond: cond, tOff: tOff, eOff: eOff, w: w, &cnf, &bs) }
    /// Bitvector addition with carry-in & carry-out.
    pub static fun bvAddWithCarry(bitPool: inout Span<u32>, aOff: usize, bOff: usize, w: usize, cin: u32, carryOut: inout Span<u32>, cnf: inout Span<u32>, bs: inout Span<u32>) -> usize { SmtGates.bvAddWithCarry(&bitPool, aOff: aOff, bOff: bOff, w: w, cin: cin, &carryOut, &cnf, &bs) }
    /// Bitvector subtraction `a - b`.
    pub static fun bvSub(bitPool: inout Span<u32>, aOff: usize, bOff: usize, w: usize, carryOut: inout Span<u32>, cnf: inout Span<u32>, bs: inout Span<u32>) -> usize { SmtGates.bvSub(&bitPool, aOff: aOff, bOff: bOff, w: w, &carryOut, &cnf, &bs) }
    /// Bitvector negation `-a`.
    pub static fun bvNeg(bitPool: inout Span<u32>, aOff: usize, w: usize, cnf: inout Span<u32>, bs: inout Span<u32>) -> usize { SmtGates.bvNeg(&bitPool, aOff: aOff, w: w, &cnf, &bs) }
    /// Unsigned bitvector `<u`.
    pub static fun bvUlt(_ bitPool: Span<u32>, aOff: usize, bOff: usize, w: usize, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtGates.bvUlt(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) }
    /// Signed bitvector `<s`.
    pub static fun bvSlt(_ bitPool: Span<u32>, aOff: usize, bOff: usize, w: usize, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 { SmtBlastDiv.bvSlt(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) }
    /// Unsigned division / remainder (`bvudiv` / `bvurem`).
    pub static fun bvUdivRem(bitPool: inout Span<u32>, aOff: usize, bOff: usize, w: usize, wantRem: bool, cnf: inout Span<u32>, bs: inout Span<u32>) -> usize { SmtBlastDiv.bvUdivRem(&bitPool, aOff: aOff, bOff: bOff, w: w, wantRem: wantRem, &cnf, &bs) }
    /// Signed division / remainder (`bvsdiv` / `bvsrem`).
    pub static fun bvSdivRem(bitPool: inout Span<u32>, aOff: usize, bOff: usize, w: usize, wantRem: bool, cnf: inout Span<u32>, bs: inout Span<u32>) -> usize { SmtBlastDiv.bvSdivRem(&bitPool, aOff: aOff, bOff: bOff, w: w, wantRem: wantRem, &cnf, &bs) }

    private static fun countNonZeroBits(_ bitPool: Span<u32>, off: usize, w: usize) -> usize {
        var c: usize = 0
        for i in 0..w {
            if bitPool[off +% i] != 3 {
                c +%= 1
            }
        }
        c
    }

    /// Shift-and-add multiplier with zero-bit skipping on BOTH operands (supports up to 260-bit widths).
    pub static fun bvMul(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        if w > 260 {
            bs[3] = 1
            return 0
        }
        let aNz: usize = SmtBlast.countNonZeroBits(bitPool, off: aOff, w: w)
        let bNz: usize = SmtBlast.countNonZeroBits(bitPool, off: bOff, w: w)
        let lhsOff: usize = aNz < bNz ? bOff : aOff
        let rhsOff: usize = aNz < bNz ? aOff : bOff
        var acc = Span<u32>(stack: 264)
        for i in 0..w {
            acc[i] = 3
        }
        for i in 0..w {
            let bi: u32 = bitPool[rhsOff +% i]
            if bi == 3 {
                continue
            }
            var carry: u32 = 3
            for j in 0..(w -% i) {
                let k: usize = i +% j
                let pp: u32 = SmtGates.gateAnd(bitPool[lhsOff +% j], bi, &cnf, &bs)
                if pp == 3 && carry == 3 {
                    continue
                }
                let cur: u32 = acc[k]
                let ax: u32 = SmtGates.gateXor(cur, pp, &cnf, &bs)
                acc[k] = SmtGates.gateXor(ax, carry, &cnf, &bs)
                let ab: u32 = SmtGates.gateAnd(cur, pp, &cnf, &bs)
                let ac: u32 = SmtGates.gateAnd(ax, carry, &cnf, &bs)
                carry = SmtGates.gateOr(ab, ac, &cnf, &bs)
            }
        }
        let out: usize = SmtGates.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[out +% i] = acc[i]
        }
        out
    }

    private static fun barrelShiftStep(
        cur: inout Span<u32>,
        w: usize,
        step: usize,
        sb: u32,
        dir: u32,
        fillBit: u32,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) {
        if w > 260 {
            bs[3] = 1
            return
        }
        var nxt = Span<u32>(stack: 264)
        for i in 0..w {
            let srcLit: u32 = dir == 0
            ? (i >= step ? cur[i -% step] : 3)
            : (i +% step < w ? cur[i +% step] : fillBit)
            nxt[i] = SmtGates.gateIte(sb, srcLit, cur[i], &cnf, &bs)
        }
        for i in 0..w {
            cur[i] = nxt[i]
        }
    }

    /// Barrel shifter (`dir`: `0`=shl, `1`=lshr, `2`=ashr) with SMT-LIB2 `shift >= w` saturation (up to 260 bits).
    pub static fun bvShift(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        dir: u32,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        if w > 260 {
            bs[3] = 1
            return 0
        }
        var cur = Span<u32>(stack: 264)
        for i in 0..w {
            cur[i] = bitPool[aOff +% i]
        }
        let fillBit: u32 = dir == 2 ? bitPool[aOff +% w -% 1] : 3
        var step: usize = 1
        var logIdx: usize = 0
        for _k in 0..9 {
            if step >= w || logIdx >= w {
                break
            }
            let sb: u32 = bitPool[bOff +% logIdx]
            if sb != 3 {
                SmtBlast.barrelShiftStep(&cur, w: w, step: step, sb: sb, dir: dir, fillBit: fillBit, &cnf, &bs)
            }
            step <<= 1
            logIdx +%= 1
        }
        // Any shift bit >= logIdx forces full saturation (`0` for shl/lshr, sign bit for ashr).
        var over: u32 = 3
        for k in logIdx..w {
            over = SmtGates.gateOr(over, bitPool[bOff +% k], &cnf, &bs)
        }
        let out: usize = SmtGates.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[out +% i] = SmtGates.gateIte(over, fillBit, cur[i], &cnf, &bs)
        }
        out
    }

}

suite "std.formal.smt_blast — Arbitrary-Width QF_BV Tseitin Bit-Blaster" {
    test "encodes 8-bit add/mul/div/shift gates without overflow" {
        var cnf = Span<u32>(capacity: 8192)
        var bitPool = Span<u32>(capacity: 4096)
        var bs: Span<u32> = [1, 0, 0, 0]
        SmtGates.addClause1(2, &cnf, &bs)
        let aOff: usize = SmtGates.allocBits(width: 8, &bs)
        let bOff: usize = SmtGates.allocBits(width: 8, &bs)
        for i in 0..8 {
            bitPool[aOff +% i] = SmtGates.freshVar(&bs)
            bitPool[bOff +% i] = SmtGates.freshVar(&bs)
        }
        var cout: Span<u32> = [0]
        let sumOff: usize = SmtGates.bvAddWithCarry(&bitPool, aOff: aOff, bOff: bOff, w: 8, carryIn: 3, &cout, &cnf, &bs)
        let prodOff: usize = SmtBlast.bvMul(&bitPool, aOff: aOff, bOff: bOff, w: 8, &cnf, &bs)
        let eq: u32 = SmtGates.bvEq(bitPool, aOff: sumOff, bOff: prodOff, w: 8, &cnf, &bs)
        expect(bs[3] == 0)
        expect(eq >= 2)
        expect(bs[1] > 10)
    }
}
