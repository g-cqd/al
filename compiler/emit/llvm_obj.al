/// Strongly-Typed General User Struct (`%al_obj`), Enum & Typed `throws` Builders (SH17).
proven mod compiler.emit.llvm_obj

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_family1
use compiler.emit.c11_buf
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor
use compiler.sema.symbols

pub struct LlvmObjOps {
    private static fun parseHex(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var acc: u64 = 0
        for i in 2..len {
            if off +% i >= src.count || src[off +% i] == 95 { continue }
            let b: u8 = src[off +% i]
            let d: u64 = b >= 48 && b <= 57 ? ((b - 48) as u64) : (b >= 97 && b <= 102 ? ((b - 87) as u64) : ((b - 55) as u64))
            acc = (acc << 4) | d
        }
        acc
    }

    pub static fun parseInt(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        if (ti as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len >= 2 && off +% 1 < src.count && src[off] == 48 && (src[off +% 1] == 120 || src[off +% 1] == 88) {
            return LlvmObjOps.parseHex(src, off: off, len: len)
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.count && src[off +% i] >= 48 && src[off +% i] <= 57 {
                acc = (acc *% 10) +% ((src[off +% i] - 48) as u64)
            }
        }
        acc
    }

    /// Resolves `self`'s LLVM type: primitive, `i32` for scalar enum, `%al_obj` for struct or payload enum.
    pub static fun resolveSelfTypeForOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32
    ) -> LlvmTy {
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let prim: u32 = SemaTable.resolvePrimitiveToken(src, tokens[ownerToken as usize])
            if prim != 0 { return LlvmTy.fromSema(prim) }
        }
        let es: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        (es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80 && SemaTable.symbolReturnType(syms, es) != SemaTy.typeUser()) ? LlvmTy.i32() : LlvmTy.userObject()
    }

    private static fun isSelfTypeNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, ownerToken: u32, ptn: u32) -> bool {
        if ptn == 0 || ownerToken == 0xFFFF_FFFF { return false }
        let ti = AstArena.nodeToken(ast, ptn) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x666C6553, len: 4)
    }

    pub static fun parameterLLVMTypeWithSyms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, _ pn: u32) -> LlvmTy {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux == 2 {
            let st: LlvmTy = LlvmObjOps.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symbolCount, ownerToken: ownerToken)
            return (st.id == 13 && (AstArena.nodeAux(ast, pn) & Wire.paramOwnedFlag()) == 0) ? LlvmTy.pointerType() : st
        }
        if paux == 3 { return LlvmTy.pointerType() }
        let ptn: u32 = AstArena.nodeA(ast, pn)
        let baseTy: LlvmTy = LlvmObjOps.isSelfTypeNode(src, tokens, ast, ownerToken: ownerToken, ptn: ptn) ? LlvmObjOps.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symbolCount, ownerToken: ownerToken) : LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolCount, ptn))
        (paux == 1 && !LlvmTy.isSpan(baseTy) && !LlvmTy.isAnyPtr(baseTy)) ? LlvmTy.pointerType() : baseTy
    }

    pub static fun parameterLLVMType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pn: u32) -> LlvmTy {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux == 2 {
            return LlvmTy.userObject()
        }
        if paux == 3 {
            return LlvmTy.pointerType()
        }
        let baseTy = LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, pn)))
        (paux == 1 && !LlvmTy.isSpan(baseTy) && !LlvmTy.isAnyPtr(baseTy)) ? LlvmTy.pointerType() : baseTy
    }

    /// Encodes a function-pointer type node's return type into the `lvars` owner slot (`0x8000_0000 | retId`).
    pub static fun fnPtrReturnMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, typeN: u32, _ bst: Span<u32>
    ) -> u32 {
        let retN: u32 = AstArena.nodeA(ast, typeN)
        let retId: u32 = retN != 0 ? LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], retN)).id : 0
        0x8000_0000 | (retId & 0xFFFF)
    }

    private static fun bindFnPtrParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, pVal: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let tn: u32 = AstArena.nodeA(ast, pn)
        if tn == 0 || (AstArena.nodeAux(ast, tn) & 16) == 0 {
            return false
        }
        let meta: u32 = LlvmObjOps.fnPtrReturnMeta(src, tokens, ast, syms, typeN: tn, bst)
        LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, ownerToken: meta, &lvars, &bst)
        true
    }

    private static fun bindMutScalarParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, pVal: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let baseTy = LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], AstArena.nodeA(ast, pn)))
        if baseTy.id == 13 || LlvmTy.isAnyPtr(baseTy) || LlvmTy.isSpan(baseTy) {
            return false
        }
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, valueType: baseTy, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
        true
    }

    private static fun bindReceiverParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, pVal: LlvmVal, ownerToken: u32,
        lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let aux: u32 = AstArena.nodeAux(ast, pn)
        if (aux & 3) == 2 && pVal.ty.id == 6 && (aux & Wire.paramOwnedFlag()) == 0 {
            LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, valueType: LlvmTy.userObject(), ownerToken: ownerToken, &lvars, &bst)
            return true
        }
        if (aux & 1) != 0 || (aux & Wire.paramOwnedFlag()) == 0 { return false }
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, pVal.ty)
        LlvmBuilder.store(&ir, &bst, pVal, into: slot, ty: pVal.ty)
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), slot, valueType: pVal.ty, ownerToken: ownerToken, &lvars, &bst)
        true
    }
    private static fun effectiveParamOwner(_ ast: Span<u32>, _ pn: u32, pty: LlvmTy, ownerToken: u32, paramIdx: u32, _ bst: Span<u32>) -> u32 {
        if bst.count >= 254 && bst[252] == (paramIdx | 0x10000) { return bst[253] }
        LlvmObjOps.parameterOwnerToken(ast, pn, pty: pty, ownerToken: ownerToken)
    }
    pub static fun bindFunctionParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, paramIdx: u32, pty: LlvmTy, ownerToken: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        let pVal: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: paramIdx, pty)
        if paux == 1 && pty.id == 6 && LlvmObjOps.bindMutScalarParam(src, tokens, ast, syms, pn: pn, pVal: pVal, &lvars, &bst) { return }
        if LlvmObjOps.bindFnPtrParam(src, tokens, ast, syms, pn: pn, pVal: pVal, &lvars, &bst) { return }
        let pOtok: u32 = LlvmObjOps.effectiveParamOwner(ast, pn, pty: pty, ownerToken: ownerToken, paramIdx: paramIdx, bst)
        if LlvmObjOps.bindReceiverParam(src, tokens, ast, pn: pn, pVal: pVal, ownerToken: pOtok, &lvars, &ir, &bst) { return }
        LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, ownerToken: pOtok, &lvars, &bst)
        if pOtok != 0xFFFF_FFFF && (pOtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[pOtok as usize], 0x63696D6F7441, len: 6) {
            let aw: u32 = LlvmObjOps.atomicWidthCode(src, tokens, ast, typeNode: AstArena.nodeA(ast, pn), initNode: 0)
            if aw == 1 {
                LlvmObjOps.markLastLvarAtomic32(&lvars, bst)
            }
            else if aw == 2 && bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
        }
    }

    /// Resolves the struct/enum `owner_tok` for a parameter (`self`/`mut self`, user-struct, or enum param).
    pub static fun parameterOwnerToken(_ ast: Span<u32>, _ pn: u32, pty: LlvmTy, ownerToken: u32) -> u32 {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux >= 2 {
            return ownerToken
        }
        if pty.id == 13 || pty.id == 4 || (paux == 1 && pty.id == 6) {
            return AstArena.nodeToken(ast, AstArena.nodeA(ast, pn))
        }
        0xFFFF_FFFF
    }

    pub static fun lvarBindOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, ownerToken: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        if (nameToken as usize) >= tokens.count {
            return
        }
        let n = bst[5] as usize
        let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = AstArena.tokenHash(src, tokens[nameToken as usize])
            lvars[base +% 1] = slot.reg as u64
            lvars[base +% 2] = (valueType.id as u64) | ((ownerToken as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    pub static fun lvarBindSSAOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, ownerToken: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        if (nameToken as usize) >= tokens.count {
            return
        }
        let n = bst[5] as usize
        let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = AstArena.tokenHash(src, tokens[nameToken as usize])
            lvars[base +% 1] = (val.reg as u64) | 0x10000
            lvars[base +% 2] = (val.ty.id as u64) | ((ownerToken as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    /// Returns `true` iff local `nameToken` was bound with `Atomic<u32>` / `Atomic<i32>` 32-bit element width.
    pub static fun lvarIsAtomic32(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> bool {
        if (nameToken as usize) >= tokens.count {
            return false
        }
        let h: u64 = AstArena.tokenHash(src, tokens[nameToken as usize])
        var i = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return (lvars[base +% 2] & 0x0100_0000) != 0
            }
        }
        false
    }

    /// Marks the most recently bound local variable as 32-bit `Atomic<u32>`/`Atomic<i32>` (bit 24 of `lvars[base+2]`).
    pub static fun markLastLvarAtomic32(lvars: inout Span<u64>, _ bst: Span<u32>) {
        if bst[5] == 0 {
            return
        }
        let base: usize = ((bst[5] -% 1) as usize) *% 3
        if base +% 2 < lvars.count {
            lvars[base +% 2] = lvars[base +% 2] | 0x0100_0000
        }
    }

    private static fun isAtomic64Tok(_ src: Span<u8>, _ t: u64) -> bool {
        AstArena.tokenIsWord(src, t, 0x343675, len: 3) || AstArena.tokenIsWord(src, t, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) || AstArena.tokenIsWord(src, t, 0x657A697369, len: 5)
    }

    /// Returns `0` for 64-bit `Atomic<u64/i64/usize/isize>`, `1` for 32-bit `Atomic<u32/i32>`, or `2` for unsupported narrow widths (`u8/u16/bool`, RT-47 HIGH-4).
    pub static fun atomicWidthCode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        let etok: u32 = typeNode != 0 && AstArena.nodeA(ast, typeNode) != 0
        ? AstArena.nodeToken(ast, AstArena.nodeA(ast, typeNode))
        : ((initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call()) ? AstArena.nodeToken(ast, initNode) : 0)
        if etok == 0 || (etok as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[etok as usize]
        if LlvmObjOps.isAtomic64Tok(src, t) {
            return 0
        }
        (AstArena.tokenIsWord(src, t, 0x323375, len: 3) || AstArena.tokenIsWord(src, t, 0x323369, len: 3)) ? 1 : 2
    }

    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        if (nameToken as usize) >= tokens.count {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let h: u64 = AstArena.tokenHash(src, tokens[nameToken as usize])
        var i = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return LlvmVal(reg: lvars[base +% 1] as u32, ty: LlvmTy.fromIdentifier((lvars[base +% 2] & 0x00FF_FFFF) as u32))
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    pub static fun lvarOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0xFFFF_FFFF
        }
        let h: u64 = AstArena.tokenHash(src, tokens[nameToken as usize])
        var i = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return ((lvars[base +% 2] >> 32) & 0xFFFF_FFFF) as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Maps compound assignment token kind (`79..84`, `92..96`) to `LlvmOp`.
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

    pub static fun objectZero(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectZero(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }
    pub static fun objectUndef(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectZero(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    private static fun packFieldWord(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal) -> LlvmVal {
        if val.ty.id == 18 { return LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.bitcast(&ir, &bst, val, to: LlvmTy.i32()), to: LlvmTy.i64()) }
        if val.ty.id == 19 { return LlvmBuilder.bitcast(&ir, &bst, val, to: LlvmTy.i64()) }
        LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64())
    }
    private static fun unpackFieldWord(ir: inout Span<u64>, bst: inout Span<u32>, _ word: LlvmVal, fieldType: LlvmTy) -> LlvmVal {
        if fieldType.id == 18 { return LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, word, to: LlvmTy.i32()), to: LlvmTy.f32()) }
        if fieldType.id == 19 { return LlvmBuilder.bitcast(&ir, &bst, word, to: LlvmTy.f64()) }
        LlvmBuilder.coerce(&ir, &bst, word, to: fieldType)
    }

    pub static fun objectSet(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, _ val: LlvmVal) -> LlvmVal {
        if fieldIndex >= 64 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return obj
        }
        let v64: LlvmVal = LlvmObjOps.packFieldWord(&ir, &bst, val)
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: r, lhs: obj.reg, rhs: v64.reg, aux: fieldIndex as u64)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    pub static fun objectGet(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, fieldType: LlvmTy) -> LlvmVal {
        if fieldIndex >= 64 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return LlvmBuilder.iconst(&ir, &bst, fieldType, 0)
        }
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: r, lhs: obj.reg, rhs: fieldIndex, aux: 0)
        LlvmObjOps.unpackFieldWord(&ir, &bst, LlvmVal(reg: r, ty: LlvmTy.i64()), fieldType: fieldType)
    }

    pub static fun objectSetRange(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, width: u32, _ val: LlvmVal) -> LlvmVal {
        if val.ty.id == 16 || val.ty.id == 17 {
            let lo: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64())
            let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i128()), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i128(), 64)), to: LlvmTy.i64())
            return LlvmObjOps.objectSet(&ir, &bst, LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: fieldIndex, lo), fieldIndex: fieldIndex +% 1, hi)
        }
        if val.ty.id != 13 { return LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: fieldIndex, val) }
        let w: u32 = width > 0 ? width : 1
        if fieldIndex +% w > 64 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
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

    pub static fun objectGetRange(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, width: u32, fieldType: LlvmTy) -> LlvmVal {
        if fieldType.id == 16 || fieldType.id == 17 {
            let lo: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex, fieldType: LlvmTy.i64()), to: fieldType)
            let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex +% 1, fieldType: LlvmTy.i64()), to: fieldType)
            return LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), hi, LlvmBuilder.iconst(&ir, &bst, fieldType, 64)), lo)
        }
        if fieldType.id != 13 { return LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: fieldIndex, fieldType: fieldType) }
        let w: u32 = width > 0 ? width : 1
        if fieldIndex +% w > 64 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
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

    /// Loads a single scalar field word (`ptr[fieldIndex]`) directly via 8-byte GEP+load (zero 512B `%al_obj` copy!).
    pub static fun objectPtrGetField(ir: inout Span<u64>, bst: inout Span<u32>, ptrV: LlvmVal, fieldIndex: u32, fieldType: LlvmTy) -> LlvmVal {
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), fieldIndex as u64))
        LlvmObjOps.unpackFieldWord(&ir, &bst, LlvmBuilder.load(&ir, &bst, ep, LlvmTy.i64()), fieldType: fieldType)
    }

    /// Stores a single scalar field word (`ptr[fieldIndex] = v`) directly via 8-byte GEP+store (zero 512B `%al_obj` RMW!).
    pub static fun objectPtrSetField(ir: inout Span<u64>, bst: inout Span<u32>, ptrV: LlvmVal, fieldIndex: u32, _ val: LlvmVal) {
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), fieldIndex as u64))
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.packFieldWord(&ir, &bst, val), into: ep, ty: LlvmTy.i64())
    }

    pub static fun ensureObjPtr(_ val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if val.ty.id == 6 { return val }
        let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
        LlvmBuilder.store(&ir, &bst, val, into: tmp, ty: LlvmTy.userObject())
        tmp
    }
    pub static fun isSingleWordScalar(_ tyId: u32) -> bool { tyId != 13 && tyId != 16 && tyId != 17 && !LlvmTy.isSpan(LlvmTy.fromIdentifier(tyId)) }
    pub static fun emitInitOrDefaultReturn(ir: inout Span<u64>, bst: inout Span<u32>, isInit: bool, initSelf: LlvmVal, expected: LlvmTy) {
        if bst[3] != 0 { return }
        if isInit { LlvmBuilder.ret(&ir, &bst, LlvmBuilder.load(&ir, &bst, initSelf, LlvmTy.userObject()), expected: expected) } else { LlvmBuilder.returnDefault(&ir, &bst, expected: expected) }
    }

    private static fun zeroInitWords(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, ownerToken: u32, slot: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let ss: u32 = ownerToken != 0xFFFF_FFFF ? SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken)) : 0xFFFF_FFFF
        let fc = ss != 0xFFFF_FFFF ? (SemaTable.symbolParameterCount(syms, ss) as usize) : 0
        if fc > 0 && fc <= 8 {
            var tot: u32 = 0
            for k in 0..fc { tot = tot +% SemaTable.symbolStructFieldWidth(syms, ss, k) }
            if tot > 0 && tot <= 16 {
                let z0: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
                for w in 0..(tot as usize) { LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: slot, fieldIndex: w as u32, z0) }
                return
            }
        }
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectZero(&ir, &bst), into: slot, ty: LlvmTy.userObject())
    }
    pub static fun bindInitSelf(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, ownerToken: u32, lvars: inout Span<u64>) -> LlvmVal {
        if bst.count >= 23 { bst[22] = 1 }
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

    pub static fun storeError(ir: inout Span<u64>, bst: inout Span<u32>, _ errorValue: LlvmVal) {
        let ev: LlvmVal = errorValue.ty.id == 13 ? errorValue : LlvmBuilder.coerce(&ir, &bst, errorValue, to: LlvmTy.i64())
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), ev.ty, dst: 0, lhs: ev.reg, rhs: 0, aux: 0)
    }

    pub static fun emitThrow(ir: inout Span<u64>, bst: inout Span<u32>, _ errorValue: LlvmVal, returnType: LlvmTy) {
        LlvmObjOps.storeError(&ir, &bst, errorValue)
        LlvmBuilder.returnDefault(&ir, &bst, expected: returnType)
    }

    pub static fun checkError(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.i1(), dst: r, lhs: 0, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i1())
    }

    pub static fun clearError(ir: inout Span<u64>, bst: inout Span<u32>) { LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.voidType(), dst: 0, lhs: 0, rhs: 0, aux: 2) }

    pub static fun loadError(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.i64(), dst: r, lhs: 0, rhs: 0, aux: 3)
        LlvmVal(reg: r, ty: LlvmTy.i64())
    }
    pub static fun loadErrorObj(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.errorOpcode(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 3)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }
}
