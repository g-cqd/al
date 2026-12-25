/// C11-Seed-Safe Shared Formal TCB: Sound Tristate Number (`Tnum`) Transfer & `BV_TNUM_CHAIN` Checker (`proven mod`).
///
/// Implements exact Linux eBPF / Vishwanathan et al. (CAV 2022) 64-bit tristate bitmask transfers:
/// a canonical `Tnum(v, m)` satisfies `(v & m) == 0` and represents `{ x : u64 | (x & ~m) == v }`,
/// with exact unsigned bounds `min = v` and `max = v | m`.
///
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, `no_alloc`, `no_recursion`).
proven mod compiler.tcb.tnum_core

/// Zero-allocation sound `Tnum` bitmask transfer and full-SSA `BV_TNUM_CHAIN` witness verifier.
pub struct TcbTnumCore {
    pub static fun opConst() -> u32
    spec { effects no_alloc, no_recursion } { 0 }

    pub static fun opInput() -> u32
    spec { effects no_alloc, no_recursion } { 1 }

    pub static fun opAdd() -> u32
    spec { effects no_alloc, no_recursion } { 2 }

    pub static fun opSub() -> u32
    spec { effects no_alloc, no_recursion } { 3 }

    pub static fun opAnd() -> u32
    spec { effects no_alloc, no_recursion } { 4 }

    pub static fun opOr() -> u32
    spec { effects no_alloc, no_recursion } { 5 }

    pub static fun opXor() -> u32
    spec { effects no_alloc, no_recursion } { 6 }

    pub static fun opShl() -> u32
    spec { effects no_alloc, no_recursion } { 7 }

    pub static fun opLshr() -> u32
    spec { effects no_alloc, no_recursion } { 8 }

    /// Returns `true` iff `(v, m)` is a canonical tristate number (`(v & m) == 0`).
    pub static fun isCanonical(v: u64, m: u64) -> bool
    spec { effects no_alloc, no_recursion } { (v & m) == 0 }

    /// Returns `true` iff every concrete `x` in canonical `Tnum(v, m)` satisfies `lo <= x <= hi`.
    pub static fun containedInRange(v: u64, m: u64, lo: u64, hi: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        (v & m) == 0 && lo <= hi && v >= lo && (v | m) <= hi
    }

    /// Sound 64-bit `tnum_add` (CAV 2022): writes `(resV, resM)` into `out[0..2)`.
    pub static fun evalAdd(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let sm: u64 = aM +% bM
        let sv: u64 = aV +% bV
        let sigma: u64 = sm +% sv
        let chi: u64 = sigma ^ sv
        let mu: u64 = chi | aM | bM
        out[0] = sv & ~mu
        out[1] = mu
    }

    /// Sound 64-bit `tnum_sub` (CAV 2022): writes `(resV, resM)` into `out[0..2)`.
    pub static fun evalSub(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let dv: u64 = aV -% bV
        let alpha: u64 = dv +% aM
        let beta: u64 = dv -% bM
        let chi: u64 = alpha ^ beta
        let mu: u64 = chi | aM | bM
        out[0] = dv & ~mu
        out[1] = mu
    }

    /// Sound 64-bit `tnum_and`: writes `(resV, resM)` into `out[0..2)`.
    pub static fun evalAnd(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let alpha: u64 = aV | aM
        let beta: u64 = bV | bM
        let v: u64 = aV & bV
        out[0] = v
        out[1] = alpha & beta & ~v
    }

    /// Sound 64-bit `tnum_or`: writes `(resV, resM)` into `out[0..2)`.
    pub static fun evalOr(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let v: u64 = aV | bV
        out[0] = v
        out[1] = (aM | bM) & ~v
    }

    /// Sound 64-bit `tnum_xor`: writes `(resV, resM)` into `out[0..2)`.
    pub static fun evalXor(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let mu: u64 = aM | bM
        out[0] = (aV ^ bV) & ~mu
        out[1] = mu
    }

