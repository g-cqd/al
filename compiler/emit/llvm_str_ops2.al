/// Extended `al` string operations (`compiler/emit/llvm_str_ops2.al`):
/// - `\(val, fixed: N)` inline precision formatting (`@__al_interp_f64_fixed`)
/// - `+` string concatenation (`"a" + "/" + "b"`, `sub + "/bar"`, `sp1 + sp2`)
/// - `+=` on `String` / appendable structs (`s += "hello"`, `s += "n=\(n)"`, `s += sub`)
proven mod compiler.emit.llvm_str_ops2

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_raii
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_synth_tok
use compiler.emit.string_decode
use compiler.sema.symbols

pub struct LlvmStrOps2 {
    /// Appends `v` formatted with `dec` fixed decimal places (`\(val, fixed: N)`) via `@__al_interp_f64_fixed`.
    pub static fun interpAppendFixed(
        acc: LlvmVal, v: LlvmVal, dec: i32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let dv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: LlvmTy.f64)
        var ar = Span<u32>(stack: 3)
        var at = Span<u32>(stack: 3)
        ar[0] = acc.reg
        at[0] = LlvmTy.spanU8.id
        ar[1] = dv.reg
        at[1] = LlvmTy.f64.id
        ar[2] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, dec as u64).reg
        at[2] = LlvmTy.i32.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF4F, ar, at, argc: 3, returnType: LlvmTy.spanU8)
    }

    private static fun isLitNode(_ ast: Span<u32>, _ n: u32) -> bool {
        n != 0 && AstArena.nodeKind(ast, n) == AstKind.stringLiteral
    }

    private static fun isStringOperand(_ ast: Span<u32>, _ n: u32, _ v: LlvmVal) -> bool {
        v.ty.id == 7 || (v.ty.id == 6 && LlvmStrOps2.isLitNode(ast, n))
    }

    /// Emits `expr as Type`, including `u64 <-> *T / *void` (`inttoptr` / `ptrtoint`) casts.
    pub static fun emitCast(
        val: LlvmVal, target: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let srcPtr: bool = LlvmTy.isAnyPtr(val.ty)
        let dstPtr: bool = LlvmTy.isAnyPtr(target)
        if !srcPtr && dstPtr && LlvmTy.intBits(val.ty) > 0 {
            let u64v: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64)
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = u64v.reg
            at[0] = LlvmTy.i64.id
            let p: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, ar, at, argc: 1, returnType: LlvmTy.pointerType)
            return LlvmVal(reg: p.reg, ty: target)
        }
        if srcPtr && !dstPtr && LlvmTy.intBits(target) > 0 {
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = val.reg
            at[0] = LlvmTy.pointerType.id
            let u64v: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF47, ar, at, argc: 1, returnType: LlvmTy.i64)
            return LlvmBuilder.coerce(&ir, &bst, u64v, to: target)
        }
        LlvmBuilder.coerce(&ir, &bst, val, to: target)
    }

    /// Emits `l + r` string concatenation -> heap `%al_span` (`Span<u8>`, RAII auto-freed) when operands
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
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let acc0: LlvmVal = LlvmStrOps.interpNew(&ir, &bst, &cpool)
        let acc1: LlvmVal = LlvmStrOps.interpAppendVal(acc: acc0, v: l, &ir, &bst, &cpool)
        LlvmStrOps.interpAppendVal(acc: acc1, v: r, &ir, &bst, &cpool)
    }

    /// Lowers `s += rhs` on any mutable object local whose type defines `mutating fun appendBytes(_ bytes: Span<u8>)`,
    /// `mutating fun append(_ bytes: Span<u8>)`, or `mutating fun appendSubstring(_ s: Substring)` (e.g., `String`).
    /// Returns `true` if handled.
    pub static fun tryEmitBuilderPlusEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, lhs: u32, rhsNode: u32, si: LlvmVal, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        if si.ty.id != 13 || AstArena.nodeKind(ast, lhs) != AstKind.ident {
            return false
        }
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count {
            return false
        }
        let pfx: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        let useSub: bool = v.ty.id == 13
        var mh: u64 = useSub
            ? LlvmSynthTok.hashSuffixBytes(pfx, b"appendSubstring")
            : LlvmSynthTok.hashSuffixBytes(pfx, b"appendBytes")
        var symIdx: u32 = SemaTable.lookup(syms, symbolCount: bst[25], mh)
        if !useSub && symIdx == 0xFFFF_FFFF {
            mh = LlvmSynthTok.hashSuffixBytes(pfx, b"append")
            symIdx = SemaTable.lookup(syms, symbolCount: bst[25], mh)
        }
        if symIdx == 0xFFFF_FFFF {
            return false
        }
        var argV: LlvmVal = v
        if !useSub && v.ty.id == 6 && AstArena.nodeKind(ast, rhsNode) == AstKind.stringLiteral {
            argV = LlvmStrOps.tryEmitTypedStringLit(src, tokens, ast, syms, litNode: rhsNode, tyId: 7, &ir, &bst, &cpool)
        }
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = si.reg & 0xFFFF
        at[0] = LlvmTy.pointerType.id
        ar[1] = argV.reg
        at[1] = argV.ty.id
        let ot: u32 = Wire.calleeTag | ((mh & Wire.calleeKeyMask) as u32)
        let nt = ((mh >> 16) & 0xFFFF_FFFF) as u32
        let _call: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ot, nameToken: nt, ar, at, argc: 2, returnType: LlvmTy.voidType)
        true
    }

    private static fun makeSpanU8(ptrVal: LlvmVal, countVal: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.structNew2, LlvmTy.spanU8, dst: r, lhs: ptrVal.reg, rhs: countVal.reg, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.spanU8)
    }

    private static fun emitCStrToSpan(_ ptrV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let pU8 = LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 30))
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lLoop: u32 = LlvmBuilder.nextLabel(&bst)
        let lStep: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lLoop)
        LlvmBuilder.label(&ir, &bst, lLoop)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        let bv: LlvmVal = LlvmBuilder.loadSpan(&ir, &bst, pU8, iv)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, bv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i8, 0)), thenL: lStep, elseL: lDone)
        LlvmBuilder.label(&ir, &bst, lStep)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, iv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: iSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lLoop)
        LlvmBuilder.label(&ir, &bst, lDone)
        LlvmStrOps2.makeSpanU8(ptrVal: ptrV, countVal: LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64), &ir, &bst)
    }

    private static fun emitStringObjToSpan(_ objV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let w0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 0, fieldType: LlvmTy.i64)
        let w1: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 1, fieldType: LlvmTy.i64)
        let w2: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 2, fieldType: LlvmTy.i64)
        let isInl: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 63)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let inlLen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 56)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 127))
        let tmp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU64, count: 2)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), w0)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1), w1)
        let spSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.spanU8)
        let lInl: u32 = LlvmBuilder.nextLabel(&bst)
        let lHeap: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, isInl, thenL: lInl, elseL: lHeap)
        LlvmBuilder.label(&ir, &bst, lInl)
        LlvmBuilder.store(&ir, &bst, LlvmStrOps2.makeSpanU8(ptrVal: LlvmBuilder.spanPointer(&ir, &bst, tmp), countVal: inlLen, &ir, &bst), into: spSlot, ty: LlvmTy.spanU8)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lHeap)
        let pReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy.pointerType, dst: pReg, lhs: w0.reg, rhs: 0, aux: (7 << 8) | (LlvmTy.i64.id as u64))
        LlvmBuilder.store(&ir, &bst, LlvmStrOps2.makeSpanU8(ptrVal: LlvmVal(reg: pReg, ty: LlvmTy.pointerType), countVal: w1, &ir, &bst), into: spSlot, ty: LlvmTy.spanU8)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
        LlvmBuilder.load(&ir, &bst, spSlot, LlvmTy.spanU8)
    }

    /// Emits null-safe value-content UTF-8 equality for two `Str` (`ty.id == 6`) operands:
    /// fast-path `p1 == p2 -> true`, `p1 == 0 || p2 == 0 -> false`, otherwise `@__al_str_eq(p1, p2)` (`strcmp == 0`).
    pub static fun emitNullSafeCStrEq(
        l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let nullReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        let z64: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy.pointerType, dst: nullReg, lhs: z64.reg, rhs: 0, aux: (7 << 8) | (LlvmTy.i64.id as u64))
        let nullP = LlvmVal(reg: nullReg, ty: LlvmTy.pointerType)
        let samePtr: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, l, r)
        let lSame: u32 = LlvmBuilder.nextLabel(&bst)
        let lChkNull: u32 = LlvmBuilder.nextLabel(&bst)
        let lCmp: u32 = LlvmBuilder.nextLabel(&bst)
        let lNull: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        let resSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i1)
        LlvmBuilder.conditionBranch(&ir, &bst, samePtr, thenL: lSame, elseL: lChkNull)
        LlvmBuilder.label(&ir, &bst, lSame)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), into: resSlot, ty: LlvmTy.i1)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lChkNull)
        let anyNull: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, l, nullP), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, r, nullP))
        LlvmBuilder.conditionBranch(&ir, &bst, anyNull, thenL: lNull, elseL: lCmp)
        LlvmBuilder.label(&ir, &bst, lNull)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), into: resSlot, ty: LlvmTy.i1)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lCmp)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = l.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = r.reg
        at[1] = LlvmTy.pointerType.id
        let eqC: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF45, ar, at, argc: 2, returnType: LlvmTy.i1)
        LlvmBuilder.store(&ir, &bst, eqC, into: resSlot, ty: LlvmTy.i1)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
        let eqV: LlvmVal = LlvmBuilder.load(&ir, &bst, resSlot, LlvmTy.i1)
        negate ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, eqV, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1)) : eqV
    }

    private static fun isStringObjNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, node: u32) -> bool {
        let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: node, depth: 0)
        pref == LlvmCollections.stringPrefixHash()
    }

    private static fun isStrOperand(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, node: u32, v: LlvmVal) -> bool {
        if v.ty.id != 6 || node == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.stringLiteral { return true }
        if k == AstKind.ident { return LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, node), lvars, bst) == 0xFFFF_FFFF }
        if k == AstKind.call || k == AstKind.member || k == AstKind.ternary || k == AstKind.binary {
            return LlvmExprP2.inferStructOwner(src, tokens, ast, extra: Span<u32>(stack: 1), syms, lvars, bst, exprNode: node, depth: 0) == 0xFFFF_FFFF
        }
        false
    }

    private static fun lowerSideToTextSpan(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if val.ty.id == 7 { return val }
        if val.ty.id == 6 {
            if node != 0 && AstArena.nodeKind(ast, node) == AstKind.stringLiteral {
                let ti: u32 = AstArena.nodeToken(ast, node)
                let n: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
                return LlvmStrOps2.makeSpanU8(ptrVal: val, countVal: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, n), &ir, &bst)
            }
            return LlvmStrOps2.emitCStrToSpan(val, &ir, &bst)
        }
        if val.ty.id == 13 {
            if LlvmStrOps2.isStringObjNode(src, tokens, ast, extra, syms, lvars, bst, node: node) {
                return LlvmStrOps2.emitStringObjToSpan(val, &ir, &bst)
            }
            let addr: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, val, fieldIndex: 0, fieldType: LlvmTy.i64)
            let len: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, val, fieldIndex: 1, fieldType: LlvmTy.i64)
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = addr.reg
            at[0] = LlvmTy.i64.id
            let p: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, ar, at, argc: 1, returnType: LlvmTy.pointerType)
            return LlvmStrOps2.makeSpanU8(ptrVal: p, countVal: len, &ir, &bst)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun emitSpanBytesEq(spL: LlvmVal, spR: LlvmVal, negate: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = LlvmBuilder.spanPointer(&ir, &bst, spL).reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = LlvmBuilder.spanLength(&ir, &bst, spL).reg
        at[1] = LlvmTy.i64.id
        ar[2] = LlvmBuilder.spanPointer(&ir, &bst, spR).reg
        at[2] = LlvmTy.pointerType.id
        ar[3] = LlvmBuilder.spanLength(&ir, &bst, spR).reg
        at[3] = LlvmTy.i64.id
        let eq: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF46, ar, at, argc: 4, returnType: LlvmTy.i1)
        negate ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, eq, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1)) : eq
    }

    private static fun isCrossTextEqPair(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, lhsNode: u32, rhsNode: u32, lId: u32, rId: u32
    ) -> bool {
        if (lId == 7 && rId == 6) || (rId == 7 && lId == 6) { return true }
        if lId == 13 && (rId == 7 || rId == 6) { return LlvmStrOps2.isStringObjNode(src, tokens, ast, extra, syms, lvars, bst, node: lhsNode) }
        rId == 13 && (lId == 7 || lId == 6) && LlvmStrOps2.isStringObjNode(src, tokens, ast, extra, syms, lvars, bst, node: rhsNode)
    }

    /// Wave 71 (`t1002`) unified cross-type text equality (`Str == Str` by UTF-8 value, `String == Span<u8>`, `String == Str`,
    /// `Span<u8> == Str`, `Substring == Str`, plus `!=`, zero heap allocations). Falls back to `LlvmStrOps.tryEmitStringEq`.
    pub static fun tryEmitTextEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let lhsNode: u32 = AstArena.nodeA(ast, node)
        let rhsNode: u32 = AstArena.nodeB(ast, node)
        let negate: bool = AstArena.nodeAux(ast, node) == 49
        if l.ty.id == 6 && r.ty.id == 6 && LlvmStrOps2.isStrOperand(src, tokens, ast, syms, lvars, bst, node: lhsNode, v: l) && LlvmStrOps2.isStrOperand(src, tokens, ast, syms, lvars, bst, node: rhsNode, v: r) {
            return LlvmStrOps2.emitNullSafeCStrEq(l: l, r: r, negate: negate, &ir, &bst, &cpool)
        }
        if LlvmStrOps2.isCrossTextEqPair(src, tokens, ast, extra, syms, lvars, bst, lhsNode: lhsNode, rhsNode: rhsNode, lId: l.ty.id, rId: r.ty.id) {
            let spL: LlvmVal = LlvmStrOps2.lowerSideToTextSpan(src, tokens, ast, extra, syms, lvars, node: lhsNode, val: l, &ir, &bst, &cpool)
            let spR: LlvmVal = LlvmStrOps2.lowerSideToTextSpan(src, tokens, ast, extra, syms, lvars, node: rhsNode, val: r, &ir, &bst, &cpool)
            if spL.ty.id == 7 && spR.ty.id == 7 { return LlvmStrOps2.emitSpanBytesEq(spL: spL, spR: spR, negate: negate, &ir, &bst, &cpool) }
        }
        LlvmStrOps.tryEmitStringEq(src, tokens, ast, lhsNode: lhsNode, rhsNode: rhsNode, l: l, r: r, negate: negate, &ir, &bst, &cpool)
    }

    /// Resolves scalar optional payload type from owner token (`u*`/`usize` -> unsigned `i64`, else signed `si64`).
    pub static fun optScalarFieldTy(_ src: Span<u8>, _ tokens: Span<u64>, otok: u32) -> LlvmTy {
        if otok != 0xFFFF_FFFF && (otok as usize) < tokens.count {
            let t: u64 = tokens[otok as usize]
            if AstArena.tokenMatches(src, t, b"u64") || AstArena.tokenMatches(src, t, b"usize") || AstArena.tokenMatches(src, t, b"u32") || AstArena.tokenMatches(src, t, b"u16") || AstArena.tokenMatches(src, t, b"u8") { return LlvmTy.i64 }
        }
        LlvmTy.si64
    }

    /// Unpacks `Span<T>?` (`field 1..2`) or `Str?` (`field 1` as `ptr`) in `if let` / `guard let` bindings.
    /// Returns `true` if handled (preventing `Span<u8>?` from being misbound as scalar `i64`).
    pub static fun tryBindSpanOrStrOpt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32,
        otok: u32, optVal: LlvmVal, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return false }
        let ot: u64 = tokens[otok as usize]
        if AstArena.tokenIsWord(src, ot, 0x6E617053, len: 4) {
            var spTy: LlvmTy = LlvmTy.spanU8
            let ei: usize = (otok as usize) +% 2
            if ei < tokens.count && tokenKind(tokens[(otok as usize) +% 1]) == 45 {
                let et: u64 = tokens[ei]
                if AstArena.tokenMatches(src, et, b"i64") || AstArena.tokenMatches(src, et, b"u64") || AstArena.tokenMatches(src, et, b"usize") { spTy = LlvmTy.spanU64 }
                else if AstArena.tokenMatches(src, et, b"u32") || AstArena.tokenMatches(src, et, b"i32") { spTy = LlvmTy.spanU32 }
            }
            let spV: LlvmVal = LlvmObjOps.objectGetRange(&ir, &bst, optVal, fieldIndex: 1, width: 2, fieldType: spTy)
            LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, node), spV, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
            return true
        }
        if AstArena.tokenMatches(src, ot, b"Str") {
            let pV: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, optVal, fieldIndex: 1, fieldType: LlvmTy.pointerType)
            LlvmObjOps.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, node), pV, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
            return true
        }
        false
    }

    /// Synthetic owner sentinel indicating a `String` scrutinee in `switch` (handles cross-module `String` values).
    pub static fun synthStringOwner() -> u32 { 0xFFFF_FF65 }

    private static fun isStringScrutOwner(_ src: Span<u8>, _ tokens: Span<u64>, scrutOwner: u32) -> bool {
        scrutOwner == LlvmStrOps2.synthStringOwner()
            || (scrutOwner != 0xFFFF_FFFF && SemaTable.ownerPrefixHash(src, tokens, ownerToken: scrutOwner) == LlvmCollections.stringPrefixHash())
    }

    private static fun patIsTextNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, patN: u32, pv: LlvmVal) -> bool {
        (patN != 0 && AstArena.nodeKind(ast, patN) == AstKind.stringLiteral) || pv.ty.id == 7
            || (pv.ty.id == 13 && LlvmStrOps2.isStringObjNode(src, tokens, ast, extra, syms, lvars, bst, node: patN))
    }

    private static fun scrutToTextSpan(scrut: LlvmVal, isStrObj: bool, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if isStrObj { return LlvmStrOps2.emitStringObjToSpan(scrut, &ir, &bst) }
        scrut.ty.id == 7 ? scrut : LlvmStrOps2.emitCStrToSpan(scrut, &ir, &bst)
    }

    private static fun isSpanSwitchPair(scrutTyId: u32, pvTyId: u32, scrutStrObj: bool, patText: bool) -> bool {
        (scrutTyId == 7 || scrutStrObj || (scrutTyId == 6 && patText)) && (pvTyId == 6 || pvTyId == 7 || pvTyId == 13)
    }

    /// Unified `switch` arm equality (`swInfo = [scrutOwner, patN]`) supporting `Str`, `Span<u8>`, `String`
    /// (SSO & heap), and `Substring` scrutinees against string/slice patterns (0 heap allocs), falling back to
    /// `LlvmStrOps.emitSwitchArmEq` for integers/enums.
    pub static fun emitSwitchTextEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, scrut: LlvmVal, pv: LlvmVal, _ swInfo: Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let patN: u32 = swInfo[1]
        let patText: bool = LlvmStrOps2.patIsTextNode(src, tokens, ast, extra, syms, lvars, bst, patN: patN, pv: pv)
        let scrutStrObj: bool = scrut.ty.id == 13 && LlvmStrOps2.isStringScrutOwner(src, tokens, scrutOwner: swInfo[0])
        if scrut.ty.id == 6 && pv.ty.id == 6 && (patText || LlvmStrOps2.isStrOperand(src, tokens, ast, syms, lvars, bst, node: patN, v: pv)) {
            return LlvmStrOps2.emitNullSafeCStrEq(l: scrut, r: pv, negate: false, &ir, &bst, &cpool)
        }
        if LlvmStrOps2.isSpanSwitchPair(scrutTyId: scrut.ty.id, pvTyId: pv.ty.id, scrutStrObj: scrutStrObj, patText: patText) {
            let spL: LlvmVal = LlvmStrOps2.scrutToTextSpan(scrut: scrut, isStrObj: scrutStrObj, &ir, &bst)
            let spR: LlvmVal = LlvmStrOps2.lowerSideToTextSpan(src, tokens, ast, extra, syms, lvars, node: patN, val: pv, &ir, &bst, &cpool)
            if spL.ty.id == 7 && spR.ty.id == 7 { return LlvmStrOps2.emitSpanBytesEq(spL: spL, spR: spR, negate: false, &ir, &bst, &cpool) }
        }
        LlvmStrOps.emitSwitchArmEq(src, tokens, ast, scrut: scrut, patN: patN, pv: pv, &ir, &bst, &cpool)
    }

    /// Converts an interpolated `%al_span` (`Span<u8>`) into an owned `String` (constructing via `String()` + `String.appendBytes`
    /// and freeing the temporary interp heap buffer immediately when `LlvmRaii.takeSpanAlloc(&bst) == 1` -> `0` leaks!).
    pub static fun spanToOwnedString(sp: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let allocTag: u32 = LlvmRaii.takeSpanAlloc(&bst)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        let sSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        let emptyStr: LlvmVal = LlvmCollections.callHash(0x981E_7F11_F3C9_407F, ar, at, argc: 0, retTy: LlvmTy.userObject, &ir, &bst, &cpool)
        LlvmBuilder.store(&ir, &bst, emptyStr, into: sSlot, ty: LlvmTy.userObject)
        ar[0] = sSlot.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = sp.reg
        at[1] = LlvmTy.spanU8.id
        let _ap: LlvmVal = LlvmCollections.callHash(0x13CA_7CE7_D1D7_F1AD, ar, at, argc: 2, retTy: LlvmTy.voidType, &ir, &bst, &cpool)
        if allocTag == 1 {
            ar[0] = sp.reg
            at[0] = LlvmTy.spanU8.id
            let _fr: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF60, ar, at, argc: 1, returnType: LlvmTy.voidType)
        }
        LlvmBuilder.load(&ir, &bst, sSlot, LlvmTy.userObject)
    }
}

test "LlvmStrOps2 emitCast lowers identity and scalar/ptr conversions cleanly" {
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let v32: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, 7)
    let same: LlvmVal = LlvmStrOps2.emitCast(val: v32, target: LlvmTy.i32, &ir, &bst, &cpool)
    let wide: LlvmVal = LlvmStrOps2.emitCast(val: v32, target: LlvmTy.i64, &ir, &bst, &cpool)
    let ptrV: LlvmVal = LlvmStrOps2.emitCast(val: wide, target: LlvmTy.pointerType, &ir, &bst, &cpool)
    expect(same.reg == v32.reg && wide.ty.id == LlvmTy.i64.id && ptrV.ty.id == LlvmTy.pointerType.id)
    expect(bst[0] >= 1)
}
