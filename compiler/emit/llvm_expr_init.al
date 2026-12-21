/// Post-lowering facade helpers (`lowerTypedInitWithOwner`, `lowerComputedSetOnPath`, `lowerStructLiteralInit`)
/// layered cleanly ABOVE `LlvmExprLower` (`bootstrap/emit/llvm_expr_init.al`).
mod compiler.emit.llvm_expr_init

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.sema.symbols

pub struct LlvmExprInit {
    /// Lowers `base.path.name = v` / `op=` where `name` is a computed property of `base.path`'s type.
    pub static fun lowerComputedSetOnPath(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        let recvN: u32 = AstArena.nodeA(ast, lhs)
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let prefix: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: recvN, depth: 0)
        let getKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: prefix, nameToken: mtok, isStatic: false)
        let getSym: u32 = prefix != 0 ? LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: getKey) : 0xFFFF_FFFF
        if getSym == 0xFFFF_FFFF {
            return false
        }
        let setKey: u64 = LlvmComputedOps.setterKey(src, tokens, ownerPrefix: prefix, nameToken: mtok)
        let setSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], setKey)
        if setSym == 0xFFFF_FFFF {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return true
        }
        var callMeta: Span<u32> = Span<u32>(stack: 9)
        callMeta[8] = 0
        let ptr: LlvmVal = LlvmExprLower.lowerReceiverVal(src, tokens, ast, extra, syms, lvars, symbolIndex: setSym, recvN: recvN, &callMeta, &ir, &bst, &cpool)
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmComputedOps.emitGetter(&ir, &bst, &cpool, syms, sym: getSym, key: getKey, recv: ptr), v)
        LlvmComputedOps.emitSetter(&ir, &bst, &cpool, syms, setSym: setSym, setKey: setKey, ptr: ptr, v: nv)
        LlvmExprP3.writeBackMutFieldReceiver(src, tokens, ast, syms, lvars, recvN: recvN, tmpReg: callMeta[8], &ir, &bst)
        true
    }

    private static fun lowerStructLiteralInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        let isArr: bool = ik == AstKind.structLiteral()
        var tokOut: Span<u32> = Span<u32>(stack: 2)
        let symIdx: u32 = LlvmExprP2.lookupLiteralCtor(src, tokens, syms, symCount: bst[25], ownerToken: ownerToken, isArray: isArr, &tokOut)
        if symIdx == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let paramTy: LlvmTy = isArr ? LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, 0)) : LlvmTy.i64()
        let spanTy: LlvmTy = LlvmExprP1.isSpanType(paramTy.id) ? paramTy : LlvmTy.spanU64()
        let argVal: LlvmVal = isArr
        ? LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: spanTy, &ir, &bst, &cpool)
        : LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, &ir, &bst, &cpool), to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 1)
        var at: Span<u32> = Span<u32>(stack: 1)
        ar[0] = argVal.reg
        at[0] = argVal.ty.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ownerToken, nameToken: tokOut[0], ar, at, argc: 1, returnType: LlvmTy.userObject())
    }

    private static fun tryLowerStructSpecialInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let dv: LlvmVal = LlvmExprP5.lowerDotStructConstInit(src, tokens, ast, syms, initializeN: initializeN, ownerToken: ownerToken, &ir, &bst, &cpool)
        if dv.ty.id == 13 {
            return dv
        }
        if LlvmExprP5.isIntOrNegIntLiteral(ast, initializeN) || AstArena.nodeKind(ast, initializeN) == AstKind.structLiteral() {
            return LlvmExprInit.lowerStructLiteralInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ownerToken: ownerToken, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers `initializeN` while temporarily setting expected owner `bst[21] = ownerToken`.
    private static fun lowerWithExpectedOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if ownerToken == 0xFFFF_FFFF || bst.count < 22 {
            return LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        }
        let prevExp: u32 = bst[21]
        bst[21] = ownerToken
        let outV: LlvmVal = LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        bst[21] = prevExp
        outV
    }

    /// Lowers contextual `Span<T>` constructor `.(stack: N)` / `.(heap: N)` / `.(capacity: N)` / `.(mapped: N)`.
    private static fun lowerDotSpanCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argOff: usize = AstArena.nodeB(ast, initializeN) as usize
        let aw: u32 = argOff < extra.count ? extra[argOff] : 0
        let rawLbl: u32 = AstArena.nodeToken(ast, aw)
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let argExpr: u32 = AstArena.nodeA(ast, aw)
        let isHeap: bool = LlvmExprP5.isHeapSpanLabel(src, tokens, ast, labelTok: lblTok, argExpr: argExpr)
        let isMapped: bool = (lblTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[lblTok as usize], 0x64657070616D, len: 6)
        if !isHeap && !isMapped {
            if AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral() {
                if bst.count >= 32 { bst[31] = bst[31] +% 1 }
                return LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: 0)
            }
            return LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argExpr)))
        }
        let cntRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argExpr, &ir, &bst, &cpool)
        let argVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, cntRaw, to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 2)
        var at: Span<u32> = Span<u32>(stack: 2)
        ar[0] = argVal.reg
        at[0] = LlvmTy.i64().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmExprP3.synthHeapToken(isMapped: isMapped, styId: ty.id), ar, at, argc: 1, returnType: ty)
    }

    /// Lowers a typed binding initializer with optional owner-type hint (`ownerToken`).
    pub static fun lowerTypedInitWithOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if ty.id == 19 {
            let fv: LlvmVal = LlvmExprP5.lowerF64LiteralInit(ast, initializeN: initializeN, &ir, &bst)
            if fv.ty.id == 19 { return fv }
        }
        if LlvmExprP1.isSpanType(ty.id) && AstArena.nodeKind(ast, initializeN) == AstKind.call() && AstArena.nodeA(ast, initializeN) == 0 {
            return LlvmExprInit.lowerDotSpanCtor(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        }
        if ty.id == 13 && ownerToken != 0xFFFF_FFFF {
            let sv: LlvmVal = LlvmExprInit.tryLowerStructSpecialInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ownerToken: ownerToken, &ir, &bst, &cpool)
            if sv.ty.id == 13 { return sv }
        }
        LlvmExprInit.lowerWithExpectedOwner(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, ownerToken: ownerToken, &ir, &bst, &cpool)
    }
}
