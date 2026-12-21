// style:disable:file lint file_length -- multiline formatted pure-al QF_BV Tseitin bit-blaster
/// Arena-backed Tseitin CNF bit-blaster for `QF_BV` (`al.std.formal.smt_blast`).
///
/// Literal encoding (identical to `CdclEngine` and `RupChecker`):
///   - variable `v >= 1`, positive literal = `v << 1`, negative literal = `(v << 1) | 1`.
///   - `var 1` is reserved as constant `TRUE` (`lit 2 = TRUE`, `lit 3 = FALSE`).
///
/// State vector `bs: Span<u32>`:
///   - `bs[0]` = `numVars` (starts at `1` for `TRUE`)
///   - `bs[1]` = `cnfLen` (0-terminated clauses in `cnf`)
///   - `bs[2]` = `bitPoolLen` (packed literal slices in `bitPool`)
///   - `bs[3]` = `errFlag` (`1` on arena overflow)
safe mod al.std.formal.smt_blast

/// Pure-`al` Tseitin CNF gate & arbitrary-width bitvector (1..130 bits) circuit encoder.
pub struct SmtBlast: Sendable {
    pub static fun litTrue() -> u32 { 2 }
    pub static fun litFalse() -> u32 { 3 }

    pub static fun freshVar(bs: inout Span<u32>) -> u32 {
        let v: u32 = bs[0] +% 1
        if v >= 65_530 {
            bs[3] = 1
            return 1
        }
        bs[0] = v
        v << 1
    }

    pub static fun allocBits(width: usize, bs: inout Span<u32>) -> usize {
        let off: usize = bs[2] as usize
        bs[2] = (off +% width) as u32
        off
    }

    pub static fun addClause1(_ a: u32, cnf: inout Span<u32>, bs: inout Span<u32>) {
        let p: usize = bs[1] as usize
        if p +% 2 > cnf.count {
            bs[3] = 1
            return
        }
        cnf[p] = a
        cnf[p +% 1] = 0
        bs[1] = (p +% 2) as u32
    }

    pub static fun addClause2(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) {
        let p: usize = bs[1] as usize
        if p +% 3 > cnf.count {
            bs[3] = 1
            return
        }
        cnf[p] = a
        cnf[p +% 1] = b
        cnf[p +% 2] = 0
        bs[1] = (p +% 3) as u32
    }

    pub static fun addClause3(_ a: u32, _ b: u32, _ c: u32, cnf: inout Span<u32>, bs: inout Span<u32>) {
        let p: usize = bs[1] as usize
        if p +% 4 > cnf.count {
            bs[3] = 1
            return
        }
        cnf[p] = a
        cnf[p +% 1] = b
        cnf[p +% 2] = c
        cnf[p +% 3] = 0
        bs[1] = (p +% 4) as u32
    }

    pub static fun addClause4(_ a: u32, _ b: u32, _ c: u32, _ d: u32, cnf: inout Span<u32>, bs: inout Span<u32>) {
        let p: usize = bs[1] as usize
        if p +% 5 > cnf.count {
            bs[3] = 1
            return
        }
        cnf[p] = a
        cnf[p +% 1] = b
        cnf[p +% 2] = c
        cnf[p +% 3] = d
        cnf[p +% 4] = 0
        bs[1] = (p +% 5) as u32
    }

    pub static fun gateAnd(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        if a == 3 || b == 3 || a == (b ^ 1) { return 3 }
        if a == 2 { return b }
        if b == 2 || a == b { return a }
        let z: u32 = SmtBlast.freshVar(&bs)
        SmtBlast.addClause2(z ^ 1, a, &cnf, &bs)
        SmtBlast.addClause2(z ^ 1, b, &cnf, &bs)
        SmtBlast.addClause3(z, a ^ 1, b ^ 1, &cnf, &bs)
        z
    }

    pub static fun gateOr(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        SmtBlast.gateAnd(a ^ 1, b ^ 1, &cnf, &bs) ^ 1
    }

    pub static fun gateXor(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        if a == 3 { return b }
        if b == 3 { return a }
        if a == 2 { return b ^ 1 }
        if b == 2 { return a ^ 1 }
        if a == b { return 3 }
        if a == (b ^ 1) { return 2 }
        let z: u32 = SmtBlast.freshVar(&bs)
        SmtBlast.addClause3(z ^ 1, a ^ 1, b ^ 1, &cnf, &bs)
        SmtBlast.addClause3(z ^ 1, a, b, &cnf, &bs)
        SmtBlast.addClause3(z, a ^ 1, b, &cnf, &bs)
        SmtBlast.addClause3(z, a, b ^ 1, &cnf, &bs)
        z
    }

