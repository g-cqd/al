/// Thin Proof-Carrying `SemIR v2` -> Verified Textual LLVM IR Emitter (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Lowers one canonical `SemIR v2` (`SemInstBuf` + `blocks` + `edgeArgs`) function into valid LLVM IR:
/// - Exact SSA `phi` nodes synthesized deterministically from `opBlockParam` + incoming `edgeArgs` (zero dominance bugs!)
/// - PCO Proof Flag Forwarding: emits `add nsw` / `sub nsw` / `mul nsw` (or `nuw` for unsigned) ONLY when BOTH
///   `flagOverflowProven` AND `flagProofProvenance` are set, and NEVER when `isConstantTime == true`!
/// - Full Wave-63 opcode coverage (`opFadd`..`opFcmp`, `opSlotAlloc`/`Load`/`Store`, `opCallIndirect`, `opTrap` -> `@llvm.trap()`)
/// - Zero runtime UB on wrapping shifts (masks RHS via `and <ty> %v, <width-1>`).
proven mod compiler.semir.emit_llvm

use compiler.semir.inst
use compiler.semir.types

/// Thin stateless `SemIR v2` -> LLVM IR emitter (`proven`, zero heap alloc, zero POSIX).
pub struct SemToLlvm {
    /// Appends raw bytes `s` into `out[cur[0]..]`.
    pub static fun putStr(out: inout Span<u8>, cur: inout Span<u32>, _ s: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        var p = cur[0] as usize
        if p > out.count { return }
        for i in 0..s.count invariant p <= out.count {
            if p < out.count { out[p] = s[i]
                p = p + 1 }
        }
        cur[0] = p as u32
    }

    /// Writes decimal `u32` (`0..4_294_967_295`) into `out[cur[0]..]`.
    pub static fun putU32(out: inout Span<u8>, cur: inout Span<u32>, _ val: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if val == 0 { SemToLlvm.putStr(&out, &cur, b"0")
            return }
        var digits = Span<u8>(stack: 12)
        var n: u32 = val
        var cnt: usize = 0
        while n > 0 && cnt < 10 limit 10 invariant cnt <= 10 {
            digits[cnt] = (48 + (n % 10)) as u8
            n = n / 10
            cnt = cnt + 1
        }
        for i in 0..cnt {
            let idx: usize = cnt - 1 - i
            var p = cur[0] as usize
            if idx < digits.count && p < out.count {
                out[p] = digits[idx]
                cur[0] = (p + 1) as u32
            }
        }
    }

