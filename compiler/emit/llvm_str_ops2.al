/// Extended pure-`al` string operations (`compiler/emit/llvm_str_ops2.al`):
/// - `\(val, fixed: N)` inline precision formatting (`@__al_interp_f64_fixed`)
/// - `+` string concatenation (`"a" + "/" + "b"`, `sub + "/bar"`, `sp1 + sp2`)
/// - `+=` on `StringBuilder` / appendable structs (`sb += "hello"`, `sb += "n=\(n)"`, `sb += sub`)
mod compiler.emit.llvm_str_ops2

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_str_ops
use compiler.emit.string_decode
use compiler.sema.symbols

pub struct LlvmStrOps2 {
    /// Appends `v` formatted with `dec` fixed decimal places (`\(val, fixed: N)`) via `@__al_interp_f64_fixed`.
    pub static fun interpAppendFixed(
        acc: LlvmVal, v: LlvmVal, dec: i32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let dv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: LlvmTy.f64())
        var ar = Span<u32>(stack: 3)
        var at = Span<u32>(stack: 3)
        ar[0] = acc.reg
        at[0] = LlvmTy.spanU8().id
        ar[1] = dv.reg
        at[1] = LlvmTy.f64().id
        ar[2] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), dec as u64).reg
        at[2] = LlvmTy.i32().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF4F, ar, at, argc: 3, returnType: LlvmTy.spanU8())
    }

    private static fun isLitNode(_ ast: Span<u32>, _ n: u32) -> bool {
        n != 0 && AstArena.nodeKind(ast, n) == AstKind.stringLiteral()
    }

    private static fun isStringOperand(_ ast: Span<u32>, _ n: u32, _ v: LlvmVal) -> bool {
        v.ty.id == 7 || (v.ty.id == 6 && LlvmStrOps2.isLitNode(ast, n))
    }

    /// Emits `expr as Type`, including `u64 <-> *T / *void` (`inttoptr` / `ptrtoint`) casts!
    pub static fun emitCast(
        val: LlvmVal, target: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let srcPtr: bool = LlvmTy.isAnyPtr(val.ty)
        let dstPtr: bool = LlvmTy.isAnyPtr(target)
        if !srcPtr && dstPtr && LlvmTy.intBits(val.ty) > 0 {
            let u64v: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64())
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = u64v.reg
            at[0] = LlvmTy.i64().id
            let p: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, ar, at, argc: 1, returnType: LlvmTy.pointerType())
            return LlvmVal(reg: p.reg, ty: target)
        }
        if srcPtr && !dstPtr && LlvmTy.intBits(target) > 0 {
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = val.reg
            at[0] = LlvmTy.pointerType().id
            let u64v: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF47, ar, at, argc: 1, returnType: LlvmTy.i64())
            return LlvmBuilder.coerce(&ir, &bst, u64v, to: target)
        }
        LlvmBuilder.coerce(&ir, &bst, val, to: target)
    }

    /// Emits `l + r` string concatenation -> heap `%al_span` (`Span<u8>`, RAII auto-freed!) when operands
    /// are string-like (`Span<u8>`, `Substring`, or string literal `Str`). Returns `voidType()` otherwise.
    pub static fun tryEmitStringConcat(
        _ ast: Span<u32>, lhsNode: u32, rhsNode: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let lStr: bool = LlvmStrOps2.isStringOperand(ast, lhsNode, l)
        let rStr: bool = LlvmStrOps2.isStringOperand(ast, rhsNode, r)
        let lSub: bool = l.ty.id == 13 && (rStr || r.ty.id == 6)
        let rSub: bool = r.ty.id == 13 && (lStr || l.ty.id == 6)
        if !(lStr || rStr || lSub || rSub) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let acc0: LlvmVal = LlvmStrOps.interpNew(&ir, &bst, &cpool)
        let acc1: LlvmVal = LlvmStrOps.interpAppendVal(acc: acc0, v: l, &ir, &bst, &cpool)
        LlvmStrOps.interpAppendVal(acc: acc1, v: r, &ir, &bst, &cpool)
    }

    private static fun hashOwnerMethod(_ ownerPrefix: u64, _ name: Str, len: usize) -> u64 {
        var h: u64 = ownerPrefix
        for i in 0..len {
            h = (h ^ (unsafe { UnsafeRawBuffer.stringByte(name, i) } as u64)) *% 1_099_511_628_211
        }
        h
    }

    /// Lowers `sb += rhs` on any mutable object local whose type defines `mutating fun append(_ bytes: Span<u8>)`
    /// or `mutating fun appendSubstring(_ s: Substring)` (e.g., `StringBuilder`!).
    /// Returns `true` if handled.
    pub static fun tryEmitBuilderPlusEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, lhs: u32, rhsNode: u32, si: LlvmVal, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        if si.ty.id != 13 || AstArena.nodeKind(ast, lhs) != AstKind.ident() {
            return false
        }
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count {
            return false
        }
        let pfx: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        let useSub: bool = v.ty.id == 13
        let mh: u64 = useSub
        ? LlvmStrOps2.hashOwnerMethod(pfx, "appendSubstring", len: 15)
        : LlvmStrOps2.hashOwnerMethod(pfx, "append", len: 6)
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: bst[25], mh)
        if symIdx == 0xFFFF_FFFF {
            return false
        }
        var argV: LlvmVal = v
        if !useSub && v.ty.id == 6 && AstArena.nodeKind(ast, rhsNode) == AstKind.stringLiteral() {
            argV = LlvmStrOps.tryEmitTypedStringLit(src, tokens, ast, syms, litNode: rhsNode, tyId: 7, &ir, &bst, &cpool)
        }
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = si.reg & 0xFFFF
        at[0] = LlvmTy.pointerType().id
        ar[1] = argV.reg
        at[1] = argV.ty.id
        let ot: u32 = Wire.calleeTag() | ((mh & Wire.calleeKeyMask()) as u32)
        let nt = ((mh >> 16) & 0xFFFF_FFFF) as u32
        let _call: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ot, nameToken: nt, ar, at, argc: 2, returnType: LlvmTy.voidType())
        true
    }
}

test "LlvmStrOps2 emitCast lowers identity and scalar/ptr conversions cleanly" {
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let v32: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 7)
    let same: LlvmVal = LlvmStrOps2.emitCast(val: v32, target: LlvmTy.i32(), &ir, &bst, &cpool)
    let wide: LlvmVal = LlvmStrOps2.emitCast(val: v32, target: LlvmTy.i64(), &ir, &bst, &cpool)
    let ptrV: LlvmVal = LlvmStrOps2.emitCast(val: wide, target: LlvmTy.pointerType(), &ir, &bst, &cpool)
    expect(same.reg == v32.reg && wide.ty.id == LlvmTy.i64().id && ptrV.ty.id == LlvmTy.pointerType().id)
    expect(bst[0] >= 1)
}
