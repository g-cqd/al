/// Core AST-to-LLVM-IR Expression Lowering Dispatcher (`proven`).
///
/// Lowers atoms, binary and short-circuit expressions, ternaries, member access, indexing,
/// slicing, tuples, and direct/indirect calls. Specialized struct constructors, instance-dispatch
/// intrinsics, builtin static calls, and string interpolation live in `compiler.emit.llvm_lower_call`.
proven mod compiler.emit.llvm_lower_expr

use compiler.ast.arena
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_emit
use compiler.emit.llvm_expr_emit2
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_pco_monoid
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_simd_ops
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_wide128
use compiler.emit.string_decode
use compiler.sema.symbols
use compiler.verify.target_facts

/// Core recursive AST expression lowerer for LLVM IR generation.
pub struct LlvmExprLower {
    /// Delegates nested field assignment lowering to `LlvmExprP5`.
    pub static fun lowerNestedFieldAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        LlvmExprP5.lowerNestedFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst)
    }

    /// Delegates stack-slot local binding to `LlvmExprP1`.
    pub static fun lvarBind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP1.lvarBind(src, tokens, nameToken, slot: slot, valueType: valueType, &lvars, &bst) }

    /// Delegates SSA local binding to `LlvmExprP1`.
    pub static fun lvarBindSSA(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP1.lvarBindSSA(src, tokens, nameToken, val: val, &lvars, &bst) }

    /// Delegates local variable lookup to `LlvmExprP1`.
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal { LlvmExprP1.lvarFind(src, tokens, nameToken, lvars, bst) }

    private static fun evalPackedList(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ cfg: Span<usize>, outPacked: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> usize {
        var n: usize = 0
        for i in 0..cfg[1] {
            if cfg[0] +% i >= extra.count || n >= cfg[2] {
                continue
            }
            let en: u32 = cfg[3] != 0 ? AstArena.nodeA(ast, extra[cfg[0] +% i]) : extra[cfg[0] +% i]
            let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, en, &ir, &bst, &cpool)
            outPacked[n] = v.reg
            outPacked[cfg[2] +% n] = v.ty.id
            n +%= 1
        }
        n
    }

    /// Evaluates up to `maxN` raw call arguments into packed `[regs | types]` slots.
    pub static fun evalRawArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, maxN: usize, outPacked: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> usize {
        let cnt = AstArena.nodeAux(ast, node) as usize
        var cfg = Span<usize>(stack: 4)
        LlvmStrOps.packEvalCfg(off: AstArena.nodeB(ast, node) as usize, cnt: cnt <= maxN ? cnt : maxN, maxN: 4, unwrap: 1, &cfg)
        LlvmExprLower.evalPackedList(src, tokens, ast, extra, syms, lvars, cfg, &outPacked, &ir, &bst, &cpool)
    }

    /// Evaluates the `idx`-th argument wrapper at `extra[argOff + idx]`.
    pub static fun evalArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, argOff: usize, idx: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let wn: u32 = argOff +% idx < extra.count ? AstArena.nodeA(ast, extra[argOff +% idx]) : 0
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, wn, &ir, &bst, &cpool)
    }

    private static fun lowerShortCircuit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, isAnd: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var meta = Span<u32>(stack: 3)
        let rawL: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
        if rawL.ty.id != 1 { LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonBoolLogicOp(), tok: AstArena.nodeToken(ast, node)) }
        LlvmExprEmit2.beginShortCircuit(rawL: rawL, isAnd: isAnd, &ir, &bst, &meta)
        let rawR: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)
        if rawR.ty.id != 1 { LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonBoolLogicOp(), tok: AstArena.nodeToken(ast, node)) }
        LlvmExprEmit2.endShortCircuit(rawR: rawR, isAnd: isAnd, meta, &ir, &bst)
    }

    private static fun lowerTernaryBranch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, branchN: u32, tyId: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let bk: u32 = AstArena.nodeKind(ast, branchN)
        if tyId != 0 && bk == 37 { return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: branchN, tyId: tyId, &ir, &bst, &cpool) }
        if bk == AstKind.structLiteral { return LlvmExprInit.lowerTernaryStructLit(src, tokens, ast, extra, syms, lvars, branchN: branchN, tyId: tyId, &ir, &bst, &cpool) }
        if tyId != 0 && bk == AstKind.stringLiteral {
            let ti: u32 = AstArena.nodeToken(ast, branchN)
            if (ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]) {
                let sp: LlvmVal = LlvmCallLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool)
                return (tyId == 13 && bst.count >= 22 && LlvmStrOps.isSubstringToken(src, tokens, tok: bst[21])) ? LlvmStrOps.spanToSubstring(sp: sp, &ir, &bst, &cpool) : sp
            }
            return LlvmStrOps.tryEmitTypedStringLitOrDefault(src, tokens, ast, syms, litNode: branchN, tyId: tyId, &ir, &bst, &cpool)
        }
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, branchN, &ir, &bst, &cpool)
    }

    /// Lowers a ternary expression (`cond ? thenExpr : elseExpr`) with optional contextual span/string type `tyId`.
    pub static fun lowerTernaryTypedSpan(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, tyId: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let pair = AstArena.nodeB(ast, node) as usize
        var labels = Span<u32>(stack: 2)
        let condV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
        let thenL: u32 = LlvmExprEmit2.beginTernary(c: condV, &ir, &bst, &labels)
        let thenN: u32 = pair < extra.count ? extra[pair] : 0
        let elseN: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let effTy: u32 = LlvmTextOpt.inferTernaryTyId(src, tokens, ast, lvars, bst, thenN: thenN, elseN: elseN, tyId: tyId)
        let t: LlvmVal = LlvmExprLower.lowerTernaryBranch(src, tokens, ast, extra, syms, lvars, branchN: thenN, tyId: effTy, &ir, &bst, &cpool)
        let predT: u32 = bst.count >= 30 ? bst[29] : thenL
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[0])
        let eTy: u32 = effTy != 0 ? effTy : ((LlvmTy.isSpan(t.ty) || t.ty.id == 13) ? t.ty.id : 0)
        let eRaw: LlvmVal = LlvmExprLower.lowerTernaryBranch(src, tokens, ast, extra, syms, lvars, branchN: elseN, tyId: eTy, &ir, &bst, &cpool)
        LlvmExprEmit2.endTernary(t: t, predT: predT, eRaw: eRaw, labels, &ir, &bst)
    }

    private static fun lowerMember(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tv: LlvmVal = LlvmExprP1.lowerTargetMember(src, tokens, ast, node: node, &ir, &bst)
        if tv.ty.id != 0 {
            return tv
        }
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mtok: u32 = AstArena.nodeToken(ast, node)
        if baseN == 0 {
            return LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: mtok, &ir, &bst, &cpool)
        }
        if AstArena.nodeKind(ast, baseN) == AstKind.stringLiteral && (mtok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[mtok as usize], b"utf8") {
            let ti: u32 = AstArena.nodeToken(ast, baseN)
            return ((ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]))
            ? LlvmCallLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool)
            : LlvmExprEmit2.emitStringSpanLit(src, tokens, ast, initializeN: baseN, &ir, &bst)
        }
        let btok: u32 = LlvmExprP1.resolveSelfType(src, tokens, bst, tok: AstArena.nodeToken(ast, baseN))
        let stv: LlvmVal = LlvmExprEmit.tryLowerStaticMember(src, tokens, ast, syms, symbolCount: symbolCount, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst, &cpool)
        if stv.ty.id != 0 {
            return stv
        }
        let locF: LlvmVal = LlvmExprP2.tryLowerLocalObjScalarField(src, tokens, ast, syms, symbolCount: symbolCount, lvars, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
        if locF.ty.id != 0 {
            return locF
        }
        let base: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, baseN, &ir, &bst, &cpool)
        let computed: LlvmVal = LlvmExprP1.tryLowerComputedGet(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, mtok: mtok, &ir, &bst, &cpool)
        computed.ty.id != 0 ? computed : LlvmExprP1.lowerMemberValue(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
    }

    private static fun lowerSpecialCallArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, argNode: u32, pty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, argNode)
        if ik == AstKind.stringLiteral && pty.id == 7 {
            return LlvmStrOps.tryEmitTypedStringLitOrDefault(src, tokens, ast, syms, litNode: argNode, tyId: 7, &ir, &bst, &cpool)
        }
        if ik == 37 && (LlvmExprP1.isSpanType(pty.id) || pty.id == 13) { return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: argNode, tyId: pty.id, &ir, &bst, &cpool) }
        if ik == AstKind.structLiteral {
            return LlvmExprInit.evalSpanLiteralList(src, tokens, ast, extra, syms, lvars, initializeN: argNode, ty: pty, &ir, &bst, &cpool)
        }
        var sm = Span<u32>(stack: 3)
        let sv: LlvmVal = LlvmExprEmit2.checkDotSpanCtor(src, tokens, ast, extra, initializeN: argNode, ty: pty, &sm, &ir, &bst)
        if sm[0] == 0 {
            return sv
        }
        let cntRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool)
        LlvmExprEmit2.finishDotSpanHeap(ty: pty, isMapped: sm[1] != 0, cntRaw: cntRaw, &ir, &bst, &cpool)
    }

    private static fun lowerCallArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, argWrap: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var preK = Span<u32>(stack: 2)
        let preV: LlvmVal = LlvmExprEmit2.preCheckCallArg(src, tokens, ast, syms, lvars, &callMeta, argWrap: argWrap, &preK, &ir, &bst)
        if preK[0] == 1 {
            return preV
        }
        let argNode: u32 = AstArena.nodeA(ast, argWrap)
        if preK[0] == 2 {
            return LlvmExprLower.lowerSpecialCallArg(src, tokens, ast, extra, syms, lvars, argNode: argNode, pty: LlvmTy.fromIdentifier(preK[1]), &ir, &bst, &cpool)
        }
        if preK[1] == 13 && AstArena.nodeKind(ast, argNode) == AstKind.stringLiteral {
            let ti: u32 = AstArena.nodeToken(ast, argNode)
            if (ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]) {
                let sp: LlvmVal = LlvmCallLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool)
                return LlvmStrOps.spanToSubstring(sp: sp, &ir, &bst, &cpool)
            }
            let cs: LlvmVal = LlvmStrOps.tryLowerCrossModuleStringArg(src, tokens, ast, syms, symIdx: callMeta[0], argIdx: callMeta[3] as usize, argNode: argNode, &ir, &bst, &cpool)
            if cs.ty.id == 13 {
                return cs
            }
        }
        var savedArgO = Span<u32>(stack: 3)
        LlvmExprEmit2.pushCallArgOwner(syms, symIdx: callMeta[0], argIdx: callMeta[3] as usize, &savedArgO, &bst)
        let rawV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argNode, &ir, &bst, &cpool)
        LlvmExprP5.restoreBinaryPeerOwner(savedArgO, &bst)
        let target: LlvmTy = LlvmExprP4.expectedArgumentType(src, tokens, syms, symbolIndex: callMeta[0], rtKind: callMeta[1], mtok: callMeta[2], argumentIndex: callMeta[3] as usize, fallbackIdentifier: rawV.ty.id)
        LlvmExprP4.coerceCallArgVal(exp: LlvmTy.fromIdentifier(preK[1]), target: target, rawV: rawV, isMutArg: (AstArena.nodeAux(ast, argWrap) & 1) != 0, &ir, &bst, &cpool)
    }

    /// Lowers a method call receiver (`self`) by pointer or value according to `symbolIndex`'s ABI.
    pub static fun lowerReceiverVal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, symbolIndex: u32, recvN: u32, callMeta: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let wantPtr: bool = LlvmExprP2.isMemberReceiverPtr(syms, symbolIndex: symbolIndex)
        if wantPtr && AstArena.nodeKind(ast, recvN) == AstKind.ident {
            let lv: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst)
            if lv.ty.id == 6 || (lv.reg & 0xFFFF_0000) == 0 {
                return LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.pointerType)
            }
        }
        let raw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, &ir, &bst, &cpool)
        if wantPtr && raw.ty.id != 6 {
            let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
            LlvmBuilder.store(&ir, &bst, raw, into: tmp, ty: LlvmTy.userObject)
            if callMeta.count >= 9 && SemaTable.symbolMutatesReceiver(syms, symbolIndex) {
                callMeta[8] = tmp.reg
            }
            return tmp
        }
        (!wantPtr && raw.ty.id == 6) ? LlvmBuilder.load(&ir, &bst, raw, LlvmTy.userObject) : raw
    }

    /// Evaluates and coerces call arguments (filling default parameters when needed) into `(ar, at)`.
    pub static fun collectCallArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>,
        ar: inout Span<u32>, at: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> usize {
        let node: u32 = callMeta[5]
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP4.checkArityForDefaults(ast, syms, &callMeta, &bst) {
            let fullP = callMeta[6] as usize
            let ntMask: u32 = SemaTable.symbolNonTrailingDefaultMask(syms, callMeta[0])
            var idxPack = Span<usize>(stack: 3)
            idxPack[0] = callMeta[4] as usize
            idxPack[1] = 0
            idxPack[2] = 0
            while idxPack[0] < fullP && idxPack[0] < ar.count limit 24 {
                if !LlvmExprEmit2.tryFillDefaultOrMissing(src, tokens, ast, extra, syms, callMeta, idxPack, &ar, &at, &ir, &bst, &cpool) {
                    callMeta[3] = idxPack[0] as u32
                    let cv: LlvmVal = LlvmExprLower.lowerCallArg(src, tokens, ast, extra, syms, lvars, &callMeta, argWrap: extra[argOff +% idxPack[1]], &ir, &bst, &cpool)
                    ar[idxPack[0]] = cv.reg
                    at[idxPack[0]] = cv.ty.id
                    idxPack[1] +%= 1
                }
                idxPack[2] = idxPack[2] +% ((ntMask >> (idxPack[0] as u32)) & 1) as usize
                idxPack[0] +%= 1
            }
            if idxPack[1] != argc {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: AstArena.nodeToken(ast, callMeta[5]))
            }
            return idxPack[0]
        }
        if SemaTable.symbolIsComputedAccessor(syms, callMeta[0]) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.callComputedAccessor(), tok: AstArena.nodeToken(ast, callMeta[5]))
        }
        var nArgs = callMeta[4] as usize
        for i in 0..argc {
            if argOff +% i >= extra.count || nArgs >= ar.count {
                continue
            }
            callMeta[3] = nArgs as u32
            let cv: LlvmVal = LlvmExprLower.lowerCallArg(src, tokens, ast, extra, syms, lvars, &callMeta, argWrap: extra[argOff +% i], &ir, &bst, &cpool)
            ar[nArgs] = cv.reg
            at[nArgs] = cv.ty.id
            nArgs +%= 1
        }
        nArgs
    }

    private static fun tryLowerTheoryBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, op: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if op == 68 {
            return LlvmPcoMonoid.tryLowerAsciiBitsetFromLvar(src, tokens, ast, lvars, node: node, &ir, &bst)
        }
        var xNode = Span<u32>(stack: 1)
        let hm: u32 = (op == 48 || op == 49) ? LlvmPcoMonoid.matchHenselDivisible(src, tokens, ast, node: node, bst, &xNode) : 0
        if hm != 0 {
            let xv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, xNode[0], &ir, &bst, &cpool)
            if xv.ty.id == 5 {
                return LlvmPcoMonoid.emitHenselDivCheck(xVal: xv, mode: hm, &ir, &bst)
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun lowerNilCoalesce(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let lhs: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
        if lhs.ty.id != 13 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonOptionalCoalesce(), tok: AstArena.nodeToken(ast, node))
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        }
        var meta = Span<u32>(stack: 3)
        let someRaw: LlvmVal = LlvmExprEmit2.beginNilCoalesce(lhs: lhs, &ir, &bst, &meta)
        let rhsRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)
        LlvmExprEmit2.endNilCoalesce(someRaw: someRaw, rhsRaw: rhsRaw, meta, &ir, &bst)
    }

    private static fun lowerBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tcmp: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: bst.count >= 80 ? bst[79] : 0)
        if tcmp != 0 {
            if tcmp == 3 {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.runtimeTargetFact(), tok: AstArena.nodeToken(ast, node))
            }
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, tcmp == 2 ? 1 : 0)
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 78 {
            return LlvmExprLower.lowerNilCoalesce(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, &ir, &bst, &cpool)
        }
        let tvTheory: LlvmVal = LlvmExprLower.tryLowerTheoryBinary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, op: op, node: node, &ir, &bst, &cpool)
        if tvTheory.ty.id != 0 { return tvTheory }
        if op == 66 || op == 68 { return LlvmExprLower.lowerShortCircuit(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, isAnd: op == 66, &ir, &bst, &cpool) }
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        var saved = Span<u32>(stack: 3)
        LlvmExprP5.pushBinaryPeerOwner(src, tokens, ast, extra, syms, lvars, op: op, peerNode: rhsN, &saved, &bst)
        let lRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, lhsN, &ir, &bst, &cpool)
        LlvmExprP5.restoreBinaryPeerOwner(saved, &bst)
        LlvmExprP5.pushBinaryPeerOwner(src, tokens, ast, extra, syms, lvars, op: op, peerNode: lhsN, &saved, &bst)
        let rRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, rhsN, &ir, &bst, &cpool)
        LlvmExprP5.restoreBinaryPeerOwner(saved, &bst)
        let lEff: LlvmVal = LlvmExprEmit.narrowF32LitForBinary(ast, op: op, peerTyId: rRaw.ty.id, node: lhsN, val: lRaw, &ir, &bst, &cpool)
        let rEff: LlvmVal = LlvmExprEmit.narrowF32LitForBinary(ast, op: op, peerTyId: lRaw.ty.id, node: rhsN, val: rRaw, &ir, &bst, &cpool)
        let sv: LlvmVal = LlvmSimdOps.tryEmitBinop(op: op, l: lEff, r: rEff, &ir, &bst, &cpool)
        if sv.ty.id != 0 { return sv }
        LlvmExprEmit2.finishBinaryOp(src, tokens, ast, extra, syms, lvars, node: node, lRaw: lEff, rRaw: rEff, &ir, &bst, &cpool)
    }

    private static fun lowerStringOrCharAtom(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, isChar: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if isChar {
            return LlvmExprEmit2.emitCharConstAtom(src, tokens, ast, node: node, &ir, &bst)
        }
        let ti: u32 = AstArena.nodeToken(ast, node)
        if (ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]) {
            return LlvmCallLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool)
        }
        LlvmExprEmit2.emitStringConstAtom(ast, node: node, &ir, &bst)
    }

    private static fun lowerAtom(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == 30 || k == 35 || k == 36 {
            let wc: LlvmVal = LlvmWide128.tryLowerWideConst(src, tokens, ast, node: node, hintSigned: false, &ir, &bst)
            if wc.ty.id != 0 {
                return wc
            }
        }
        switch k {
            case 30 { return LlvmExprP2.lowerNumOrNoopLit(src, tokens, ast, node: node, &ir, &bst) }
            case 31 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, AstArena.nodeAux(ast, node) != 0 ? 1 : 0) }
            case 32, 33 { return LlvmExprLower.lowerStringOrCharAtom(src, tokens, ast, syms, lvars, node, isChar: k == 33, &ir, &bst, &cpool) }
            case 34 { return LlvmExprP2.lowerIdent(src, tokens, ast, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 35 { return LlvmExprEmit.emitUnaryOp(op: AstArena.nodeAux(ast, node), tok: AstArena.nodeToken(ast, node), sub: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst, &cpool) }
            case 36 { return LlvmExprLower.lowerBinary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, &ir, &bst, &cpool) }
            case 37 { return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: node, tyId: 0, &ir, &bst, &cpool) }
            default { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0) }
        }
    }

    private static fun lowerIndexExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let bn: u32 = AstArena.nodeA(ast, node)
        let iv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)
        let direct: LlvmVal = LlvmCollections.lowerSubscriptExpr(src, tokens, ast, extra, syms, lvars, bn: bn, iv: iv, &ir, &bst, &cpool)
        if direct.ty.id != 0 {
            return direct
        }
        let bv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, bn, &ir, &bst, &cpool)
        let sv: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: bv, idx: iv, &ir, &bst, &cpool)
        if sv.ty.id != 0 { return sv }
        bv.ty.id == 13
        ? LlvmCollections.emitSubscriptGet(syms, ownerPref: LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: bn, depth: 0), base: bv, idx: iv, &ir, &bst, &cpool)
        : LlvmBuilder.loadSpan(&ir, &bst, bv, iv)
    }

    private static fun lowerSliceExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
        let off = AstArena.nodeB(ast, node) as usize
        let loN: u32 = off < extra.count ? extra[off] : 0
        let hiN: u32 = off +% 1 < extra.count ? extra[off +% 1] : 0
        let lowV: LlvmVal = loN != 0 ? LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, loN, &ir, &bst, &cpool) : LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        if LlvmTy.isAnyPtr(sp.ty) {
            if hiN == 0 {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedExpr(), tok: AstArena.nodeToken(ast, node))
                return LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: sp, countVal: lowV, spanTy: LlvmExprP4.ptrToSpanTy(sp.ty))
            }
            let hiP: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hiN, &ir, &bst, &cpool)
            return LlvmExprEmit2.finishPtrSlice(isInclusive: AstArena.nodeAux(ast, node) != 0, ptrV: sp, lowV: lowV, rawHigh: hiP, &ir, &bst, &cpool)
        }
        let hiV: LlvmVal = hiN != 0 ? LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hiN, &ir, &bst, &cpool) : LlvmBuilder.spanLength(&ir, &bst, sp)
        LlvmExprEmit.finishSlice(isInclusive: AstArena.nodeAux(ast, node) != 0, sp: sp, lowV: lowV, rawHigh: hiV, &ir, &bst)
    }

    private static fun lowerTupleExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var pk = Span<u32>(stack: 16)
        let cnt = AstArena.nodeAux(ast, node) as usize
        if cnt > 8 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.tupleOver8(), tok: AstArena.nodeToken(ast, node))
        }
        var cfg = Span<usize>(stack: 4)
        LlvmStrOps.packEvalCfg(off: AstArena.nodeA(ast, node) as usize, cnt: cnt <= 8 ? cnt : 8, maxN: 8, unwrap: 0, &cfg)
        let lim: usize = LlvmExprLower.evalPackedList(src, tokens, ast, extra, syms, lvars, cfg, &pk, &ir, &bst, &cpool)
        LlvmExprEmit2.emitTupleObj(pk[0..8], pk[8..16], lim: lim, &ir, &bst)
    }

    /// Recursively lowers any expression AST node into an `LlvmVal`.
    pub static fun lower(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if node == 0 {
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k <= 37 {
            return LlvmExprLower.lowerAtom(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool)
        }
        switch k {
            case 38 { return LlvmCallLower.lowerCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 39 { return LlvmExprLower.lowerIndexExpr(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 40 { return LlvmExprLower.lowerMember(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 41 { return LlvmStrOps2.emitCast(val: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), target: LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, node))), &ir, &bst, &cpool) }
            case 42 { return LlvmExprInit.lowerTernaryStructLit(src, tokens, ast, extra, syms, lvars, branchN: node, tyId: 0, &ir, &bst, &cpool) }
            case 44 { return LlvmExprEmit.emitTryDisarmed(src, tokens, ast, innerN: AstArena.nodeA(ast, node), v: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst) }
            case 46 { return LlvmExprLower.lowerSliceExpr(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 53 { return LlvmExprLower.lowerTupleExpr(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool) }
            case 54 { return LlvmAsync.lowerClosureExpr(tokens, ast, lvars, node, &ir, &bst, &cpool) }
            default { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0) }
        }
    }
}
