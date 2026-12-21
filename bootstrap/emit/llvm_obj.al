// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Strongly-Typed General User Struct (`%al_obj`), Enum & Typed `throws` Builders/Renderers (SH17).
///
/// Extends `LlvmBuilder` and `LlvmRender` with zero-string-concatenation typed opcodes:
/// - `41` (`obj_zero`), `42` (`obj_set`), `43` (`obj_get`): universal `[8 x i64]` value-struct ops
/// - `44` (`err_op`): typed `throws`/`try`/`throw`/`do-catch` global error channel ops
mod bootstrap.emit.llvm_obj

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.ast.parse_family1
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_ir_ty
use bootstrap.parser.cursor
use bootstrap.sema.symbols

/// Typed builder & renderer helpers for general user structs (`%al_obj`) and typed `throws`.
pub struct LlvmObjOps {
    private static fun parseHex(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var acc: u64 = 0
        for i in 2..len {
            if off +% i >= src.count || src[off +% i] == 95 {
                continue
            }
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

    /// Resolves a parameter's exact `LlvmTy` (`self` -> `i32` for enum or `%al_obj` for struct, `mut self` / `mut UserStruct` / `mut scalar` -> `ptr`).
    /// Resolves parameter LLVM type consulting `syms` so enum parameters & enum `self` lower to `i32`.
    private static fun resolveSelfTypeForOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32
    ) -> LlvmTy {
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let t: u64 = tokens[ownerToken as usize]
            let prim: u32 = SemaTable.resolvePrimitiveToken(src, t)
            if prim != 0 {
                return LlvmTy.fromSema(prim)
            }
        }
        SemaTable.isEnumOwner(src, tokens, syms, symCount: symbolCount, ownerToken: ownerToken) ? LlvmTy.i32() : LlvmTy.userObject()
    }

