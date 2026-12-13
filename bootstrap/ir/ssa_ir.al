mod al.bootstrap.ir

/// Compact Structure-of-Arrays (SoA) SSA IR foundation in pure `al` (Zig ZIR/AIR & Cranelift style).
///
/// Every SSA instruction is packed into a single cache-friendly 64-bit word:
/// `[ op: 8 (bits 56..63) | dst: 12 (bits 44..55) | lhs: 12 (bits 32..43) | rhs: 12 (bits 20..31) | imm20: 20 (bits 0..19) ]`
///
/// Opcodes:
/// - `1` = `CONST` (dst = imm20)
/// - `2` = `ADD`   (dst = lhs + rhs)
/// - `3` = `SUB`   (dst = lhs - rhs)
/// - `4` = `MUL`   (dst = lhs * rhs)
/// - `5` = `XOR`   (dst = lhs ^ rhs)
/// - `6` = `AND`   (dst = lhs & rhs)
/// - `7` = `OR`    (dst = lhs | rhs)
/// - `8`  = `COPY`   (dst = lhs)
/// - `9`  = `RET`    (return lhs)
/// - `10` = `CMP_EQ` (dst = (lhs == rhs) ? 1 : 0)
/// - `11` = `CMP_LT` (dst = (lhs < rhs) ? 1 : 0)
/// - `12` = `CMP_GT` (dst = (lhs > rhs) ? 1 : 0)
/// - `13` = `SELECT` (dst = (v[imm20] != 0) ? lhs : rhs)
/// - `14` = `CMP_NE` (dst = (lhs != rhs) ? 1 : 0)
/// - `15` = `CMP_LE` (dst = (lhs <= rhs) ? 1 : 0)
pub struct SsaIR {
    /// Packs an SSA instruction into a single 64-bit word with proven lossless round-trip fields.
    pub fun pack(_ op: u8, dst: u32, lhs: u32, rhs: u32, imm20: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires dst < 4096 && lhs < 4096 && rhs < 4096 && imm20 < 1_048_576
        ensures  ((result >> 56) & 0xFF) == (op as u64)
        ensures  ((result >> 44) & 0xFFF) == (dst as u64)
        ensures  ((result >> 32) & 0xFFF) == (lhs as u64)
        ensures  ((result >> 20) & 0xFFF) == (rhs as u64)
        ensures  (result & 0xFFFFF) == (imm20 as u64)
    } {
        let hi: u64 = ((op as u64) << 56) | (((dst as u64) & 0xFFF) << 44)
        let mid: u64 = (((lhs as u64) & 0xFFF) << 32) | (((rhs as u64) & 0xFFF) << 20)
        hi | mid | ((imm20 as u64) & 0xFFFFF)
    }

