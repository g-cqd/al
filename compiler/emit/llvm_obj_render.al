/// Stack `Span<T>` / `OutputSpan<T>` & Destructuring Lowering Helpers (Wave 44 `t808`).
///
/// Legacy text-LLVM function/instruction rendering was retired when `al emit-llvm` unified onto
/// `DriverEmitLlvm` (`LLVMPrintModuleToString`); only strongly-typed binary-IR lowerers remain here.
proven mod compiler.emit.llvm_obj_render

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.parser.cursor

/// Pure, strongly-typed `Span<T>`, `OutputSpan<T>`, and destructuring statement lowerers.
pub struct LlvmObjRender {
    pub static fun isSpan64Elem(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x343675, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x657A697375, len: 5)
    }

    pub static fun isSpan32Elem(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x323375, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x323369, len: 3)
    }

    private static fun spanCtorSmallTypeId(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x363175, len: 3) {
            return 41
        }
        if AstArena.tokenIsWord(src, tok, 0x363169, len: 3) {
            return 42
        }
        if AstArena.tokenIsWord(src, tok, 0x3869, len: 2) {
            return 43
        }
        let off: usize = tokenOffset(tok)
        (off < src.count && src[off] >= 65 && src[off] <= 90) ? 27 : 7
    }

    pub static fun spanCtorTypeId(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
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
        if AstArena.tokenIsWord(src, tok, 0x323369, len: 3) {
            return 25
        }
        if AstArena.tokenIsWord(src, tok, 0x343669, len: 3) {
            return 26
        }
        if LlvmObjRender.isSpan64Elem(src, tok) {
            return 9
        }
        if LlvmObjRender.isSpan32Elem(src, tok) {
            return 8
        }
        LlvmObjRender.spanCtorSmallTypeId(src, tok)
    }

    /// Lowers `OutputRawSpan(stack: N)` (packed `[N x i8]`) and `OutputSpan<T>(stack: N)` (`[N x i64]`)
    /// to an uninitialized stack alloca wrapped safely inside `(dataPtr, totalCapacity: N, writtenCount: 0)` with ZERO `_bzero`.
    pub static fun tryLowerOutputSpanStack(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        nameToken: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if (nameToken as usize) >= tokens.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let nt: u64 = tokens[nameToken as usize]
        let isRawBytes: bool = AstArena.tokenMatches(src, nt, b"OutputRawSpan")
        if !isRawBytes && !AstArena.tokenMatches(src, nt, b"OutputSpan") { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let argOff = AstArena.nodeB(ast, node) as usize
        if AstArena.nodeAux(ast, node) != 1 || argOff >= extra.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let aw: u32 = extra[argOff]
        let rawLbl: u32 = AstArena.nodeToken(ast, aw)
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        if (lblTok as usize) >= tokens.count || !AstArena.tokenMatches(src, tokens[lblTok as usize], b"stack") { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let argExpr: u32 = AstArena.nodeA(ast, aw)
        if AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonConstStackSpan(), tok: AstArena.nodeToken(ast, argExpr))
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        let sty = LlvmTy.fromIdentifier(isRawBytes ? 7 : 9)
        let rawCnt: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argExpr))
        let rawSp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: sty, count: rawCnt | 0x8000_0000_0000_0000)
        let ptrV: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, rawSp)
        let o0: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        let o1: LlvmVal = LlvmObjOps.objectSetRange(&ir, &bst, o0, fieldIndex: 0, width: 1, ptrV)
        let o2: LlvmVal = LlvmObjOps.objectSetRange(&ir, &bst, o1, fieldIndex: 1, width: 1, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, rawCnt))
        LlvmObjOps.objectSetRange(&ir, &bst, o2, fieldIndex: 2, width: 1, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
    }

    /// Lowers `Span<T>(capacity: N)` to a zero-initialized stack-backed `%al_span`.
    pub static fun lowerSpanCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let etok: u32 = AstArena.nodeToken(ast, node)
        let argumentOffset = AstArena.nodeB(ast, node) as usize
        let sty = LlvmTy.fromIdentifier(LlvmObjRender.spanCtorTypeId(src, tokens, etok: etok))
        let argumentE: u32 = argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0
        if AstArena.nodeKind(ast, argumentE) != AstKind.intLiteral {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonConstStackSpan(), tok: AstArena.nodeToken(ast, argumentE))
            return LlvmBuilder.stackSpan(&ir, &bst, spanType: sty, count: 0)
        }
        LlvmBuilder.stackSpan(&ir, &bst, spanType: sty, count: LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argumentE)))
    }

    /// Lowers `let [a, b, ...rest] = sp` partial iterable decomposition into SSA element loads + zero-copy sub-span.
    pub static fun lowerDecompStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ sp: LlvmVal, _ node: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let aux: u32 = AstArena.nodeAux(ast, node)
        let pcnt = (aux & 0xFF) as usize
        let hasRest: bool = ((aux >> 8) & 1) != 0
        let isVar: bool = ((aux >> 9) & 1) != 0
        let off = AstArena.nodeB(ast, node) as usize
        if sp.ty.id == 13 {
            let lim: usize = pcnt < 8 ? pcnt : 8
            for i in 0..lim {
                if off +% i < extra.count {
                    let ev: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, sp, fieldIndex: i as u32, fieldType: LlvmTy.i64)
                    if isVar {
                        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
                        LlvmObjOps.lvarBindOwner(src, tokens, extra[off +% i], slot, LlvmTy.i64, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
                        LlvmBuilder.store(&ir, &bst, ev, into: slot, ty: LlvmTy.i64)
                    } else {
                        LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% i], ev, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
                    }
                }
            }
            return
        }
        for i in 0..pcnt {
            if off +% i < extra.count {
                let ev: LlvmVal = LlvmBuilder.loadSpan(&ir, &bst, sp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, i as u64))
                LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% i], ev, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
            }
        }
        if hasRest && off +% pcnt < extra.count {
            let lo: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, pcnt as u64)
            let nlen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, LlvmBuilder.spanLength(&ir, &bst, sp), lo)
            let sub: LlvmVal = LlvmObjOps.spanSlice(&ir, &bst, sp, lo: lo, newLength: nlen)
            LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% pcnt], sub, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
        }
    }
}
