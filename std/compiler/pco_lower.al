/// `al.std.compiler.pco_lower` — End-to-end Proof-Carrying Optimization lowering bridge
/// connecting `ProofOpt` (PCO-1..PCO-10) directly to ARM64, x86-64, and
/// `WasmEmitter`, plus verified PCO-6 4-way associative monoid reduction and PCO-7
/// zero-division Sudoku `[0, 80] / 9` Barrett lowering (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let proof = PcoAddProof(aLo: 0, aHi: 100, bLo: 0, bHi: 200, is64: true, isSigned: false, isSecretOrCt: false, isRawFfi: false)
/// var code = Span<u32>(stack: 8)
/// var pos: Span<usize> = [0]
/// PcoLower.emitArm64Add(proof, rd: 0, rn: 1, rm: 2, &code, &pos) && pos[0] == 1
/// ```
proven mod al.std.compiler.pco_lower

use al.std.compiler.proof_opt
use al.std.compiler.wasm_emit

/// Verified operand interval & security context passed to `PcoLower.emitArm64Add` / `emitX64Add`.
pub struct PcoAddProof: Sendable {
    /// Proven lower bound of left operand.
    pub let aLo: u64
    /// Proven upper bound of left operand.
    pub let aHi: u64
    /// Proven lower bound of right operand.
    pub let bLo: u64
    /// Proven upper bound of right operand.
    pub let bHi: u64
    /// `true` for 64-bit operation, `false` for 32-bit operation.
    pub let is64: bool
    /// `true` for signed addition (`nsw`), `false` for unsigned (`nuw`).
    pub let isSigned: bool
    /// `true` if either operand is `secret` or inside `effects constant_time` (`CT-6`).
    pub let isSecretOrCt: bool
    /// `true` if either operand comes unfrozen across raw FFI.
    pub let isRawFfi: bool
}

/// End-to-end proof-gated codegen lowering across ARM64, x86-64, and WASM32 (`proven`).
pub struct PcoLower: Sendable {
    /// WebAssembly `i32.div_u` fallback opcode (`0x6E`).
    private static let wasmI32DivU: u8 = 0x6E

    /// Returns `true` iff `ProofOpt.noWrapAddFlags` certified the required `nuw` (unsigned) or `nsw` (signed) flag.
    private static fun hasAddProof(_ p: PcoAddProof) -> bool
    spec { effects no_alloc, no_recursion } {
        let width: u32 = p.is64 ? 64 : 32
        let flags: u32 = ProofOpt.noWrapAddFlags(
            aLo: p.aLo, aHi: p.aHi, bLo: p.bLo, bHi: p.bHi,
            width: width, isSigned: p.isSigned, isSecretOrCt: p.isSecretOrCt, isRawFfi: p.isRawFfi
        )
        p.isSigned ? ((flags & PcoArithFlags.nsw) != 0) : ((flags & PcoArithFlags.nuw) != 0)
    }

    private static fun pushArm64(_ word: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = word
        pos[0] = p +% 1
        true
    }

    private static fun pushX64(_ byte: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = byte
        pos[0] = p +% 1
        true
    }

    /// PCO-1+2 ARM64 lowering: emits 1-word trap-free `ADD` when `ProofOpt` certifies no overflow
    /// (and `!isSecretOrCt && !isRawFfi`), otherwise emits 3-word checked `ADDS + B.VC + BRK #1`.
    pub static fun emitArm64Add(
        _ proof: PcoAddProof,
        rd: u32,
        rn: u32,
        rm: u32,
        code: inout Span<u32>,
        pos: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        let provenSafe: bool = PcoLower.hasAddProof(proof)
        let sf: u32 = proof.is64 ? 0x8000_0000 : 0x0000_0000
        let base: u32 = sf | 0x0B00_0000 | (provenSafe ? 0 : 0x2000_0000)
        let insn: u32 = base | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
        if !PcoLower.pushArm64(insn, &code, &pos) { return false }
        if provenSafe { return true }
        PcoLower.pushArm64(0x5400_0047, &code, &pos) && PcoLower.pushArm64(0xD420_0020, &code, &pos)
    }

