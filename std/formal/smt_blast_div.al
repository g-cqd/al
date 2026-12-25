/// `al` Tseitin bitvector division (`bvUdivRem`/`bvSdivRem`) & signed comparator (`bvSlt`) circuits.
///
/// ```al
/// var bitPool = Span<u32>(capacity: 512)
/// bitPool[0] = 2
/// bitPool[1] = 2
/// bitPool[2] = 2
/// bitPool[3] = 3
/// bitPool[4] = 2
/// bitPool[5] = 2
/// bitPool[6] = 3
/// bitPool[7] = 3
/// var cnf = Span<u32>(capacity: 1024)
/// var bs: Span<u32> = [2, 0, 8, 0]
/// let qOff: usize = SmtBlastDiv.bvUdivRem(&bitPool, aOff: 0, bOff: 4, w: 4, wantRem: false, &cnf, &bs)
/// expect(bitPool[qOff] == 3 && bitPool[qOff +% 1] == 2)
/// ```
proven mod al.std.formal.smt_blast_div

use al.std.formal.smt_blast_gates

/// Arbitrary-width (`1..260` bits) bitvector division and signed comparator circuits.
pub struct SmtBlastDiv: Sendable {
    /// Direct majority-gate signed comparator `a <s b` across `w` bits.
    pub static fun bvSlt(
        _ bitPool: Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        if w == 0 {
            return 3
        }
        var lt: u32 = 3
        for i in 0..w {
            let isMsb: bool = i +% 1 == w
            let ai: u32 = isMsb ? (bitPool[aOff +% i] ^ 1) : bitPool[aOff +% i]
            let bi: u32 = isMsb ? (bitPool[bOff +% i] ^ 1) : bitPool[bOff +% i]
            if ai == bi {
                continue
            }
            if ai == 2 && bi == 3 {
                lt = 3
            } else if ai == 3 && bi == 2 {
                lt = 2
            } else if lt == 3 {
                lt = SmtGates.gateAnd(ai ^ 1, bi, &cnf, &bs)
            } else if lt == 2 {
                lt = SmtGates.gateOr(ai ^ 1, bi, &cnf, &bs)
            } else {
                let z: u32 = SmtGates.freshVar(&bs)
                SmtGates.addClause3(z ^ 1, ai ^ 1, bi, &cnf, &bs)
                SmtGates.addClause3(z ^ 1, ai ^ 1, lt, &cnf, &bs)
                SmtGates.addClause3(z ^ 1, bi, lt, &cnf, &bs)
                SmtGates.addClause3(z, ai, bi ^ 1, &cnf, &bs)
                SmtGates.addClause3(z, ai, lt ^ 1, &cnf, &bs)
                SmtGates.addClause3(z, bi ^ 1, lt ^ 1, &cnf, &bs)
                lt = z
            }
        }
        lt
    }