    pub static fun parameterLLVMTypeWithSyms(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, _ pn: u32
    ) -> LlvmTy {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux == 2 {
            return LlvmObjOps.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symbolCount, ownerToken: ownerToken)
        }
        if paux == 3 {
            return LlvmTy.pointerType()
        }
        let baseTy: LlvmTy = LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolCount, AstArena.nodeA(ast, pn)))
        (paux == 1 && !LlvmTy.isSpan(baseTy) && baseTy.id != 6) ? LlvmTy.pointerType() : baseTy
    }

    pub static fun parameterLLVMType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pn: u32) -> LlvmTy {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux == 2 {
            return LlvmTy.userObject()
        }
        if paux == 3 {
            return LlvmTy.pointerType()
        }
        let baseTy: LlvmTy = LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, pn)))
        (paux == 1 && !LlvmTy.isSpan(baseTy) && baseTy.id != 6) ? LlvmTy.pointerType() : baseTy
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
        LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, ownerToken: meta, inout lvars, inout bst)
        true
    }

    private static fun bindMutScalarParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, pVal: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let baseTy: LlvmTy = LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], AstArena.nodeA(ast, pn)))
        if baseTy.id == 13 || baseTy.id == 6 || LlvmTy.isSpan(baseTy) {
            return false
        }
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, valueType: baseTy, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
        true
    }

    /// An owned (`consuming` / `move`, aux bit `Wire.paramOwnedFlag`) receiver or parameter is the callee's own copy: bind it to a
    /// writable slot (SE-0377).
    private static fun bindOwnedReceiver(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, pVal: LlvmVal, ownerToken: u32,
        lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let aux: u32 = AstArena.nodeAux(ast, pn)
        if (aux & 1) != 0 || (aux & Wire.paramOwnedFlag()) == 0 {
            return false
        }
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, pVal.ty)
        LlvmBuilder.store(inout ir, inout bst, pVal, into: slot, ty: pVal.ty)
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), slot, valueType: pVal.ty, ownerToken: ownerToken, inout lvars, inout bst)
        true
    }

    /// Binds function parameter `pn` at index `paramIdx` into `lvars` (using address-slot binding for `mut` scalar params).
    pub static fun bindFunctionParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, paramIdx: u32, pty: LlvmTy, ownerToken: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        let pVal: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: paramIdx, pty)
        if paux == 1 && pty.id == 6 && LlvmObjOps.bindMutScalarParam(src, tokens, ast, syms, pn: pn, pVal: pVal, inout lvars, inout bst) {
            return
        }
        if LlvmObjOps.bindFnPtrParam(src, tokens, ast, syms, pn: pn, pVal: pVal, inout lvars, inout bst) {
            return
        }
        let pOtok: u32 = LlvmObjOps.parameterOwnerToken(ast, pn, pty: pty, ownerToken: ownerToken)
        if LlvmObjOps.bindOwnedReceiver(src, tokens, ast, pn: pn, pVal: pVal, ownerToken: pOtok, inout lvars, inout ir, inout bst) {
            return
        }
        LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, ownerToken: pOtok, inout lvars, inout bst)
        if pOtok != 0xFFFF_FFFF && (pOtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[pOtok as usize], 0x63696D6F7441, len: 6) {
            let aw: u32 = LlvmObjOps.atomicWidthCode(src, tokens, ast, typeNode: AstArena.nodeA(ast, pn), initNode: 0)
            if aw == 1 {
                LlvmObjOps.markLastLvarAtomic32(inout lvars, bst)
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
        let n: usize = bst[5] as usize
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
        let n: usize = bst[5] as usize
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
        var i: usize = bst[5] as usize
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
        var i: usize = bst[5] as usize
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
        var i: usize = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return ((lvars[base +% 2] >> 32) & 0xFFFF_FFFF) as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Maps compound assignment token kind (`79..84`) to `LlvmOp`.
    pub static fun compoundOpcode(_ ak: u32) -> LlvmOp {
        switch ak {
            case 79 { return LlvmOp.add() }
            case 80 { return LlvmOp.sub() }
            case 81 { return LlvmOp.mul() }
            case 82 { return LlvmOp.bitOr() }
            case 83 { return LlvmOp.bitAnd() }
            default { return LlvmOp.bitXor() }
        }
        LlvmOp.add()
    }

    /// Emits a zero-copy `Span<u8>` (`%al_span { ptr @.str.<id>, i64 count }`) from a string literal.
    pub static fun stringSpanConst(ir: inout Span<u64>, bst: inout Span<u32>, stringToken: u32, stringIdentifier: u32, count: u64) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        if bst.count >= 28 {
            bst[27] = 1
        }
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.stringSpan(), LlvmTy.spanU8(), dst: r, lhs: stringToken, rhs: stringIdentifier, aux: count)
        LlvmVal(reg: r, ty: LlvmTy.spanU8())
    }

    /// Emits a zero-copy sub-span (`{ gep(span.ptr, lo), new_len }`) preserving the span element type.
    pub static fun spanSlice(ir: inout Span<u64>, bst: inout Span<u32>, _ sp: LlvmVal, lo: LlvmVal, newLength: LlvmVal) -> LlvmVal {
        let lo64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, lo, to: LlvmTy.i64())
        let len64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, newLength, to: LlvmTy.i64())
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.spanSlice(), sp.ty, dst: r, lhs: sp.reg, rhs: lo64.reg, aux: len64.reg as u64)
        LlvmVal(reg: r, ty: sp.ty)
    }

    /// Creates a zero-initialized universal user value struct (`%al_obj = [8 x i64]`).
    pub static fun objectZero(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectZero(), LlvmTy.userObject(), dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    private static fun packFieldWord(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal) -> LlvmVal {
        if val.ty.id == 18 {
            let b32: LlvmVal = LlvmBuilder.bitcast(inout ir, inout bst, val, to: LlvmTy.i32())
            return LlvmBuilder.coerce(inout ir, inout bst, b32, to: LlvmTy.i64())
        }
        if val.ty.id == 19 {
            return LlvmBuilder.bitcast(inout ir, inout bst, val, to: LlvmTy.i64())
        }
        LlvmBuilder.coerce(inout ir, inout bst, val, to: LlvmTy.i64())
    }

    private static fun unpackFieldWord(ir: inout Span<u64>, bst: inout Span<u32>, _ word: LlvmVal, fieldType: LlvmTy) -> LlvmVal {
        if fieldType.id == 18 {
            let b32: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, word, to: LlvmTy.i32())
            return LlvmBuilder.bitcast(inout ir, inout bst, b32, to: LlvmTy.f32())
        }
        if fieldType.id == 19 {
            return LlvmBuilder.bitcast(inout ir, inout bst, word, to: LlvmTy.f64())
        }
        LlvmBuilder.coerce(inout ir, inout bst, word, to: fieldType)
    }

    /// Inserts scalar field `val` (widened/bitcast to `i64`) into slot `field_idx` (`0..31`) of `%al_obj`.
    /// Records an error in `bst[31]` if `fieldIndex >= 32` instead of silently aliasing slot 31 (RT-27 HIGH-2).
    pub static fun objectSet(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, _ val: LlvmVal) -> LlvmVal {
        if fieldIndex >= 32 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return obj
        }
        let v64: LlvmVal = LlvmObjOps.packFieldWord(inout ir, inout bst, val)
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: r, lhs: obj.reg, rhs: v64.reg, aux: fieldIndex as u64)
        LlvmVal(reg: r, ty: LlvmTy.userObject())
    }

    /// Extracts slot `field_idx` (`0..31`) from `%al_obj` and coerces/bitcasts to `field_ty`.
    /// Records an error in `bst[31]` if `fieldIndex >= 32` instead of silently aliasing slot 31 (RT-27 HIGH-2).
    pub static fun objectGet(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, fieldType: LlvmTy) -> LlvmVal {
        if fieldIndex >= 32 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.iconst(inout ir, inout bst, fieldType, 0)
        }
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: r, lhs: obj.reg, rhs: fieldIndex, aux: 0)
        LlvmObjOps.unpackFieldWord(inout ir, inout bst, LlvmVal(reg: r, ty: LlvmTy.i64()), fieldType: fieldType)
    }

    /// Inserts scalar or nested user-struct (`width >= 1`) field `val` into flattened slot range `[fieldIndex ..< fieldIndex + width)` of `%al_obj`.
    pub static fun objectSetRange(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, width: u32, _ val: LlvmVal) -> LlvmVal {
        if val.ty.id != 13 {
            return LlvmObjOps.objectSet(inout ir, inout bst, obj, fieldIndex: fieldIndex, val)
        }
        let w: u32 = width > 0 ? width : 1
        if fieldIndex +% w > 32 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return obj
        }
        var curReg: u32 = obj.reg
        for k in 0..(w as usize) {
            let wr: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
            LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: wr, lhs: val.reg, rhs: k as u32, aux: 0)
            let nr: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
            LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: nr, lhs: curReg, rhs: wr, aux: (fieldIndex +% (k as u32)) as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    /// Extracts scalar or nested user-struct (`width >= 1`) field from flattened slot range `[fieldIndex ..< fieldIndex + width)` of `%al_obj`.
    pub static fun objectGetRange(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, fieldIndex: u32, width: u32, fieldType: LlvmTy) -> LlvmVal {
        if fieldType.id != 13 {
            return LlvmObjOps.objectGet(inout ir, inout bst, obj, fieldIndex: fieldIndex, fieldType: fieldType)
        }
        let w: u32 = width > 0 ? width : 1
        if fieldIndex +% w > 32 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmObjOps.objectZero(inout ir, inout bst)
        }
        var curReg: u32 = LlvmObjOps.objectZero(inout ir, inout bst).reg
        for k in 0..(w as usize) {
            let wr: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
            LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectGet(), LlvmTy.i64(), dst: wr, lhs: obj.reg, rhs: fieldIndex +% (k as u32), aux: 0)
            let nr: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
            LlvmBuilder.push(inout ir, inout bst, LlvmOp.objectSet(), LlvmTy.userObject(), dst: nr, lhs: curReg, rhs: wr, aux: k as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    /// Emits `ret` of the accumulated imperative `init` `self` object (if `isInit`) or default return value.
    pub static fun emitInitOrDefaultReturn(ir: inout Span<u64>, bst: inout Span<u32>, isInit: bool, initSelf: LlvmVal, expected: LlvmTy) {
        if bst[3] != 0 {
            return
        }
        if isInit {
            LlvmBuilder.ret(inout ir, inout bst, LlvmBuilder.load(inout ir, inout bst, initSelf, LlvmTy.userObject()), expected: expected)
        }
        else {
            LlvmBuilder.returnDefault(inout ir, inout bst, expected: expected)
        }
    }

    /// Allocates and binds a zero-initialized mutable `self` (`%al_obj`) for imperative `init` bodies (RT-42 HIGH-3).
    pub static fun bindInitSelf(ir: inout Span<u64>, bst: inout Span<u32>, ownerToken: u32, lvars: inout Span<u64>) -> LlvmVal {
        if bst.count >= 23 {
            bst[22] = 1
        }
        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.userObject())
        LlvmBuilder.store(inout ir, inout bst, LlvmObjOps.objectZero(inout ir, inout bst), into: slot, ty: LlvmTy.userObject())
        var h: u64 = 14_695_981_039_346_656_037
        h = (h ^ 0x73) *% 1_099_511_628_211
        h = (h ^ 0x65) *% 1_099_511_628_211
        h = (h ^ 0x6C) *% 1_099_511_628_211
        h = (h ^ 0x66) *% 1_099_511_628_211
        let n: usize = bst[5] as usize
        let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = h
            lvars[base +% 1] = slot.reg as u64
            lvars[base +% 2] = (LlvmTy.userObject().id as u64) | ((ownerToken as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
        slot
    }

    /// Emits typed `throw err_val`: records error code & flag, then returns default value.
    pub static fun emitThrow(ir: inout Span<u64>, bst: inout Span<u32>, _ errorValue: LlvmVal, returnType: LlvmTy) {
        let e64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, errorValue, to: LlvmTy.i64())
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.errorOpcode(), LlvmTy.voidType(), dst: 0, lhs: e64.reg, rhs: 0, aux: 0)
        LlvmBuilder.returnDefault(inout ir, inout bst, expected: returnType)
    }

    /// Loads current typed-throws error flag (`i1`).
    pub static fun checkError(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.errorOpcode(), LlvmTy.i1(), dst: r, lhs: 0, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i1())
    }

    /// Clears typed-throws error flag (`store i1 false, ptr @__al_err_flag`).
    pub static fun clearError(ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.errorOpcode(), LlvmTy.voidType(), dst: 0, lhs: 0, rhs: 0, aux: 2)
    }

    /// Loads thrown error value (`i64`) inside a `catch` block.
    pub static fun loadError(ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.errorOpcode(), LlvmTy.i64(), dst: r, lhs: 0, rhs: 0, aux: 3)
        LlvmVal(reg: r, ty: LlvmTy.i64())
    }

    private static fun putS(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 {
            return
        }
        var pos: usize = cur[0] as usize
        let cap: usize = out.count
        var i: usize = 0
        for i < 256 limit 256 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i) }
            if b == 0 {
                break
            }
            if pos < cap {
                out[pos] = b
                pos = pos +% 1
            }
            i = i +% 1
        }
        cur[0] = pos as u32
    }

    private static fun putRegister(out: inout Span<u8>, cur: inout Span<u32>, _ r: u32) {
        if r >= 0xC000 {
            C11Buf.putU32(inout out, inout cur, r & 0x3FFF)
            return
        }
        if r >= 0x8000 {
            C11Buf.putW(inout out, inout cur, 0x7025, len: 2)
            C11Buf.putU32(inout out, inout cur, r & 0x3FFF)
            return
        }
        C11Buf.putW(inout out, inout cur, 0x7625, len: 2)
        C11Buf.putU32(inout out, inout cur, r)
    }

    /// Renders opcodes `41..46` (`obj_zero`, `obj_set`, `obj_get`, `err_op`, `str_span`, `span_slice`) to textual LLVM IR.
    pub static fun renderObjectOrError(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        switch op.code {
            case 41 {
                LlvmObjOps.putS("  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = insertvalue %al_obj zeroinitializer, i64 0, 0\n", inout out, inout cur)
            }
            case 42 {
                LlvmObjOps.putS("  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = insertvalue %al_obj ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, lhs)
                LlvmObjOps.putS(", i64 ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, rhs)
                LlvmObjOps.putS(", ", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, aux as u32)
                C11Buf.putB(inout out, inout cur, 10)
            }
            case 43 {
                LlvmObjOps.putS("  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = extractvalue %al_obj ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, lhs)
                LlvmObjOps.putS(", ", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, rhs)
                C11Buf.putB(inout out, inout cur, 10)
            }
            case 44 { LlvmObjOps.renderErrorOpcode(dst: dst, lhs: lhs, aux: aux, inout out, inout cur) }
            case 45 {
                LlvmObjOps.putS("  %ss_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(" = insertvalue %al_span undef, ptr @.str.", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, rhs)
                LlvmObjOps.putS(", 0\n  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = insertvalue %al_span %ss_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(", i64 ", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, aux as u32)
                LlvmObjOps.putS(", 1\n", inout out, inout cur)
            }
            case 46 {
                LlvmObjOps.putS("  %slp_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(" = extractvalue %al_span ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, lhs)
                LlvmObjOps.putS(", 0\n  %slg_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(" = getelementptr inbounds ", inout out, inout cur)
                LlvmObjOps.putS(ty.id == 9 ? "i64" : (ty.id == 8 ? "i32" : "i8"), inout out, inout cur)
                LlvmObjOps.putS(", ptr %slp_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(", i64 ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, rhs)
                LlvmObjOps.putS("\n  %sls_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(" = insertvalue %al_span undef, ptr %slg_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(", 0\n  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = insertvalue %al_span %sls_", inout out, inout cur)
                C11Buf.putU32(inout out, inout cur, dst)
                LlvmObjOps.putS(", i64 ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, aux as u32)
                LlvmObjOps.putS(", 1\n", inout out, inout cur)
            }
            default {}
        }
    }

    /// Emits `declare <ret> @name(<param_tys>)\n` for `native fun` C-ABI externs (deduped via `cur[10..32]`).
    pub static fun renderExternDeclaration(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, pOffset: usize, pCount: usize, returnType: LlvmTy, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let functionToken: u32 = AstArena.nodeToken(ast, functionNode)
        if cur.count >= 32 && (functionToken as usize) < tokens.count {
            let h: u32 = (AstArena.tokenHash(src, tokens[functionToken as usize]) as u32) | 1
            for k in 10..32 {
                if cur[k] == h {
                    return
                }
                if cur[k] == 0 {
                    cur[k] = h
                    break
                }
            }
        }
        C11Buf.putW(inout out, inout cur, 0x206572616C636564, len: 8)
        LlvmObjOps.putTypeQuick(inout out, inout cur, returnType)
        C11Buf.putW(inout out, inout cur, 0x4020, len: 2)
        C11Buf.putToken(src, tokens, functionToken, inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 40)
        for i in 0..pCount {
            if i > 0 {
                C11Buf.putW(inout out, inout cur, 0x202C, len: 2)
            }
            if pOffset +% i < extra.count {
                let rawTy: LlvmTy = LlvmObjOps.parameterLLVMType(src, tokens, ast, extra[pOffset +% i])
                LlvmObjOps.putTypeQuick(inout out, inout cur, LlvmTy.isSpan(rawTy) ? LlvmTy.pointerType() : rawTy)
            }
        }
        C11Buf.putW(inout out, inout cur, 0x0A29, len: 2)
    }

    private static fun putFunHeaderName(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, ownerToken: u32,
        functionNode: u32, pOffset: usize, pCount: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            C11Buf.putW(inout out, inout cur, 0x5F706F, len: 3)
            C11Buf.putB(inout out, inout cur, (48 +% opCode) as u8)
            return
        }
        if (fAux & 16) != 0 && pCount < 16 {
            let lblTok: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
            let st: u32 = SemaTable.initSynthToken(src, tokens, pCount: pCount as u32, firstLabelTok: lblTok)
            C11Buf.putW(inout out, inout cur, 0x5F74696E69, len: 5)
            if st >= 0xFFFF_E000 && st <= 0xFFFF_EFFF {
                C11Buf.putB(inout out, inout cur, 104)
                C11Buf.putU32(inout out, inout cur, st & 0x0FFF)
            } else {
                C11Buf.putU32(inout out, inout cur, pCount as u32)
            }
            return
        }
        let ovTag: u32 = SemaTable.methodOverloadTagForDecl(src, tokens, ast, extra, syms, symCount: symbolCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), inout out, inout cur)
        if ovTag != 0 {
            C11Buf.putW(inout out, inout cur, 0x766F5F, len: 3)
            for i in 0..3 {
                let nib: u32 = (ovTag >> ((8 -% (i *% 4)) as u32)) & 0xF
                C11Buf.putB(inout out, inout cur, (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8)
            }
        }
    }

    /// Emits `define [internal] <ret> @[Owner__]name(<params>) nounwind {\nentry:\n`.
    pub static fun renderFunctionHeader(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ bst: Span<u32>,
        functionNode: u32, ownerToken: u32, pOffset: usize, pCount: usize,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let returnType: LlvmTy = LlvmTy.fromIdentifier(bst[24])
        let symbolCount: u32 = bst[25]
        C11Buf.putW(inout out, inout cur, 0x20656E69666564, len: 7)
        if ownerToken != 0xFFFF_FFFF {
            C11Buf.putW(inout out, inout cur, 0x6C616E7265746E69, len: 8)
            C11Buf.putB(inout out, inout cur, 32)
        }
        LlvmObjOps.putTypeQuick(inout out, inout cur, returnType)
        C11Buf.putW(inout out, inout cur, 0x4020, len: 2)
        if ownerToken != 0xFFFF_FFFF {
            C11Buf.putToken(src, tokens, ownerToken, inout out, inout cur)
            C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
        }
        LlvmObjOps.putFunHeaderName(src, tokens, ast, extra, syms, symbolCount: symbolCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount, inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 40)
        for i in 0..pCount {
            if i > 0 {
                C11Buf.putW(inout out, inout cur, 0x202C, len: 2)
            }
            if pOffset +% i < extra.count {
                let pty: LlvmTy = LlvmObjOps.parameterLLVMTypeWithSyms(
                    src, tokens, ast, syms, symbolCount: symbolCount, ownerToken: ownerToken, extra[pOffset +% i]
                )
                LlvmObjOps.putTypeQuick(inout out, inout cur, pty)
                C11Buf.putW(inout out, inout cur, 0x702520, len: 3)
                C11Buf.putU32(inout out, inout cur, i as u32)
            }
        }
        C11Buf.putW(inout out, inout cur, 0x6E756F6E2029, len: 6)
        C11Buf.putW(inout out, inout cur, 0x0A7B20646E6977, len: 7)
        C11Buf.putW(inout out, inout cur, 0x0A3A7972746E65, len: 7)
    }

    private static fun putTypeQuick(out: inout Span<u8>, cur: inout Span<u32>, _ ty: LlvmTy) {
        switch ty.id {
            case 0 { C11Buf.putW(inout out, inout cur, 0x64696F76, len: 4) }
            case 1 { C11Buf.putW(inout out, inout cur, 0x3169, len: 2) }
            case 2 { C11Buf.putW(inout out, inout cur, 0x3869, len: 2) }
            case 3 { C11Buf.putW(inout out, inout cur, 0x363169, len: 3) }
            case 4, 14 { C11Buf.putW(inout out, inout cur, 0x323369, len: 3) }
            case 5, 15 { C11Buf.putW(inout out, inout cur, 0x343669, len: 3) }
            case 6 { C11Buf.putW(inout out, inout cur, 0x727470, len: 3) }
            case 7, 8, 9, 23, 24 { C11Buf.putW(inout out, inout cur, 0x6E6170735F6C6125, len: 8) }
            case 10 { C11Buf.putW(inout out, inout cur, 0x79546D766C4C25, len: 7) }
            case 11 { C11Buf.putW(inout out, inout cur, 0x704F6D766C4C25, len: 7) }
            case 12 { C11Buf.putW(inout out, inout cur, 0x6C61566D766C4C25, len: 8) }
            case 13 { C11Buf.putW(inout out, inout cur, 0x6A626F5F6C6125, len: 7) }
            case 16, 17 { C11Buf.putW(inout out, inout cur, 0x38323169, len: 4) }
            case 18 { C11Buf.putW(inout out, inout cur, 0x74616F6C66, len: 5) }
            case 19 { C11Buf.putW(inout out, inout cur, 0x656C62756F64, len: 6) }
            case 20 { LlvmObjOps.putS("<16 x i8>", inout out, inout cur) }
            case 21 { LlvmObjOps.putS("<4 x i32>", inout out, inout cur) }
            case 22 { LlvmObjOps.putS("<2 x i64>", inout out, inout cur) }
            default { C11Buf.putW(inout out, inout cur, 0x343669, len: 3) }
        }
    }

    private static fun isSpan64Elem(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x343675, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x657A697375, len: 5)
    }

    private static fun isSpan32Elem(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x323375, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x323369, len: 3)
    }

    private static fun spanCtorTypeId(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count {
            return 7
        }
        let tok: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, tok, 0x323366, len: 3) {
            return 23
        }
        if AstArena.tokenIsWord(src, tok, 0x343666, len: 3) {
            return 24
        }
        if LlvmObjOps.isSpan64Elem(src, tok) {
            return 9
        }
        LlvmObjOps.isSpan32Elem(src, tok) ? 8 : 7
    }

    /// Lowers `Span<T>(capacity: N)` to a zero-initialized stack-backed `%al_span`.
    pub static fun lowerSpanCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let etok: u32 = AstArena.nodeToken(ast, node)
        let argumentOffset: usize = AstArena.nodeB(ast, node) as usize
        let sty: LlvmTy = LlvmTy.fromIdentifier(LlvmObjOps.spanCtorTypeId(src, tokens, etok: etok))
        let argumentE: u32 = argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0
        if AstArena.nodeKind(ast, argumentE) != AstKind.intLiteral() {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.stackSpan(inout ir, inout bst, spanType: sty, count: 0)
        }
        LlvmBuilder.stackSpan(inout ir, inout bst, spanType: sty, count: LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argumentE)))
    }

    /// Lowers `let [a, b, ...rest] = sp` partial iterable decomposition into SSA element loads + zero-copy sub-span.
    pub static fun lowerDecompStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ sp: LlvmVal, _ node: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let aux: u32 = AstArena.nodeAux(ast, node)
        let pcnt: usize = (aux & 0xFF) as usize
        let hasRest: bool = ((aux >> 8) & 1) != 0
        let isVar: bool = ((aux >> 9) & 1) != 0
        let off: usize = AstArena.nodeB(ast, node) as usize
        if sp.ty.id == 13 {
            let lim: usize = pcnt < 8 ? pcnt : 8
            for i in 0..lim {
                if off +% i < extra.count {
                    let ev: LlvmVal = LlvmObjOps.objectGet(inout ir, inout bst, sp, fieldIndex: i as u32, fieldType: LlvmTy.i64())
                    if isVar {
                        let slot: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.i64())
                        LlvmObjOps.lvarBindOwner(src, tokens, extra[off +% i], slot, LlvmTy.i64(), ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
                        LlvmBuilder.store(inout ir, inout bst, ev, into: slot, ty: LlvmTy.i64())
                    } else {
                        LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% i], ev, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
                    }
                }
            }
            return
        }
        for i in 0..pcnt {
            if off +% i < extra.count {
                let ev: LlvmVal = LlvmBuilder.loadSpan(inout ir, inout bst, sp, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), i as u64))
                LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% i], ev, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
            }
        }
        if hasRest && off +% pcnt < extra.count {
            let lo: LlvmVal = LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), pcnt as u64)
            let nlen: LlvmVal = LlvmBuilder.binop(inout ir, inout bst, LlvmOp.sub(), LlvmBuilder.spanLength(inout ir, inout bst, sp), lo)
            let sub: LlvmVal = LlvmObjOps.spanSlice(inout ir, inout bst, sp, lo: lo, newLength: nlen)
            LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% pcnt], sub, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
        }
    }

    private static fun renderErrorOpcode(dst: u32, lhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        switch aux {
            case 0 {
                LlvmObjOps.putS("  store i64 ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, lhs)
                LlvmObjOps.putS(", ptr @__al_err_val\n  store i1 true, ptr @__al_err_flag\n", inout out, inout cur)
            }
            case 1 {
                LlvmObjOps.putS("  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = load i1, ptr @__al_err_flag\n", inout out, inout cur)
            }
            case 2 { LlvmObjOps.putS("  store i1 false, ptr @__al_err_flag\n", inout out, inout cur) }
            default {
                LlvmObjOps.putS("  ", inout out, inout cur)
                LlvmObjOps.putRegister(inout out, inout cur, dst)
                LlvmObjOps.putS(" = load i64, ptr @__al_err_val\n", inout out, inout cur)
            }
        }
    }
}