    /// PCO-1+2 x86-64 lowering: emits 3-byte trap-free `ADD` when `ProofOpt` certifies no overflow
    /// (and `!isSecretOrCt && !isRawFfi`), otherwise emits 7-byte checked `ADD + JNO +2; UD2`.
    pub static fun emitX64Add(
        _ proof: PcoAddProof,
        dst: u8,
        src: u8,
        code: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        let provenSafe: bool = PcoLower.hasAddProof(proof)
        let rex: u8 = 0x40 | (proof.is64 ? 0x08 : 0) | (((src >> 3) & 1) << 2) | ((dst >> 3) & 1)
        if rex != 0x40 && !PcoLower.pushX64(rex, &code, &pos) { return false }
        let modrm: u8 = 0xC0 | ((src & 7) << 3) | (dst & 7)
        if !PcoLower.pushX64(0x01, &code, &pos) || !PcoLower.pushX64(modrm, &code, &pos) { return false }
        if provenSafe { return true }
        PcoLower.pushX64(0x71, &code, &pos) && PcoLower.pushX64(0x02, &code, &pos)
            && PcoLower.pushX64(0x0F, &code, &pos) && PcoLower.pushX64(0x0B, &code, &pos)
    }

    /// PCO-7 WASM32 lowering for `x / divisor` (`x` already on WASM operand stack, `0 <= x <= maxVal`):
    /// emits trap-free `i32.const <mul>; i32.mul; i32.const <shift>; i32.shr_u` (0 `div_u` traps)
    /// when `ProofOpt.narrowBarrettMagic` certifies `(mul, shift)` and `!isSecretOrCt`, otherwise
    /// falls back cleanly to `i32.const <divisor>; i32.div_u`.
    pub static fun emitWasmDivU32(
        divisor: u64,
        maxVal: u64,
        isSecretOrCt: bool,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires divisor >= 2 && divisor <= 65_536 && maxVal <= 4_096 && pos.count >= 1
    } {
        if !isSecretOrCt {
            let b: NarrowBarrett = ProofOpt.narrowBarrettMagic(divisor: divisor, maxVal: maxVal)
            if b.valid && b.mul <= 2_147_483_647 && b.shift <= 31 {
                return WasmEmitter.pushByte(WasmOp.i32Const(), &out, &pos)
                    && WasmEmitter.emitSleb128(b.mul as i64, &out, &pos)
                    && WasmEmitter.pushByte(WasmOp.i32Mul(), &out, &pos)
                    && WasmEmitter.pushByte(WasmOp.i32Const(), &out, &pos)
                    && WasmEmitter.emitSleb128(b.shift as i64, &out, &pos)
                    && WasmEmitter.pushByte(WasmOp.i32ShrU(), &out, &pos)
            }
        }
        WasmEmitter.pushByte(WasmOp.i32Const(), &out, &pos)
            && WasmEmitter.emitSleb128(divisor as i64, &out, &pos)
            && WasmEmitter.pushByte(PcoLower.wasmI32DivU, &out, &pos)
    }

    /// PCO-6 monoid reduction: computes `(sum(xs[0..len))) mod modQ` using 4-way tree-height
    /// associative accumulators when `ProofOpt.planMonoidLanes == 4`, or scalar reduction otherwise.
    pub static fun reduceAddModQ(
        _ xs: Span<u64>,
        len: usize,
        modQ: u64,
        hasAssocAxiom: bool,
        hasIdAxiom: bool,
        isSecret: bool
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= xs.count && len <= 1_000_000 && modQ >= 2 && modQ <= 0x3FFF_FFFF_FFFF_FFFF
        ensures result < modQ
    } {
        let lanes: u32 = ProofOpt.planMonoidLanes(
            hasAssociativeAxiom: hasAssocAxiom,
            hasIdentityAxiom: hasIdAxiom,
            isPure: true,
            isSecret: isSecret
        )
        if lanes == 4 {
            var a0: u64 = 0
            var a1: u64 = 0
            var a2: u64 = 0
            var a3: u64 = 0
            var i: usize = 0
            for _ in 0..(len / 4) invariant i <= len {
                a0 = (a0 +% (xs[i] % modQ)) % modQ
                a1 = (a1 +% (xs[i +% 1] % modQ)) % modQ
                a2 = (a2 +% (xs[i +% 2] % modQ)) % modQ
                a3 = (a3 +% (xs[i +% 3] % modQ)) % modQ
                i +%= 4
            }
            var acc: u64 = ((a0 +% a1) % modQ +% (a2 +% a3) % modQ) % modQ
            for r in i..len {
                acc = (acc +% (xs[r] % modQ)) % modQ
            }
            return acc
        }
        var acc: u64 = 0
        for i in 0..len {
            acc = (acc +% (xs[i] % modQ)) % modQ
        }
        acc
    }