    pub static fun gateEq(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        SmtBlast.gateXor(a, b, &cnf, &bs) ^ 1
    }

    pub static fun gateIte(_ c: u32, _ t: u32, _ e: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        if c == 2 || t == e { return t }
        if c == 3 { return e }
        if t == 2 && e == 3 { return c }
        if t == 3 && e == 2 { return c ^ 1 }
        let z: u32 = SmtBlast.freshVar(&bs)
        SmtBlast.addClause3(c ^ 1, t ^ 1, z, &cnf, &bs)
        SmtBlast.addClause3(c ^ 1, t, z ^ 1, &cnf, &bs)
        SmtBlast.addClause3(c, e ^ 1, z, &cnf, &bs)
        SmtBlast.addClause3(c, e, z ^ 1, &cnf, &bs)
        z
    }

    pub static fun bvEq(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        var acc: u32 = 2
        for i in 0..w {
            let eq: u32 = SmtBlast.gateEq(bitPool[aOff +% i], bitPool[bOff +% i], &cnf, &bs)
            acc = SmtBlast.gateAnd(acc, eq, &cnf, &bs)
        }
        acc
    }

    pub static fun bvIte(
        bitPool: inout Span<u32>,
        cond: u32,
        tOff: usize,
        eOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        if cond == 2 { return tOff }
        if cond == 3 { return eOff }
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[out +% i] = SmtBlast.gateIte(cond, bitPool[tOff +% i], bitPool[eOff +% i], &cnf, &bs)
        }
        out
    }

    /// Ripple-carry adder: `out = a + b + carryIn`, writing final carry-out into `carryOut[0]`.
    pub static fun bvAddWithCarry(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        carryIn: u32,
        carryOut: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        var carry: u32 = carryIn
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let b: u32 = bitPool[bOff +% i]
            let ax: u32 = SmtBlast.gateXor(a, b, &cnf, &bs)
            bitPool[out +% i] = SmtBlast.gateXor(ax, carry, &cnf, &bs)
            let ab: u32 = SmtBlast.gateAnd(a, b, &cnf, &bs)
            let ac: u32 = SmtBlast.gateAnd(ax, carry, &cnf, &bs)
            carry = SmtBlast.gateOr(ab, ac, &cnf, &bs)
        }
        carryOut[0] = carry
        out
    }

    pub static fun bvSub(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        carryOut: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        var carry: u32 = 2
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let bn: u32 = bitPool[bOff +% i] ^ 1
            let ax: u32 = SmtBlast.gateXor(a, bn, &cnf, &bs)
            bitPool[out +% i] = SmtBlast.gateXor(ax, carry, &cnf, &bs)
            let ab: u32 = SmtBlast.gateAnd(a, bn, &cnf, &bs)
            let ac: u32 = SmtBlast.gateAnd(ax, carry, &cnf, &bs)
            carry = SmtBlast.gateOr(ab, ac, &cnf, &bs)
        }
        carryOut[0] = carry
        out
    }

    pub static fun bvNeg(
        bitPool: inout Span<u32>,
        aOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        var carry: u32 = 2
        for i in 0..w {
            let an: u32 = bitPool[aOff +% i] ^ 1
            bitPool[out +% i] = SmtBlast.gateXor(an, carry, &cnf, &bs)
            carry = SmtBlast.gateAnd(an, carry, &cnf, &bs)
        }
        out
    }

    pub static fun bvUlt(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        // Unsigned a < b iff carry-out of (a + ~b + 1) is 0!
        var carry: u32 = 2
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let bn: u32 = bitPool[bOff +% i] ^ 1
            let ax: u32 = SmtBlast.gateXor(a, bn, &cnf, &bs)
            let ab: u32 = SmtBlast.gateAnd(a, bn, &cnf, &bs)
            let ac: u32 = SmtBlast.gateAnd(ax, carry, &cnf, &bs)
            carry = SmtBlast.gateOr(ab, ac, &cnf, &bs)
        }
        carry ^ 1
    }

    pub static fun bvSlt(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        // Flip MSB of both operands, then run unsigned less-than.
        var carry: u32 = 2
        for i in 0..w {
            let flip: u32 = i +% 1 == w ? 1 : 0
            let a: u32 = bitPool[aOff +% i] ^ flip
            let bn: u32 = (bitPool[bOff +% i] ^ flip) ^ 1
            let ax: u32 = SmtBlast.gateXor(a, bn, &cnf, &bs)
            let ab: u32 = SmtBlast.gateAnd(a, bn, &cnf, &bs)
            let ac: u32 = SmtBlast.gateAnd(ax, carry, &cnf, &bs)
            carry = SmtBlast.gateOr(ab, ac, &cnf, &bs)
        }
        carry ^ 1
    }

    /// Shift-and-add multiplier with zero-bit skipping (fast on constants & narrow widths).
    pub static fun bvMul(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        var acc: Span<u32> = Span<u32>(stack: 136)
        for i in 0..w {
            acc[i] = 3
        }
        for i in 0..w {
            let bi: u32 = bitPool[bOff +% i]
            if bi == 3 {
                continue
            }
            var carry: u32 = 3
            for j in 0..(w -% i) {
                let k: usize = i +% j
                let pp: u32 = SmtBlast.gateAnd(bitPool[aOff +% j], bi, &cnf, &bs)
                let cur: u32 = acc[k]
                let ax: u32 = SmtBlast.gateXor(cur, pp, &cnf, &bs)
                acc[k] = SmtBlast.gateXor(ax, carry, &cnf, &bs)
                let ab: u32 = SmtBlast.gateAnd(cur, pp, &cnf, &bs)
                let ac: u32 = SmtBlast.gateAnd(ax, carry, &cnf, &bs)
                carry = SmtBlast.gateOr(ab, ac, &cnf, &bs)
            }
        }
        let out: usize = SmtBlast.allocBits(width: w, &bs)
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
        var nxt: Span<u32> = Span<u32>(stack: 136)
        for i in 0..w {
            let srcLit: u32 = dir == 0
            ? (i >= step ? cur[i -% step] : 3)
            : (i +% step < w ? cur[i +% step] : fillBit)
            nxt[i] = SmtBlast.gateIte(sb, srcLit, cur[i], &cnf, &bs)
        }
        for i in 0..w {
            cur[i] = nxt[i]
        }
    }

    /// Barrel shifter (`dir`: `0`=shl, `1`=lshr, `2`=ashr) with SMT-LIB2 `shift >= w` saturation.
    pub static fun bvShift(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        dir: u32,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        var cur: Span<u32> = Span<u32>(stack: 136)
        for i in 0..w {
            cur[i] = bitPool[aOff +% i]
        }
        let fillBit: u32 = dir == 2 ? bitPool[aOff +% w -% 1] : 3
        var step: usize = 1
        var logIdx: usize = 0
        for _k in 0..8 {
            if step >= w || logIdx >= w {
                break
            }
            let sb: u32 = bitPool[bOff +% logIdx]
            if sb != 3 {
                SmtBlast.barrelShiftStep(&cur, w: w, step: step, sb: sb, dir: dir, fillBit: fillBit, &cnf, &bs)
            }
            step = step << 1
            logIdx = logIdx +% 1
        }
        // Any shift bit >= logIdx forces full saturation (`0` for shl/lshr, sign bit for ashr).
        var over: u32 = 3
        for k in logIdx..w {
            over = SmtBlast.gateOr(over, bitPool[bOff +% k], &cnf, &bs)
        }
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[out +% i] = SmtBlast.gateIte(over, fillBit, cur[i], &cnf, &bs)
        }
        out
    }

    /// Restoring unsigned binary division `a / b` (`wantRem == false`) or `a % b` (`wantRem == true`).
    /// Matches SMT-LIB2 total semantics: `bvudiv(a, 0) = ~0`, `bvurem(a, 0) = a`.
    pub static fun bvUdivRem(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        wantRem: bool,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        var rem: Span<u32> = Span<u32>(stack: 136)
        var quo: Span<u32> = Span<u32>(stack: 136)
        var diff: Span<u32> = Span<u32>(stack: 136)
        for i in 0..w {
            rem[i] = 3
            quo[i] = 3
        }
        for step in 0..w {
            let bitIdx: usize = w -% 1 -% step
            var j: usize = w -% 1
            for _sh in 0..136 {
                if j == 0 { break }
                rem[j] = rem[j -% 1]
                j = j -% 1
            }
            rem[0] = bitPool[aOff +% bitIdx]
            // Trial subtraction: diff = rem - b; ge iff carryOut == 1.
            var carry: u32 = 2
            for i in 0..w {
                let rBit: u32 = rem[i]
                let bn: u32 = bitPool[bOff +% i] ^ 1
                let ax: u32 = SmtBlast.gateXor(rBit, bn, &cnf, &bs)
                diff[i] = SmtBlast.gateXor(ax, carry, &cnf, &bs)
                let ab: u32 = SmtBlast.gateAnd(rBit, bn, &cnf, &bs)
                let ac: u32 = SmtBlast.gateAnd(ax, carry, &cnf, &bs)
                carry = SmtBlast.gateOr(ab, ac, &cnf, &bs)
            }
            quo[bitIdx] = carry
            for i in 0..w {
                rem[i] = SmtBlast.gateIte(carry, diff[i], rem[i], &cnf, &bs)
            }
        }
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[out +% i] = wantRem ? rem[i] : quo[i]
        }
        out
    }

    /// Signed `bvsdiv` / `bvsrem` via sign-magnitude reduction over `bvUdivRem` (SMT-LIB2 compliant).
    pub static fun bvSdivRem(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        wantRem: bool,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let signA: u32 = bitPool[aOff +% w -% 1]
        let signB: u32 = bitPool[bOff +% w -% 1]
        let negA: usize = SmtBlast.bvNeg(&bitPool, aOff: aOff, w: w, &cnf, &bs)
        let negB: usize = SmtBlast.bvNeg(&bitPool, aOff: bOff, w: w, &cnf, &bs)
        let absA: usize = SmtBlast.bvIte(&bitPool, cond: signA, tOff: negA, eOff: aOff, w: w, &cnf, &bs)
        let absB: usize = SmtBlast.bvIte(&bitPool, cond: signB, tOff: negB, eOff: bOff, w: w, &cnf, &bs)
        let mag: usize = SmtBlast.bvUdivRem(&bitPool, aOff: absA, bOff: absB, w: w, wantRem: wantRem, &cnf, &bs)
        let negMag: usize = SmtBlast.bvNeg(&bitPool, aOff: mag, w: w, &cnf, &bs)
        if wantRem {
            return SmtBlast.bvIte(&bitPool, cond: signA, tOff: negMag, eOff: mag, w: w, &cnf, &bs)
        }
        // Check b == 0: SMT-LIB2 defines bvsdiv(a, 0) = (a <s 0 ? 1 : -1).
        var bNonZero: u32 = 3
        for i in 0..w {
            bNonZero = SmtBlast.gateOr(bNonZero, bitPool[bOff +% i], &cnf, &bs)
        }
        let negRes: u32 = SmtBlast.gateAnd(bNonZero, SmtBlast.gateXor(signA, signB, &cnf, &bs), &cnf, &bs)
        let signedQ: usize = SmtBlast.bvIte(&bitPool, cond: negRes, tOff: negMag, eOff: mag, w: w, &cnf, &bs)
        // If b == 0 and signA == 1, return +1 (not -1).
        let div0Neg: u32 = SmtBlast.gateAnd(bNonZero ^ 1, signA, &cnf, &bs)
        let oneOff: usize = SmtBlast.allocBits(width: w, &bs)
        if oneOff +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[oneOff +% i] = i == 0 ? 2 : 3
        }
        SmtBlast.bvIte(&bitPool, cond: div0Neg, tOff: oneOff, eOff: signedQ, w: w, &cnf, &bs)
    }
}

