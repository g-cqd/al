/// Formally verified Proof-Guided `SemIR` -> Zero-Text Binary LLVM IR Emitter (`proven`, SH-5 / AX-1 Part B).
///
/// Lowers verified `SemInstBuf` (`bootstrap.semir.inst`) into compact stride-2 binary LLVM records
/// (`irOut: Span<u64>`) matching `bootstrap.emit.llvm_builder` opcodes, preserving per-instruction
/// AX-1 proof-opt flags in `w0[16..31]` (strictly masked to `0` under `proofsEnabled == false`,
/// `isConstantTimeFn == true`, or `secret` taint):
/// - `flagOverflowProven == 1` on `opAddChecked`/`opSubChecked`/`opMulChecked` -> `add`/`sub`/`mul` + `nuw`/`nsw`
/// - `flagOverflowProven == 0` -> checked overflow intrinsic + conditional trap branch (poison-free!)
/// - `flagBoundsProven == 1` on `opLoadSpan` -> elided bounds check + `gep inbounds` (`irFlagInbounds`)
/// - `flagBoundsProven == 0` -> runtime `ult` trap guard (or branchless Blade CT mask when `flagCtMasked == 1`)
/// - `opOr` (`flagDisjoint` -> `or disjoint`), `opLshr` (`flagExact` -> `lshr exact`),
///   `opUdiv` (`flagNonZero` elides div-by-zero trap + `flagExact` -> `udiv exact`),
///   `opZext` (`flagNneg` -> `zext nneg`).
/// - `!range` metadata: `SemLlvmText` renders legal LLVM IR (`!range !N` on loads using `llvmRangeUpper`)
///   so Apple Silicon ARM64 `clang`/`opt` consumes every AX-1 hint directly and differentially tests vs `proofs=off`.
proven mod compiler.semir.emit_llvm

use compiler.semir.emit_llvm_op

use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_facts

/// Compact binary LLVM IR opcodes & `w0[16..31]` AX-1 optimization flags (`proven mod`, zero external deps).
pub struct SemLlvmEmit {
    pub static fun mapTypeID(_ semTy: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.mapTypeID(semTy)
    }

    pub static fun pushInstFlags(irOut: inout Span<u64>, irCount: inout Span<u32>, op: u32, ty: u32, irFlags: u16, dst: u32, a: u32, b: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        SemLlvmBuf.pushInstFlags(&irOut, &irCount, op: op, ty: ty, irFlags: irFlags, dst: dst, a: a, b: b)
    }

    pub static fun pushInst(irOut: inout Span<u64>, irCount: inout Span<u32>, op: u32, ty: u32, dst: u32, a: u32, b: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        SemLlvmBuf.pushInst(&irOut, &irCount, op: op, ty: ty, dst: dst, a: a, b: b)
    }

    pub static fun readOp(_ irOut: Span<u64>, at idx: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.readOp(irOut, at: idx)
    }

