// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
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
proven mod bootstrap.semir.emit_llvm

use bootstrap.semir.inst
use bootstrap.semir.types
use bootstrap.semir.verify_facts

/// Compact binary LLVM IR opcodes & `w0[16..31]` AX-1 optimization flags (`proven mod`, zero external deps).
pub struct SemLlvmOp {
    pub static fun iconst() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun load() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun store() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun add() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }
    pub static fun sub() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 6
    } { 6 }
    pub static fun mul() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 7
    } { 7 }
    pub static fun udiv() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub static fun bitAnd() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 10
    } { 10 }
    pub static fun bitOr() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 11
    } { 11 }
    pub static fun lshr() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 14
    } { 14 }
    pub static fun icmpNe() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }
    pub static fun icmpUlt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 17
    } { 17 }
    pub static fun icmpUgt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 19
    } { 19 }
    pub static fun zext() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 21
    } { 21 }
    pub static fun selectOp() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 23
    } { 23 }
    pub static fun gep() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 24
    } { 24 }
    pub static fun br() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 28
    } { 28 }
    pub static fun condBr() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 29
    } { 29 }
    pub static fun label() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 30
    } { 30 }
    pub static fun ret() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 31
    } { 31 }
    pub static fun paramBind() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 33
    } { 33 }
    pub static fun callOp() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 34
    } { 34 }
    pub static fun fieldGet() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 38
    } { 38 }
    pub static fun trapOp() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 44
    } { 44 }
    pub static fun sext() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 54
    } { 54 }
    pub static fun checkedAddOvf() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 55
    } { 55 }
    pub static fun checkedSubOvf() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 56
    } { 56 }
    pub static fun checkedMulOvf() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 57
    } { 57 }

    // AX-1 binary LLVM instruction optimization flags packed in `w0[16..31]`
    pub static fun irFlagNuw() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun irFlagNsw() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun irFlagExact() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun irFlagNneg() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub static fun irFlagDisjoint() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }
    pub static fun irFlagInbounds() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }
}

/// Formally verified `SemIR` -> binary LLVM IR emitter (`proven`, AX-1 Part B).
pub struct SemLlvmEmit {
    /// Maps a canonical `SemType` scalar ID (`0..12`) to `LlvmTy.id`.
    pub static fun mapTypeID(_ semTy: u32) -> u32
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

    /// Appends a single 16-byte stride-2 binary LLVM IR instruction `(op, ty, irFlags, dst, a, b)` into `irOut`.
    pub static fun pushInstFlags(
        irOut: inout Span<u64>,
        irCount: inout Span<u32>,
        op: u32,
        ty: u32,
        irFlags: u16,
        dst: u32,
        a: u32,
        b: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        let idx: usize = irCount[0] as usize
        if idx >= 500_000 {
            return false
        }
        let base: usize = idx << 1
        if base + 1 >= irOut.count {
            return false
        }
        let w0: u64 = ((op & 0xFF) as u64)
        | (((ty & 0xFF) as u64) << 8)
        | ((irFlags as u64) << 16)
        | ((dst as u64) << 32)
        let w1: u64 = (a as u64) | ((b as u64) << 32)
        irOut[base] = w0
        irOut[base + 1] = w1
        irCount[0] = (idx + 1) as u32
        true
    }

    /// Appends a single 16-byte binary LLVM IR instruction with `irFlags == 0`.
    pub static fun pushInst(
        irOut: inout Span<u64>,
        irCount: inout Span<u32>,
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
        SemLlvmEmit.pushInstFlags(inout irOut, inout irCount, op: op, ty: ty, irFlags: 0, dst: dst, a: a, b: b)
    }

    /// Unpacks the LLVM opcode from binary IR slot `idx`.
    pub static fun readOp(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? ((irOut[base] & 0xFF) as u32) : 0
    }

    /// Unpacks the AX-1 LLVM optimization flags (`w0[16..31]`) from binary IR slot `idx`.
    pub static fun readFlags(_ irOut: Span<u64>, at idx: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? (((irOut[base] >> 16) & 0xFFFF) as u16) : 0
    }

    /// Unpacks `ty`, `dst`, `a`, `b` from binary IR slot `idx`.
    pub static fun readType(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? (((irOut[base] >> 8) & 0xFF) as u32) : 0
    }

    pub static fun readDst(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? ((irOut[base] >> 32) as u32) : 0
    }

    pub static fun readArg0(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base + 1 < irOut.count ? ((irOut[base + 1] & 0xFFFF_FFFF) as u32) : 0
    }

