/// Pure-`al` string equality (`==`/`!=`), string `switch`, and implicit `"..."` -> `Substring` lowering (`compiler/emit/llvm_str_ops.al`).
///
/// Works uniformly across all 3 string representations in `al`:
/// - `Str` (`ty.id == 6`, NUL-terminated `ptr`)
/// - `Span<u8>` (`ty.id == 7`, `%al_span { ptr, i64 }`)
/// - `Substring` (`ty.id == 13`, `%al_obj` `{ address: u64, count: usize }`, identified by owner name `"Substring"`)
mod compiler.emit.llvm_str_ops

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.string_decode
use compiler.parser.cursor

pub struct LlvmStrOps {
    /// Returns `true` iff `tok` is the 9-byte type name `"Substring"`.
    pub static fun isSubstringToken(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        if tok == 0xFFFF_FFFF || (tok as usize) >= tokens.count {
            return false
        }
        let t: u64 = tokens[tok as usize]
        if tokenLength(t) != 9 {
            return false
        }
        let off: usize = tokenOffset(t)
        if off +% 9 > src.count {
            return false
        }
        var lo: u64 = 0
        for i in 0..8 {
            lo = lo | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        lo == 0x6E69727473627553 && src[off +% 8] == 103
    }

    /// Lowers a string literal directly to `Span<u8>` (`tyId == 7`) or `Substring` (`tyId == 13 && bst[21] == Substring`).
    pub static fun tryEmitTypedStringLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, litNode: u32, tyId: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if tyId == 7 {
            let sid: u32 = bst.count >= 27 ? bst[26] : 0
            if bst.count >= 27 { bst[26] = sid +% 1 }
            let ti: u32 = AstArena.nodeToken(ast, litNode)
            let len: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
            return LlvmObjOps.stringSpanConst(&ir, &bst, stringToken: ti, stringIdentifier: sid, count: len)
        }
        if tyId == 13 && bst.count >= 22 && LlvmStrOps.isSubstringToken(src, tokens, tok: bst[21]) {
            return LlvmStrOps.emitSubstringLit(src, tokens, ast, litNode: litNode, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Emits a `Substring` (`%al_obj { ptr_u64, decoded_len }`) directly from a string literal AST node!
    pub static fun emitSubstringLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, litNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 {
            bst[26] = sid +% 1
        }
        let ti: u32 = AstArena.nodeToken(ast, litNode)
        let len: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
        let sp: LlvmVal = LlvmBuilder.stringConst(&ir, &bst, stringToken: ti, stringIdentifier: sid)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = sp.reg
        at[0] = LlvmTy.pointerType().id
        let addrU64: LlvmVal = len == 0
        ? LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
        : LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF47, ar, at, argc: 1, returnType: LlvmTy.i64())
        let z: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
        let o1: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, value: addrU64)
        LlvmObjOps.objectSet(&ir, &bst, o1, fieldIndex: 1, value: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), len))
    }

    /// Extracts `(ptr: ptr, len: i64)` from a string-like operand (`Span<u8>`, `Substring`, or string-literal `Str`)
    /// into `out[0] = ptr.reg`, `out[1] = len.reg`. Returns `true` if operand is byte-counted (not raw C `Str`).
    private static fun extractPtrLen(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, val: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        out: inout Span<u32>
    ) -> bool {
        if val.ty.id == 7 {
            let p: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, val)
            let n: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, val)
            out[0] = p.reg
            out[1] = n.reg
            return true
        }
        if val.ty.id == 13 {
            let addr: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, val, fieldIndex: 0, fieldType: LlvmTy.i64())
            let len: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, val, fieldIndex: 1, fieldType: LlvmTy.i64())
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = addr.reg
            at[0] = LlvmTy.i64().id
            let p: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, ar, at, argc: 1, returnType: LlvmTy.pointerType())
            out[0] = p.reg
            out[1] = len.reg
            return true
        }
        if val.ty.id == 6 && node != 0 && AstArena.nodeKind(ast, node) == AstKind.stringLiteral() {
            let ti: u32 = AstArena.nodeToken(ast, node)
            let len: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
            let lv: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), len)
            out[0] = val.reg
            out[1] = lv.reg
            return true
        }
        false
    }

    private static fun isStringCmpOp(_ op: u32) -> bool {
        op == 48 || op == 49
    }

    private static fun callStrEq(
        l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = l.reg
        at[0] = LlvmTy.pointerType().id
        ar[1] = r.reg
        at[1] = LlvmTy.pointerType().id
        let eq: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF45, ar, at, argc: 2, returnType: LlvmTy.i1())
        negate ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), eq, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1)) : eq
    }

    private static fun callBytesEq(
        _ lp: Span<u32>, _ rp: Span<u32>, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = lp[0]
        at[0] = LlvmTy.pointerType().id
        ar[1] = lp[1]
        at[1] = LlvmTy.i64().id
        ar[2] = rp[0]
        at[2] = LlvmTy.pointerType().id
        ar[3] = rp[1]
        at[3] = LlvmTy.i64().id
        let eq: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF46, ar, at, argc: 4, returnType: LlvmTy.i1())
        negate ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), eq, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1)) : eq
    }

    private static fun isByteCountedPair(_ lId: u32, _ rId: u32) -> bool {
        lId == 7 || rId == 7 || (lId == 13 && rId == 6) || (rId == 13 && lId == 6)
    }

    private static fun isLitNode(_ ast: Span<u32>, _ node: u32) -> bool {
        node != 0 && AstArena.nodeKind(ast, node) == AstKind.stringLiteral()
    }

    /// Emits `a == b` (or `a != b` when `negate == true`) for `Span<u8>`, `Substring`, or `Str` operands.
    /// Returns `LlvmTy.voidType()` when operands are not a string equality comparison.
    pub static fun tryEmitStringEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        lhsNode: u32, rhsNode: u32, l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if l.ty.id == 6 && r.ty.id == 6 && (LlvmStrOps.isLitNode(ast, lhsNode) || LlvmStrOps.isLitNode(ast, rhsNode)) {
            return LlvmStrOps.callStrEq(l: l, r: r, negate: negate, &ir, &bst, &cpool)
        }
        if !LlvmStrOps.isByteCountedPair(l.ty.id, r.ty.id) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        var lp = Span<u32>(stack: 2)
        var rp = Span<u32>(stack: 2)
        if !LlvmStrOps.extractPtrLen(src, tokens, ast, node: lhsNode, val: l, &ir, &bst, &cpool, &lp) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        if !LlvmStrOps.extractPtrLen(src, tokens, ast, node: rhsNode, val: r, &ir, &bst, &cpool, &rp) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        LlvmStrOps.callBytesEq(lp, rp, negate: negate, &ir, &bst, &cpool)
    }

    /// Emits `Substring == Substring` (both `ty.id == 13` with owner `"Substring"`) via `__al_bytes_eq`.
    pub static fun emitSubstringPairEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var lp = Span<u32>(stack: 2)
        var rp = Span<u32>(stack: 2)
        let _ok1: bool = LlvmStrOps.extractPtrLen(src, tokens, ast, node: 0, val: l, &ir, &bst, &cpool, &lp)
        let _ok2: bool = LlvmStrOps.extractPtrLen(src, tokens, ast, node: 0, val: r, &ir, &bst, &cpool, &rp)
        LlvmStrOps.callBytesEq(lp, rp, negate: negate, &ir, &bst, &cpool)
    }

    /// Emits equality for a `switch` arm matching `scrut` against pattern `patN` (`pv`), handling string patterns
    /// (`Str`, `Span<u8>`, `Substring`) seamlessly alongside integer/enum patterns!
    pub static fun emitSwitchArmEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        scrut: LlvmVal, patN: u32, pv: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if patN != 0 && AstArena.nodeKind(ast, patN) == AstKind.stringLiteral() {
            let strEq: LlvmVal = LlvmStrOps.tryEmitStringEq(src, tokens, ast, lhsNode: 0, rhsNode: patN, l: scrut, r: pv, negate: false, &ir, &bst, &cpool)
            if strEq.ty.id != 0 {
                return strEq
            }
        }
        let scrutTag: LlvmVal = scrut.ty.id == 13
        ? LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, scrut, fieldIndex: 0, fieldType: LlvmTy.i64()), to: LlvmTy.i32())
        : scrut
        LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals(), scrutTag, pv)
    }
}