    /// Sound 64-bit `tnum_shl` (constant shift `< 64`, else fail-closed `top`).
    pub static fun evalShl(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        if bM != 0 || bV >= 64 {
            out[0] = 0
            out[1] = 0xFFFF_FFFF_FFFF_FFFF
            return
        }
        out[0] = aV << bV
        out[1] = aM << bV
    }

    /// Sound 64-bit `tnum_lshr` (constant shift `< 64`, else fail-closed `top`).
    pub static fun evalLshr(aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        if bM != 0 || bV >= 64 {
            out[0] = 0
            out[1] = 0xFFFF_FFFF_FFFF_FFFF
            return
        }
        out[0] = aV >> bV
        out[1] = aM >> bV
    }

    /// Dispatches binary `Tnum` transfer `op ∈ 2..8`, returning `false` on unknown opcode.
    pub static fun evalBinary(op: u32, aV: u64, aM: u64, bV: u64, bM: u64, out: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        switch op {
            case 2 {
                TcbTnumCore.evalAdd(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            case 3 {
                TcbTnumCore.evalSub(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            case 4 {
                TcbTnumCore.evalAnd(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            case 5 {
                TcbTnumCore.evalOr(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            case 6 {
                TcbTnumCore.evalXor(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            case 7 {
                TcbTnumCore.evalShl(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            case 8 {
                TcbTnumCore.evalLshr(aV: aV, aM: aM, bV: bV, bM: bM, &out)
                return true
            }
            default {
                return false
            }
        }
    }

    private static fun readU64(_ w: Span<u32>, at idx: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if idx +% 1 >= w.count { return 0 }
        (w[idx] as u64) | ((w[idx +% 1] as u64) << 32)
    }

    private static fun loadInputs(
        _ payload: Span<u32>, nInputs: usize, inV: inout Span<u64>, inM: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        for k in 0..nInputs {
            let off: usize = 6 +% (k *% 4)
            let v: u64 = TcbTnumCore.readU64(payload, at: off)
            let m: u64 = TcbTnumCore.readU64(payload, at: off +% 2)
            if !TcbTnumCore.isCanonical(v: v, m: m) { return false }
            inV[k] = v
            inM[k] = m
        }
        true
    }

    private static fun verifyOneNode(
        _ payload: Span<u32>, off: usize, nodeIdx: usize, nInputs: usize,
        _ inV: Span<u64>, _ inM: Span<u64>,
        nodeV: inout Span<u64>, nodeM: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let op: u32 = payload[off]
        let a: u32 = payload[off +% 1]
        let b: u32 = payload[off +% 2]
        let claimV: u64 = TcbTnumCore.readU64(payload, at: off +% 3)
        let claimM: u64 = TcbTnumCore.readU64(payload, at: off +% 5)
        if !TcbTnumCore.isCanonical(v: claimV, m: claimM) { return false }
        var out = Span<u64>(stack: 2)
        if op == 0 {
            out[0] = (a as u64) | ((b as u64) << 32)
            out[1] = 0
        } else if op == 1 {
            if (a as usize) >= nInputs || b != 0 { return false }
            out[0] = inV[a as usize]
            out[1] = inM[a as usize]
        } else {
            if (a as usize) >= nodeIdx || (b as usize) >= nodeIdx { return false }
            if !TcbTnumCore.evalBinary(op: op, aV: nodeV[a as usize], aM: nodeM[a as usize], bV: nodeV[b as usize], bM: nodeM[b as usize], &out) {
                return false
            }
        }
        if out[0] != claimV || out[1] != claimM { return false }
        nodeV[nodeIdx] = claimV
        nodeM[nodeIdx] = claimM
        true
    }

    /// Verifies a full SSA `BV_TNUM_CHAIN` binary payload (`Span<u32>`):
    /// `[nInputs, nNodes, claimLo_lo, claimLo_hi, claimHi_lo, claimHi_hi, inputs[nInputs*4], nodes[nNodes*7]]`.
    /// Checks exact payload length, canonicality of every input & node, strict DAG order (`arg < idx`),
    /// exact sound transfer on every step, and final range containment `claimLo <= x <= claimHi`.
    pub static fun verifyChain(_ payload: Span<u32>, payloadLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if payloadLen < 6 || payloadLen > payload.count { return false }
        let nInputs = payload[0] as usize
        let nNodes = payload[1] as usize
        if nInputs > 16 || nNodes == 0 || nNodes > 64 { return false }
        let expected: usize = 6 +% (nInputs *% 4) +% (nNodes *% 7)
        if payloadLen != expected { return false }

        var inV = Span<u64>(stack: 16)
        var inM = Span<u64>(stack: 16)
        if !TcbTnumCore.loadInputs(payload, nInputs: nInputs, &inV, &inM) { return false }

        var nodeV = Span<u64>(stack: 64)
        var nodeM = Span<u64>(stack: 64)
        let nodeBase: usize = 6 +% (nInputs *% 4)
        for i in 0..nNodes {
            if !TcbTnumCore.verifyOneNode(payload, off: nodeBase +% (i *% 7), nodeIdx: i, nInputs: nInputs, inV, inM, &nodeV, &nodeM) {
                return false
            }
        }
        let claimLo: u64 = TcbTnumCore.readU64(payload, at: 2)
        let claimHi: u64 = TcbTnumCore.readU64(payload, at: 4)
        TcbTnumCore.containedInRange(v: nodeV[nNodes -% 1], m: nodeM[nNodes -% 1], lo: claimLo, hi: claimHi)
    }
}

test "TcbTnumCore verifies sound BV_TNUM_CHAIN transfers and rejects forged masks or out-of-range bounds" {
    // Prove: forall x:u64. ((x & 15) + 4) in [4, 19]
    // Input 0: top (v=0, m=u64.max). Node 0: input 0. Node 1: const 15. Node 2: and(0, 1) -> (0, 15).
    // Node 3: const 4. Node 4: add(2, 3) -> (0, 31) in [0, 31].
    var p = Span<u32>(stack: 45)
    p[0] = 1
    p[1] = 5
    p[2] = 0
    p[3] = 0
    p[4] = 31
    p[5] = 0
    // Input 0: v=0, m=0xFFFF_FFFF_FFFF_FFFF
    p[6] = 0
    p[7] = 0
    p[8] = 0xFFFF_FFFF
    p[9] = 0xFFFF_FFFF
    // Node 0: opInput(0) -> (0, u64.max)
    p[10] = 1
    p[11] = 0
    p[12] = 0
    p[13] = 0
    p[14] = 0
    p[15] = 0xFFFF_FFFF
    p[16] = 0xFFFF_FFFF
    // Node 1: opConst(15) -> (15, 0)
    p[17] = 0
    p[18] = 15
    p[19] = 0
    p[20] = 15
    p[21] = 0
    p[22] = 0
    p[23] = 0
    // Node 2: opAnd(0, 1) -> (0, 15)
    p[24] = 4
    p[25] = 0
    p[26] = 1
    p[27] = 0
    p[28] = 0
    p[29] = 15
    p[30] = 0
    // Node 3: opConst(4) -> (4, 0)
    p[31] = 0
    p[32] = 4
    p[33] = 0
    p[34] = 4
    p[35] = 0
    p[36] = 0
    p[37] = 0
    // Node 4: opAdd(2, 3) -> sm=15, sv=4, sigma=19, chi=23, mu=31, v=0
    p[38] = 2
    p[39] = 2
    p[40] = 3
    p[41] = 0
    p[42] = 0
    p[43] = 31
    p[44] = 0
    expect(TcbTnumCore.verifyChain(p, payloadLen: 45))

    // Forge tighter claimHi=30 -> MUST REJECT!
    p[4] = 30
    expect(!TcbTnumCore.verifyChain(p, payloadLen: 45))
    p[4] = 31

    // Forge intermediate mask on Node 2 -> MUST REJECT!
    p[29] = 7
    expect(!TcbTnumCore.verifyChain(p, payloadLen: 45))
}