    /// PCO-7 verified zero-division Sudoku `[0, 80]` cell `(row, col)` decoder packed as `(row << 4) | col`.
    /// Uses `ProofOpt.narrowBarrettMagic(9, 80) == (57, 9)` (`0` hardware divisions).
    pub static fun sudokuRowColPacked(_ cell: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cell <= 80
        ensures (result >> 4) <= 8 && (result & 15) <= 8
    } {
        let row: u32 = (cell *% 57) >> 9
        let col: u32 = cell -% (row *% 9)
        (row << 4) | col
    }
}

suite "al.std.compiler.pco_lower — End-to-End ARM64/x86-64/WASM32 PCO Lowering Bridge" {
    test "PCO-1+2 lowers proven ADD to 1-word ARM64 / 3-byte x64 and keeps traps on secret or wrap" {
        let pubOk = PcoAddProof(aLo: 0, aHi: 100, bLo: 0, bHi: 200, is64: true, isSigned: false, isSecretOrCt: false, isRawFfi: false)
        let secAdd = PcoAddProof(aLo: 0, aHi: 100, bLo: 0, bHi: 200, is64: true, isSigned: false, isSecretOrCt: true, isRawFfi: false)
        let wrap32 = PcoAddProof(aLo: 0, aHi: 4_294_967_294, bLo: 0, bHi: 2, is64: false, isSigned: false, isSecretOrCt: false, isRawFfi: false)

        var armCode = Span<u32>(stack: 16)
        var armPos = Span<usize>(stack: 1)
        armPos[0] = 0
        expect(PcoLower.emitArm64Add(pubOk, rd: 0, rn: 1, rm: 2, &armCode, &armPos))
        expect(armPos[0] == 1)
        expect(PcoLower.emitArm64Add(secAdd, rd: 0, rn: 1, rm: 2, &armCode, &armPos))
        expect(armPos[0] == 4)

        var x64Code = Span<u8>(stack: 32)
        var x64Pos = Span<usize>(stack: 1)
        x64Pos[0] = 0
        expect(PcoLower.emitX64Add(pubOk, dst: 0, src: 7, &x64Code, &x64Pos))
        expect(x64Pos[0] == 3)
        expect(PcoLower.emitX64Add(wrap32, dst: 0, src: 7, &x64Code, &x64Pos))
        expect(x64Pos[0] == 9)
    }

    test "PCO-6 4-way monoid matches scalar bit-exactly & PCO-7 emits trap-free WASM32 Barrett div_u=0" {
        var wasm = Span<u8>(stack: 32)
        var wp = Span<usize>(stack: 1)
        wp[0] = 0
        expect(PcoLower.emitWasmDivU32(divisor: 9, maxVal: 80, isSecretOrCt: false, &wasm, &wp))
        expect(wp[0] == 6 && wasm[0] == WasmOp.i32Const() && wasm[1] == 57 && wasm[2] == WasmOp.i32Mul())
        expect(wasm[3] == WasmOp.i32Const() && wasm[4] == 9 && wasm[5] == WasmOp.i32ShrU())
        let prevLen: usize = wp[0]
        expect(PcoLower.emitWasmDivU32(divisor: 9, maxVal: 80, isSecretOrCt: true, &wasm, &wp))
        expect(wp[0] == prevLen +% 3 && wasm[prevLen +% 2] == 0x6E)

        for c in 0..81 {
            let cell = c as u32
            let p: u32 = PcoLower.sudokuRowColPacked(cell)
            expect((p >> 4) == cell / 9 && (p & 15) == cell % 9)
        }

        let xs: Span<u64> = [1001, 2002, 3003, 4004, 5005, 6006, 7007]
        let r4: u64 = PcoLower.reduceAddModQ(xs, len: xs.count, modQ: 997, hasAssocAxiom: true, hasIdAxiom: true, isSecret: false)
        let r1: u64 = PcoLower.reduceAddModQ(xs, len: xs.count, modQ: 997, hasAssocAxiom: false, hasIdAxiom: true, isSecret: false)
        expect(r4 == r1 && r4 == (28_028 % 997))
    }
}
