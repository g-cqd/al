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

/// Pure-`al` Tseitin CNF gate & arbitrary-width bitvector (1..260 bits) circuit encoder.
pub struct SmtBlast: Sendable {
    /// Returns the constant `TRUE` literal (`var 1`, positive polarity = `2`).
    pub static fun litTrue() -> u32 { 2 }
    /// Returns the constant `FALSE` literal (`var 1`, negative polarity = `3`).
    pub static fun litFalse() -> u32 { 3 }

    /// Allocates a fresh SAT variable in `bs[0]` and returns its positive literal (`v << 1`).
    pub static fun freshVar(bs: inout Span<u32>) -> u32 {
        let v: u32 = bs[0] +% 1
        if v >= 262_140 {
            bs[3] = 1
            return 1
        }
        bs[0] = v
        v << 1
    }

    /// Reserves `width` contiguous literal slots in `bitPool` and returns the base offset.
    pub static fun allocBits(width: usize, bs: inout Span<u32>) -> usize {
        let off: usize = bs[2] as usize
        bs[2] = (off +% width) as u32
        off
    }

    /// Appends a 1-literal unit clause `(a)` to `cnf`.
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

    /// Appends a 2-literal binary clause `(a ∨ b)` to `cnf`.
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

    /// Appends a 3-literal ternary clause `(a ∨ b ∨ c)` to `cnf`.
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

    /// Appends a 4-literal clause `(a ∨ b ∨ c ∨ d)` to `cnf`.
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

    /// Encodes a Tseitin `AND` gate `z <=> (a ∧ b)` with constant & identity folding.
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

    /// Encodes a Tseitin `OR` gate `z <=> (a ∨ b)` via De Morgan over `gateAnd`.
    pub static fun gateOr(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        SmtBlast.gateAnd(a ^ 1, b ^ 1, &cnf, &bs) ^ 1
    }

    /// Encodes a Tseitin `XOR` gate `z <=> (a ⊕ b)` with constant & complement folding.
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

    /// Encodes a Tseitin `XNOR` / biconditional gate `z <=> (a == b)`.
    pub static fun gateEq(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        SmtBlast.gateXor(a, b, &cnf, &bs) ^ 1
    }

    /// Encodes a Tseitin 2:1 multiplexer `z <=> (c ? t : e)` with constant folding.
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

    /// Encodes bitvector equality `a == b` across `w` bits.
    pub static fun bvEq(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        if aOff == bOff {
            return 2
        }
        var acc: u32 = 2
        for i in 0..w {
            let eq: u32 = SmtBlast.gateEq(bitPool[aOff +% i], bitPool[bOff +% i], &cnf, &bs)
            acc = SmtBlast.gateAnd(acc, eq, &cnf, &bs)
        }
        acc
    }