    pub static fun readFlags(_ irOut: Span<u64>, at idx: usize) -> u16
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.readFlags(irOut, at: idx)
    }

    pub static fun readType(_ irOut: Span<u64>, at idx: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.readType(irOut, at: idx)
    }

    pub static fun readDst(_ irOut: Span<u64>, at idx: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.readDst(irOut, at: idx)
    }

    pub static fun readArg0(_ irOut: Span<u64>, at idx: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.readArg0(irOut, at: idx)
    }

    pub static fun readArg1(_ irOut: Span<u64>, at idx: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        SemLlvmBuf.readArg1(irOut, at: idx)
    }

    private static fun arithIrFlags(semFlags: u16, allowOpt: bool) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures !allowOpt ==> result == 0
    } {
        if !allowOpt {
            return 0
        }
        let nuw: u16 = (semFlags & SemOp.flagNuw()) != 0 ? SemLlvmOp.irFlagNuw() : 0
        let nsw: u16 = (semFlags & SemOp.flagNsw()) != 0 ? SemLlvmOp.irFlagNsw() : 0
        nuw | nsw
    }

    private static fun emitCheckedArith(
        irOut: inout Span<u64>, irCount: inout Span<u32>, nextReg: inout Span<u32>,
        llvmOp: u32, llvmTy: u32, dst: u32, a: u32, b: u32, semFlags: u16, allowProofs: bool, allowOpt: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures result <= 1
    } {
        if allowProofs && (semFlags & SemOp.flagOverflowProven()) != 0 {
            let f: u16 = SemLlvmEmit.arithIrFlags(semFlags: semFlags, allowOpt: allowOpt)
            let _ok1: bool = SemLlvmBuf.pushInstFlags(&irOut, &irCount, op: llvmOp, ty: llvmTy, irFlags: f, dst: dst, a: a, b: b)
            return 0
        }
        let ovfOp: u32 = llvmOp == SemLlvmOp.add()
        ? SemLlvmOp.checkedAddOvf()
        : (llvmOp == SemLlvmOp.sub() ? SemLlvmOp.checkedSubOvf() : SemLlvmOp.checkedMulOvf())
        let ovfFlag: u32 = nextReg[0]
        nextReg[0] = ovfFlag +% 1
        let trapLbl: u32 = nextReg[0]
        nextReg[0] = trapLbl +% 1
        let okLbl: u32 = nextReg[0]
        nextReg[0] = okLbl +% 1
        let _ov: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: ovfOp, ty: llvmTy, dst: dst, a: a, b: b)
        let _b: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.condBr(), ty: 0, dst: ovfFlag, a: trapLbl, b: okLbl)
        let _lt: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
        let _tr: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
        let _lo: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
        1
    }

    private static fun emitUdivChecked(
        irOut: inout Span<u64>, irCount: inout Span<u32>, nextReg: inout Span<u32>,
        llvmTy: u32, dst: u32, a: u32, b: u32, semFlags: u16, allowProofs: bool, allowOpt: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures result <= 1
    } {
        let exactF: u16 = (allowOpt && (semFlags & SemOp.flagExact()) != 0) ? SemLlvmOp.irFlagExact() : 0
        if allowProofs && (semFlags & SemOp.flagNonZero()) != 0 {
            let _ok: bool = SemLlvmBuf.pushInstFlags(
                &irOut, &irCount, op: SemLlvmOp.udiv(), ty: llvmTy, irFlags: exactF, dst: dst, a: a, b: b
            )
            return 0
        }
        let zeroR: u32 = nextReg[0]
        nextReg[0] = zeroR +% 1
        let cmpR: u32 = nextReg[0]
        nextReg[0] = cmpR +% 1
        let okLbl: u32 = nextReg[0]
        nextReg[0] = okLbl +% 1
        let trapLbl: u32 = nextReg[0]
        nextReg[0] = trapLbl +% 1
        let _z: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.iconst(), ty: llvmTy, dst: zeroR, a: 0, b: 0)
        let _c: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.icmpNe(), ty: 1, dst: cmpR, a: b, b: zeroR)
        let _br: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.condBr(), ty: 0, dst: cmpR, a: okLbl, b: trapLbl)
        let _lt: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
        let _tr: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
        let _lo: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
        let _d: bool = SemLlvmBuf.pushInstFlags(
            &irOut, &irCount, op: SemLlvmOp.udiv(), ty: llvmTy, irFlags: exactF, dst: dst, a: a, b: b
        )
        1
    }

    private static fun emitBoundsOrCtGuard(
        irOut: inout Span<u64>, irCount: inout Span<u32>, nextReg: inout Span<u32>,
        baseOrLen: u32, idxReg: u32, flags: u16, allowProofs: bool, effIdxOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1 && effIdxOut.count >= 1
        ensures result <= 1
    } {
        effIdxOut[0] = idxReg
        if (flags & SemOp.flagCtMasked()) != 0 {
            let cmpR: u32 = nextReg[0]
            nextReg[0] = cmpR +% 1
            let mask64: u32 = nextReg[0]
            nextReg[0] = mask64 +% 1
            let mskR: u32 = nextReg[0]
            nextReg[0] = mskR +% 1
            let _c: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpR, a: idxReg, b: baseOrLen)
            let _x: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.sext(), ty: 5, dst: mask64, a: cmpR, b: 0)
            let _m: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.bitAnd(), ty: 5, dst: mskR, a: idxReg, b: mask64)
            effIdxOut[0] = mskR
            return 1
        }
        if !allowProofs || (flags & SemOp.flagBoundsProven()) == 0 {
            let cmpR: u32 = nextReg[0]
            nextReg[0] = cmpR +% 1
            let okLbl: u32 = nextReg[0]
            nextReg[0] = okLbl +% 1
            let trapLbl: u32 = nextReg[0]
            nextReg[0] = trapLbl +% 1
            let _c: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpR, a: idxReg, b: baseOrLen)
            let _b: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.condBr(), ty: 0, dst: cmpR, a: okLbl, b: trapLbl)
            let _lt: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
            let _tr: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
            let _lo: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
            return 1
        }
        0
    }

    private static fun emitSpanAccess(
        irOut: inout Span<u64>, irCount: inout Span<u32>, nextReg: inout Span<u32>,
        llvmTy: u32, dst: u32, baseOrLen: u32, idxOrVal: u32,
        flags: u16, allowProofs: bool, allowOpt: bool, isStore: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures result <= 1
    } {
        var effIdx = Span<u32>(stack: 1)
        let checksEmitted: u32 = SemLlvmEmit.emitBoundsOrCtGuard(
            &irOut, &irCount, &nextReg, baseOrLen: baseOrLen,
            idxReg: isStore ? baseOrLen : idxOrVal, flags: flags, allowProofs: allowProofs, &effIdx
        )
        let gepR: u32 = nextReg[0]
        nextReg[0] = gepR +% 1
        let inbF: u16 = (allowOpt && (flags & SemOp.flagBoundsProven()) != 0 && (flags & SemOp.flagCtMasked()) == 0)
        ? SemLlvmOp.irFlagInbounds()
        : 0
        let _g: bool = SemLlvmBuf.pushInstFlags(
            &irOut, &irCount, op: SemLlvmOp.gep(), ty: 6, irFlags: inbF, dst: gepR, a: baseOrLen, b: effIdx[0]
        )
        if isStore {
            let _st: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.store(), ty: llvmTy, dst: 0, a: idxOrVal, b: gepR)
        } else {
            let _ld: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.load(), ty: llvmTy, dst: dst, a: gepR, b: 0)
        }
        checksEmitted
    }

    private static fun emitProofBitwiseOrCast(
        irOut: inout Span<u64>, irCount: inout Span<u32>, op: u8, ty: u32, dst: u32, a: u32, b: u32, flags: u16, allowOpt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        if op == SemOp.opOr() {
            let f: u16 = (allowOpt && (flags & SemOp.flagDisjoint()) != 0) ? SemLlvmOp.irFlagDisjoint() : 0
            let _ok: bool = SemLlvmBuf.pushInstFlags(&irOut, &irCount, op: SemLlvmOp.bitOr(), ty: ty, irFlags: f, dst: dst, a: a, b: b)
            return true
        }
        if op == SemOp.opLshr() {
            let f: u16 = (allowOpt && (flags & SemOp.flagExact()) != 0) ? SemLlvmOp.irFlagExact() : 0
            let _ok: bool = SemLlvmBuf.pushInstFlags(&irOut, &irCount, op: SemLlvmOp.lshr(), ty: ty, irFlags: f, dst: dst, a: a, b: b)
            return true
        }
        if op == SemOp.opZext() {
            let f: u16 = (allowOpt && (flags & SemOp.flagNneg()) != 0) ? SemLlvmOp.irFlagNneg() : 0
            let _ok: bool = SemLlvmBuf.pushInstFlags(&irOut, &irCount, op: SemLlvmOp.zext(), ty: ty, irFlags: f, dst: dst, a: a, b: 0)
            return true
        }
        false
    }

    private static fun emitSimpleValueOp(
        irOut: inout Span<u64>, irCount: inout Span<u32>,
        op: u8, ty: u32, dst: u32, a: u32, b: u32, flags: u16, allowOpt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        if op == SemOp.opConst() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.iconst(), ty: ty, dst: dst, a: a, b: 0)
            return true
        }
        if op == SemOp.opParam() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.paramBind(), ty: ty, dst: dst, a: a, b: 0)
            return true
        }
        if op == SemOp.opAddWrap() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.add(), ty: ty, dst: dst, a: a, b: b)
            return true
        }
        SemLlvmEmit.emitProofBitwiseOrCast(&irOut, &irCount, op: op, ty: ty, dst: dst, a: a, b: b, flags: flags, allowOpt: allowOpt)
    }

    private static fun emitOneInst(
        _ words: Span<u64>, at id: usize, allowProofs: bool, isConstantTimeFn: bool, isSecret: bool,
        irOut: inout Span<u64>, irCount: inout Span<u32>, nextReg: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && id < 250_000
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures result <= 1
    } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id as u32)
        let w1: u64 = SemInstBuf.readWord1(words, id: id as u32)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let ty: u32 = SemLlvmBuf.mapTypeID(SemInstBuf.unpackTypeID(w0))
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let dst = id as u32
        // Hard AX-1 CT gate: NEVER emit UB-assuming LLVM flags on secret or constant_time instructions!
        let allowOpt: bool = allowProofs && !isConstantTimeFn && !isSecret

        if SemLlvmEmit.emitSimpleValueOp(&irOut, &irCount, op: op, ty: ty, dst: dst, a: a, b: b, flags: flags, allowOpt: allowOpt) {
            return 0
        }
        if op == SemOp.opAddChecked() || op == SemOp.opSubChecked() || op == SemOp.opMulChecked() {
            let llvmOp: u32 = op == SemOp.opAddChecked()
            ? SemLlvmOp.add()
            : (op == SemOp.opSubChecked() ? SemLlvmOp.sub() : SemLlvmOp.mul())
            return SemLlvmEmit.emitCheckedArith(
                &irOut, &irCount, &nextReg, llvmOp: llvmOp, llvmTy: ty, dst: dst, a: a, b: b,
                semFlags: flags, allowProofs: allowProofs, allowOpt: allowOpt
            )
        }
        if op == SemOp.opUdiv() {
            return SemLlvmEmit.emitUdivChecked(
                &irOut, &irCount, &nextReg, llvmTy: ty, dst: dst, a: a, b: b,
                semFlags: flags, allowProofs: allowProofs, allowOpt: allowOpt
            )
        }
        if op == SemOp.opLoadSpan() || op == SemOp.opStoreSpan() {
            return SemLlvmEmit.emitSpanAccess(
                &irOut, &irCount, &nextReg, llvmTy: ty, dst: dst, baseOrLen: a, idxOrVal: b,
                flags: flags, allowProofs: allowProofs, allowOpt: allowOpt, isStore: op == SemOp.opStoreSpan()
            )
        }
        SemLlvmEmit.emitControlOrMem(&irOut, &irCount, op: op, ty: ty, dst: dst, a: a, b: b)
        0
    }

    private static fun isCallLikeOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opCall() || op == SemOp.opRelease() || op == SemOp.opDeferEdge()
            || op == SemOp.opAsyncSpawn() || op == SemOp.opAsyncJoin()
    }

    private static fun emitControlOrMem(
        irOut: inout Span<u64>, irCount: inout Span<u32>, op: u8, ty: u32, dst: u32, a: u32, b: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        if op == SemOp.opStoreField() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.store(), ty: ty, dst: 0, a: b, b: a)
            return
        }
        if op == SemOp.opLoadField() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.fieldGet(), ty: ty, dst: dst, a: a, b: b)
            return
        }
        if op == SemOp.opMove() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.add(), ty: ty, dst: dst, a: a, b: 0)
            return
        }
        if SemLlvmEmit.isCallLikeOp(op) {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.callOp(), ty: ty, dst: dst, a: a, b: b)
            return
        }
        if op == SemOp.opBranch() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.br(), ty: 0, dst: 0, a: a, b: 0)
            return
        }
        if op == SemOp.opCondBr() {
            let thenBlk: u32 = (b >> 16) & 0xFFFF
            let elseBlk: u32 = b & 0xFFFF
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.condBr(), ty: 0, dst: a, a: thenBlk, b: elseBlk)
            return
        }
        if op == SemOp.opRet() || op == SemOp.opThrow() {
            let _ok: bool = SemLlvmBuf.pushInst(&irOut, &irCount, op: SemLlvmOp.ret(), ty: ty, dst: 0, a: a, b: 0)
        }
    }

    private static fun updateSecretBit(
        secBits: inout Span<u64>, at id: usize, op: u8, qual: u8, a: usize, b: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires secBits.count >= 16 && id < 1024 && qual <= 15
    } {
        var tainted: bool = !SemType.canBranchOrIndex(qual)
        if !tainted && SemProofFacts.arg0IsSsa(op) && a < 1024 {
            tainted = ((secBits[a >> 6] >> ((a & 63) as u64)) & 1) != 0
        }
        if !tainted && SemProofFacts.arg1IsSsa(op) && b < 1024 {
            tainted = ((secBits[b >> 6] >> ((b & 63) as u64)) & 1) != 0
        }
        if tainted {
            let wIdx: usize = id >> 6
            secBits[wIdx] = secBits[wIdx] | ((1 as u64) << ((id & 63) as u64))
        }
        tainted
    }

    /// Lowers verified `words[0..<instCount]` into binary LLVM IR `irOut` with explicit AX-1 `proofsEnabled`
    /// and `isConstantTimeFn` controls (supports `proofs=off` differential oracle & hard CT gate!).
    /// Returns the number of runtime safety traps/masks emitted (`0` when all obligations are proven!).
    pub static fun emitFunctionWithOptions(
        _ words: Span<u64>,
        instCount: usize,
        proofsEnabled: bool,
        isConstantTimeFn: bool,
        irOut: inout Span<u64>,
        irCount: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024
        requires irOut.count <= 2_000_000 && irCount.count >= 1
        ensures result <= instCount
    } {
        var secBits = Span<u64>(stack: 16)
        for k in 0..16 {
            secBits[k] = 0
        }
        var nextReg = Span<u32>(stack: 1)
        nextReg[0] = (instCount + 1) as u32
        var runtimeChecks: usize = 0
        for i in 0..instCount invariant runtimeChecks <= i {
            let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
            let w1: u64 = SemInstBuf.readWord1(words, id: i as u32)
            let tainted: bool = SemLlvmEmit.updateSecretBit(
                &secBits, at: i, op: SemInstBuf.unpackOp(w0), qual: SemInstBuf.unpackQualifiers(w0) & 15,
                a: SemInstBuf.unpackArg0(w1) as usize, b: SemInstBuf.unpackArg1(w1) as usize
            )
            let emitted: u32 = SemLlvmEmit.emitOneInst(
                words, at: i, allowProofs: proofsEnabled, isConstantTimeFn: isConstantTimeFn,
                isSecret: tainted, &irOut, &irCount, &nextReg
            )
            runtimeChecks = runtimeChecks + (emitted as usize)
        }
        runtimeChecks
    }

    /// Lowers verified `words[0..<instCount]` into binary LLVM IR `irOut` with proofs enabled (non-CT default).
    pub static fun emitFunction(
        _ words: Span<u64>,
        instCount: usize,
        irOut: inout Span<u64>,
        irCount: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 1024
        requires irOut.count <= 2_000_000 && irCount.count >= 1
        ensures result <= instCount
    } {
        SemLlvmEmit.emitFunctionWithOptions(
            words, instCount: instCount, proofsEnabled: true, isConstantTimeFn: false, &irOut, &irCount
        )
    }
}

test "SemLlvmEmit elides runtime check when flagOverflowProven is set on public add" {
    var words = Span<u64>(stack: 6)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64())
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64())
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    var irOut = Span<u64>(stack: 32)
    var irCnt: Span<u32> = [0]
    let rUnproven: usize = SemLlvmEmit.emitFunction(words, instCount: 2, &irOut, &irCnt)
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddChecked(), qualifiers: 0, flags: SemOp.flagOverflowProven(), typeID: SemType.typeU64())
    irCnt[0] = 0
    let rProven: usize = SemLlvmEmit.emitFunction(words, instCount: 2, &irOut, &irCnt)
    expect(rUnproven == 1 && rProven == 0)
}
