/// Strongly-Typed General User Struct (`%al_obj`), Span, and Typed-`throws` IR Builders (`proven`).
///
/// Handles `%al_obj` word/range insertion and extraction, 8-byte GEP scalar field access,
/// compact initializer zeroing, compound-assignment opcode mapping, and typed `throws` error
/// channel operations. Parameter ABI and local-variable binding live in `compiler.emit.llvm_lvar`.
proven mod compiler.emit.llvm_obj

use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lvar
use compiler.sema.layout
use compiler.sema.symbols
use compiler.verify.layout_synth

/// Universal value-aggregate (`%al_obj`), span-slicing, and typed-`throws` LLVM IR builder facade.
pub struct LlvmObjOps {
    /// Delegates integer literal parsing to `LlvmLvar.parseInt`.
    pub static fun parseInt(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 { LlvmLvar.parseInt(src, tokens, ti) }

    /// Delegates `self` receiver LLVM type resolution to `LlvmLvar.resolveSelfTypeForOwner`.
    pub static fun resolveSelfTypeForOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32) -> LlvmTy { LlvmLvar.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symbolCount, ownerToken: ownerToken) }

    /// Delegates symbol-aware parameter LLVM type resolution to `LlvmLvar.parameterLLVMTypeWithSyms`.
    pub static fun parameterLLVMTypeWithSyms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, _ pn: u32) -> LlvmTy { LlvmLvar.parameterLLVMTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolCount, ownerToken: ownerToken, pn) }

    /// Delegates basic parameter LLVM type resolution to `LlvmLvar.parameterLLVMType`.
    pub static fun parameterLLVMType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pn: u32) -> LlvmTy { LlvmLvar.parameterLLVMType(src, tokens, ast, pn) }

    /// Delegates function-pointer return metadata encoding to `LlvmLvar.fnPtrReturnMeta`.
    pub static fun fnPtrReturnMeta(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, typeN: u32, _ bst: Span<u32>) -> u32 { LlvmLvar.fnPtrReturnMeta(src, tokens, ast, syms, typeN: typeN, bst) }

    private static fun recordParamStructWords(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, paramIdx: u32, pty: LlvmTy, ownerToken: u32, bst: inout Span<u32>
    ) {
        if bst.count < 247 { return }
        if paramIdx == 0 {
            bst[243] = 0
            bst[244] = 0
            bst[245] = 0
            bst[246] = 0
        }
        if paramIdx >= 16 || (pty.id != 13 && pty.id != 6) { return }
        let pOtok: u32 = LlvmLvar.parameterOwnerToken(ast, pn, pty: pty, ownerToken: ownerToken)
        if pOtok == 0xFFFF_FFFF { return }
        let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: pOtok))
        if ss == 0xFFFF_FFFF { return }
        let rawW: u32 = SemaTable.symbolFieldWordWidth(syms, ss)
        let w: u32 = rawW > 64 ? 64 : (rawW == 0 ? 1 : rawW)
        let slot: usize = 243 +% ((paramIdx >> 2) as usize)
        let sh: u32 = (paramIdx & 3) *% 8
        bst[slot] = (bst[slot] & ~(0xFF << sh)) | ((w & 0xFF) << sh)
    }

    /// Returns the recorded field word count (`1..64`, or `0` if unknown) for struct parameter `paramIdx`.
    pub static fun paramStructWords(_ bst: Span<u32>, paramIdx: u32) -> u32 { (paramIdx >= 16 || bst.count < 247) ? 0 : ((bst[243 +% ((paramIdx >> 2) as usize)] >> ((paramIdx & 3) *% 8)) & 0xFF) }

    /// Delegates function parameter binding to `LlvmLvar.bindFunctionParam` while recording struct param word counts in `bst[243..246]`.
    pub static fun bindFunctionParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, pn: u32, paramIdx: u32, pty: LlvmTy, ownerToken: u32, bodyNode: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmObjOps.recordParamStructWords(src, tokens, ast, syms, pn: pn, paramIdx: paramIdx, pty: pty, ownerToken: ownerToken, &bst)
        LlvmLvar.bindFunctionParam(src, tokens, ast, syms, pn: pn, paramIdx: paramIdx, pty: pty, ownerToken: ownerToken, bodyNode: bodyNode, &lvars, &ir, &bst)
    }

    /// Delegates parameter owner-token resolution to `LlvmLvar.parameterOwnerToken`.
    pub static fun parameterOwnerToken(_ ast: Span<u32>, _ pn: u32, pty: LlvmTy, ownerToken: u32) -> u32 { LlvmLvar.parameterOwnerToken(ast, pn, pty: pty, ownerToken: ownerToken) }

    /// Delegates pointer-backed local binding to `LlvmLvar.lvarBindOwner`.
    pub static fun lvarBindOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, ownerToken: u32, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmLvar.lvarBindOwner(src, tokens, nameToken, slot: slot, valueType: valueType, ownerToken: ownerToken, &lvars, &bst) }

    /// Delegates SSA local binding to `LlvmLvar.lvarBindSSAOwner`.
    pub static fun lvarBindSSAOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, ownerToken: u32, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmLvar.lvarBindSSAOwner(src, tokens, nameToken, val: val, ownerToken: ownerToken, &lvars, &bst) }

    /// Delegates 32-bit atomic local check to `LlvmLvar.lvarIsAtomic32`.
    pub static fun lvarIsAtomic32(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> bool { LlvmLvar.lvarIsAtomic32(src, tokens, nameToken, lvars, bst) }

    /// Delegates 32-bit atomic local tagging to `LlvmLvar.markLastLvarAtomic32`.
    pub static fun markLastLvarAtomic32(lvars: inout Span<u64>, _ bst: Span<u32>) { LlvmLvar.markLastLvarAtomic32(&lvars, bst) }

    /// Delegates `Atomic<T>` width classification to `LlvmLvar.atomicWidthCode`.
    pub static fun atomicWidthCode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 { LlvmLvar.atomicWidthCode(src, tokens, ast, typeNode: typeNode, initNode: initNode) }

    /// Delegates local variable lookup to `LlvmLvar.lvarFind`.
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal { LlvmLvar.lvarFind(src, tokens, nameToken, lvars, bst) }

    /// Delegates local owner lookup to `LlvmLvar.lvarOwner`.
    pub static fun lvarOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> u32 { LlvmLvar.lvarOwner(src, tokens, nameToken, lvars, bst) }

    /// Maps compound assignment token kind (`79..84`, `92..96`) to its corresponding `LlvmOp`.
    pub static fun compoundOpcode(_ ak: u32) -> LlvmOp {
        switch ak {
            case 79, 92 { return LlvmOp.add() }
            case 80, 93 { return LlvmOp.sub() }
            case 81, 94 { return LlvmOp.mul() }
            case 82 { return LlvmOp.bitOr() }
            case 83 { return LlvmOp.bitAnd() }
            case 84 { return LlvmOp.bitXor() }
            case 95 { return LlvmOp.shl() }
            case 96 { return LlvmOp.lshr() }
            default { return LlvmOp.bitXor() }
        }
        LlvmOp.add()
    }

    /// Emits a zero-copy `Span<u8>` (`%al_span { ptr @.str.<id>, i64 count }`) from a string literal.
    pub static fun stringSpanConst(ir: inout Span<u64>, bst: inout Span<u32>, stringToken: u32, stringIdentifier: u32, count: u64) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        if bst.count >= 28 {
            bst[27] = 1
        }
        LlvmBuilder.push(&ir, &bst, LlvmOp.stringSpan(), LlvmTy.spanU8(), dst: r, lhs: stringToken, rhs: stringIdentifier, aux: count)
        LlvmVal(reg: r, ty: LlvmTy.spanU8())
    }

    /// Emits a zero-copy sub-span (`{ gep(span.ptr, lo), new_len }`) preserving the span element type.
    pub static fun spanSlice(ir: inout Span<u64>, bst: inout Span<u32>, _ sp: LlvmVal, lo: LlvmVal, newLength: LlvmVal) -> LlvmVal {
        let lo64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, lo, to: LlvmTy.i64())
        let len64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, newLength, to: LlvmTy.i64())
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.spanSlice(), sp.ty, dst: r, lhs: sp.reg, rhs: lo64.reg, aux: len64.reg as u64)
        LlvmVal(reg: r, ty: sp.ty)
    }

    /// Emits a zero-initialized `%al_obj` aggregate (`zeroinitializer`).
    pub static fun objectZero(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectZero(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    /// Emits an `undef`-padded `%al_obj` aggregate so dead trailing words are elided by SROA.
    pub static fun objectUndef(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectZero(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    private static fun packFieldWord(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal) -> LlvmVal {
        if LlvmTy.isAnyPtr(val.ty) {
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast(), LlvmTy.i64(), dst: r, lhs: val.reg, rhs: 0, aux: (6 << 8) | (val.ty.id as u64))
            return LlvmVal(reg: r, ty: LlvmTy.i64())
        }
        if val.ty.id == 18 {
            return LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.bitcast(&ir, &bst, val, to: LlvmTy.i32()), to: LlvmTy.i64())
        }
        if val.ty.id == 19 {
            return LlvmBuilder.bitcast(&ir, &bst, val, to: LlvmTy.i64())
        }
        LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64())
    }

    private static fun unpackFieldWord(ir: inout Span<u64>, bst: inout Span<u32>, _ word: LlvmVal, fieldType: LlvmTy) -> LlvmVal {
        if LlvmTy.isAnyPtr(fieldType) {
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast(), fieldType, dst: r, lhs: word.reg, rhs: 0, aux: (7 << 8) | (LlvmTy.i64().id as u64))
            return LlvmVal(reg: r, ty: fieldType)
        }
        if fieldType.id == 18 {
            return LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, word, to: LlvmTy.i32()), to: LlvmTy.f32())
        }
        if fieldType.id == 19 {
            return LlvmBuilder.bitcast(&ir, &bst, word, to: LlvmTy.f64())
        }
        LlvmBuilder.coerce(&ir, &bst, word, to: fieldType)
    }

    /// Inserts scalar `val` at word `fieldIndex` inside `%al_obj` aggregate `obj`.
    pub static fun objectSet(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, _ val: LlvmVal) -> LlvmVal {
        if fieldIndex >= 64 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.structOver64Words(), tok: 0xFFFF_FFFF)
            return obj
        }
        let v64: LlvmVal = LlvmObjOps.packFieldWord(&ir, &bst, val)
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: r, lhs: obj.reg, rhs: v64.reg, aux: fieldIndex as u64)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    /// Extracts scalar field at word `fieldIndex` from `%al_obj` aggregate `obj`.
    pub static fun objectGet(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, fieldType: LlvmTy) -> LlvmVal {
        if fieldIndex >= 64 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.structOver64Words(), tok: 0xFFFF_FFFF)
            return LlvmBuilder.iconst(&ir, &bst, fieldType, 0)
        }
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: r, lhs: obj.reg, rhs: fieldIndex, aux: 0)
        LlvmObjOps.unpackFieldWord(&ir, &bst, LlvmVal(reg: r, ty: LlvmTy.i64()), fieldType: fieldType)
    }

    /// Inserts a multi-word (`i128`/`u128`, `Span<T>`, or nested `%al_obj`) value starting at `fieldIndex`.
    pub static fun objectSetRange(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, width: u32, _ val: LlvmVal) -> LlvmVal {
        if LlvmTy.isSpan(val.ty) {
            let spPtr: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, val)
            let spLen: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, val)
            return LlvmObjOps.objectSet(&ir, &bst, LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: fieldIndex, spPtr), fieldIndex: fieldIndex +% 1, spLen)
        }
        if val.ty.id == 16 || val.ty.id == 17 {
            let lo: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64())
            let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i128()), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i128(), 64)), to: LlvmTy.i64())
            return LlvmObjOps.objectSet(&ir, &bst, LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: fieldIndex, lo), fieldIndex: fieldIndex +% 1, hi)
        }
        if val.ty.id != 13 {
            return LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: fieldIndex, val)
        }
        let w: u32 = width > 0 ? width : 1
        if fieldIndex +% w > 64 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.structOver64Words(), tok: 0xFFFF_FFFF)
            return obj
        }
        var curReg: u32 = obj.reg
        for k in 0..(w as usize) {
            let wr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: wr, lhs: val.reg, rhs: k as u32, aux: 0)
            let nr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: nr, lhs: curReg, rhs: wr, aux: (fieldIndex +% (k as u32)) as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    /// Extracts a multi-word (`i128`/`u128`, `Span<T>`, or nested `%al_obj`) value starting at `fieldIndex`.
    pub static fun objectGetRange(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, width: u32, fieldType: LlvmTy) -> LlvmVal {
        if LlvmTy.isSpan(fieldType) {
            let spPtr: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex, fieldType: LlvmTy.pointerType())
            let spLen: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex +% 1, fieldType: LlvmTy.i64())
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.structNew2(), fieldType, dst: r, lhs: spPtr.reg, rhs: spLen.reg, aux: 1)
            return LlvmVal(reg: r, ty: fieldType)
        }
        if fieldType.id == 16 || fieldType.id == 17 {
            let lo: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex, fieldType: LlvmTy.i64()), to: fieldType)
            let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex +% 1, fieldType: LlvmTy.i64()), to: fieldType)
            return LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), hi, LlvmBuilder.iconst(&ir, &bst, fieldType, 64)), lo)
        }
        if fieldType.id != 13 {
            return LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex, fieldType: fieldType)
        }
        let w: u32 = width > 0 ? width : 1
        if fieldIndex +% w > 64 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.structOver64Words(), tok: 0xFFFF_FFFF)
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        var curReg: u32 = LlvmObjOps.objectUndef(&ir, &bst).reg
        for k in 0..(w as usize) {
            let wr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: wr, lhs: obj.reg, rhs: fieldIndex +% (k as u32), aux: 0)
            let nr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: nr, lhs: curReg, rhs: wr, aux: k as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    /// Loads a single scalar field word (`ptr[fieldIndex]`) directly via 8-byte GEP and load.
    pub static fun objectPtrGetField(ir: inout Span<u64>, bst: inout Span<u32>, ptrV: LlvmVal, fieldIndex: u32, fieldType: LlvmTy) -> LlvmVal {
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), fieldIndex as u64))
        LlvmObjOps.unpackFieldWord(&ir, &bst, LlvmBuilder.load(&ir, &bst, ep, LlvmTy.i64()), fieldType: fieldType)
    }

    /// Stores a single scalar field word (`ptr[fieldIndex] = val`) directly via 8-byte GEP and store.
    pub static fun objectPtrSetField(ir: inout Span<u64>, bst: inout Span<u32>, ptrV: LlvmVal, fieldIndex: u32, _ val: LlvmVal) {
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), fieldIndex as u64))
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.packFieldWord(&ir, &bst, val), into: ep, ty: LlvmTy.i64())
    }

    /// Returns `val` if already a pointer, otherwise spills `%al_obj` to a fresh stack alloca.
    pub static fun ensureObjPtr(_ val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if val.ty.id == 6 {
            return val
        }
        let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
        LlvmBuilder.store(&ir, &bst, val, into: tmp, ty: LlvmTy.userObject())
        tmp
    }

    /// Packs an internal `%al_obj` (`[64 x i64]`) into a compact exact-size register struct `%al_obj1..4` (`tyId 45..48`).
    pub static fun packObjToCompact(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, compactTyId: u32) -> LlvmVal {
        let w = (compactTyId -% 44) as usize
        let cty = LlvmTy.fromIdentifier(compactTyId)
        var curReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectZero(), cty, dst: curReg, lhs: 0, rhs: 0, aux: 1)
        for k in 0..w {
            let wr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: wr, lhs: obj.reg, rhs: k as u32, aux: 0)
            let nr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectSet(), cty, dst: nr, lhs: curReg, rhs: wr, aux: k as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: cty)
    }

    /// Unpacks a compact exact-size register struct `%al_obj1..4` (`tyId 45..48`) back into `%al_obj` for local lowering.
    pub static fun unpackCompactToObj(ir: inout Span<u64>, bst: inout Span<u32>, _ compact: LlvmVal) -> LlvmVal {
        if compact.ty.id < 45 || compact.ty.id > 48 {
            return compact
        }
        let w = (compact.ty.id -% 44) as usize
        var curReg: u32 = LlvmObjOps.objectUndef(&ir, &bst).reg
        for k in 0..w {
            let wr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: wr, lhs: compact.reg, rhs: k as u32, aux: compact.ty.id as u64)
            let nr: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: nr, lhs: curReg, rhs: wr, aux: k as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    private static fun resolveRetStructTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32) -> u32 {
        if (AstArena.nodeAux(ast, functionNode) & 16) != 0 { return ownerToken }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        let rtNode: u32 = mOff +% 2 < extra.count ? extra[mOff +% 2] : 0
        if rtNode == 0 { return 0xFFFF_FFFF }
        if (AstArena.nodeAux(ast, rtNode) & 512) != 0 {
            let opTok: u32 = SemaTable.inferOpaqueReturnToken(ast, extra, bodyNode: AstArena.nodeB(ast, functionNode))
            if opTok != 0xFFFF_FFFF { return opTok }
        }
        let tok: u32 = AstArena.nodeToken(ast, rtNode)
        ((tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6553, len: 4)) ? ownerToken : tok
    }

    /// Resolves the compact register struct return type (`45..48` for `%al_obj1..4`, else `13`) via `SemaLayout.classifyFastCc`.
    pub static fun compactReturnTyForFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, functionNode: u32, ownerToken: u32, retId: u32
    ) -> u32 {
        if retId != 13 { return retId }
        let retTok: u32 = LlvmObjOps.resolveRetStructTok(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken)
        if retTok == 0xFFFF_FFFF { return 13 }
        let cty: u32 = SemaTable.compactObjTyByPrefix(syms, symCount: symCount, ownerPrefHash: SemaTable.ownerPrefixHash(src, tokens, ownerToken: retTok))
        if cty < 45 || cty > 48 { return 13 }
        var regs = Span<u32>(stack: 1)
        let cls: u32 = SemaLayout.classifyFastCc(totalSize: (cty -% 44) *% 8, &regs)
        (cls == SemaLayout.abiDirectInt() && regs[0] >= 1 && regs[0] <= 4) ? (44 +% regs[0]) : 13
    }

    private static fun nicheLlvmTy(packedBytes: u32, isPtr: bool) -> LlvmTy {
        if isPtr { return LlvmTy.pointerType() }
        packedBytes <= 1 ? LlvmTy.i8() : (packedBytes <= 2 ? LlvmTy.i16() : (packedBytes <= 4 ? LlvmTy.i32() : LlvmTy.i64()))
    }

    /// Emits a single-register niche-packed `Optional<T>.none` (`t647`: `i8 2` for `bool`, `ptr null` for `*T`/`Str`, `i8/16/32 N` for `Enum(N)`).
    pub static fun emitNicheOptionalNone(
        ir: inout Span<u64>, bst: inout Span<u32>, innerSemaTy: u32, enumCases: u32
    ) -> LlvmVal {
        var np = Span<u32>(stack: 4)
        if !LayoutSynth.synthesizeOptionalNiche(innerTy: innerSemaTy, enumCaseCount: enumCases, invLo: 0, invHi: 0, hasInvariant: false, &np) {
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        let nty: LlvmTy = LlvmObjOps.nicheLlvmTy(packedBytes: np[1], isPtr: SemaLayout.isPtrTy(innerSemaTy))
        LlvmBuilder.iconst(&ir, &bst, nty, LayoutSynth.nicheEncodeNone(sentinel: np[3] as u64))
    }

    /// Emits a single-register niche-packed `Optional<T>.some(val)` (`zext i1 -> i8` for `bool`, zero-cost identity for `*T`/`Enum`).
    pub static fun emitNicheOptionalSome(
        ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, innerSemaTy: u32, enumCases: u32
    ) -> LlvmVal {
        var np = Span<u32>(stack: 4)
        if !LayoutSynth.synthesizeOptionalNiche(innerTy: innerSemaTy, enumCaseCount: enumCases, invLo: 0, invHi: 0, hasInvariant: false, &np) {
            return LlvmObjOps.objectSet(&ir, &bst, LlvmObjOps.objectSet(&ir, &bst, LlvmObjOps.objectZero(&ir, &bst), fieldIndex: 0, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 1)), fieldIndex: 1, val)
        }
        let nty: LlvmTy = LlvmObjOps.nicheLlvmTy(packedBytes: np[1], isPtr: SemaLayout.isPtrTy(innerSemaTy))
        LlvmBuilder.coerce(&ir, &bst, val, to: nty)
    }

    /// Emits a 1-instruction `icmp ne optVal, sentinel` presence test for a niche-packed `Optional<T>`.
    pub static fun emitNicheOptionalIsSome(
        ir: inout Span<u64>, bst: inout Span<u32>, _ optVal: LlvmVal, innerSemaTy: u32, enumCases: u32
    ) -> LlvmVal {
        var np = Span<u32>(stack: 4)
        let _ok: bool = LayoutSynth.synthesizeOptionalNiche(innerTy: innerSemaTy, enumCaseCount: enumCases, invLo: 0, invHi: 0, hasInvariant: false, &np)
        let sent: LlvmVal = LlvmBuilder.iconst(&ir, &bst, optVal.ty, np[3] as u64)
        LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals(), optVal, sent)
    }

    /// Unwraps a verified `.some` niche-packed `Optional<T>` back to `payloadTy`.
    pub static fun emitNicheOptionalUnwrap(
        ir: inout Span<u64>, bst: inout Span<u32>, _ optVal: LlvmVal, payloadTy: LlvmTy
    ) -> LlvmVal {
        LlvmBuilder.coerce(&ir, &bst, optVal, to: payloadTy)
    }

    /// Returns `true` when `tyId` fits inside one 64-bit scalar word.
    pub static fun isSingleWordScalar(_ tyId: u32) -> bool {
        tyId != 13 && tyId != 16 && tyId != 17 && !LlvmTy.isSpan(LlvmTy.fromIdentifier(tyId))
    }

    /// Emits the implicit function epilogue return (loading `initSelf` for initializers).
    pub static fun emitInitOrDefaultReturn(ir: inout Span<u64>, bst: inout Span<u32>, isInit: bool, initSelf: LlvmVal, expected: LlvmTy) {
        if bst[3] != 0 {
            return
        }
        if isInit {
            LlvmBuilder.ret(&ir, &bst, LlvmBuilder.load(&ir, &bst, initSelf, LlvmTy.userObject()), expected: expected)
        } else {
            LlvmBuilder.returnDefault(&ir, &bst, expected: expected)
        }
    }

    private static fun zeroInitWords(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, ownerToken: u32, slot: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let ss: u32 = ownerToken != 0xFFFF_FFFF ? SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken)) : 0xFFFF_FFFF
        let fc = ss != 0xFFFF_FFFF ? (SemaTable.symbolParameterCount(syms, ss) as usize) : 0
        if fc > 0 && fc <= 8 {
            var tot: u32 = 0
            for k in 0..fc {
                tot +%= SemaTable.symbolStructFieldWidth(syms, ss, k)
            }
            if tot > 0 && tot <= 16 {
                let z0: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
                for w in 0..(tot as usize) {
                    LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: slot, fieldIndex: w as u32, z0)
                }
                return
            }
        }
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectZero(&ir, &bst), into: slot, ty: LlvmTy.userObject())
    }

    /// Allocates and word-exact zero-initializes mutable `self` for imperative `init` bodies.
    pub static fun bindInitSelf(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, ownerToken: u32, lvars: inout Span<u64>) -> LlvmVal {
        if bst.count >= 23 {
            bst[22] = 1
        }
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
        LlvmObjOps.zeroInitWords(src, tokens, syms, ownerToken: ownerToken, slot: slot, &ir, &bst)
        let n = bst[5] as usize
        let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = 0x2D19_E518_D407_92B7
            lvars[base +% 1] = slot.reg as u64
            lvars[base +% 2] = (LlvmTy.userObject().id as u64) | ((ownerToken as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
        slot
    }

    /// Writes `errorValue` into the thread-local typed-`throws` error channel.
    pub static fun storeError(ir: inout Span<u64>, bst: inout Span<u32>, _ errorValue: LlvmVal) {
        let ev: LlvmVal = errorValue.ty.id == 13 ? errorValue : LlvmBuilder.coerce(&ir, &bst, errorValue, to: LlvmTy.i64())
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), ev.ty, dst: 0, lhs: ev.reg, rhs: 0, aux: 0)
    }

    /// Emits a register-ABI throw return (`ret %al_throw { 0, err64, true }`) without touching global `@__al_err_flag`.
    pub static fun emitRegThrowRet(ir: inout Span<u64>, bst: inout Span<u32>, _ errVal: LlvmVal) {
        if bst[3] != 0 {
            return
        }
        let z0: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
        let e64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, errVal, to: LlvmTy.i64())
        let packed: LlvmVal = LlvmBuilder.packRegThrow(&ir, &bst, z0, e64, isErr: true)
        LlvmBuilder.push(&ir, &bst, LlvmOp.ret(), LlvmTy.regThrow(), dst: 0, lhs: packed.reg, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Stores `errorValue` and emits a default return for `throw` (uses register `%al_throw` when `bst[210] != 0`).
    pub static fun emitThrow(ir: inout Span<u64>, bst: inout Span<u32>, _ errorValue: LlvmVal, returnType: LlvmTy) {
        if bst.count >= 211 && bst[210] != 0 {
            LlvmObjOps.emitRegThrowRet(&ir, &bst, errorValue)
            return
        }
        LlvmObjOps.storeError(&ir, &bst, errorValue)
        LlvmBuilder.returnDefault(&ir, &bst, expected: returnType)
    }

    /// Loads the active error-channel flag as an `i1` boolean.
    pub static fun checkError(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.i1(), dst: r, lhs: 0, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i1())
    }

    /// Resets the active error-channel flag.
    pub static fun clearError(ir: inout Span<u64>, bst: inout Span<u32>) { LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.voidType(), dst: 0, lhs: 0, rhs: 0, aux: 2) }

    /// Loads the scalar `i64` payload from the error channel.
    pub static fun loadError(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.i64(), dst: r, lhs: 0, rhs: 0, aux: 3)
        LlvmVal(reg: r, ty: LlvmTy.i64())
    }

    /// Loads the `%al_obj` payload from the error channel.
    pub static fun loadErrorObj(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 3)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }
}