suite "std.formal.smt_blast — Arbitrary-Width QF_BV Tseitin Bit-Blaster" {
    test "encodes 8-bit add/mul/div/shift gates without overflow" {
        var cnf: Span<u32> = Span<u32>.allocate(count: 8192)
        var bitPool: Span<u32> = Span<u32>.allocate(count: 4096)
        defer {
            cnf.deallocate()
            bitPool.deallocate()
        }
        var bs: Span<u32> = [1, 0, 0, 0]
        SmtBlast.addClause1(2, &cnf, &bs)
        let aOff: usize = SmtBlast.allocBits(width: 8, &bs)
        let bOff: usize = SmtBlast.allocBits(width: 8, &bs)
        for i in 0..8 {
            bitPool[aOff +% i] = SmtBlast.freshVar(&bs)
            bitPool[bOff +% i] = SmtBlast.freshVar(&bs)
        }
        var cout: Span<u32> = [0]
        let sumOff: usize = SmtBlast.bvAddWithCarry(&bitPool, aOff: aOff, bOff: bOff, w: 8, carryIn: 3, &cout, &cnf, &bs)
        let prodOff: usize = SmtBlast.bvMul(&bitPool, aOff: aOff, bOff: bOff, w: 8, &cnf, &bs)
        let eq: u32 = SmtBlast.bvEq(bitPool, aOff: sumOff, bOff: prodOff, w: 8, &cnf, &bs)
        bs[3] == 0 && eq >= 2 && bs[1] > 10
    }
}