    pub static fun readArg1(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base + 1 < irOut.count ? ((irOut[base + 1] >> 32) as u32) : 0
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
            let _ok1: bool = SemLlvmEmit.pushInstFlags(inout irOut, inout irCount, op: llvmOp, ty: llvmTy, irFlags: f, dst: dst, a: a, b: b)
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
        let _ov: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: ovfOp, ty: llvmTy, dst: dst, a: a, b: b)
        let _b: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.condBr(), ty: 0, dst: ovfFlag, a: trapLbl, b: okLbl)
        let _lt: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
        let _tr: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
        let _lo: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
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
            let _ok: bool = SemLlvmEmit.pushInstFlags(
                inout irOut, inout irCount, op: SemLlvmOp.udiv(), ty: llvmTy, irFlags: exactF, dst: dst, a: a, b: b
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
        let _z: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.iconst(), ty: llvmTy, dst: zeroR, a: 0, b: 0)
        let _c: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.icmpNe(), ty: 1, dst: cmpR, a: b, b: zeroR)
        let _br: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.condBr(), ty: 0, dst: cmpR, a: okLbl, b: trapLbl)
        let _lt: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
        let _tr: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
        let _lo: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
        let _d: bool = SemLlvmEmit.pushInstFlags(
            inout irOut, inout irCount, op: SemLlvmOp.udiv(), ty: llvmTy, irFlags: exactF, dst: dst, a: a, b: b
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
            let _c: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpR, a: idxReg, b: baseOrLen)
            let _x: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.sext(), ty: 5, dst: mask64, a: cmpR, b: 0)
            let _m: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.bitAnd(), ty: 5, dst: mskR, a: idxReg, b: mask64)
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
            let _c: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.icmpUlt(), ty: 1, dst: cmpR, a: idxReg, b: baseOrLen)
            let _b: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.condBr(), ty: 0, dst: cmpR, a: okLbl, b: trapLbl)
            let _lt: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.label(), ty: 0, dst: trapLbl, a: 0, b: 0)
            let _tr: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.trapOp(), ty: 0, dst: 0, a: 0, b: 0)
            let _lo: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.label(), ty: 0, dst: okLbl, a: 0, b: 0)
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
        var effIdx: Span<u32> = Span<u32>(stack: 1)
        let checksEmitted: u32 = SemLlvmEmit.emitBoundsOrCtGuard(
            inout irOut, inout irCount, inout nextReg, baseOrLen: baseOrLen,
            idxReg: isStore ? baseOrLen : idxOrVal, flags: flags, allowProofs: allowProofs, inout effIdx
        )
        let gepR: u32 = nextReg[0]
        nextReg[0] = gepR +% 1
        let inbF: u16 = (allowOpt && (flags & SemOp.flagBoundsProven()) != 0 && (flags & SemOp.flagCtMasked()) == 0)
        ? SemLlvmOp.irFlagInbounds()
        : 0
        let _g: bool = SemLlvmEmit.pushInstFlags(
            inout irOut, inout irCount, op: SemLlvmOp.gep(), ty: 6, irFlags: inbF, dst: gepR, a: baseOrLen, b: effIdx[0]
        )
        if isStore {
            let _st: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.store(), ty: llvmTy, dst: 0, a: idxOrVal, b: gepR)
        } else {
            let _ld: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.load(), ty: llvmTy, dst: dst, a: gepR, b: 0)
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
            let _ok: bool = SemLlvmEmit.pushInstFlags(inout irOut, inout irCount, op: SemLlvmOp.bitOr(), ty: ty, irFlags: f, dst: dst, a: a, b: b)
            return true
        }
        if op == SemOp.opLshr() {
            let f: u16 = (allowOpt && (flags & SemOp.flagExact()) != 0) ? SemLlvmOp.irFlagExact() : 0
            let _ok: bool = SemLlvmEmit.pushInstFlags(inout irOut, inout irCount, op: SemLlvmOp.lshr(), ty: ty, irFlags: f, dst: dst, a: a, b: b)
            return true
        }
        if op == SemOp.opZext() {
            let f: u16 = (allowOpt && (flags & SemOp.flagNneg()) != 0) ? SemLlvmOp.irFlagNneg() : 0
            let _ok: bool = SemLlvmEmit.pushInstFlags(inout irOut, inout irCount, op: SemLlvmOp.zext(), ty: ty, irFlags: f, dst: dst, a: a, b: 0)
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
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.iconst(), ty: ty, dst: dst, a: a, b: 0)
            return true
        }
        if op == SemOp.opParam() {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.paramBind(), ty: ty, dst: dst, a: a, b: 0)
            return true
        }
        if op == SemOp.opAddWrap() {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.add(), ty: ty, dst: dst, a: a, b: b)
            return true
        }
        SemLlvmEmit.emitProofBitwiseOrCast(inout irOut, inout irCount, op: op, ty: ty, dst: dst, a: a, b: b, flags: flags, allowOpt: allowOpt)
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
        let ty: u32 = SemLlvmEmit.mapTypeID(SemInstBuf.unpackTypeID(w0))
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let dst: u32 = id as u32
        // Hard AX-1 CT gate: NEVER emit UB-assuming LLVM flags on secret or constant_time instructions!
        let allowOpt: bool = allowProofs && !isConstantTimeFn && !isSecret

        if SemLlvmEmit.emitSimpleValueOp(inout irOut, inout irCount, op: op, ty: ty, dst: dst, a: a, b: b, flags: flags, allowOpt: allowOpt) {
            return 0
        }
        if op == SemOp.opAddChecked() || op == SemOp.opSubChecked() || op == SemOp.opMulChecked() {
            let llvmOp: u32 = op == SemOp.opAddChecked()
            ? SemLlvmOp.add()
            : (op == SemOp.opSubChecked() ? SemLlvmOp.sub() : SemLlvmOp.mul())
            return SemLlvmEmit.emitCheckedArith(
                inout irOut, inout irCount, inout nextReg, llvmOp: llvmOp, llvmTy: ty, dst: dst, a: a, b: b,
                semFlags: flags, allowProofs: allowProofs, allowOpt: allowOpt
            )
        }
        if op == SemOp.opUdiv() {
            return SemLlvmEmit.emitUdivChecked(
                inout irOut, inout irCount, inout nextReg, llvmTy: ty, dst: dst, a: a, b: b,
                semFlags: flags, allowProofs: allowProofs, allowOpt: allowOpt
            )
        }
        if op == SemOp.opLoadSpan() || op == SemOp.opStoreSpan() {
            return SemLlvmEmit.emitSpanAccess(
                inout irOut, inout irCount, inout nextReg, llvmTy: ty, dst: dst, baseOrLen: a, idxOrVal: b,
                flags: flags, allowProofs: allowProofs, allowOpt: allowOpt, isStore: op == SemOp.opStoreSpan()
            )
        }
        SemLlvmEmit.emitControlOrMem(inout irOut, inout irCount, op: op, ty: ty, dst: dst, a: a, b: b)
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
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.store(), ty: ty, dst: 0, a: b, b: a)
            return
        }
        if op == SemOp.opLoadField() {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.fieldGet(), ty: ty, dst: dst, a: a, b: b)
            return
        }
        if op == SemOp.opMove() {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.add(), ty: ty, dst: dst, a: a, b: 0)
            return
        }
        if SemLlvmEmit.isCallLikeOp(op) {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.callOp(), ty: ty, dst: dst, a: a, b: b)
            return
        }
        if op == SemOp.opBranch() {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.br(), ty: 0, dst: 0, a: a, b: 0)
            return
        }
        if op == SemOp.opCondBr() {
            let thenBlk: u32 = (b >> 16) & 0xFFFF
            let elseBlk: u32 = b & 0xFFFF
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.condBr(), ty: 0, dst: a, a: thenBlk, b: elseBlk)
            return
        }
        if op == SemOp.opRet() || op == SemOp.opThrow() {
            let _ok: bool = SemLlvmEmit.pushInst(inout irOut, inout irCount, op: SemLlvmOp.ret(), ty: ty, dst: 0, a: a, b: 0)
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
        var secBits: Span<u64> = Span<u64>(stack: 16)
        for k in 0..16 {
            secBits[k] = 0
        }
        var nextReg: Span<u32> = Span<u32>(stack: 1)
        nextReg[0] = (instCount + 1) as u32
        var runtimeChecks: usize = 0
        for i in 0..instCount invariant runtimeChecks <= i {
            let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
            let w1: u64 = SemInstBuf.readWord1(words, id: i as u32)
            let tainted: bool = SemLlvmEmit.updateSecretBit(
                inout secBits, at: i, op: SemInstBuf.unpackOp(w0), qual: SemInstBuf.unpackQualifiers(w0) & 15,
                a: SemInstBuf.unpackArg0(w1) as usize, b: SemInstBuf.unpackArg1(w1) as usize
            )
            let emitted: u32 = SemLlvmEmit.emitOneInst(
                words, at: i, allowProofs: proofsEnabled, isConstantTimeFn: isConstantTimeFn,
                isSecret: tainted, inout irOut, inout irCount, inout nextReg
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
            words, instCount: instCount, proofsEnabled: true, isConstantTimeFn: false, inout irOut, inout irCount
        )
    }
}