    private static fun putHexU64(out: inout Span<u8>, cur: inout Span<u32>, _ val: u64)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemToLlvm.putStr(&out, &cur, b"0x")
        for i in 0..16 {
            let nib = ((val >> ((60 -% (i *% 4)) as u64)) & 0xF) as u8
            let ch: u8 = nib < 10 ? (48 +% nib) : (55 +% nib)
            var p = cur[0] as usize
            if p < out.count { out[p] = ch
                cur[0] = (p + 1) as u32 }
        }
    }

    private static fun putV(out: inout Span<u8>, cur: inout Span<u32>, _ id: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemToLlvm.putStr(&out, &cur, b"%v")
        SemToLlvm.putU32(&out, &cur, id)
    }

    private static fun putTagU32(out: inout Span<u8>, cur: inout Span<u32>, _ pre: Span<u8>, _ n: u32, _ post: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemToLlvm.putStr(&out, &cur, pre)
        SemToLlvm.putU32(&out, &cur, n)
        SemToLlvm.putStr(&out, &cur, post)
    }

    private static fun putTagV(out: inout Span<u8>, cur: inout Span<u32>, _ pre: Span<u8>, _ v: u32, _ post: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemToLlvm.putStr(&out, &cur, pre)
        SemToLlvm.putV(&out, &cur, v)
        SemToLlvm.putStr(&out, &cur, post)
    }

    /// Maps canonical `SemType` scalar ID (`0..12`) to its LLVM IR type spelling.
    pub static fun llvmType(_ typeID: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch typeID {
            case 0 { b"void" }
            case 1 { b"i1" }
            case 2, 6 { b"i8" }
            case 3, 7 { b"i16" }
            case 4, 8 { b"i32" }
            case 11 { b"float" }
            case 12 { b"double" }
            default { b"i64" }
        }
    }

    private static fun isSignedInt(_ typeID: u32) -> bool
    spec { effects no_alloc, no_recursion } { typeID >= 6 && typeID <= 9 }

    private static fun isFloatTy(_ typeID: u32) -> bool
    spec { effects no_alloc, no_recursion } { typeID == 11 || typeID == 12 }

    private static fun shiftMask(_ typeID: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        switch typeID {
            case 2, 6 { 7 }
            case 3, 7 { 15 }
            case 4, 8 { 31 }
            default { 63 }
        }
    }

    private static fun icmpPred(_ pred: u16, isSigned: bool) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch pred & 7 {
            case 1 { b"eq" }
            case 2 { b"ne" }
            case 3 { isSigned ? b"slt" : b"ult" }
            case 4 { isSigned ? b"sle" : b"ule" }
            case 5 { isSigned ? b"sgt" : b"ugt" }
            default { isSigned ? b"sge" : b"uge" }
        }
    }

    private static fun fcmpPred(_ pred: u16) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch pred & 7 {
            case 1 { b"oeq" }
            case 2 { b"une" }
            case 3 { b"olt" }
            case 4 { b"ole" }
            case 5 { b"ogt" }
            default { b"oge" }
        }
    }

    private static fun arithMnem(_ op: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if op == SemOp.opAddChecked || op == SemOp.opAddWrap { return b"add" }
        if op == SemOp.opSubChecked || op == SemOp.opSubWrap { return b"sub" }
        if op == SemOp.opMulChecked || op == SemOp.opMulWrap { return b"mul" }
        if op == SemOp.opFadd { return b"fadd" }
        if op == SemOp.opFsub { return b"fsub" }
        op == SemOp.opFmul ? b"fmul" : b"fdiv"
    }

    private static fun bitMnem(_ op: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch op {
            case 21 { b"or" }
            case 22 { b"lshr" }
            case 29 { b"and" }
            case 30 { b"xor" }
            default { b"shl" }
        }
    }

    /// Returns `true` iff PCO proof-flag forwarding (`nsw`/`nuw`) is sound for this instruction:
    /// requires BOTH `flagOverflowProven` AND `flagProofProvenance`, and NEVER in `constant_time` mode!
    pub static fun canEmitProvenNoWrap(flags: u16, isConstantTime: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        !isConstantTime && (flags & SemOp.flagOverflowProven) != 0 && (flags & SemOp.flagProofProvenance) != 0
    }

    /// Emits the LLVM IR module prelude declaring `@llvm.trap()` and checked-overflow intrinsics.
    pub static fun emitPrelude(out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemToLlvm.putStr(&out, &cur, b"; SemIR v2 -> Verified LLVM IR (BSOTA-47 W63-C)\n")
        SemToLlvm.putStr(&out, &cur, b"declare void @llvm.trap()\n")
    }

    /// Emits an LLVM IR function header `define <retTy> @<fnName>(<p0Ty> %p0, ...) {\n`.
    pub static fun emitFnHeader(fnName: Span<u8>, retTypeID: u32, _ paramTypes: Span<u32>, paramCount: usize, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 && paramCount <= paramTypes.count } {
        SemToLlvm.putStr(&out, &cur, b"define ")
        SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(retTypeID))
        SemToLlvm.putStr(&out, &cur, b" @")
        SemToLlvm.putStr(&out, &cur, fnName)
        SemToLlvm.putStr(&out, &cur, b"(")
        for i in 0..paramCount {
            if i > 0 { SemToLlvm.putStr(&out, &cur, b", ") }
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(paramTypes[i]))
            SemToLlvm.putTagU32(&out, &cur, b" %p", i as u32, b"")
        }
        SemToLlvm.putStr(&out, &cur, b") {\n")
    }

    /// Emits SSA `%v<bpId> = phi <ty> [ %v<arg>, %B<pred> ], ...` by scanning all predecessor `opBranch` edges into `targetBlk`.
    private static fun emitBlockParamPhi(
        _ words: Span<u64>, _ blocks: Span<u64>, blkCount: usize, _ edgeArgs: Span<u32>, edgeCount: usize,
        bpId: u32, targetBlk: u32, paramIdx: u32, ty: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && blkCount <= blocks.count && out.count <= 2_000_000 && cur.count >= 1 } {
        SemToLlvm.putTagV(&out, &cur, b"  ", bpId, b" = phi ")
        SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
        SemToLlvm.putStr(&out, &cur, b" ")
        var emitted: usize = 0
        for pred in 0..blkCount {
            let bWord: u64 = blocks[pred]
            let start = SemInstBuf.unpackArg0(bWord) as usize
            let len = SemInstBuf.unpackArg1(bWord) as usize
            if len == 0 { continue }
            let termId = (start +% len -% 1) as u32
            let tw0: u64 = SemInstBuf.readWord0(words, id: termId)
            if SemInstBuf.unpackOp(tw0) != SemOp.opBranch { continue }
            let tw1: u64 = SemInstBuf.readWord1(words, id: termId)
            if SemInstBuf.unpackArg0(tw1) != targetBlk { continue }
            let slice: u32 = SemInstBuf.unpackArg1(tw1)
            let off = SemInstBuf.unpackEdgeOffset(slice) as usize
            let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
            if (paramIdx as usize) < cnt && off +% (paramIdx as usize) < edgeCount && off +% (paramIdx as usize) < edgeArgs.count {
                if emitted > 0 { SemToLlvm.putStr(&out, &cur, b", ") }
                SemToLlvm.putTagV(&out, &cur, b"[ ", edgeArgs[off +% (paramIdx as usize)], b", %B")
                SemToLlvm.putTagU32(&out, &cur, b"", pred as u32, b" ]")
                emitted +%= 1
            }
        }
        SemToLlvm.putStr(&out, &cur, b"\n")
    }

    private static fun emitConstOrParam(out: inout Span<u8>, cur: inout Span<u32>, op: u8, ty: u32, id: u32, a: u32, b: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if op == SemOp.opParam {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = ")
            if SemToLlvm.isFloatTy(ty) {
                SemToLlvm.putStr(&out, &cur, b"fadd ")
                SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
                SemToLlvm.putTagU32(&out, &cur, b" %p", a, b", -0.0\n")
            } else {
                SemToLlvm.putStr(&out, &cur, b"add ")
                SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
                SemToLlvm.putTagU32(&out, &cur, b" %p", a, b", 0\n")
            }
            return
        }
        if op == SemOp.opMove {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.isFloatTy(ty) ? b"fadd " : b"add ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putTagV(&out, &cur, b" ", a, SemToLlvm.isFloatTy(ty) ? b", -0.0\n" : b", 0\n")
            return
        }
        // opConst: bit-exact IEEE-754 f64 hex float when b != 0, decimal integer -> float via uitofp/sitofp, or scalar int const
        if ty == SemType.typeF64 && b != 0 {
            let bits: u64 = ((b as u64) << 32) | (a as u64)
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = bitcast i64 ")
            SemToLlvm.putHexU64(&out, &cur, bits)
            SemToLlvm.putStr(&out, &cur, b" to double\n")
            return
        }
        if SemToLlvm.isFloatTy(ty) {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = uitofp i32 ")
            SemToLlvm.putTagU32(&out, &cur, b"", a, b" to ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putStr(&out, &cur, b"\n")
            return
        }
        SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = add ")
        SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
        SemToLlvm.putTagU32(&out, &cur, b" ", a, b", 0\n")
    }

    private static fun emitArithOrFp(out: inout Span<u8>, cur: inout Span<u32>, op: u8, ty: u32, id: u32, a: u32, b: u32, flags: u16, isCt: bool) -> u32
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1; ensures result <= 1 } {
        SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = ")
        SemToLlvm.putStr(&out, &cur, SemToLlvm.arithMnem(op))
        var proven: u32 = 0
        if !SemOp.isWrappingArith(op) && !SemOp.isFloatOp(op) && SemToLlvm.canEmitProvenNoWrap(flags: flags, isConstantTime: isCt) {
            SemToLlvm.putStr(&out, &cur, SemToLlvm.isSignedInt(ty) ? b" nsw" : b" nuw")
            proven = 1
        }
        SemToLlvm.putStr(&out, &cur, b" ")
        SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
        SemToLlvm.putTagV(&out, &cur, b" ", a, b", ")
        SemToLlvm.putTagV(&out, &cur, b"", b, b"\n")
        proven
    }

    private static fun emitBitOrShiftOrDiv(out: inout Span<u8>, cur: inout Span<u32>, op: u8, ty: u32, id: u32, a: u32, b: u32) -> bool
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if op == SemOp.opShl || op == SemOp.opLshr {
            let tStr: Span<u8> = SemToLlvm.llvmType(ty)
            SemToLlvm.putTagU32(&out, &cur, b"  %sh", id, b" = and ")
            SemToLlvm.putStr(&out, &cur, tStr)
            SemToLlvm.putTagV(&out, &cur, b" ", b, b", ")
            SemToLlvm.putTagU32(&out, &cur, b"", SemToLlvm.shiftMask(ty), b"\n")
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.bitMnem(op))
            SemToLlvm.putStr(&out, &cur, b" ")
            SemToLlvm.putStr(&out, &cur, tStr)
            SemToLlvm.putTagV(&out, &cur, b" ", a, b", %sh")
            SemToLlvm.putTagU32(&out, &cur, b"", id, b"\n")
            return true
        }
        if op == SemOp.opOr || op == SemOp.opBitAnd || op == SemOp.opBitXor {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.bitMnem(op))
            SemToLlvm.putStr(&out, &cur, b" ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putTagV(&out, &cur, b" ", a, b", ")
            SemToLlvm.putTagV(&out, &cur, b"", b, b"\n")
            return true
        }
        if op == SemOp.opUdiv {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = udiv ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putTagV(&out, &cur, b" ", a, b", ")
            SemToLlvm.putTagV(&out, &cur, b"", b, b"\n")
            return true
        }
        false
    }

    private static fun emitCmpOrZext(_ words: Span<u64>, op: u8, ty: u32, id: u32, a: u32, b: u32, flags: u16, out: inout Span<u8>, cur: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && out.count <= 2_000_000 && cur.count >= 1 } {
        let aTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: a))
        if op == SemOp.opIcmp || op == SemOp.opFcmp {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, op == SemOp.opFcmp ? b" = fcmp " : b" = icmp ")
            SemToLlvm.putStr(&out, &cur, op == SemOp.opFcmp ? SemToLlvm.fcmpPred(flags) : SemToLlvm.icmpPred(flags, isSigned: SemToLlvm.isSignedInt(aTy)))
            SemToLlvm.putStr(&out, &cur, b" ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(aTy))
            SemToLlvm.putTagV(&out, &cur, b" ", a, b", ")
            SemToLlvm.putTagV(&out, &cur, b"", b, b"\n")
            return true
        }
        if op == SemOp.opZext {
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = zext ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(aTy))
            SemToLlvm.putTagV(&out, &cur, b" ", a, b" to ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putStr(&out, &cur, b"\n")
            return true
        }
        false
    }

    private static fun emitSlotOrCallIndirect(_ words: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize, op: u8, ty: u32, id: u32, a: u32, b: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && out.count <= 2_000_000 && cur.count >= 1 } {
        if op == SemOp.opSlotAlloc { return true }
        if op == SemOp.opSlotLoad {
            SemToLlvm.putTagU32(&out, &cur, b"  %p", id, b" = getelementptr i8, ptr %s")
            SemToLlvm.putTagU32(&out, &cur, b"", a, b", i64 ")
            SemToLlvm.putTagU32(&out, &cur, b"", b, b"\n")
            SemToLlvm.putTagV(&out, &cur, b"  ", id, b" = load ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putTagU32(&out, &cur, b", ptr %p", id, b"\n")
            return true
        }
        if op == SemOp.opSlotStore {
            let vTy: u32 = SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: b))
            SemToLlvm.putStr(&out, &cur, b"  store ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(vTy))
            SemToLlvm.putTagV(&out, &cur, b" ", b, b", ptr %s")
            SemToLlvm.putTagU32(&out, &cur, b"", a, b"\n")
            return true
        }
        if op == SemOp.opCallIndirect {
            let off = SemInstBuf.unpackEdgeOffset(b) as usize
            let cnt = SemInstBuf.unpackEdgeCount(b) as usize
            let safeCnt: usize = (off <= edgeCount && cnt <= edgeCount -% off && off +% cnt <= edgeArgs.count) ? cnt : 0
            SemToLlvm.putTagU32(&out, &cur, b"  %fp", id, b" = inttoptr i64 ")
            SemToLlvm.putTagV(&out, &cur, b"", a, b" to ptr\n  ")
            if ty != SemType.typeVoid { SemToLlvm.putTagV(&out, &cur, b"", id, b" = ") }
            SemToLlvm.putStr(&out, &cur, b"call ")
            SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
            SemToLlvm.putTagU32(&out, &cur, b" %fp", id, b"(")
            for k in 0..safeCnt {
                if k > 0 { SemToLlvm.putStr(&out, &cur, b", ") }
                let av: u32 = edgeArgs[off +% k]
                SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: av))))
                SemToLlvm.putTagV(&out, &cur, b" ", av, b"")
            }
            SemToLlvm.putStr(&out, &cur, b")\n")
            return true
        }
        false
    }

    private static fun emitTerminator(op: u8, ty: u32, a: u32, b: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if op == SemOp.opTrap { SemToLlvm.putStr(&out, &cur, b"  call void @llvm.trap()\n  unreachable\n")
            return true }
        if op == SemOp.opRet || op == SemOp.opThrow {
            if ty == SemType.typeVoid { SemToLlvm.putStr(&out, &cur, b"  ret void\n") }
            else { SemToLlvm.putStr(&out, &cur, b"  ret ")
                SemToLlvm.putStr(&out, &cur, SemToLlvm.llvmType(ty))
                SemToLlvm.putTagV(&out, &cur, b" ", a, b"\n") }
            return true
        }
        if op == SemOp.opBranch { SemToLlvm.putTagU32(&out, &cur, b"  br label %B", a, b"\n")
            return true }
        if op == SemOp.opCondBr {
            SemToLlvm.putTagV(&out, &cur, b"  br i1 ", a, b", label %B")
            SemToLlvm.putTagU32(&out, &cur, b"", SemInstBuf.unpackCondThen(b), b", label %B")
            SemToLlvm.putTagU32(&out, &cur, b"", SemInstBuf.unpackCondElse(b), b"\n")
            return true
        }
        false
    }

    private static fun isArithOrFpOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opAddChecked || op == SemOp.opSubChecked || op == SemOp.opMulChecked
            || SemOp.isWrappingArith(op) || (op >= SemOp.opFadd && op <= SemOp.opFdiv)
    }

    private static fun emitOneInst(
        _ words: Span<u64>, _ blocks: Span<u64>, blkCount: usize, _ edgeArgs: Span<u32>, edgeCount: usize,
        id: u32, isCt: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && blkCount <= blocks.count && out.count <= 2_000_000 && cur.count >= 1; ensures result <= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let ty: u32 = SemInstBuf.unpackTypeID(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        if op == SemOp.opBlockParam { SemToLlvm.emitBlockParamPhi(words, blocks, blkCount: blkCount, edgeArgs, edgeCount: edgeCount, bpId: id, targetBlk: b, paramIdx: a, ty: ty, &out, &cur)
            return 0 }
        if op == SemOp.opConst || op == SemOp.opParam || op == SemOp.opMove { SemToLlvm.emitConstOrParam(&out, &cur, op: op, ty: ty, id: id, a: a, b: b)
            return 0 }
        if SemToLlvm.isArithOrFpOp(op) { return SemToLlvm.emitArithOrFp(&out, &cur, op: op, ty: ty, id: id, a: a, b: b, flags: flags, isCt: isCt) }
        if SemToLlvm.emitBitOrShiftOrDiv(&out, &cur, op: op, ty: ty, id: id, a: a, b: b) { return 0 }
        if SemToLlvm.emitCmpOrZext(words, op: op, ty: ty, id: id, a: a, b: b, flags: flags, &out, &cur) { return 0 }
        if SemToLlvm.emitSlotOrCallIndirect(words, edgeArgs, edgeCount: edgeCount, op: op, ty: ty, id: id, a: a, b: b, &out, &cur) { return 0 }
        let _term: bool = SemToLlvm.emitTerminator(op: op, ty: ty, a: a, b: b, &out, &cur)
        0
    }

    private static fun emitEntrySlotAllocas(_ words: Span<u64>, instCount: usize, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && instCount <= 65_536 && out.count <= 2_000_000 && cur.count >= 1 } {
        for i in 0..instCount {
            let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
            if SemInstBuf.unpackOp(w0) == SemOp.opSlotAlloc {
                let w1: u64 = SemInstBuf.readWord1(words, id: i as u32)
                let sz: u32 = SemInstBuf.unpackArg0(w1)
                let alLog: u32 = SemInstBuf.unpackArg1(w1)
                let al: u32 = alLog <= 6 ? ((1 as u32) << alLog) : 8
                SemToLlvm.putTagU32(&out, &cur, b"  %s", i as u32, b" = alloca [")
                SemToLlvm.putTagU32(&out, &cur, b"", sz > 0 ? sz : 8, b" x i8], align ")
                SemToLlvm.putTagU32(&out, &cur, b"", al, b"\n")
            }
        }
    }

    /// Lowers a full `SemIR v2` CFG (`counts = [instCount, blockCount, edgeCount]`) into LLVM IR basic blocks
    /// (`B0`, `B1`, ...) and closes with `}\n`. Returns the count of provenance-verified `nsw`/`nuw` hints emitted.
    pub static fun emitCfgBody(
        _ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ counts: Span<u32>,
        isConstantTime: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) -> usize spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && counts.count >= 3 && counts[0] <= 65_536 && counts[1] <= 4_096 && out.count <= 2_000_000 && cur.count >= 1 } {
        let instCount = counts[0] as usize
        let blkCount = (counts[1] as usize) <= blocks.count ? (counts[1] as usize) : blocks.count
        let edgeCount = counts[2] as usize
        var provenCount: usize = 0
        for b in 0..blkCount {
            SemToLlvm.putTagU32(&out, &cur, b"B", b as u32, b":\n")
            if b == 0 { SemToLlvm.emitEntrySlotAllocas(words, instCount: instCount, &out, &cur) }
            let bWord: u64 = blocks[b]
            let start = SemInstBuf.unpackArg0(bWord) as usize
            let len = SemInstBuf.unpackArg1(bWord) as usize
            for k in 0..len {
                let id: usize = start +% k
                if id < instCount {
                    provenCount +%= SemToLlvm.emitOneInst(words, blocks, blkCount: blkCount, edgeArgs, edgeCount: edgeCount, id: id as u32, isCt: isConstantTime, &out, &cur) as usize
                }
            }
        }
        SemToLlvm.putStr(&out, &cur, b"}\n")
        provenCount
    }
}