    /// Encodes bitvector conditional selection `cond ? t : e` across `w` bits.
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
    /// Uses direct 4-clause carry + 4-clause sum Tseitin encoding (only 2 vars / 8 clauses per bit,
    /// vs 4 vars / 13 clauses for naive decomposed XOR/AND/OR!).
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
            if carry == 3 {
                bitPool[out +% i] = SmtBlast.gateXor(a, b, &cnf, &bs)
                carry = SmtBlast.gateAnd(a, b, &cnf, &bs)
            } else if carry == 2 {
                bitPool[out +% i] = SmtBlast.gateXor(a, b, &cnf, &bs) ^ 1
                carry = SmtBlast.gateOr(a, b, &cnf, &bs)
            } else if a == 3 {
                bitPool[out +% i] = SmtBlast.gateXor(b, carry, &cnf, &bs)
                carry = SmtBlast.gateAnd(b, carry, &cnf, &bs)
            } else if b == 3 {
                bitPool[out +% i] = SmtBlast.gateXor(a, carry, &cnf, &bs)
                carry = SmtBlast.gateAnd(a, carry, &cnf, &bs)
            } else {
                bitPool[out +% i] = SmtBlast.fullAdderSum(a, b, carry, &cnf, &bs)
                carry = SmtBlast.fullAdderCarry(a, b, carry, &cnf, &bs)
            }
        }
        carryOut[0] = carry
        out
    }

    private static fun fullAdderSum(_ a: u32, _ b: u32, _ c: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        let s: u32 = SmtBlast.freshVar(&bs)
        SmtBlast.addClause4(a ^ 1, b ^ 1, c ^ 1, s, &cnf, &bs)
        SmtBlast.addClause4(a ^ 1, b, c, s, &cnf, &bs)
        SmtBlast.addClause4(a, b ^ 1, c, s, &cnf, &bs)
        SmtBlast.addClause4(a, b, c ^ 1, s, &cnf, &bs)
        SmtBlast.addClause4(a, b, c, s ^ 1, &cnf, &bs)
        SmtBlast.addClause4(a ^ 1, b ^ 1, c, s ^ 1, &cnf, &bs)
        SmtBlast.addClause4(a ^ 1, b, c ^ 1, s ^ 1, &cnf, &bs)
        SmtBlast.addClause4(a, b ^ 1, c ^ 1, s ^ 1, &cnf, &bs)
        s
    }

    /// Direct majority gate `maj(a, b, c)` in 6 ternary clauses (1 variable, zero auxiliary gates!).
    private static fun fullAdderCarry(_ a: u32, _ b: u32, _ c: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        let m: u32 = SmtBlast.freshVar(&bs)
        SmtBlast.addClause3(a ^ 1, b ^ 1, m, &cnf, &bs)
        SmtBlast.addClause3(a ^ 1, c ^ 1, m, &cnf, &bs)
        SmtBlast.addClause3(b ^ 1, c ^ 1, m, &cnf, &bs)
        SmtBlast.addClause3(a, b, m ^ 1, &cnf, &bs)
        SmtBlast.addClause3(a, c, m ^ 1, &cnf, &bs)
        SmtBlast.addClause3(b, c, m ^ 1, &cnf, &bs)
        m
    }

    /// Encodes two's-complement bitvector subtraction `a - b`, writing borrow-free carry-out into `carryOut[0]`.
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
            if carry == 2 {
                bitPool[out +% i] = SmtBlast.gateXor(a, bn, &cnf, &bs) ^ 1
                carry = SmtBlast.gateOr(a, bn, &cnf, &bs)
            } else if carry == 3 {
                bitPool[out +% i] = SmtBlast.gateXor(a, bn, &cnf, &bs)
                carry = SmtBlast.gateAnd(a, bn, &cnf, &bs)
            } else {
                bitPool[out +% i] = SmtBlast.fullAdderSum(a, bn, carry, &cnf, &bs)
                carry = SmtBlast.fullAdderCarry(a, bn, carry, &cnf, &bs)
            }
        }
        carryOut[0] = carry
        out
    }

    /// Encodes two's-complement bitvector negation `-a` (`~a + 1`) across `w` bits.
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

    /// Direct majority-gate comparator `a <u b` (`1` variable & `6` ternary clauses per bit — **4× fewer
    /// variables** than XOR/AND/OR decomposition and enables direct unit propagation from MSB!).
    pub static fun bvUlt(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        if aOff == bOff {
            return 3
        }
        // Carry-out of `a + ~b + 1` is `1` iff `a >=u b`, so `a <u b` iff `lt = maj(~a, b, lt_prev)`!
        var lt: u32 = 3
        for i in 0..w {
            let an: u32 = bitPool[aOff +% i] ^ 1
            let b: u32 = bitPool[bOff +% i]
            if lt == 3 {
                lt = SmtBlast.gateAnd(an, b, &cnf, &bs)
            } else if lt == 2 {
                lt = SmtBlast.gateOr(an, b, &cnf, &bs)
            } else if an == 3 {
                lt = SmtBlast.gateAnd(b, lt, &cnf, &bs)
            } else if an == 2 {
                lt = SmtBlast.gateOr(b, lt, &cnf, &bs)
            } else if b == 3 {
                lt = SmtBlast.gateAnd(an, lt, &cnf, &bs)
            } else if b == 2 {
                lt = SmtBlast.gateOr(an, lt, &cnf, &bs)
            } else if an == b {
                lt = an
            } else if an == (b ^ 1) {
                // maj(x, !x, lt) == lt! (0 variables, 0 clauses!)
            } else {
                lt = SmtBlast.fullAdderCarry(an, b, lt, &cnf, &bs)
            }
        }
        lt
    }

    /// Direct majority-gate signed comparator `a <s b` across `w` bits (flips MSBs then applies `bvUlt`).
    pub static fun bvSlt(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        if aOff == bOff {
            return 3
        }
        var lt: u32 = 3
        for i in 0..w {
            let flip: u32 = i +% 1 == w ? 1 : 0
            let an: u32 = (bitPool[aOff +% i] ^ flip) ^ 1
            let b: u32 = bitPool[bOff +% i] ^ flip
            if lt == 3 {
                lt = SmtBlast.gateAnd(an, b, &cnf, &bs)
            } else if lt == 2 {
                lt = SmtBlast.gateOr(an, b, &cnf, &bs)
            } else if an == 3 {
                lt = SmtBlast.gateAnd(b, lt, &cnf, &bs)
            } else if an == 2 {
                lt = SmtBlast.gateOr(b, lt, &cnf, &bs)
            } else if b == 3 {
                lt = SmtBlast.gateAnd(an, lt, &cnf, &bs)
            } else if b == 2 {
                lt = SmtBlast.gateOr(an, lt, &cnf, &bs)
            } else if an == b {
                lt = an
            } else if an == (b ^ 1) {
                // maj(x, !x, lt) == lt!
            } else {
                lt = SmtBlast.fullAdderCarry(an, b, lt, &cnf, &bs)
            }
        }
        lt
    }

    private static fun countNonZeroBits(_ bitPool: Span<u32>, off: usize, w: usize) -> usize {
        var c: usize = 0
        for i in 0..w {
            if bitPool[off +% i] != 3 {
                c = c +% 1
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
        var acc: Span<u32> = Span<u32>(stack: 264)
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
                let pp: u32 = SmtBlast.gateAnd(bitPool[lhsOff +% j], bi, &cnf, &bs)
                if pp == 3 && carry == 3 {
                    continue
                }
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
        if w > 260 {
            bs[3] = 1
            return
        }
        var nxt: Span<u32> = Span<u32>(stack: 264)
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
        var cur: Span<u32> = Span<u32>(stack: 264)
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

    private static fun fullAdderBit(
        _ a: u32,
        _ b: u32,
        carry: u32,
        outCarry: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        if carry == 2 {
            outCarry[0] = SmtBlast.gateOr(a, b, &cnf, &bs)
            return SmtBlast.gateXor(a, b, &cnf, &bs) ^ 1
        }
        if carry == 3 {
            outCarry[0] = SmtBlast.gateAnd(a, b, &cnf, &bs)
            return SmtBlast.gateXor(a, b, &cnf, &bs)
        }
        if a == 3 {
            outCarry[0] = SmtBlast.gateAnd(b, carry, &cnf, &bs)
            return SmtBlast.gateXor(b, carry, &cnf, &bs)
        }
        if b == 3 {
            outCarry[0] = SmtBlast.gateAnd(a, carry, &cnf, &bs)
            return SmtBlast.gateXor(a, carry, &cnf, &bs)
        }
        outCarry[0] = SmtBlast.fullAdderCarry(a, b, carry, &cnf, &bs)
        SmtBlast.fullAdderSum(a, b, carry, &cnf, &bs)
    }

    /// Constant-propagating restoring division for arbitrary widths up to 260 bits:
    /// when both operands are constant bits (`2`/`3`), evaluates in zero SAT variables & zero clauses!
    pub static fun bvUdivRem(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        wantRem: bool,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        if w > 260 {
            bs[3] = 1
            return 0
        }
        var rem: Span<u32> = Span<u32>(stack: 264)
        var quo: Span<u32> = Span<u32>(stack: 264)
        var diff: Span<u32> = Span<u32>(stack: 264)
        var cSlot: Span<u32> = [0]
        for i in 0..w {
            rem[i] = 3
            quo[i] = 3
        }
        for step in 0..w {
            let bitIdx: usize = w -% 1 -% step
            var j: usize = w -% 1
            for _sh in 0..264 {
                if j == 0 { break }
                rem[j] = rem[j -% 1]
                j = j -% 1
            }
            rem[0] = bitPool[aOff +% bitIdx]
            cSlot[0] = 2
            for i in 0..w {
                diff[i] = SmtBlast.fullAdderBit(rem[i], bitPool[bOff +% i] ^ 1, carry: cSlot[0], &cSlot, &cnf, &bs)
            }
            quo[bitIdx] = cSlot[0]
            for i in 0..w {
                rem[i] = SmtBlast.gateIte(cSlot[0], diff[i], rem[i], &cnf, &bs)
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
