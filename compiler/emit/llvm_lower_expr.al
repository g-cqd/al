// style:disable:file lint cyclomatic_complexity -- Stage-1 expression lowerer core (<= 500 lines).
proven mod compiler.emit.llvm_lower_expr

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_expr_emit
use compiler.emit.llvm_expr_emit2
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_raii
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_sync
use compiler.emit.llvm_wide128
use compiler.emit.string_decode
use compiler.sema.symbols
use compiler.verify.target_facts

pub struct LlvmExprLower {
    pub static fun lowerNestedFieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP5.lowerNestedFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst) }
    pub static fun lvarBind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP1.lvarBind(src, tokens, nameToken, slot: slot, valueType: valueType, &lvars, &bst) }
    pub static fun lvarBindSSA(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP1.lvarBindSSA(src, tokens, nameToken, val: val, &lvars, &bst) }
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal { LlvmExprP1.lvarFind(src, tokens, nameToken, lvars, bst) }

    private static fun evalPackedList(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ cfg: Span<usize>, outPacked: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> usize {
        var n: usize = 0
        for i in 0..cfg[1] {
            if cfg[0] +% i >= extra.count || n >= cfg[2] { continue }
            let en: u32 = cfg[3] != 0 ? AstArena.nodeA(ast, extra[cfg[0] +% i]) : extra[cfg[0] +% i]
            let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, en, &ir, &bst, &cpool)
            outPacked[n] = v.reg
            outPacked[cfg[2] +% n] = v.ty.id
            n = n +% 1
        }
        n
    }

    private static fun evalRawArgs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, maxN: usize, outPacked: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> usize {
        let cnt = AstArena.nodeAux(ast, node) as usize
        var cfg = Span<usize>(stack: 4)
        LlvmStrOps.packEvalCfg(off: AstArena.nodeB(ast, node) as usize, cnt: cnt <= maxN ? cnt : maxN, maxN: 4, unwrap: 1, &cfg)
        LlvmExprLower.evalPackedList(src, tokens, ast, extra, syms, lvars, cfg, &outPacked, &ir, &bst, &cpool)
    }

    private static fun lowerShortCircuit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, isAnd: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var meta = Span<u32>(stack: 3)
        LlvmExprEmit2.beginShortCircuit(rawL: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), isAnd: isAnd, &ir, &bst, &meta)
        LlvmExprEmit2.endShortCircuit(rawR: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool), isAnd: isAnd, meta, &ir, &bst)
    }

    private static fun lowerTernaryBranch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, branchN: u32, tyId: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let bk: u32 = AstArena.nodeKind(ast, branchN)
        if tyId != 0 && bk == 37 { return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: branchN, tyId: tyId, &ir, &bst, &cpool) }
        if tyId != 0 && bk == AstKind.stringLiteral() {
            let ti: u32 = AstArena.nodeToken(ast, branchN)
            if (ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]) {
                let sp: LlvmVal = LlvmExprLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool)
                return (tyId == 13 && bst.count >= 22 && LlvmStrOps.isSubstringToken(src, tokens, tok: bst[21])) ? LlvmStrOps.spanToSubstring(sp: sp, &ir, &bst, &cpool) : sp
            }
            return LlvmStrOps.tryEmitTypedStringLitOrDefault(src, tokens, ast, syms, litNode: branchN, tyId: tyId, &ir, &bst, &cpool)
        }
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, branchN, &ir, &bst, &cpool)
    }

    pub static fun lowerTernaryTypedSpan(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, tyId: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let pair = AstArena.nodeB(ast, node) as usize
        var labels = Span<u32>(stack: 2)
        let thenL: u32 = LlvmExprEmit2.beginTernary(c: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst, &labels)
        let t: LlvmVal = LlvmExprLower.lowerTernaryBranch(src, tokens, ast, extra, syms, lvars, branchN: pair < extra.count ? extra[pair] : 0, tyId: tyId, &ir, &bst, &cpool)
        let predT: u32 = bst.count >= 30 ? bst[29] : thenL
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[0])
        let eRaw: LlvmVal = LlvmExprLower.lowerTernaryBranch(src, tokens, ast, extra, syms, lvars, branchN: pair +% 1 < extra.count ? extra[pair +% 1] : 0, tyId: tyId, &ir, &bst, &cpool)
        LlvmExprEmit2.endTernary(t: t, predT: predT, eRaw: eRaw, labels, &ir, &bst)
    }

    private static fun lowerStructCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let nameToken: u32 = LlvmCollections.effectiveCtorToken(ast, calleeN: AstArena.nodeA(ast, node), bst)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let bi: u32 = LlvmStrOps.isCompilerBuiltinStruct(src, (nameToken as usize) < tokens.count ? tokens[nameToken as usize] : 0)
        if bi == 2 { return LlvmBuilder.makeStruct2(&ir, &bst, LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 1, &ir, &bst, &cpool)) }
        if bi != 0 { return LlvmBuilder.makeStruct1(&ir, &bst, structType: LlvmTy.fromIdentifier(bi), LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool)) }
        let initSym: u32 = LlvmExprP5.shouldDispatchInit(src, tokens, ast, extra, syms, bst, ownerToken: nameToken, argOff: argOff, argc: argc)
        if initSym != 0xFFFF_FFFF {
            var ar = Span<u32>(stack: 16)
            var at = Span<u32>(stack: 16)
            var cm = Span<u32>(stack: 8)
            cm[0] = initSym
            cm[5] = node
            let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: nameToken, nameToken: LlvmExprEmit2.resolveInitTok(src, tokens, ast, extra, syms, initSym: initSym, node: node, nArgs: nArgs), ar, at, argc: nArgs, returnType: LlvmTy.userObject())
        }
        let convK: u32 = LlvmCollections.convCtorKind(src, tokens, ast, extra, nameToken: nameToken, argOff: argOff, argc: argc)
        if convK != 0 {
            let argN: u32 = AstArena.nodeA(ast, extra[argOff])
            return LlvmCollections.emitConvCtor(syms, kind: convK, srcVal: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argN, &ir, &bst, &cpool), srcPref: LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: argN, depth: 0), &ir, &bst, &cpool)
        }
        let effOwner: u32 = ((nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x666C6553, len: 4) && bst.count >= 29) ? bst[28] : nameToken
        let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: effOwner))
        if argc > 64 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        var curReg: u32 = (ss != 0xFFFF_FFFF && argc == (SemaTable.symbolParameterCount(syms, ss) as usize)) ? LlvmObjOps.objectUndef(&ir, &bst).reg : LlvmObjOps.objectZero(&ir, &bst).reg
        for i in 0..argc {
            if argOff +% i >= extra.count { continue }
            let wrap: u32 = extra[argOff +% i]
            let enumFv: LlvmVal = LlvmExprP5.tryLowerMemberwiseEnumArg(src, tokens, ast, syms, ownerToken: effOwner, argWrap: wrap, &ir, &bst, &cpool)
            curReg = LlvmExprEmit.writeMemberwiseField(src, tokens, ast, syms, effOwner: effOwner, ss: ss, wrap: wrap, idx: i, curReg: curReg, rawFv: enumFv.ty.id != 0 ? enumFv : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, wrap), &ir, &bst, &cpool), &ir, &bst)
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    private static fun lowerMember(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let tv: LlvmVal = LlvmExprP1.lowerTargetMember(src, tokens, ast, node: node, &ir, &bst)
        if tv.ty.id != 0 { return tv }
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mtok: u32 = AstArena.nodeToken(ast, node)
        if baseN == 0 { return LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: mtok, &ir, &bst, &cpool) }
        if AstArena.nodeKind(ast, baseN) == AstKind.stringLiteral() && (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x38667475, len: 4) {
            let ti: u32 = AstArena.nodeToken(ast, baseN)
            return ((ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize])) ? LlvmExprLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool) : LlvmExprEmit2.emitStringSpanLit(src, tokens, ast, initializeN: baseN, &ir, &bst)
        }
        let btok: u32 = LlvmExprP1.resolveSelfType(src, tokens, bst, tok: AstArena.nodeToken(ast, baseN))
        let stv: LlvmVal = LlvmExprEmit.tryLowerStaticMember(src, tokens, ast, syms, symbolCount: symbolCount, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst, &cpool)
        if stv.ty.id != 0 { return stv }
        let locF: LlvmVal = LlvmExprP2.tryLowerLocalObjScalarField(src, tokens, ast, syms, symbolCount: symbolCount, lvars, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
        if locF.ty.id != 0 { return locF }
        let base: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, baseN, &ir, &bst, &cpool)
        let computed: LlvmVal = LlvmExprP1.tryLowerComputedGet(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, mtok: mtok, &ir, &bst, &cpool)
        computed.ty.id != 0 ? computed : LlvmExprP1.lowerMemberValue(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
    }
    private static fun lowerSpecialCallArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, argNode: u32, pty: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, argNode)
        if ik == AstKind.stringLiteral() && pty.id == 7 { return LlvmStrOps.tryEmitTypedStringLitOrDefault(src, tokens, ast, syms, litNode: argNode, tyId: 7, &ir, &bst, &cpool) }
        if ik == 37 && pty.id == 7 { return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: argNode, tyId: 7, &ir, &bst, &cpool) }
        if ik == AstKind.structLiteral() { return LlvmExprInit.evalSpanLiteralList(src, tokens, ast, extra, syms, lvars, initializeN: argNode, ty: pty, &ir, &bst, &cpool) }
        var sm = Span<u32>(stack: 3)
        let sv: LlvmVal = LlvmExprEmit2.checkDotSpanCtor(src, tokens, ast, extra, initializeN: argNode, ty: pty, &sm, &ir, &bst)
        sm[0] == 0 ? sv : LlvmExprEmit2.finishDotSpanHeap(ty: pty, isMapped: sm[1] != 0, cntRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool), &ir, &bst, &cpool)
    }

    private static fun lowerCallArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, argWrap: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var preK = Span<u32>(stack: 2)
        let preV: LlvmVal = LlvmExprEmit2.preCheckCallArg(src, tokens, ast, syms, lvars, &callMeta, argWrap: argWrap, &preK, &ir, &bst)
        if preK[0] == 1 { return preV }
        let argNode: u32 = AstArena.nodeA(ast, argWrap)
        if preK[0] == 2 { return LlvmExprLower.lowerSpecialCallArg(src, tokens, ast, extra, syms, lvars, argNode: argNode, pty: LlvmTy.fromIdentifier(preK[1]), &ir, &bst, &cpool) }
        if preK[1] == 13 && AstArena.nodeKind(ast, argNode) == AstKind.stringLiteral() {
            let ti: u32 = AstArena.nodeToken(ast, argNode)
            if (ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]) {
                return LlvmStrOps.spanToSubstring(sp: LlvmExprLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool), &ir, &bst, &cpool)
            }
            let cs: LlvmVal = LlvmStrOps.tryLowerCrossModuleStringArg(src, tokens, ast, syms, symIdx: callMeta[0], argIdx: callMeta[3] as usize, argNode: argNode, &ir, &bst, &cpool)
            if cs.ty.id == 13 { return cs }
        }
        let prevArgO: u32 = LlvmExprEmit2.pushCallArgOwner(syms, symIdx: callMeta[0], argIdx: callMeta[3] as usize, &bst)
        let rawV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argNode, &ir, &bst, &cpool)
        if bst.count >= 22 { bst[21] = prevArgO }
        let target: LlvmTy = LlvmExprP4.expectedArgumentType(src, tokens, syms, symbolIndex: callMeta[0], rtKind: callMeta[1], mtok: callMeta[2], argumentIndex: callMeta[3] as usize, fallbackIdentifier: rawV.ty.id)
        LlvmExprP4.coerceCallArgVal(exp: LlvmTy.fromIdentifier(preK[1]), target: target, rawV: rawV, isMutArg: (AstArena.nodeAux(ast, argWrap) & 1) != 0, &ir, &bst, &cpool)
    }

    pub static fun lowerReceiverVal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, symbolIndex: u32, recvN: u32, callMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let wantPtr: bool = LlvmExprP2.isMemberReceiverPtr(syms, symbolIndex: symbolIndex)
        if wantPtr && AstArena.nodeKind(ast, recvN) == AstKind.ident() {
            let lv: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst)
            if lv.ty.id == 6 || (lv.reg & 0xFFFF_0000) == 0 { return LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.pointerType()) }
        }
        let raw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, &ir, &bst, &cpool)
        if wantPtr && raw.ty.id != 6 {
            let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
            LlvmBuilder.store(&ir, &bst, raw, into: tmp, ty: LlvmTy.userObject())
            if callMeta.count >= 9 && SemaTable.symbolMutatesReceiver(syms, symbolIndex) { callMeta[8] = tmp.reg }
            return tmp
        }
        (!wantPtr && raw.ty.id == 6) ? LlvmBuilder.load(&ir, &bst, raw, LlvmTy.userObject()) : raw
    }
    private static fun lowerInstanceDispatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP3.isHasherCombineCall(src, tokens, ownerToken: callMeta[3], nameToken: nameToken, argc: argc) {
            let ptrReg: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident()
            ? (LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF)
            : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, &ir, &bst, &cpool).reg
            let av: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
            return LlvmExprEmit.emitHasherCombine(ptrReg: ptrReg, av: av, &ir, &bst, &cpool)
        }
        if LlvmSync.isMutexWithLock(src, tokens, ownerToken: callMeta[3], nameToken: nameToken) && AstArena.nodeKind(ast, recvN) == AstKind.ident() {
            return LlvmSync.lowerMutexWithLock(mPtrReg: LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF, lbTok: LlvmSync.closureLbToken(ast, extra, argOff: argOff, argIdx: 0, argc: argc), lvars, &ir, &bst, &cpool)
        }
        var aInfo = Span<u32>(stack: 3)
        let aMode: u32 = LlvmExprEmit2.checkAtomicDispatch(src, tokens, ast, lvars, ownerToken: callMeta[3], nameToken: nameToken, recvN: recvN, &aInfo, &bst)
        if aMode == 1 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        if aMode == 2 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 2, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitAtomicMethod(ptrReg: aInfo[1], isA32: aInfo[2] != 0, synthTok: aInfo[0], pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        let sv: LlvmVal = LlvmExprLower.lowerReceiverVal(src, tokens, ast, extra, syms, lvars, symbolIndex: callMeta[0], recvN: recvN, &callMeta, &ir, &bst, &cpool)
        if LlvmCollections.isPrimHashCall(src, tokens, sv: sv, nameToken: nameToken, argc: argc) && argOff < extra.count {
            let hn: u32 = AstArena.nodeA(ast, extra[argOff])
            let hp: LlvmVal = AstArena.nodeKind(ast, hn) == AstKind.ident() ? LlvmVal(reg: LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, hn), lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType()) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hn, &ir, &bst, &cpool)
            return LlvmCollections.emitPrimitiveHash(hasherPtr: hp, val: sv, &ir, &bst, &cpool)
        }
        if argc == 0 && LlvmExprP3.isDeallocateCall(src, tokens, sv: sv, nameToken: nameToken) {
            LlvmRaii.disarmExpr(src, tokens, ast, exprNode: recvN, &ir, &bst)
            return LlvmExprP3.lowerSpanDeallocate(sv, &ir, &bst, &cpool)
        }
        let st: u32 = LlvmExprEmit2.simdMethodSynthTok(src, tokens, tyId: sv.ty.id, nameToken: nameToken)
        if st != 0 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 3, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitSimdMethod(sv: sv, synthTok: st, pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        sv
    }

    private static fun evalArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, argOff: usize, idx: usize, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let wn: u32 = argOff +% idx < extra.count ? AstArena.nodeA(ast, extra[argOff +% idx]) : 0
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, wn, &ir, &bst, &cpool)
    }

    private static fun lowerSpecialCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, rtk: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP3.isSpanStaticAllocate(src, tokens, ast, callee: callee, nameToken: nameToken, argc: argc) {
            return LlvmExprEmit.emitSpanHeapAllocRaw(src, tokens, etok: AstArena.nodeToken(ast, node), cntRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), &ir, &bst, &cpool)
        }
        var rbInfo = Span<u32>(stack: 3)
        let rbFast: LlvmVal = LlvmExprEmit2.checkRawBufGeneric(src, tokens, ast, rtk: rtk, nameToken: nameToken, node: node, &rbInfo, &ir, &bst)
        if rbInfo[0] == 1 { return rbFast }
        if rbInfo[0] == 2 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 3, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitRawBufGeneric(gk: rbInfo[1], ec: rbInfo[2], pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        if argc == 3 && LlvmExprP3.isConstantTimeSelect(src, tokens, rtk: rtk, nameToken: nameToken) { return LlvmExprEmit.emitCtSelect(condRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), aV: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 1, &ir, &bst, &cpool), bRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 2, &ir, &bst, &cpool), &ir, &bst, &cpool) }
        if argc == 1 && argOff < extra.count && LlvmExprP3.isConstantTimeWipe(src, tokens, rtk: rtk, nameToken: nameToken) { return LlvmExprEmit.emitCtWipe(spV: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), &ir, &bst, &cpool) }
        if LlvmExprEmit2.isSimd4F32StaticCall(src, tokens, ast, rtk: rtk, node: node) {
            var pk = Span<u32>(stack: 8)
            return LlvmExprEmit.emitSimd4F32Static(src, tokens, nameToken: nameToken, pk[0..4], pk[4..8], argc: LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 4, &pk, &ir, &bst, &cpool), &ir, &bst, &cpool)
        }
        if argc == 2 && AstArena.nodeKind(ast, callee) == AstKind.member() && LlvmSync.isTaskGroupRun(src, tokens, ownerToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)), nameToken: nameToken) {
            return LlvmSync.lowerTaskGroupRun(workersRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), lbTok: LlvmSync.closureLbToken(ast, extra, argOff: argOff, argIdx: 1, argc: argc), lvars, &ir, &bst, &cpool)
        }
        let isS4: bool = LlvmExprP3.isSimd4StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken)
        let isS2: bool = !isS4 && LlvmExprP3.isSimd2StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken)
        if isS4 || isS2 { return LlvmExprEmit.emitSimdStaticLoad(isSimd2: isS2, spV: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), idxRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 1, &ir, &bst, &cpool), &ir, &bst, &cpool) }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        if callee == 0 && bst.count >= 22 && bst[21] != 0xFFFF_FFFF { return LlvmExprLower.lowerStructCtor(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool) }
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP5.shouldLowerAsImplicitEnum(src, tokens, ast, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, bst) {
            let tagVal: LlvmVal = LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: nameToken, &ir, &bst, &cpool)
            if argc == 0 || tagVal.ty.id != 13 { return tagVal }
            var pk = Span<u32>(stack: 8)
            return LlvmExprP1.packEnumPayloads(tagVal: tagVal, pk[0..4], pk[4..8], argc: LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 4, &pk, &ir, &bst, &cpool), &ir, &bst)
        }
        let ck: u32 = LlvmExprP3.resolveCallKind(src, tokens, ast, extra, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, argumentOffset: argOff, argc: argc)
        if ck == 1 {
            if (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x6E617053, len: 4) {
                var sm = Span<u32>(stack: 3)
                let stkV: LlvmVal = LlvmExprEmit2.checkSpanCtor(src, tokens, ast, extra, node: node, &sm, &ir, &bst)
                return sm[0] == 0 ? stkV : LlvmExprEmit.emitSpanHeapAlloc(src, tokens, etok: AstArena.nodeToken(ast, node), isMapped: sm[1] != 0, cntRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool), &ir, &bst, &cpool)
            }
            return LlvmExprLower.lowerStructCtor(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool)
        }
        if ck == 2 { return LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool) }
        if ck == 3 { return LlvmExprP1.lowerStackbuf(src, tokens, ast, extra, mtok: nameToken, argumentOffset: argOff, &ir, &bst) }
        var tgt = Span<u32>(stack: 4)
        LlvmExprP5.resolveCalleeTarget(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, bst, callee: callee, nameToken: nameToken, node: node, &tgt)
        let rtk: u32 = tgt[1] == 0xFFFF_FFFF ? LlvmRtHeader.builtinRtKind(src, tokens, ownerToken: tgt[0], mtok: nameToken) : 0
        let tk: u32 = LlvmExprP3.testAssertKind(src, tokens, ast, tgt, rtk: rtk, callee: callee, bst)
        if tk != 0 {
            if argc == 0 || argOff >= extra.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
            bst[76] = 1
            let condRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
            let _a: LlvmVal = LlvmExprEmit.emitTestAssertBranch(kind: tk, condRaw: condRaw, &ir, &bst)
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        var ar = Span<u32>(stack: 16)
        var at = Span<u32>(stack: 16)
        var cm = Span<u32>(stack: 18)
        var indInfo = Span<u32>(stack: 2)
        if LlvmExprEmit2.prepareIndirectCall(src, tokens, ast, lvars, tgt, rtk: rtk, node: node, &cm, &indInfo, &ir, &bst) {
            let nInd: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDE, nameToken: indInfo[0], ar, at, argc: nInd, returnType: LlvmTy.fromIdentifier(indInfo[1]))
        }
        let specV: LlvmVal = LlvmExprLower.lowerSpecialCall(src, tokens, ast, extra, syms, lvars, rtk: rtk, node: node, &ir, &bst, &cpool)
        if specV.ty.id != 0 { return specV }
        if specV.reg == 0xFFFF_FFFF { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let retId: u32 = LlvmExprEmit2.initCallMeta(src, tokens, syms, tgt, rtk: rtk, nameToken: nameToken, node: node, &cm)
        if LlvmExprP5.isInstanceMemberCall(src, tokens, ast, callee: callee) {
            let sv: LlvmVal = LlvmExprLower.lowerInstanceDispatch(src, tokens, ast, extra, syms, lvars, &cm, node: node, &ir, &bst, &cpool)
            if sv.reg == 0xFFFF_FFFF && sv.ty.id == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
            if LlvmExprP5.wasHandledByInstanceDispatch(src, tokens, sv: sv, rtk: rtk, symbolIndex: tgt[1], ownerToken: tgt[0], nameToken: nameToken) { return sv }
            ar[0] = sv.reg
            at[0] = sv.ty.id
            cm[4] = 1
        }
        let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
        let callRes: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: tgt[2], nameToken: tgt[3], ar, at, argc: nArgs, returnType: LlvmTy.fromIdentifier(retId))
        LlvmExprEmit2.finishCallWriteBacks(src, tokens, ast, syms, lvars, callee: callee, cm, &ir, &bst)
        callRes
    }

    private static fun collectCallArgs(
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
            for idxPack[0] < fullP && idxPack[0] < 16 limit 16 {
                if !LlvmExprEmit2.tryFillDefaultOrMissing(src, tokens, ast, extra, syms, callMeta, idxPack, &ar, &at, &ir, &bst, &cpool) {
                    callMeta[3] = idxPack[0] as u32
                    let cv: LlvmVal = LlvmExprLower.lowerCallArg(src, tokens, ast, extra, syms, lvars, &callMeta, argWrap: extra[argOff +% idxPack[1]], &ir, &bst, &cpool)
                    ar[idxPack[0]] = cv.reg
                    at[idxPack[0]] = cv.ty.id
                    idxPack[1] = idxPack[1] +% 1
                }
                idxPack[2] = idxPack[2] +% ((ntMask >> (idxPack[0] as u32)) & 1) as usize
                idxPack[0] = idxPack[0] +% 1
            }
            if idxPack[1] != argc && bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return idxPack[0]
        }
        if SemaTable.symbolIsComputedAccessor(syms, callMeta[0]) && bst.count >= 32 { bst[31] = bst[31] +% 1 }
        var nArgs = callMeta[4] as usize
        for i in 0..argc {
            if argOff +% i >= extra.count || nArgs >= 16 { continue }
            callMeta[3] = nArgs as u32
            let cv: LlvmVal = LlvmExprLower.lowerCallArg(src, tokens, ast, extra, syms, lvars, &callMeta, argWrap: extra[argOff +% i], &ir, &bst, &cpool)
            ar[nArgs] = cv.reg
            at[nArgs] = cv.ty.id
            nArgs = nArgs +% 1
        }
        nArgs
    }

    private static fun lowerBinary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let tcmp: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: bst.count >= 80 ? bst[79] : 0)
        if tcmp != 0 {
            if tcmp == 3 && bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), tcmp == 2 ? 1 : 0)
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 78 {
            let lhs: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
            if lhs.ty.id != 13 {
                if bst.count >= 32 { bst[31] = bst[31] +% 1 }
                return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
            }
            var meta = Span<u32>(stack: 3)
            let someRaw: LlvmVal = LlvmExprEmit2.beginNilCoalesce(lhs: lhs, &ir, &bst, &meta)
            return LlvmExprEmit2.endNilCoalesce(someRaw: someRaw, rhsRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool), meta, &ir, &bst)
        }
        if op == 66 || op == 68 { return LlvmExprLower.lowerShortCircuit(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, isAnd: op == 66, &ir, &bst, &cpool) }
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        let prevL: u32 = LlvmExprP5.pushBinaryPeerOwner(src, tokens, ast, lvars, op: op, peerNode: rhsN, &bst)
        let lRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, lhsN, &ir, &bst, &cpool)
        let prevR: u32 = LlvmExprP5.restoreAndPushPeer(src, tokens, ast, lvars, prev: prevL, op: op, peerNode: lhsN, &bst)
        let rRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, rhsN, &ir, &bst, &cpool)
        if bst.count >= 22 { bst[21] = prevR }
        LlvmExprEmit2.finishBinaryOp(src, tokens, ast, extra, syms, lvars, node: node, lRaw: lRaw, rRaw: rRaw, &ir, &bst, &cpool)
    }

    private static fun lowerInterpToken(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ lvars: Span<u64>, _ seg: Span<usize>, decOut: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var trimEnd = Span<usize>(stack: 1)
        let dec: i32 = StringDecode.splitInterpFixed(src, exprStart: seg[2], exprEnd: seg[3], &trimEnd)
        decOut[0] = dec >= 0 ? (dec as u32) : 0xFFFF_FFFF
        var subToks = Span<u64>(stack: 128)
        let tn: usize = StringDecode.lexInterpExpr(src, exprStart: seg[2], exprEnd: trimEnd[0], &subToks)
        if tn == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        var merged: Span<u64> = LlvmStrOps.mergeSubTokens(tokens, subToks, tn: tn)
        var sAst = Span<u32>(stack: 512)
        var sExt = Span<u32>(stack: 256)
        var sSt = Span<u32>(stack: 8)
        AstArena.initializeState(&sSt)
        sSt[0] = tokens.count as u32
        let prevInterp: u32 = bst.count >= 84 ? bst[83] : 0
        if bst.count >= 84 { bst[83] = 1 }
        let ev: LlvmVal = LlvmExprLower.lower(src, merged, sAst, sExt, syms, symbolCount: bst[25], lvars, AstExprParser.parseExpression(src, merged, &sAst, &sExt, &sSt), &ir, &bst, &cpool)
        if bst.count >= 84 { bst[83] = prevInterp }
        merged.deallocate()
        ev
    }

    private static fun lowerInterpLiteral(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ lvars: Span<u64>, litTokIdx: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var hdr = Span<usize>(stack: 5)
        StringDecode.parseHeader(src, tokens[litTokIdx as usize], &hdr)
        var acc: LlvmVal = LlvmStrOps.interpNew(&ir, &bst, &cpool)
        var st = Span<usize>(stack: 1)
        st[0] = hdr[0]
        var seg = Span<usize>(stack: 5)
        var decOut = Span<u32>(stack: 1)
        var first = true
        for _part in 0..32 {
            if !StringDecode.nextInterpSegment(src, e: hdr[1], hashes: hdr[2], &st, &seg) { break }
            acc = LlvmStrOps.interpAppendLit(src, acc: acc, seg, hdr, firstSeg: first, &ir, &bst, &cpool)
            first = false
            if seg[4] == 0 { continue }
            let ev: LlvmVal = LlvmExprLower.lowerInterpToken(src, tokens, syms, lvars, seg, &decOut, &ir, &bst, &cpool)
            if ev.ty.id != 0 { acc = decOut[0] != 0xFFFF_FFFF ? LlvmStrOps2.interpAppendFixed(acc: acc, v: ev, dec: decOut[0] as i32, &ir, &bst, &cpool) : LlvmStrOps.interpAppendVal(acc: acc, v: ev, &ir, &bst, &cpool) }
        }
        acc
    }
    private static fun lowerAtom(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == 30 || k == 35 || k == 36 {
            let wc: LlvmVal = LlvmWide128.tryLowerWideConst(src, tokens, ast, node: node, hintSigned: false, &ir, &bst)
            if wc.ty.id != 0 { return wc }
        }
        switch k {
            case 30 { return LlvmExprP2.lowerNumOrNoopLit(src, tokens, ast, node: node, &ir, &bst) }
            case 31 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), AstArena.nodeAux(ast, node) != 0 ? 1 : 0) }
            case 32 {
                let ti: u32 = AstArena.nodeToken(ast, node)
                return ((ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize])) ? LlvmExprLower.lowerInterpLiteral(src, tokens, syms, lvars, litTokIdx: ti, &ir, &bst, &cpool) : LlvmExprEmit2.emitStringConstAtom(ast, node: node, &ir, &bst)
            }
            case 33 { return LlvmExprEmit2.emitCharConstAtom(src, tokens, ast, node: node, &ir, &bst) }
            case 34 { return LlvmExprP2.lowerIdent(src, tokens, ast, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 35 { return LlvmExprEmit.emitUnaryOp(op: AstArena.nodeAux(ast, node), sub: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst) }
            case 36 { return LlvmExprLower.lowerBinary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, &ir, &bst, &cpool) }
            case 37 { return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: node, tyId: 0, &ir, &bst, &cpool) }
            default { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        }
    }

    pub static fun lower(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if node == 0 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k <= 37 { return LlvmExprLower.lowerAtom(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
        if k == 38 { return LlvmExprLower.lowerCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
        if k == 39 {
            let bn: u32 = AstArena.nodeA(ast, node)
            let iv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)
            let direct: LlvmVal = LlvmCollections.lowerSubscriptExpr(src, tokens, ast, extra, syms, lvars, bn: bn, iv: iv, &ir, &bst, &cpool)
            if direct.ty.id != 0 { return direct }
            let bv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, bn, &ir, &bst, &cpool)
            return bv.ty.id == 13 ? LlvmCollections.emitSubscriptGet(syms, ownerPref: LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: bn, depth: 0), base: bv, idx: iv, &ir, &bst, &cpool) : LlvmBuilder.loadSpan(&ir, &bst, bv, iv)
        }
        switch k {
            case 40 { return LlvmExprLower.lowerMember(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 41 { return LlvmStrOps2.emitCast(val: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), target: LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, node))), &ir, &bst, &cpool) }
            case 44 { return LlvmExprEmit.emitTryDisarmed(src, tokens, ast, innerN: AstArena.nodeA(ast, node), v: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst) }
            case 46 {
                let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
                let off = AstArena.nodeB(ast, node) as usize
                let loN: u32 = off < extra.count ? extra[off] : 0
                let hiN: u32 = off +% 1 < extra.count ? extra[off +% 1] : 0
                return LlvmExprEmit.finishSlice(isInclusive: AstArena.nodeAux(ast, node) != 0, sp: sp, lowV: loN != 0 ? LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, loN, &ir, &bst, &cpool) : LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), rawHigh: hiN != 0 ? LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hiN, &ir, &bst, &cpool) : LlvmBuilder.spanLength(&ir, &bst, sp), &ir, &bst)
            }
            case 53 {
                var pk = Span<u32>(stack: 16)
                let cnt = AstArena.nodeAux(ast, node) as usize
                if cnt > 8 && bst.count >= 32 { bst[31] = bst[31] +% 1 }
                var cfg = Span<usize>(stack: 4)
                LlvmStrOps.packEvalCfg(off: AstArena.nodeA(ast, node) as usize, cnt: cnt <= 8 ? cnt : 8, maxN: 8, unwrap: 0, &cfg)
                return LlvmExprEmit2.emitTupleObj(pk[0..8], pk[8..16], lim: LlvmExprLower.evalPackedList(src, tokens, ast, extra, syms, lvars, cfg, &pk, &ir, &bst, &cpool), &ir, &bst)
            }
            case 54 { return LlvmAsync.lowerClosureExpr(tokens, ast, lvars, node, &ir, &bst, &cpool) }
            default { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        }
    }
}
