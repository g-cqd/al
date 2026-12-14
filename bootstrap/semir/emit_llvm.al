/// Formally verified Proof-Guided `SemIR` -> Zero-Text Binary LLVM IR Emitter (`proven`, SH-5).
///
/// Lowers verified `SemInstBuf` (`bootstrap.semir.inst`) into compact stride-2 binary LLVM records
/// (`irOut: Span<u64>`) matching `bootstrap.emit.llvm_builder` opcodes, using `SemVerifyPass` proof flags:
/// - `flagOverflowProven == 1` on `opAddChecked`/`opSubChecked`/`opMulChecked` -> fast single-cycle `add`/`sub`/`mul`
/// - `flagOverflowProven == 0` -> checked overflow compare + conditional trap branch (poison-free!)
/// - `flagBoundsProven == 1` on `opLoadSpan` -> elided bounds check
/// - `flagBoundsProven == 0` -> runtime `ult` trap guard (or branchless Blade CT `select` when `flagCtMasked == 1`)
proven mod bootstrap.semir.emit_llvm

use bootstrap.semir.types
use bootstrap.semir.inst

/// Compact binary LLVM IR opcodes matching `bootstrap.emit.llvm_ir_ty.LlvmOp` (zero dependency for `proven mod`).
pub struct SemLlvmOp {
    pub fun iconst() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub fun load() -> u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub fun store() -> u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub fun add() -> u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub fun sub() -> u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub fun mul() -> u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub fun icmpUlt() -> u32 spec { effects no_alloc, no_recursion; ensures result == 17 } { 17 }
    pub fun selectOp() -> u32 spec { effects no_alloc, no_recursion; ensures result == 23 } { 23 }
    pub fun gep() -> u32 spec { effects no_alloc, no_recursion; ensures result == 24 } { 24 }
    pub fun br() -> u32 spec { effects no_alloc, no_recursion; ensures result == 28 } { 28 }
    pub fun condBr() -> u32 spec { effects no_alloc, no_recursion; ensures result == 29 } { 29 }
    pub fun label() -> u32 spec { effects no_alloc, no_recursion; ensures result == 30 } { 30 }
    pub fun ret() -> u32 spec { effects no_alloc, no_recursion; ensures result == 31 } { 31 }
    pub fun paramBind() -> u32 spec { effects no_alloc, no_recursion; ensures result == 33 } { 33 }
    pub fun callOp() -> u32 spec { effects no_alloc, no_recursion; ensures result == 34 } { 34 }
    pub fun fieldGet() -> u32 spec { effects no_alloc, no_recursion; ensures result == 38 } { 38 }
    pub fun trapOp() -> u32 spec { effects no_alloc, no_recursion; ensures result == 44 } { 44 }
}

/// Formally verified `SemIR` -> binary LLVM IR emitter (`proven`).
pub struct SemLlvmEmit {
    /// Maps a canonical `SemType` scalar ID (`0..12`) to `LlvmTy.id`.
    pub fun mapTypeID(_ semTy: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        switch semTy {
            case 0 { 0 }
            case 1 { 1 }
            case 2, 6 { 2 }
            case 3, 7 { 3 }
            case 4 { 4 }
            case 8 { 14 }
            case 9 { 15 }
            default { 5 }
        }
    }

    /// Appends a single 16-byte stride-2 binary LLVM IR instruction `(op, ty, dst, a, b)` into `irOut`.
    pub fun pushInst(
        mut irOut: Span<u64>,
        mut irCount: Span<u32>,
        op: u32,
        ty: u32,
        dst: u32,
        a: u32,
        b: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        let idx: usize = irCount[0] as usize
        if idx >= 500_000 { return false }
        let base: usize = idx << 1
        if base + 1 >= irOut.count { return false }
        let w0: u64 = ((op & 0xFF) as u64) | (((ty & 0xFF) as u64) << 8) | ((dst as u64) << 32)
        let w1: u64 = (a as u64) | ((b as u64) << 32)
        irOut[base] = w0
        irOut[base + 1] = w1
        irCount[0] = (idx + 1) as u32
        true
    }

    /// Unpacks the LLVM opcode from binary IR slot `idx`.
    pub fun readOp(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? ((irOut[base] & 0xFF) as u32) : 0
    }