    private static fun fullAdderBit(
        _ a: u32,
        _ b: u32,
        _ carry: u32,
        outCout: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> u32 {
        if carry == 2 {
            outCout[0] = SmtGates.gateOr(a, b, &cnf, &bs)
            return SmtGates.gateXor(a, b, &cnf, &bs) ^ 1
        }
        if carry == 3 {
            outCout[0] = SmtGates.gateAnd(a, b, &cnf, &bs)
            return SmtGates.gateXor(a, b, &cnf, &bs)
        }
        if a == 3 {
            outCout[0] = SmtGates.gateAnd(b, carry, &cnf, &bs)
            return SmtGates.gateXor(b, carry, &cnf, &bs)
        }
        if b == 3 {
            outCout[0] = SmtGates.gateAnd(a, carry, &cnf, &bs)
            return SmtGates.gateXor(a, carry, &cnf, &bs)
        }
        outCout[0] = SmtGates.fullAdderCarry(a, b, carry, &cnf, &bs)
        SmtGates.fullAdderSum(a, b, carry, &cnf, &bs)
    }

    /// Constant-propagating restoring division for arbitrary widths up to 260 bits.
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
        var rem = Span<u32>(stack: 264)
        var quot = Span<u32>(stack: 264)
        var diff = Span<u32>(stack: 264)
        var cout: Span<u32> = [0]
        for i in 0..w {
            rem[i] = 3
            quot[i] = 3
        }
        for step in 0..w {
            let bitIdx: usize = w -% 1 -% step
            for j in 0..(w -% 1) {
                let k: usize = w -% 1 -% j
                rem[k] = rem[k -% 1]
            }
            rem[0] = bitPool[aOff +% bitIdx]
            var carry: u32 = 2
            for j in 0..w {
                let nb: u32 = bitPool[bOff +% j] ^ 1
                diff[j] = SmtBlastDiv.fullAdderBit(rem[j], nb, carry, &cout, &cnf, &bs)
                carry = cout[0]
            }
            quot[bitIdx] = carry
            for j in 0..w {
                rem[j] = SmtGates.gateIte(carry, diff[j], rem[j], &cnf, &bs)
            }
        }
        let outOff: usize = SmtGates.allocBits(width: w, &bs)
        if outOff +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[outOff +% i] = wantRem ? rem[i] : quot[i]
        }
        outOff
    }

    /// Signed division (`bvsdiv`) / signed remainder (`bvsrem`) via sign normalization + `bvUdivRem`.
    pub static fun bvSdivRem(
        bitPool: inout Span<u32>,
        aOff: usize,
        bOff: usize,
        w: usize,
        wantRem: bool,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        if w == 0 || w > 260 {
            bs[3] = 1
            return 0
        }
        let aNeg: u32 = bitPool[aOff +% w -% 1]
        let bNeg: u32 = bitPool[bOff +% w -% 1]
        let negA: usize = SmtGates.bvNeg(&bitPool, aOff: aOff, w: w, &cnf, &bs)
        let negB: usize = SmtGates.bvNeg(&bitPool, aOff: bOff, w: w, &cnf, &bs)
        let absA: usize = SmtGates.bvIte(&bitPool, cond: aNeg, tOff: negA, eOff: aOff, w: w, &cnf, &bs)
        let absB: usize = SmtGates.bvIte(&bitPool, cond: bNeg, tOff: negB, eOff: bOff, w: w, &cnf, &bs)
        let uRes: usize = SmtBlastDiv.bvUdivRem(&bitPool, aOff: absA, bOff: absB, w: w, wantRem: wantRem, &cnf, &bs)
        let negRes: usize = SmtGates.bvNeg(&bitPool, aOff: uRes, w: w, &cnf, &bs)
        if wantRem {
            return SmtGates.bvIte(&bitPool, cond: aNeg, tOff: negRes, eOff: uRes, w: w, &cnf, &bs)
        }
        // Per SMT-LIB2 FixedSizeBitVectors: bvsdiv(a, 0) == (a < 0 ? +1 : -1).
        // When b == 0, uRes == all-1s (-1), bNeg == 0, so wantNeg == (aNeg ^ bNeg) == aNeg yields -(-1) == +1 for a < 0!
        let wantNeg: u32 = SmtGates.gateXor(aNeg, bNeg, &cnf, &bs)
        SmtGates.bvIte(&bitPool, cond: wantNeg, tOff: negRes, eOff: uRes, w: w, &cnf, &bs)
    }
}

suite "SmtBlastDiv Bit-Blasted Unsigned & Signed Bitvector Division" {
    test "bvUdivRem computes exact 4-bit quotient and remainder on constant bitvectors (7 / 3 = 2 rem 1)" {
        var bitPool = Span<u32>(capacity: 512)
        // a = 7 (0b0111) at [0.4), b = 3 (0b0011) at [4.8) using 2=TRUE, 3=FALSE
        bitPool[0] = 2
        bitPool[1] = 2
        bitPool[2] = 2
        bitPool[3] = 3
        bitPool[4] = 2
        bitPool[5] = 2
        bitPool[6] = 3
        bitPool[7] = 3
        var cnf = Span<u32>(capacity: 2048)
        var bs: Span<u32> = [2, 0, 8, 0]
        let qOff: usize = SmtBlastDiv.bvUdivRem(&bitPool, aOff: 0, bOff: 4, w: 4, wantRem: false, &cnf, &bs)
        let rOff: usize = SmtBlastDiv.bvUdivRem(&bitPool, aOff: 0, bOff: 4, w: 4, wantRem: true, &cnf, &bs)
        expect(bs[3] == 0)
        // quotient = 2 (0b0010): bit0=FALSE(3), bit1=TRUE(2), bit2=FALSE(3), bit3=FALSE(3)
        expect(bitPool[qOff] == 3 && bitPool[qOff +% 1] == 2 && bitPool[qOff +% 2] == 3 && bitPool[qOff +% 3] == 3)
        // remainder = 1 (0b0001): bit0=TRUE(2), bit1.3=FALSE(3)
        expect(bitPool[rOff] == 2 && bitPool[rOff +% 1] == 3 && bitPool[rOff +% 2] == 3 && bitPool[rOff +% 3] == 3)
    }
}