    /// Extracts the 8-bit opcode from a packed SSA instruction word.
    pub fun op(_ inst: u64) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result == (((inst >> 56) & 0xFF) as u8)
    } { ((inst >> 56) & 0xFF) as u8 }

    /// Extracts the 12-bit destination SSA register index.
    pub fun dst(_ inst: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result < 4096
    } { ((inst >> 44) & 0xFFF) as u32 }

    /// Extracts the 12-bit left-hand operand SSA register index.
    pub fun lhs(_ inst: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result < 4096
    } { ((inst >> 32) & 0xFFF) as u32 }

    /// Extracts the 12-bit right-hand operand SSA register index.
    pub fun rhs(_ inst: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result < 4096
    } { ((inst >> 20) & 0xFFF) as u32 }

    /// Extracts the 20-bit immediate constant payload.
    pub fun imm20(_ inst: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result < 1_048_576
    } { (inst & 0xFFFFF) as u32 }

    /// Pure constant-folding arithmetic & comparison evaluator for 20-bit immediate SSA constants.
    pub fun evalConstOpcode(_ op: u8, _ a: u32, _ b: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result < 1_048_576
    } {
        switch op {
            case 2  { (a +% b) & 0xFFFFF }
            case 3  { (a -% b) & 0xFFFFF }
            case 4  { (a *% b) & 0xFFFFF }
            case 5  { (a ^ b) & 0xFFFFF }
            case 6  { (a & b) & 0xFFFFF }
            case 7  { (a | b) & 0xFFFFF }
            case 10 { a == b ? 1 : 0 }
            case 11 { a < b ? 1 : 0 }
            case 12 { a > b ? 1 : 0 }
            case 14 { a != b ? 1 : 0 }
            case 15 { a <= b ? 1 : 0 }
            default { 0 }
        }
    }

    private fun isConstRegister(_ reg: usize, _ isConst: Span<u8>, _ constValue: Span<u32>) -> bool {
        reg < isConst.count && reg < constValue.count && isConst[reg] != 0
    }

    private fun foldRightIdentity(_ inst: u64, _ opcode: u8, _ d: u32, _ l: u32, _ rv: u32) -> u64 {
        if rv == 0 {
            if opcode == 2 || opcode == 3 || opcode == 5 || opcode == 7 {
                return SsaIR.pack(8, dst: d, lhs: l, rhs: 0, imm20: 0)
            }
            if opcode == 4 || opcode == 6 {
                return SsaIR.pack(1, dst: d, lhs: 0, rhs: 0, imm20: 0)
            }
        }
        if opcode == 4 && rv == 1 {
            return SsaIR.pack(8, dst: d, lhs: l, rhs: 0, imm20: 0)
        }
        inst
    }

    private fun foldSelect(_ inst: u64, _ d: u32, _ l: u32, _ r: u32, _ isConst: Span<u8>, _ constValue: Span<u32>) -> u64 {
        let ci: usize = SsaIR.imm20(inst) as usize
        if !SsaIR.isConstRegister(ci, isConst, constValue) { return inst }
        let chosen: u32 = constValue[ci] != 0 ? l : r
        let chosenI: usize = chosen as usize
        if SsaIR.isConstRegister(chosenI, isConst, constValue) {
            return SsaIR.pack(1, dst: d, lhs: 0, rhs: 0, imm20: constValue[chosenI])
        }
        SsaIR.pack(8, dst: d, lhs: chosen, rhs: 0, imm20: 0)
    }

    private fun isBinaryFoldable(_ opcode: u8) -> bool {
        (opcode >= 2 && opcode <= 7) || (opcode >= 10 && opcode <= 12) || opcode == 14 || opcode == 15
    }

    private fun foldSingle(
        _ inst: u64,
        _ isConst: Span<u8>,
        _ constValue: Span<u32>
    ) -> u64 {
        let opcode: u8 = SsaIR.op(inst)
        let d: u32 = SsaIR.dst(inst)
        let l: u32 = SsaIR.lhs(inst)
        let r: u32 = SsaIR.rhs(inst)
        if opcode == 13 { return SsaIR.foldSelect(inst, d, l, r, isConst, constValue) }
        if opcode == 8 {
            let li: usize = l as usize
            return SsaIR.isConstRegister(li, isConst, constValue)
                ? SsaIR.pack(1, dst: d, lhs: 0, rhs: 0, imm20: constValue[li]) : inst
        }
        if !SsaIR.isBinaryFoldable(opcode) { return inst }
        if l == r && (opcode == 3 || opcode == 5) {
            return SsaIR.pack(1, dst: d, lhs: 0, rhs: 0, imm20: 0)
        }
        let li: usize = l as usize
        let ri: usize = r as usize
        let lc: bool = SsaIR.isConstRegister(li, isConst, constValue)
        let rc: bool = SsaIR.isConstRegister(ri, isConst, constValue)
        if lc && rc {
            return SsaIR.pack(1, dst: d, lhs: 0, rhs: 0, imm20: SsaIR.evalConstOpcode(opcode, constValue[li], constValue[ri]))
        }
        if rc && opcode <= 7 {
            return SsaIR.foldRightIdentity(inst, opcode, d, l, constValue[ri])
        }
        inst
    }

    /// Runs a single-pass constant-folding & algebraic-identity optimization over `insts[0..count)`.
    /// Returns the number of instructions simplified to `CONST` or `COPY`.
    pub fun foldStream(
        mut insts: Span<u64>,
        count: usize,
        mut isConst: Span<u8>,
        mut constValue: Span<u32>
    ) -> usize {
        let hi: usize = count <= insts.count ? count : insts.count
        for i in 0..isConst.count { isConst[i] = 0 }
        var simplified: usize = 0
        for i in 0..hi {
            let orig: u64 = insts[i]
            let next: u64 = SsaIR.foldSingle(orig, isConst, constValue)
            if next != orig {
                insts[i] = next
                simplified += 1
            }
            let d: usize = SsaIR.dst(next) as usize
            if SsaIR.op(next) == 1 && d < isConst.count && d < constValue.count {
                isConst[d] = 1
                constValue[d] = SsaIR.imm20(next)
            }
        }
        simplified
    }

    /// Linear-scan physical register assignment over SSA virtual registers (`0..num_vregs`),
    /// mapping each virtual register to a hardware register in `[0, phys_regs)` (or `0xFFFF` spill slot).
    pub fun allocateLinearScan(
        _ insts: Span<u64>,
        count: usize,
        physicalRegisters: u32,
        mut virtualRegisterToPhysical: Span<u32>
    ) -> usize {
        let hi: usize = count <= insts.count ? count : insts.count
        let pmax: u32 = physicalRegisters > 0 ? physicalRegisters : 1
        for i in 0..virtualRegisterToPhysical.count { virtualRegisterToPhysical[i] = 0xFFFF }
        var assigned: usize = 0
        var nextRegister: u32 = 0
        for i in 0..hi {
            let opcode: u8 = SsaIR.op(insts[i])
            if opcode >= 1 && opcode <= 15 && opcode != 9 {
                let d: usize = SsaIR.dst(insts[i]) as usize
                if d < virtualRegisterToPhysical.count && virtualRegisterToPhysical[d] == 0xFFFF {
                    virtualRegisterToPhysical[d] = nextRegister
                    nextRegister = nextRegister + 1 < pmax ? nextRegister + 1 : 0
                    assigned += 1
                }
            }
        }
        assigned
    }
}

/// Top-level C-ABI bootstrap entry point: pack a single SoA SSA IR instruction word.
pub fun al_ir_pack_inst(_ op: u8, dst: u32, lhs: u32, rhs: u32, imm20: u32) -> u64 {
    if dst >= 4096 || lhs >= 4096 || rhs >= 4096 || imm20 >= 1_048_576 { return 0 }
    SsaIR.pack(op, dst: dst, lhs: lhs, rhs: rhs, imm20: imm20)
}

/// Top-level C-ABI bootstrap entry point: constant-fold & simplify an SSA instruction stream in place.
pub fun al_ir_fold_stream(
    mut insts: Span<u64>,
    count: usize,
    mut isConst: Span<u8>,
    mut constValue: Span<u32>
) -> usize {
    SsaIR.foldStream(mut insts, count: count, mut isConst, mut constValue)
}

/// Top-level C-ABI bootstrap entry point: linear-scan register allocation over SSA instructions.
pub fun al_ir_alloc_regs(
    _ insts: Span<u64>,
    count: usize,
    physicalRegisters: u32,
    mut virtualRegisterToPhysical: Span<u32>
) -> usize {
    SsaIR.allocateLinearScan(insts, count: count, physicalRegisters: physicalRegisters, mut virtualRegisterToPhysical)
}