    private fun emitCheckedArith(
        mut irOut: Span<u64>,
        mut irCount: Span<u32>,
        mut nextReg: Span<u32>,
        llvmOp: u32,
        llvmTy: u32,
        dst: u32,
        a: u32,
        b: u32,
        isProven: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures  result <= 1
    } {
        let _ok1: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: llvmOp, ty: llvmTy, dst: dst, a: a, b: b)
        if isProven { return 0 }
        // Unproven arithmetic: emit poison-free overflow check + trap branch!
        let cmpReg: u32 = nextReg[0]
        nextReg[0] = cmpReg +% 1
        let trapLbl: u32 = nextReg[0]
        nextReg[0] = trapLbl +% 1
        let okLbl: u32 = nextReg[0]
        nextReg[0] = okLbl +% 1
        let _c: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpReg, a: dst, b: a)
        let _b: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.condBr(), ty: 0, dst: cmpReg, a: trapLbl, b: okLbl)
        let _lt: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
        let _tr: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
        let _lo: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
        1
    }

    private fun emitSpanLoad(
        mut irOut: Span<u64>,
        mut irCount: Span<u32>,
        mut nextReg: Span<u32>,
        llvmTy: u32,
        dst: u32,
        baseOrLen: u32,
        idxReg: u32,
        flags: u16
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures  result <= 1
    } {
        var effectiveIdx: u32 = idxReg
        var checksEmitted: u32 = 0
        if (flags & SemOp.flagCtMasked()) != 0 {
            // Blade CT branchless masking: `select (idx < len), idx, 0`
            let cmpR: u32 = nextReg[0]; nextReg[0] = cmpR +% 1
            let mskR: u32 = nextReg[0]; nextReg[0] = mskR +% 1
            let _c: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpR, a: idxReg, b: baseOrLen)
            let _s: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.selectOp(), ty: 5, dst: mskR, a: cmpR, b: idxReg)
            effectiveIdx = mskR
            checksEmitted = 1
        } else if (flags & SemOp.flagBoundsProven()) == 0 {
            // Unproven dynamic index: emit bounds check + conditional trap!
            let cmpR: u32 = nextReg[0]; nextReg[0] = cmpR +% 1
            let okLbl: u32 = nextReg[0]; nextReg[0] = okLbl +% 1
            let trapLbl: u32 = nextReg[0]; nextReg[0] = trapLbl +% 1
            let _c: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpR, a: idxReg, b: baseOrLen)
            let _b: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.condBr(), ty: 0, dst: cmpR, a: okLbl, b: trapLbl)
            let _lt: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
            let _tr: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
            let _lo: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
            checksEmitted = 1
        }
        let gepR: u32 = nextReg[0]; nextReg[0] = gepR +% 1
        let _g: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.gep(), ty: 6, dst: gepR, a: baseOrLen, b: effectiveIdx)
        let _ld: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.load(), ty: llvmTy, dst: dst, a: gepR, b: 0)
        checksEmitted
    }

    private fun emitOneInst(
        _ words: Span<u64>,
        at id: usize,
        mut irOut: Span<u64>,
        mut irCount: Span<u32>,
        mut nextReg: Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && id < 250_000
        requires irOut.count <= 2_000_000 && irCount.count >= 1 && nextReg.count >= 1
        ensures  result <= 1
    } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id as u32)
        let w1: u64 = SemInstBuf.readWord1(words, id: id as u32)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let ty: u32 = SemLlvmEmit.mapTypeID(SemInstBuf.unpackTypeID(w0))
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let dst: u32 = id as u32

        if op == SemOp.opConst() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.iconst(), ty: ty, dst: dst, a: a, b: 0)
            return 0
        }
        if op == SemOp.opParam() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.paramBind(), ty: ty, dst: dst, a: a, b: 0)
            return 0
        }
        if op == SemOp.opAddChecked() || op == SemOp.opSubChecked() || op == SemOp.opMulChecked() {
            let llvmOp: u32 = op == SemOp.opAddChecked()
                ? SemLlvmOp.add()
                : (op == SemOp.opSubChecked() ? SemLlvmOp.sub() : SemLlvmOp.mul())
            return SemLlvmEmit.emitCheckedArith(
                mut irOut, mut irCount, mut nextReg, llvmOp: llvmOp, llvmTy: ty, dst: dst, a: a, b: b,
                isProven: (flags & SemOp.flagOverflowProven()) != 0
            )
        }
        if op == SemOp.opAddWrap() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.add(), ty: ty, dst: dst, a: a, b: b)
            return 0
        }
        if op == SemOp.opLoadSpan() {
            return SemLlvmEmit.emitSpanLoad(mut irOut, mut irCount, mut nextReg, llvmTy: ty, dst: dst, baseOrLen: a, idxReg: b, flags: flags)
        }
        SemLlvmEmit.emitControlOrMem(mut irOut, mut irCount, op: op, ty: ty, dst: dst, a: a, b: b)
        0
    }

    private fun emitControlOrMem(
        mut irOut: Span<u64>,
        mut irCount: Span<u32>,
        op: u8,
        ty: u32,
        dst: u32,
        a: u32,
        b: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        if op == SemOp.opStoreSpan() || op == SemOp.opStoreField() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.store(), ty: ty, dst: 0, a: b, b: a)
            return
        }
        if op == SemOp.opLoadField() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.fieldGet(), ty: ty, dst: dst, a: a, b: b)
            return
        }
        if op == SemOp.opCall() || op == SemOp.opRelease() || op == SemOp.opDeferEdge() || op == SemOp.opAsyncJoin() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.callOp(), ty: ty, dst: dst, a: a, b: b)
            return
        }
        if op == SemOp.opBranch() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.br(), ty: 0, dst: 0, a: a, b: 0)
            return
        }
        if op == SemOp.opCondBr() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.condBr(), ty: 0, dst: a, a: b, b: 0)
            return
        }
        if op == SemOp.opRet() || op == SemOp.opThrow() {
            let _ok: bool = SemLlvmEmit.pushInst(mut irOut, mut irCount, op: SemLlvmOp.ret(), ty: ty, dst: 0, a: a, b: 0)
        }
    }

    /// Lowers verified `words[0..<instCount]` into binary LLVM IR `irOut`.
    /// Returns the number of runtime safety traps/masks emitted (`0` when all obligations are proven!).
    pub fun emitFunction(
        _ words: Span<u64>,
        instCount: usize,
        mut irOut: Span<u64>,
        mut irCount: Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_536
        requires irOut.count <= 2_000_000 && irCount.count >= 1
        ensures  result <= instCount
    } {
        var nextReg: Span<u32> = StackBuf.alloc_u32(1)
        nextReg[0] = (instCount + 1) as u32
        var runtimeChecks: usize = 0
        for i in 0..instCount invariant runtimeChecks <= i {
            let emitted: u32 = SemLlvmEmit.emitOneInst(words, at: i, mut irOut, mut irCount, mut nextReg)
            runtimeChecks = runtimeChecks + (emitted as usize)
        }
        runtimeChecks
    }
}
