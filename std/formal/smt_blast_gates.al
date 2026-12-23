/// Pure-`al` Tseitin CNF gate primitives and bitvector add/sub/compare circuits (`std/formal/smt_blast_gates.al`).
///
/// ```al
/// var cnf = Span<u32>(stack: 64)
/// var bs: Span<u32> = [2, 0, 8, 0]
/// expect(SmtGates.bvUlt([3, 2, 3, 3, 2, 2, 3, 3], aOff: 0, bOff: 4, w: 4, &cnf, &bs) == 2)
/// ```
proven mod al.std.formal.smt_blast_gates

/// Public struct `SmtGates`.
pub struct SmtGates: Sendable {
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
        let off = bs[2] as usize
        bs[2] = (off +% width) as u32
        off
    }

    /// Appends a 1-literal unit clause `(a)` to `cnf`.
    pub static fun addClause1(_ a: u32, cnf: inout Span<u32>, bs: inout Span<u32>) {
        let p = bs[1] as usize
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
        let p = bs[1] as usize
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
        let p = bs[1] as usize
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
        let p = bs[1] as usize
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
        if a == 3 || b == 3 || a == (b ^ 1) {
            return 3
        }
        if a == 2 {
            return b
        }
        if b == 2 || a == b {
            return a
        }
        let z: u32 = SmtGates.freshVar(&bs)
        SmtGates.addClause2(z ^ 1, a, &cnf, &bs)
        SmtGates.addClause2(z ^ 1, b, &cnf, &bs)
        SmtGates.addClause3(z, a ^ 1, b ^ 1, &cnf, &bs)
        z
    }

    /// Encodes a Tseitin `OR` gate `z <=> (a ∨ b)` via De Morgan over `gateAnd`.
    pub static fun gateOr(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        SmtGates.gateAnd(a ^ 1, b ^ 1, &cnf, &bs) ^ 1
    }

    /// Encodes a Tseitin `XOR` gate `z <=> (a ⊕ b)` with constant & complement folding.
    pub static fun gateXor(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        if a == 3 {
            return b
        }
        if b == 3 {
            return a
        }
        if a == 2 {
            return b ^ 1
        }
        if b == 2 {
            return a ^ 1
        }
        if a == b {
            return 3
        }
        if a == (b ^ 1) {
            return 2
        }
        let z: u32 = SmtGates.freshVar(&bs)
        SmtGates.addClause3(z ^ 1, a ^ 1, b ^ 1, &cnf, &bs)
        SmtGates.addClause3(z ^ 1, a, b, &cnf, &bs)
        SmtGates.addClause3(z, a ^ 1, b, &cnf, &bs)
        SmtGates.addClause3(z, a, b ^ 1, &cnf, &bs)
        z
    }

    /// Encodes a Tseitin `XNOR` / biconditional gate `z <=> (a == b)`.
    pub static fun gateEq(_ a: u32, _ b: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        SmtGates.gateXor(a, b, &cnf, &bs) ^ 1
    }

    /// Encodes a Tseitin 2:1 multiplexer `z <=> (c ? t : e)` with constant folding.
    pub static fun gateIte(_ c: u32, _ t: u32, _ e: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        if c == 2 || t == e {
            return t
        }
        if c == 3 {
            return e
        }
        if t == 2 && e == 3 {
            return c
        }
        if t == 3 && e == 2 {
            return c ^ 1
        }
        let z: u32 = SmtGates.freshVar(&bs)
        SmtGates.addClause3(c ^ 1, t ^ 1, z, &cnf, &bs)
        SmtGates.addClause3(c ^ 1, t, z ^ 1, &cnf, &bs)
        SmtGates.addClause3(c, e ^ 1, z, &cnf, &bs)
        SmtGates.addClause3(c, e, z ^ 1, &cnf, &bs)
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
            let eq: u32 = SmtGates.gateEq(bitPool[aOff +% i], bitPool[bOff +% i], &cnf, &bs)
            acc = SmtGates.gateAnd(acc, eq, &cnf, &bs)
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
        if cond == 2 {
            return tOff
        }
        if cond == 3 {
            return eOff
        }
        let out: usize = SmtGates.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[out +% i] = SmtGates.gateIte(cond, bitPool[tOff +% i], bitPool[eOff +% i], &cnf, &bs)
        }
        out
    }

    /// Ripple-carry adder: `out = a + b + carryIn`, writing final carry-out into `carryOut[0]`.
    /// Uses direct 4-clause carry + 4-clause sum Tseitin encoding (only 2 vars / 8 clauses per bit,
    /// vs 4 vars / 13 clauses for naive decomposed XOR/AND/OR).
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
        let out: usize = SmtGates.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        var carry: u32 = carryIn
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let b: u32 = bitPool[bOff +% i]
            if carry == 3 {
                bitPool[out +% i] = SmtGates.gateXor(a, b, &cnf, &bs)
                carry = SmtGates.gateAnd(a, b, &cnf, &bs)
            } else if carry == 2 {
                bitPool[out +% i] = SmtGates.gateXor(a, b, &cnf, &bs) ^ 1
                carry = SmtGates.gateOr(a, b, &cnf, &bs)
            } else if a == 3 {
                bitPool[out +% i] = SmtGates.gateXor(b, carry, &cnf, &bs)
                carry = SmtGates.gateAnd(b, carry, &cnf, &bs)
            } else if b == 3 {
                bitPool[out +% i] = SmtGates.gateXor(a, carry, &cnf, &bs)
                carry = SmtGates.gateAnd(a, carry, &cnf, &bs)
            } else {
                bitPool[out +% i] = SmtGates.fullAdderSum(a, b, carry, &cnf, &bs)
                carry = SmtGates.fullAdderCarry(a, b, carry, &cnf, &bs)
            }
        }
        carryOut[0] = carry
        out
    }

    /// Public fun `fullAdderSum`.
    pub static fun fullAdderSum(_ a: u32, _ b: u32, _ c: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        let s: u32 = SmtGates.freshVar(&bs)
        SmtGates.addClause4(a ^ 1, b ^ 1, c ^ 1, s, &cnf, &bs)
        SmtGates.addClause4(a ^ 1, b, c, s, &cnf, &bs)
        SmtGates.addClause4(a, b ^ 1, c, s, &cnf, &bs)
        SmtGates.addClause4(a, b, c ^ 1, s, &cnf, &bs)
        SmtGates.addClause4(a, b, c, s ^ 1, &cnf, &bs)
        SmtGates.addClause4(a ^ 1, b ^ 1, c, s ^ 1, &cnf, &bs)
        SmtGates.addClause4(a ^ 1, b, c ^ 1, s ^ 1, &cnf, &bs)
        SmtGates.addClause4(a, b ^ 1, c ^ 1, s ^ 1, &cnf, &bs)
        s
    }

    /// Direct majority gate `maj(a, b, c)` in 6 ternary clauses (1 variable, zero auxiliary gates).
    pub static fun fullAdderCarry(_ a: u32, _ b: u32, _ c: u32, cnf: inout Span<u32>, bs: inout Span<u32>) -> u32 {
        let m: u32 = SmtGates.freshVar(&bs)
        SmtGates.addClause3(a ^ 1, b ^ 1, m, &cnf, &bs)
        SmtGates.addClause3(a ^ 1, c ^ 1, m, &cnf, &bs)
        SmtGates.addClause3(b ^ 1, c ^ 1, m, &cnf, &bs)
        SmtGates.addClause3(a, b, m ^ 1, &cnf, &bs)
        SmtGates.addClause3(a, c, m ^ 1, &cnf, &bs)
        SmtGates.addClause3(b, c, m ^ 1, &cnf, &bs)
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
        let out: usize = SmtGates.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        var carry: u32 = 2
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let bn: u32 = bitPool[bOff +% i] ^ 1
            if carry == 2 {
                bitPool[out +% i] = SmtGates.gateXor(a, bn, &cnf, &bs) ^ 1
                carry = SmtGates.gateOr(a, bn, &cnf, &bs)
            } else if carry == 3 {
                bitPool[out +% i] = SmtGates.gateXor(a, bn, &cnf, &bs)
                carry = SmtGates.gateAnd(a, bn, &cnf, &bs)
            } else {
                bitPool[out +% i] = SmtGates.fullAdderSum(a, bn, carry, &cnf, &bs)
                carry = SmtGates.fullAdderCarry(a, bn, carry, &cnf, &bs)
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
        let out: usize = SmtGates.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        var carry: u32 = 2
        for i in 0..w {
            let an: u32 = bitPool[aOff +% i] ^ 1
            bitPool[out +% i] = SmtGates.gateXor(an, carry, &cnf, &bs)
            carry = SmtGates.gateAnd(an, carry, &cnf, &bs)
        }
        out
    }

    /// Direct majority-gate comparator `a <u b` (`1` variable & `6` ternary clauses per bit — **4× fewer
    /// variables** than XOR/AND/OR decomposition and enables direct unit propagation from MSB).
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
                lt = SmtGates.gateAnd(an, b, &cnf, &bs)
            } else if lt == 2 {
                lt = SmtGates.gateOr(an, b, &cnf, &bs)
            } else if an == 3 {
                lt = SmtGates.gateAnd(b, lt, &cnf, &bs)
            } else if an == 2 {
                lt = SmtGates.gateOr(b, lt, &cnf, &bs)
            } else if b == 3 {
                lt = SmtGates.gateAnd(an, lt, &cnf, &bs)
            } else if b == 2 {
                lt = SmtGates.gateOr(an, lt, &cnf, &bs)
            } else if an == b {
                lt = an
            } else if an == (b ^ 1) {
                // maj(x, !x, lt) == lt. (0 variables, 0 clauses)
            } else {
                lt = SmtGates.fullAdderCarry(an, b, lt, &cnf, &bs)
            }
        }
        lt
    }
}

suite "SmtGates Bit-Blasting Constants & Unsigned Comparator" {
    test "bvUlt evaluates constant bitvectors without emitting unnecessary CNF variables" {
        var bits: Span<u32> = [3, 2, 3, 3, 2, 2, 3, 3] // a = 2 (0b0010), b = 3 (0b0011)
        var cnf = Span<u32>(stack: 64)
        var bs: Span<u32> = [2, 0, 8, 0]
        let ltAB: u32 = SmtGates.bvUlt(bits, aOff: 0, bOff: 4, w: 4, &cnf, &bs)
        let ltBA: u32 = SmtGates.bvUlt(bits, aOff: 4, bOff: 0, w: 4, &cnf, &bs)
        let ltAA: u32 = SmtGates.bvUlt(bits, aOff: 0, bOff: 0, w: 4, &cnf, &bs)
        expect(ltAB == 2, "2 <u 3 must evaluate to constant TRUE literal (2)")
        expect(ltBA == 3, "3 <u 2 must evaluate to constant FALSE literal (3)")
        expect(ltAA == 3, "a <u a must evaluate to constant FALSE literal (3)")
    }
}
