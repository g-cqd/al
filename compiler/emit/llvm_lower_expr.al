// style:disable:file lint cyclomatic_complexity -- Stage-1 expression lowerer core (<= 500 lines).
/// Core recursive expression lowerer (`LlvmExprLower`), delegating leaf emitters to
/// `LlvmExprP1..P5`, `LlvmExprEmit`, and `LlvmExprEmit2`.
mod compiler.emit.llvm_lower_expr

use compiler.ast.arena
use compiler.emit.llvm_builder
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
use compiler.sema.symbols
use compiler.verify.target_facts

pub struct LlvmExprLower {
    pub static fun lowerNestedFieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP5.lowerNestedFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst) }
    pub static fun lvarBind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP1.lvarBind(src, tokens, nameToken, slot: slot, valueType: valueType, &lvars, &bst) }
    pub static fun lvarBindSSA(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>) { LlvmExprP1.lvarBindSSA(src, tokens, nameToken, val: val, &lvars, &bst) }
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal { LlvmExprP1.lvarFind(src, tokens, nameToken, lvars, bst) }

    private static fun evalRawArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, maxN: usize,
        outPacked: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> usize {
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        var n: usize = 0
        for i in 0..argc {
            if argOff +% i >= extra.count || n >= maxN { continue }
            let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% i]), &ir, &bst, &cpool)
            outPacked[n] = v.reg
            outPacked[4 +% n] = v.ty.id
            n = n +% 1
        }
        n
    }

    private static fun lowerShortCircuit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, isAnd: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var meta = Span<u32>(stack: 3)
        LlvmExprEmit2.beginShortCircuit(rawL: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), isAnd: isAnd, &ir, &bst, &meta)
        LlvmExprEmit2.endShortCircuit(rawR: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool), isAnd: isAnd, meta, &ir, &bst)
    }

    private static fun lowerTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let pair: usize = AstArena.nodeB(ast, node) as usize
        var labels = Span<u32>(stack: 2)
        let thenL: u32 = LlvmExprEmit2.beginTernary(c: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst, &labels)
        let t: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, pair < extra.count ? extra[pair] : 0, &ir, &bst, &cpool)
        let predT: u32 = bst.count >= 30 ? bst[29] : thenL
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[0])
        LlvmExprEmit2.endTernary(t: t, predT: predT, eRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &ir, &bst, &cpool), labels, &ir, &bst)
    }

    private static fun lowerStructCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let calleeN: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = calleeN == 0 ? (bst.count >= 22 ? bst[21] : 0xFFFF_FFFF) : AstArena.nodeToken(ast, calleeN)
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let tok: u64 = (nameToken as usize) < tokens.count ? tokens[nameToken as usize] : 0
        if AstArena.tokenIsWord(src, tok, 0x6C61566D766C4C, len: 7) {
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argOff < extra.count ? AstArena.nodeA(ast, extra[argOff]) : 0, &ir, &bst, &cpool)
            let a1: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argOff +% 1 < extra.count ? AstArena.nodeA(ast, extra[argOff +% 1]) : 0, &ir, &bst, &cpool)
            return LlvmBuilder.makeStruct2(&ir, &bst, a0, a1)
        }
        if AstArena.tokenIsWord(src, tok, 0x79546D766C4C, len: 6) || AstArena.tokenIsWord(src, tok, 0x704F6D766C4C, len: 6) {
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argOff < extra.count ? AstArena.nodeA(ast, extra[argOff]) : 0, &ir, &bst, &cpool)
            return LlvmBuilder.makeStruct1(&ir, &bst, structType: LlvmTy.fromIdentifier(AstArena.tokenIsWord(src, tok, 0x704F6D766C4C, len: 6) ? 11 : 10), a0)
        }
        let initSym: u32 = LlvmExprP5.shouldDispatchInit(src, tokens, ast, extra, syms, bst, ownerToken: nameToken, argOff: argOff, argc: argc)
        if initSym != 0xFFFF_FFFF {
            var ar = Span<u32>(stack: 16)
            var at = Span<u32>(stack: 16)
            var cm = Span<u32>(stack: 8)
            cm[0] = initSym
            cm[5] = node
            let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
            let initTok: u32 = LlvmExprEmit2.resolveInitTok(src, tokens, ast, extra, syms, initSym: initSym, node: node, nArgs: nArgs)
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: nameToken, nameToken: initTok, ar, at, argc: nArgs, returnType: LlvmTy.userObject())
        }
        let effOwner: u32 = ((nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x666C6553, len: 4) && bst.count >= 29) ? bst[28] : nameToken
        let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: effOwner))
        if argc > 32 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        var curReg: u32 = LlvmObjOps.objectZero(&ir, &bst).reg
        for i in 0..argc {
            if argOff +% i >= extra.count { continue }
            let wrap: u32 = extra[argOff +% i]
            let enumFv: LlvmVal = LlvmExprP5.tryLowerMemberwiseEnumArg(src, tokens, ast, syms, ownerToken: effOwner, argWrap: wrap, &ir, &bst)
            let rawFv: LlvmVal = enumFv.ty.id != 0 ? enumFv : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, wrap), &ir, &bst, &cpool)
            curReg = LlvmExprEmit.writeMemberwiseField(src, tokens, ast, syms, effOwner: effOwner, ss: ss, wrap: wrap, idx: i, curReg: curReg, rawFv: rawFv, &ir, &bst)
        }
        LlvmVal(reg: curReg, ty: LlvmTy.userObject())
    }

    private static fun lowerMember(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tv: LlvmVal = LlvmExprP1.lowerTargetMember(src, tokens, ast, node: node, &ir, &bst)
        if tv.ty.id != 0 { return tv }
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mtok: u32 = AstArena.nodeToken(ast, node)
        if baseN == 0 {
            return LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: mtok, &ir, &bst, &cpool)
        }
        if AstArena.nodeKind(ast, baseN) == AstKind.stringLiteral() && (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x38667475, len: 4) {
            return LlvmExprEmit2.emitStringSpanLit(src, tokens, ast, initializeN: baseN, &ir, &bst)
        }
        let btok: u32 = LlvmExprP1.resolveSelfType(src, tokens, bst, tok: AstArena.nodeToken(ast, baseN))
        let stv: LlvmVal = LlvmExprEmit.tryLowerStaticMember(src, tokens, ast, syms, symbolCount: symbolCount, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst, &cpool)
        if stv.ty.id != 0 { return stv }
        let base: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, baseN, &ir, &bst, &cpool)
        let computed: LlvmVal = LlvmExprP1.tryLowerComputedGet(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, mtok: mtok, &ir, &bst, &cpool)
        computed.ty.id != 0 ? computed : LlvmExprP1.lowerMemberValue(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
    }

    private static fun lowerCallArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, argWrap: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var preK = Span<u32>(stack: 2)
        let preV: LlvmVal = LlvmExprEmit2.preCheckCallArg(src, tokens, ast, syms, lvars, &callMeta, argWrap: argWrap, &preK, &ir, &bst)
        if preK[0] == 1 { return preV }
        let argNode: u32 = AstArena.nodeA(ast, argWrap)
        if preK[0] == 2 { return LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: argNode, ty: LlvmTy.fromIdentifier(preK[1]), &ir, &bst, &cpool) }
        let prevArgO: u32 = LlvmExprEmit2.pushCallArgOwner(syms, symIdx: callMeta[0], argIdx: callMeta[3] as usize, &bst)
        let rawV: LlvmVal = (AstArena.nodeKind(ast, argNode) == AstKind.stringLiteral() && preK[1] == 13)
        ? LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: argNode, ty: LlvmTy.userObject(), &ir, &bst, &cpool)
        : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argNode, &ir, &bst, &cpool)
        if bst.count >= 22 { bst[21] = prevArgO }
        let target: LlvmTy = LlvmExprP4.expectedArgumentType(src, tokens, syms, symbolIndex: callMeta[0], rtKind: callMeta[1], mtok: callMeta[2], argumentIndex: callMeta[3] as usize, fallbackIdentifier: rawV.ty.id)
        LlvmExprP4.coerceCallArgVal(exp: LlvmTy.fromIdentifier(preK[1]), target: target, rawV: rawV, isMutArg: (AstArena.nodeAux(ast, argWrap) & 1) != 0, &ir, &bst, &cpool)
    }

    /// Evaluates receiver `recvN` for instance method / computed property dispatch (mutating ptr or value).
    pub static fun lowerReceiverVal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, symbolIndex: u32, recvN: u32, callMeta: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let wantPtr: bool = LlvmExprP2.isMemberReceiverPtr(syms, symbolIndex: symbolIndex)
        if wantPtr && AstArena.nodeKind(ast, recvN) == AstKind.ident() {
            return LlvmVal(reg: LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType())
        }
        let raw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, &ir, &bst, &cpool)
        if wantPtr && raw.ty.id != 6 {
            let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
            LlvmBuilder.store(&ir, &bst, raw, into: tmp, ty: LlvmTy.userObject())
            if callMeta.count >= 9 { callMeta[8] = tmp.reg }
            return tmp
        }
        (!wantPtr && raw.ty.id == 6) ? LlvmBuilder.load(&ir, &bst, raw, LlvmTy.userObject()) : raw
    }

    private static fun lowerInstanceDispatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP3.isHasherCombineCall(src, tokens, ownerToken: callMeta[3], nameToken: nameToken, argc: argc) {
            let ptrReg: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident()
            ? (LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF)
            : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, &ir, &bst, &cpool).reg
            let av: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
            return LlvmExprEmit.emitHasherCombine(ptrReg: ptrReg, av: av, &ir, &bst, &cpool)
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

    private static fun lowerSpecialCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, rtk: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP3.isSpanStaticAllocate(src, tokens, ast, callee: callee, nameToken: nameToken, argc: argc) {
            let aw: u32 = argOff < extra.count ? extra[argOff] : 0
            let cntRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, aw), &ir, &bst, &cpool)
            return LlvmExprEmit.emitSpanHeapAllocRaw(src, tokens, etok: AstArena.nodeToken(ast, node), cntRaw: cntRaw, &ir, &bst, &cpool)
        }
        var rbInfo = Span<u32>(stack: 3)
        let rbFast: LlvmVal = LlvmExprEmit2.checkRawBufGeneric(src, tokens, ast, rtk: rtk, nameToken: nameToken, node: node, &rbInfo, &ir, &bst)
        if rbInfo[0] == 1 { return rbFast }
        if rbInfo[0] == 2 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 3, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitRawBufGeneric(gk: rbInfo[1], ec: rbInfo[2], pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        if argc == 3 && LlvmExprP3.isConstantTimeSelect(src, tokens, rtk: rtk, nameToken: nameToken) {
            let c0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% 1]), &ir, &bst, &cpool)
            let b0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% 2]), &ir, &bst, &cpool)
            return LlvmExprEmit.emitCtSelect(condRaw: c0, aV: a0, bRaw: b0, &ir, &bst)
        }
        if argc == 1 && argOff < extra.count && LlvmExprP3.isConstantTimeWipe(src, tokens, rtk: rtk, nameToken: nameToken) {
            let spV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
            return LlvmExprEmit.emitCtWipe(spV: spV, &ir, &bst, &cpool)
        }
        let isS4: bool = LlvmExprP3.isSimd4StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken)
        let isS2: bool = !isS4 && LlvmExprP3.isSimd2StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken)
        if isS4 || isS2 {
            let spV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
            let idxV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% 1]), &ir, &bst, &cpool)
            return LlvmExprEmit.emitSimdStaticLoad(isSimd2: isS2, spV: spV, idxRaw: idxV, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        if callee == 0 && bst.count >= 22 && bst[21] != 0xFFFF_FFFF {
            return LlvmExprLower.lowerStructCtor(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool)
        }
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP5.shouldLowerAsImplicitEnum(src, tokens, ast, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, bst) {
            let tagVal: LlvmVal = LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: nameToken, &ir, &bst, &cpool)
            if argc == 0 || tagVal.ty.id != 13 { return tagVal }
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 4, &pk, &ir, &bst, &cpool)
            return LlvmExprP1.packEnumPayloads(tagVal: tagVal, pk[0..4], pk[4..8], argc: rn, &ir, &bst)
        }
        let ck: u32 = LlvmExprP3.resolveCallKind(src, tokens, ast, extra, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, argumentOffset: argOff, argc: argc)
        if ck == 1 {
            if (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x6E617053, len: 4) {
                var sm = Span<u32>(stack: 3)
                let stkV: LlvmVal = LlvmExprEmit2.checkSpanCtor(src, tokens, ast, extra, node: node, &sm, &ir, &bst)
                if sm[0] == 0 { return stkV }
                let cntRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool)
                return LlvmExprEmit.emitSpanHeapAlloc(src, tokens, etok: AstArena.nodeToken(ast, node), isMapped: sm[1] != 0, cntRaw: cntRaw, &ir, &bst, &cpool)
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
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP4.checkArityForDefaults(ast, syms, &callMeta, &bst) {
            let fullP: usize = callMeta[6] as usize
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
        var nArgs: usize = callMeta[4] as usize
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

    pub static fun lowerTypedInitialize(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if ik == AstKind.stringLiteral() && (ty.id == 7 || (ty.id == 13 && bst.count >= 22 && LlvmStrOps.isSubstringToken(src, tokens, tok: bst[21]))) { return LlvmStrOps.tryEmitTypedStringLit(src, tokens, ast, litNode: initializeN, tyId: ty.id, &ir, &bst, &cpool) }
        if ik == AstKind.call() && AstArena.nodeA(ast, initializeN) == 0 && LlvmExprP1.isSpanType(ty.id) {
            var sm = Span<u32>(stack: 3)
            let sv: LlvmVal = LlvmExprEmit2.checkDotSpanCtor(src, tokens, ast, extra, initializeN: initializeN, ty: ty, &sm, &ir, &bst)
            return sm[0] == 0 ? sv : LlvmExprEmit2.finishDotSpanHeap(ty: ty, isMapped: sm[1] != 0, cntRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool), &ir, &bst, &cpool)
        }
        if AstArena.nodeKind(ast, initializeN) == AstKind.structLiteral() && LlvmExprP1.isSpanType(ty.id) {
            let off: usize = AstArena.nodeA(ast, initializeN) as usize
            let cnt: usize = AstArena.nodeB(ast, initializeN) as usize
            let sp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: cnt as u64)
            for i in 0..cnt {
                if off +% i >= extra.count { continue }
                LlvmBuilder.storeSpan(&ir, &bst, sp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), i as u64), LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[off +% i], &ir, &bst, &cpool))
            }
            return sp
        }
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, &ir, &bst, &cpool)
        (ty.id == 13 && v.ty.id != 13) ? LlvmExprEmit.wrapOptionalSome(v: v, &ir, &bst) : v
    }

    private static fun lowerBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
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
            let rhsRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)
            return LlvmExprEmit2.endNilCoalesce(someRaw: someRaw, rhsRaw: rhsRaw, meta, &ir, &bst)
        }
        if op == 66 || op == 68 {
            return LlvmExprLower.lowerShortCircuit(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, isAnd: op == 66, &ir, &bst, &cpool)
        }
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        let prevL: u32 = LlvmExprP5.pushBinaryPeerOwner(src, tokens, ast, lvars, op: op, peerNode: rhsN, &bst)
        let lRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, lhsN, &ir, &bst, &cpool)
        let prevR: u32 = LlvmExprP5.restoreAndPushPeer(src, tokens, ast, lvars, prev: prevL, op: op, peerNode: lhsN, &bst)
        let rRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, rhsN, &ir, &bst, &cpool)
        if bst.count >= 22 { bst[21] = prevR }
        LlvmExprEmit2.finishBinaryOp(src, tokens, ast, extra, syms, lvars, node: node, lRaw: lRaw, rRaw: rRaw, &ir, &bst, &cpool)
    }

    private static fun lowerAtom(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        switch AstArena.nodeKind(ast, node) {
            case 30 { return LlvmExprP2.lowerNumOrNoopLit(src, tokens, ast, node: node, &ir, &bst) }
            case 31 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), AstArena.nodeAux(ast, node) != 0 ? 1 : 0) }
            case 32 { return LlvmExprEmit2.emitStringConstAtom(ast, node: node, &ir, &bst) }
            case 33 { return LlvmExprEmit2.emitCharConstAtom(src, tokens, ast, node: node, &ir, &bst) }
            case 34 { return LlvmExprP2.lowerIdent(src, tokens, ast, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 35 { return LlvmExprEmit.emitUnaryOp(op: AstArena.nodeAux(ast, node), sub: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst) }
            case 36 { return LlvmExprLower.lowerBinary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, &ir, &bst, &cpool) }
            case 37 { return LlvmExprLower.lowerTernary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            default { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        }
    }

    pub static fun lower(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if node == 0 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k <= 37 { return LlvmExprLower.lowerAtom(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
        if k == 38 { return LlvmExprLower.lowerCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
        switch k {
            case 39 { return LlvmBuilder.loadSpan(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)) }
            case 40 { return LlvmExprLower.lowerMember(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, &ir, &bst, &cpool) }
            case 41 { return LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), to: LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, node)))) }
            case 44 { return LlvmExprEmit.emitTryDisarmed(src, tokens, ast, innerN: AstArena.nodeA(ast, node), v: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), &ir, &bst) }
            case 46 {
                let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
                let off: usize = AstArena.nodeB(ast, node) as usize
                let loN: u32 = off < extra.count ? extra[off] : 0
                let hiN: u32 = off +% 1 < extra.count ? extra[off +% 1] : 0
                let lowV: LlvmVal = loN != 0 ? LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, loN, &ir, &bst, &cpool) : LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
                let rawHigh: LlvmVal = hiN != 0 ? LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hiN, &ir, &bst, &cpool) : LlvmBuilder.spanLength(&ir, &bst, sp)
                return LlvmExprEmit.finishSlice(isInclusive: AstArena.nodeAux(ast, node) != 0, sp: sp, lowV: lowV, rawHigh: rawHigh, &ir, &bst)
            }
            case 53 {
                let off: usize = AstArena.nodeA(ast, node) as usize
                let cnt: usize = AstArena.nodeAux(ast, node) as usize
                if cnt > 8 && bst.count >= 32 { bst[31] = bst[31] +% 1 }
                let lim: usize = cnt <= 8 ? cnt : 8
                var rr = Span<u32>(stack: 8)
                var rt = Span<u32>(stack: 8)
                var n: usize = 0
                for i in 0..lim {
                    if off +% i >= extra.count { continue }
                    let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, extra[off +% i], &ir, &bst, &cpool)
                    rr[n] = ev.reg
                    rt[n] = ev.ty.id
                    n = n +% 1
                }
                return LlvmExprEmit2.emitTupleObj(rr, rt, lim: n, &ir, &bst)
            }
            case 54 { return LlvmBuilder.fnRef(&ir, &bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40) }
            default { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0) }
        }
    }
}