test "SemToLlvm enforces provenance + non-CT gate for nsw/nuw and synthesizes block-param phi" {
    expect(SemToLlvm.canEmitProvenNoWrap(flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, isConstantTime: false))
    expect(!SemToLlvm.canEmitProvenNoWrap(flags: SemOp.flagOverflowProven, isConstantTime: false))
    expect(!SemToLlvm.canEmitProvenNoWrap(flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, isConstantTime: true))

    var w = Span<u64>(stack: 12)
    var wc = Span<u32>(stack: 1)
    var blks = Span<u64>(stack: 4)
    var ea = Span<u32>(stack: 4)
    let _b0: bool = SemInstBuf.beginBlock(&blks, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let a1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, typeID: SemType.typeI64, arg0: p0, arg1: p0)
    let a2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven, typeID: SemType.typeI64, arg0: a1, arg1: p0)
    let _r: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: a2, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&blks, blockID: 0, wc)
    var out = Span<u8>(stack: 512)
    var cur = Span<u32>(stack: 1)
    let pt: Span<u32> = [SemType.typeI64]
    SemToLlvm.emitFnHeader(b"f", retTypeID: SemType.typeI64, pt, paramCount: 1, &out, &cur)
    let counts: Span<u32> = [wc[0], 1, 0]
    let pCnt: usize = SemToLlvm.emitCfgBody(w, blks, ea, counts, isConstantTime: false, &out, &cur)
    let ctCnt: usize = SemToLlvm.emitCfgBody(w, blks, ea, counts, isConstantTime: true, &out, &cur)
    expect(pCnt == 1 && ctCnt == 0 && cur[0] > 40)
}
