/// Specialized Call, Constructor, Instance-Dispatch, and String-Interpolation LLVM Lowering (`proven`).
///
/// Extracted from `LlvmExprLower` (`compiler.emit.llvm_lower_expr`) to keep the core expression
/// dispatcher concise and readable with idiomatic multi-line control flow under the 500-line ceiling.
proven mod compiler.emit.llvm_lower_call

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.emit.llvm_array_mw
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_emit
use compiler.emit.llvm_expr_emit2
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_prim_props
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_simd_ops
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_sync
use compiler.emit.llvm_text_opt
use compiler.emit.string_decode
use compiler.sema.symbols
use compiler.sema.symbols_proto
/// Call-dispatch, struct constructor, and string-interpolation LLVM IR lowerer.
pub struct LlvmCallLower {
    private static fun fillDefaultMemberwiseFields(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ stInfo: Span<u32>, writtenMask: u64, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> u32 {
        var defMeta = Span<u32>(stack: 64)
        let defCnt: usize = LlvmTextOpt.collectMissingDefaultFields(src, tokens, ast, extra, syms, effOwner: stInfo[0], ss: stInfo[1], writtenMask: writtenMask, bst, &defMeta)
        var curReg: u32 = stInfo[2]
        for k in 0..defCnt {
            let dNode: u32 = defMeta[k *% 4]
            let expTy = LlvmTy.fromIdentifier(defMeta[k *% 4 +% 3])
            let dRaw: LlvmVal = (expTy.id == 7 && AstArena.nodeKind(ast, dNode) == AstKind.stringLiteral) ? LlvmExprEmit2.emitStringSpanLit(src, tokens, ast, initializeN: dNode, &ir, &bst) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, dNode, &ir, &bst, &cpool)
            let dv: LlvmVal = (expTy.id == 13 && dRaw.ty.id != 13) ? LlvmExprEmit.wrapOptionalSome(v: dRaw, &ir, &bst) : LlvmBuilder.coerce(&ir, &bst, dRaw, to: expTy)
            curReg = LlvmObjOps.objectSetRange(&ir, &bst, LlvmVal(reg: curReg, ty: LlvmTy.userObject), fieldIndex: defMeta[k *% 4 +% 1], width: defMeta[k *% 4 +% 2], dv).reg
        }
        curReg
    }
    private static fun writeOneMemberwiseArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ stInfo: Span<u32>, wrap: u32, idx: usize, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> u32 {
        let enumFv: LlvmVal = LlvmExprP5.tryLowerMemberwiseEnumArg(src, tokens, ast, syms, ownerToken: stInfo[0], argWrap: wrap, &ir, &bst, &cpool)
        let rawFv: LlvmVal = enumFv.ty.id != 0 ? enumFv : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, wrap), &ir, &bst, &cpool)
        let rawLbl: u32 = AstArena.nodeToken(ast, wrap)
        var gpTok = Span<u32>(stack: 1)
        if (rawFv.ty.id == 13 || (rawFv.ty.id >= 45 && rawFv.ty.id <= 48)) && (rawLbl > 0 ? SemaProto.isGenericFieldOfStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: stInfo[0], fieldTok: rawLbl -% 1, &gpTok) : SemaProto.isBoundedGenericStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: stInfo[0])) { return LlvmObjOps.objectSetRange(&ir, &bst, LlvmVal(reg: stInfo[2], ty: LlvmTy.userObject), fieldIndex: 32, width: 16, LlvmObjOps.unpackCompactToObj(&ir, &bst, rawFv)).reg }
        LlvmExprEmit.writeMemberwiseField(src, tokens, ast, syms, effOwner: stInfo[0], ss: stInfo[1], wrap: wrap, idx: idx, curReg: stInfo[2], rawFv: rawFv, &ir, &bst)
    }
    private static fun lowerMemberwiseStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, nameToken: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let effOwner: u32 = LlvmTextOpt.resolveStructOwner(src, tokens, nameToken: nameToken, bst)
        let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: effOwner))
        if argc > 64 { LlvmEmitErr.record(&bst, code: LlvmEmitErr.structOver64Words(), tok: nameToken)
            return LlvmObjOps.objectZero(&ir, &bst) }
        let fullArity: bool = ss != 0xFFFF_FFFF && argc == (SemaTable.symbolParameterCount(syms, ss) as usize)
        var stInfo = Span<u32>(stack: 3)
        stInfo[0] = effOwner
        stInfo[1] = ss
        stInfo[2] = fullArity ? LlvmObjOps.objectUndef(&ir, &bst).reg : LlvmObjOps.objectZero(&ir, &bst).reg
        var writtenMask: u64 = 0
        for i in 0..argc {
            if argOff +% i >= extra.count { continue }
            let wrap: u32 = extra[argOff +% i]
            let sl: u32 = LlvmExprP5.memberwiseFieldSlot(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: i)
            if sl < 64 { writtenMask |= (1 << sl) }
            stInfo[2] = LlvmCallLower.writeOneMemberwiseArg(src, tokens, ast, extra, syms, lvars, stInfo, wrap: wrap, idx: i, &ir, &bst, &cpool)
        }
        if !fullArity && ss != 0xFFFF_FFFF { stInfo[2] = LlvmCallLower.fillDefaultMemberwiseFields(src, tokens, ast, extra, syms, lvars, stInfo, writtenMask: writtenMask, &ir, &bst, &cpool) }
        LlvmVal(reg: stInfo[2], ty: LlvmTy.userObject)
    }
    /// Lowers struct constructors (builtin tuples/spans, explicit `init`, conversion ctors, and memberwise literals).
    pub static fun lowerStructCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let nameToken: u32 = LlvmCollections.effectiveCtorToken(ast, calleeN: AstArena.nodeA(ast, node), bst)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let bi: u32 = LlvmStrOps.isCompilerBuiltinStruct(src, (nameToken as usize) < tokens.count ? tokens[nameToken as usize] : 0)
        if bi == 2 { return LlvmBuilder.makeStruct2(&ir, &bst, LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 1, &ir, &bst, &cpool)) }
        if bi != 0 { return LlvmBuilder.makeStruct1(&ir, &bst, structType: LlvmTy.fromIdentifier(bi), LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool)) }
        let initSym: u32 = LlvmExprP5.shouldDispatchInit(src, tokens, ast, extra, syms, bst, ownerToken: nameToken, argOff: argOff, argc: argc)
        if initSym != 0xFFFF_FFFF {
            var ar = Span<u32>(stack: 24)
            var at = Span<u32>(stack: 24)
            var cm = Span<u32>(stack: 8)
            cm[0] = initSym
            cm[5] = node
            let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
            let itok: u32 = LlvmExprEmit2.resolveInitTok(src, tokens, ast, extra, syms, initSym: initSym, node: node, nArgs: nArgs)
            let cRetId: u32 = SemaTable.compactObjTyByPrefix(syms, symCount: bst[25], ownerPrefHash: SemaTable.ownerPrefixHash(src, tokens, ownerToken: nameToken))
            return LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: nameToken, nameToken: itok, ar, at, argc: nArgs, returnType: LlvmTy.fromIdentifier(cRetId)))
        }
        let convK: u32 = LlvmCollections.convCtorKind(src, tokens, ast, extra, nameToken: nameToken, argOff: argOff, argc: argc)
        if convK != 0 {
            let argN: u32 = AstArena.nodeA(ast, extra[argOff])
            return LlvmCollections.emitConvCtor(syms, kind: convK, srcVal: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argN, &ir, &bst, &cpool), srcPref: LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: argN, depth: 0), &ir, &bst, &cpool)
        }
        LlvmCallLower.lowerMemberwiseStruct(src, tokens, ast, extra, syms, lvars, nameToken: nameToken, node: node, &ir, &bst, &cpool)
    }
    private static fun tryLowerPrimInstanceCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, sv: LlvmVal, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let nameToken: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, node))
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if callMeta[0] != 0xFFFF_FFFF || !LlvmPrimProps.isPrimMethodCall(src, tokens, sv: sv, nameToken: nameToken, argc: argc) { return sv }
        let a0: LlvmVal = argc == 1 && argOff < extra.count ? LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
        let pv: LlvmVal = LlvmPrimProps.tryEmitMethodCall(src, tokens, sv: sv, nameToken: nameToken, arg0: a0, argc: argc, &ir, &bst)
        if pv.ty.id != 0 { callMeta[17] = 1
            return pv }
        sv
    }
    private static fun lowerInstancePostRecv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, sv: LlvmVal, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        var meta = Span<u32>(stack: 1)
        let oppK: u32 = LlvmComputedOps.classifyOpportunisticCall(src, tokens, syms, bst, symIdx: callMeta[0], mtok: nameToken, argc: argc, recvPref: LlvmExprP1.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: recvN, depth: 0), &meta)
        if oppK == 1 { callMeta[17] = 1
            return LlvmExprP1.lowerObjectField(src, tokens, ast, extra, syms, lvars, sv, baseN: recvN, btok: AstArena.nodeToken(ast, recvN), mtok: nameToken, &ir, &bst) }
        if oppK == 2 && argOff < extra.count {
            let hn: u32 = AstArena.nodeA(ast, extra[argOff])
            let hp: LlvmVal = AstArena.nodeKind(ast, hn) == AstKind.ident ? LlvmVal(reg: LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, hn), lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hn, &ir, &bst, &cpool)
            return LlvmComputedOps.emitOpportunisticPodHash(hasherPtr: hp, val: sv, wordCount: meta[0], &ir, &bst, &cpool)
        }
        if LlvmCollections.isPrimHashCall(src, tokens, sv: sv, nameToken: nameToken, argc: argc) && argOff < extra.count {
            let hn: u32 = AstArena.nodeA(ast, extra[argOff])
            let hp: LlvmVal = AstArena.nodeKind(ast, hn) == AstKind.ident ? LlvmVal(reg: LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, hn), lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, hn, &ir, &bst, &cpool)
            return LlvmCollections.emitPrimitiveHash(hasherPtr: hp, val: sv, &ir, &bst, &cpool)
        }
        if argc == 0 && LlvmExprP3.isDeallocateCall(src, tokens, sv: sv, nameToken: nameToken) { LlvmRaii.disarmExpr(src, tokens, ast, exprNode: recvN, &ir, &bst)
            return LlvmExprP3.lowerSpanDeallocate(sv, &ir, &bst, &cpool) }
        let st: u32 = LlvmExprEmit2.simdMethodSynthTok(src, tokens, tyId: sv.ty.id, nameToken: nameToken)
        if st != 0 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 3, &pk, &ir, &bst, &cpool)
            return sv.ty.id >= 50 ? LlvmSimdOps.emitSimd8AnyMethod(sv: sv, synthTok: st, pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool) : LlvmExprEmit.emitSimdMethod(sv: sv, synthTok: st, pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        LlvmCallLower.tryLowerPrimInstanceCall(src, tokens, ast, extra, syms, lvars, &callMeta, sv: sv, node: node, &ir, &bst, &cpool)
    }
    /// Lowers instance-method fast paths (`Hasher.combine`, `Mutex.withLock`, `Atomic<T>`, primitive `.hash`, `Span.deallocate`, SIMD methods).
    pub static fun lowerInstanceDispatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP3.isHasherCombineCall(src, tokens, ownerToken: callMeta[3], nameToken: nameToken, argc: argc) {
            let ptrReg: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident ? (LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, &ir, &bst, &cpool).reg
            return LlvmExprEmit.emitHasherCombine(ptrReg: ptrReg, av: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool), &ir, &bst, &cpool)
        }
        if LlvmSync.isMutexWithLock(src, tokens, ownerToken: callMeta[3], nameToken: nameToken) && AstArena.nodeKind(ast, recvN) == AstKind.ident {
            return LlvmSync.lowerMutexWithLock(mPtrReg: LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF, lbTok: LlvmSync.closureLbToken(ast, extra, argOff: argOff, argIdx: 0, argc: argc), lvars, &ir, &bst, &cpool)
        }
        var aInfo = Span<u32>(stack: 3)
        let aMode: u32 = LlvmExprEmit2.checkAtomicDispatch(src, tokens, ast, lvars, ownerToken: callMeta[3], nameToken: nameToken, recvN: recvN, &aInfo, &bst)
        if aMode == 1 { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0) }
        if aMode == 2 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 2, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitAtomicMethod(ptrReg: aInfo[1], isA32: aInfo[2] != 0, synthTok: aInfo[0], pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        var mwInfo = Span<u32>(stack: 3)
        let mwKind: u32 = LlvmArrayMw.checkCall(src, tokens, ast, syms, lvars, nameToken: nameToken, recvN: recvN, argc: argc, &mwInfo, &ir, &bst)
        if mwKind != 0 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 2, &pk, &ir, &bst, &cpool)
            callMeta[17] = 1
            return LlvmArrayMw.emitMethod(kind: mwKind, ptrReg: mwInfo[0], words: mwInfo[1], pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        let sv: LlvmVal = LlvmExprLower.lowerReceiverVal(src, tokens, ast, extra, syms, lvars, symbolIndex: callMeta[0], recvN: recvN, &callMeta, &ir, &bst, &cpool)
        LlvmCallLower.lowerInstancePostRecv(src, tokens, ast, extra, syms, lvars, &callMeta, sv: sv, node: node, &ir, &bst, &cpool)
    }
    private static fun lowerSimd8WideStaticCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, kind: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let nameToken: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, node))
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        var rArr = Span<u32>(stack: 8)
        var tArr = Span<u32>(stack: 8)
        let lim: usize = argc <= 8 ? argc : 8
        for i in 0..lim {
            let av: LlvmVal = LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: i, &ir, &bst, &cpool)
            rArr[i] = av.reg
            tArr[i] = av.ty.id
        }
        LlvmSimdOps.emitSimd8WideStatic(src, tokens, kind: kind, nameToken: nameToken, rArr, tArr, argc: lim, &ir, &bst, &cpool)
    }
    private static fun lowerSpecialCallTail(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, rtk: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let s8k: u32 = LlvmSimdOps.simd8WideStaticKind(src, tokens, ast, rtk: rtk, node: node)
        if s8k != 0 { return LlvmCallLower.lowerSimd8WideStaticCall(src, tokens, ast, extra, syms, lvars, kind: s8k, node: node, &ir, &bst, &cpool) }
        if LlvmExprEmit2.isSimd4F32StaticCall(src, tokens, ast, rtk: rtk, node: node) {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 4, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitSimd4F32Static(src, tokens, nameToken: nameToken, pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        if argc == 2 && AstArena.nodeKind(ast, callee) == AstKind.member && LlvmSync.isTaskGroupRun(src, tokens, ownerToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)), nameToken: nameToken) {
            return LlvmSync.lowerTaskGroupRun(workersRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), lbTok: LlvmSync.closureLbToken(ast, extra, argOff: argOff, argIdx: 1, argc: argc), lvars, &ir, &bst, &cpool)
        }
        let isS4: bool = LlvmExprP3.isSimd4StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken)
        let isS2: bool = !isS4 && LlvmExprP3.isSimd2StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken)
        if isS4 || isS2 { return LlvmExprEmit.emitSimdStaticLoad(isSimd2: isS2, spV: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), idxRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 1, &ir, &bst, &cpool), &ir, &bst, &cpool) }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Lowers special builtin static calls (`Span.allocate`, `UnsafeRawBuffer`, `ConstantTime`, `Simd4<f32>`, `TaskGroup.run`, `Simd*.load`).
    pub static fun lowerSpecialCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, rtk: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP3.isSpanStaticAllocate(src, tokens, ast, callee: callee, nameToken: nameToken, argc: argc) { return LlvmExprEmit.emitSpanHeapAllocRaw(src, tokens, etok: AstArena.nodeToken(ast, node), cntRaw: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), &ir, &bst, &cpool) }
        let fbKind: u32 = LlvmPrimProps.staticFromBitsKind(src, tokens, ast, callee: callee, nameToken: nameToken, argc: argc)
        if fbKind != 0 && argOff < extra.count { return LlvmPrimProps.emitFromBits(isF64: fbKind == 2, rawBits: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), &ir, &bst) }
        var rbInfo = Span<u32>(stack: 3)
        let rbFast: LlvmVal = LlvmExprEmit2.checkRawBufGeneric(src, tokens, ast, rtk: rtk, nameToken: nameToken, node: node, &rbInfo, &ir, &bst)
        if rbInfo[0] == 1 { return rbFast }
        if rbInfo[0] == 2 {
            var pk = Span<u32>(stack: 8)
            let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 3, &pk, &ir, &bst, &cpool)
            return LlvmExprEmit.emitRawBufGeneric(gk: rbInfo[1], ec: rbInfo[2], pk[0..4], pk[4..8], argc: rn, &ir, &bst, &cpool)
        }
        if argc == 3 && LlvmExprP3.isConstantTimeSelect(src, tokens, rtk: rtk, nameToken: nameToken) {
            let condRaw: LlvmVal = LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool)
            let aV: LlvmVal = LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 1, &ir, &bst, &cpool)
            let bRaw: LlvmVal = LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 2, &ir, &bst, &cpool)
            return LlvmExprEmit.emitCtSelect(condRaw: condRaw, aV: aV, bRaw: bRaw, &ir, &bst, &cpool)
        }
        if argc == 1 && argOff < extra.count && LlvmExprP3.isConstantTimeWipe(src, tokens, rtk: rtk, nameToken: nameToken) {
            return LlvmExprEmit.emitCtWipe(spV: LlvmExprLower.evalArg(src, tokens, ast, extra, syms, lvars, argOff: argOff, idx: 0, &ir, &bst, &cpool), &ir, &bst, &cpool)
        }
        LlvmCallLower.lowerSpecialCallTail(src, tokens, ast, extra, syms, lvars, rtk: rtk, node: node, &ir, &bst, &cpool)
    }
    private static fun unpackRegThrowResult(
        isRegThrow: bool, rawRes: LlvmVal, retId: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if !isRegThrow {
            if bst.count >= 214 { bst[211] = 0 }
            return rawRes
        }
        let val64: LlvmVal = LlvmBuilder.getField(&ir, &bst, rawRes, fieldIndex: 0, fieldType: LlvmTy.i64)
        let err64: LlvmVal = LlvmBuilder.getField(&ir, &bst, rawRes, fieldIndex: 1, fieldType: LlvmTy.i64)
        let isErr: LlvmVal = LlvmBuilder.getField(&ir, &bst, rawRes, fieldIndex: 2, fieldType: LlvmTy.i1)
        if bst.count >= 214 {
            bst[211] = 1
            bst[212] = err64.reg
            bst[213] = isErr.reg
        }
        retId == 0 ? LlvmVal(reg: 0, ty: LlvmTy.voidType) : LlvmBuilder.coerce(&ir, &bst, val64, to: LlvmTy.fromIdentifier(retId))
    }
    private static fun unpackCallResult(
        isRegThrow: bool, callRetId: u32, rawRes: LlvmVal, retId: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if !isRegThrow && callRetId >= 45 && callRetId <= 48 {
            if bst.count >= 214 { bst[211] = 0 }
            return LlvmObjOps.unpackCompactToObj(&ir, &bst, rawRes)
        }
        LlvmCallLower.unpackRegThrowResult(isRegThrow: isRegThrow, rawRes: rawRes, retId: retId, &ir, &bst)
    }
    private static fun effectiveCallRetId(_ syms: Span<u64>, symCount: u32, symIdx: u32, isRegThrow: bool, retId: u32) -> u32 {
        if isRegThrow { return LlvmTy.regThrow.id }
        (retId == 13 && symIdx != 0xFFFF_FFFF) ? SemaTable.symbolCompactReturnTyId(syms, symCount: symCount, symIdx) : retId
    }
    private static fun tryLowerGenFieldRecv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, recvN: u32, symIdx: u32, outInfo: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let none = LlvmVal(reg: 0, ty: LlvmTy.voidType)
        if bst.count < 252 || bst[250] == 0 || bst[251] == 0 || AstArena.nodeKind(ast, recvN) != AstKind.member { return none }
        let baseN: u32 = AstArena.nodeA(ast, recvN)
        if AstArena.nodeKind(ast, baseN) != AstKind.ident { return none }
        let bTok: u32 = AstArena.nodeToken(ast, baseN)
        var gpTok = Span<u32>(stack: 1)
        if !SemaProto.isGenericFieldOfStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: LlvmObjOps.lvarOwner(src, tokens, bTok, lvars, bst), fieldTok: AstArena.nodeToken(ast, recvN), &gpTok) { return none }
        let lv: LlvmVal = LlvmExprP1.lvarFind(src, tokens, bTok, lvars, bst)
        let isPtr: bool = lv.ty.id == 6 || (lv.reg & 0xFFFF_0000) == 0
        let curSelf: LlvmVal = isPtr ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.pointerType), LlvmTy.userObject) : lv
        let innerV: LlvmVal = LlvmObjOps.objectGetRange(&ir, &bst, curSelf, fieldIndex: 32, width: 16, fieldType: LlvmTy.userObject)
        if !LlvmExprP2.isMemberReceiverPtr(syms, symbolIndex: symIdx) { return innerV }
        let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        LlvmBuilder.store(&ir, &bst, innerV, into: tmp, ty: LlvmTy.userObject)
        outInfo[0] = tmp.reg
        outInfo[1] = lv.reg & 0xFFFF
        tmp
    }
    private static fun writeBackGenFieldRecv(_ syms: Span<u64>, symIdx: u32, _ genInfo: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) {
        if genInfo[0] == 0 || symIdx == 0xFFFF_FFFF || !SemaTable.symbolMutatesReceiver(syms, symIdx) { return }
        let bptr = LlvmVal(reg: genInfo[1], ty: LlvmTy.pointerType)
        let upd: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: genInfo[0], ty: LlvmTy.pointerType), LlvmTy.userObject)
        let cur: LlvmVal = LlvmBuilder.load(&ir, &bst, bptr, LlvmTy.userObject)
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectSetRange(&ir, &bst, cur, fieldIndex: 32, width: 16, upd), into: bptr, ty: LlvmTy.userObject)
    }
    private static fun dispatchInstanceOrGenField(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ tgt: Span<u32>, cm: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let node: u32 = cm[5]
        let callee: u32 = AstArena.nodeA(ast, node)
        var gi = Span<u32>(stack: 2)
        let gfV: LlvmVal = LlvmCallLower.tryLowerGenFieldRecv(src, tokens, ast, extra, syms, lvars, recvN: AstArena.nodeA(ast, callee), symIdx: cm[0], &gi, &ir, &bst)
        if gfV.ty.id != 0 { cm[18] = gi[0]
            cm[19] = gi[1]
            return gfV }
        let sv: LlvmVal = LlvmCallLower.lowerInstanceDispatch(src, tokens, ast, extra, syms, lvars, &cm, node: node, &ir, &bst, &cpool)
        if (sv.reg == 0xFFFF_FFFF && sv.ty.id == 0) || cm[17] != 0 || LlvmExprP5.wasHandledByInstanceDispatch(src, tokens, sv: sv, rtk: cm[1], symbolIndex: tgt[1], ownerToken: tgt[0], nameToken: AstArena.nodeToken(ast, callee)) { cm[17] = 1 }
        sv
    }
    private static fun lowerCallResolved(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ tgt: Span<u32>, rtk: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        var ar = Span<u32>(stack: 24)
        var at = Span<u32>(stack: 24)
        var cm = Span<u32>(stack: 20)
        var indInfo = Span<u32>(stack: 2)
        if LlvmExprEmit2.prepareIndirectCall(src, tokens, ast, lvars, tgt, rtk: rtk, node: node, &cm, &indInfo, &ir, &bst) {
            let nInd: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDE, nameToken: indInfo[0], ar, at, argc: nInd, returnType: LlvmTy.fromIdentifier(indInfo[1]))
        }
        if tgt[1] != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, tgt[1]) == 0x80 {
            let nEnum: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 4, &ar, &ir, &bst, &cpool)
            return LlvmTextOpt.emitQualifiedEnumCtor(syms, symIdx: tgt[1], ar[0..4], ar[4..8], argc: nEnum, &ir, &bst)
        }
        let specV: LlvmVal = LlvmCallLower.lowerSpecialCall(src, tokens, ast, extra, syms, lvars, rtk: rtk, node: node, &ir, &bst, &cpool)
        if specV.ty.id != 0 || specV.reg == 0xFFFF_FFFF { return specV.ty.id != 0 ? specV : LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let retId: u32 = LlvmExprEmit2.initCallMeta(src, tokens, syms, tgt, rtk: rtk, nameToken: nameToken, node: node, &cm)
        if LlvmExprP5.isInstanceMemberCall(src, tokens, ast, callee: callee) {
            let sv: LlvmVal = LlvmCallLower.dispatchInstanceOrGenField(src, tokens, ast, extra, syms, lvars, tgt, &cm, &ir, &bst, &cpool)
            if cm[17] != 0 { return sv.reg == 0xFFFF_FFFF && sv.ty.id == 0 ? LlvmVal(reg: 0, ty: LlvmTy.voidType) : sv }
            ar[0] = sv.reg
            at[0] = sv.ty.id
            cm[4] = 1
        }
        let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, &cm, &ar, &at, &ir, &bst, &cpool)
        let isRegThrowCall: bool = cm[0] != 0xFFFF_FFFF && SemaTable.symbolUsesRegThrows(syms, cm[0])
        let callRetId: u32 = LlvmCallLower.effectiveCallRetId(syms, symCount: bst[25], symIdx: cm[0], isRegThrow: isRegThrowCall, retId: retId)
        let rawRes: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: tgt[2], nameToken: tgt[3], ar, at, argc: nArgs, returnType: LlvmTy.fromIdentifier(callRetId))
        LlvmCallLower.writeBackGenFieldRecv(syms, symIdx: cm[0], cm[18..20], &ir, &bst)
        LlvmExprEmit2.finishCallWriteBacks(src, tokens, ast, syms, lvars, callee: callee, cm, &ir, &bst)
        LlvmTextOpt.tryUnpackGenericFloatCallRet(src, tokens, ast, lvars, callee: callee, nameToken: nameToken, res: LlvmCallLower.unpackCallResult(isRegThrow: isRegThrowCall, callRetId: callRetId, rawRes: rawRes, retId: retId, &ir, &bst), &ir, &bst)
    }
    private static fun lowerCtorOrSpanCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, nameToken: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if (nameToken as usize) < tokens.count && AstArena.tokenMatches(src, tokens[nameToken as usize], b"Span") {
            var sm = Span<u32>(stack: 3)
            let stkV: LlvmVal = LlvmExprEmit2.checkSpanCtor(src, tokens, ast, extra, node: node, &sm, &ir, &bst)
            if sm[0] == 0 { return stkV }
            let cntRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool)
            if sm[0] == 2 { return LlvmExprEmit2.emitSpanFromPtr(src, tokens, etok: AstArena.nodeToken(ast, node), ptrRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[1], &ir, &bst, &cpool), cntRaw: cntRaw, &ir, &bst, &cpool) }
            return LlvmExprEmit.emitSpanHeapAlloc(src, tokens, etok: AstArena.nodeToken(ast, node), isMapped: sm[1] != 0, cntRaw: cntRaw, &ir, &bst, &cpool)
        }
        let osV: LlvmVal = LlvmObjRender.tryLowerOutputSpanStack(src, tokens, ast, extra, nameToken: nameToken, node: node, &ir, &bst)
        osV.ty.id != 0 ? osV : LlvmCallLower.lowerStructCtor(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool)
    }
    private static fun lowerImplicitEnumCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, nameToken: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let tagVal: LlvmVal = LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: nameToken, &ir, &bst, &cpool)
        if AstArena.nodeAux(ast, node) == 0 || tagVal.ty.id != 13 { return tagVal }
        var pk = Span<u32>(stack: 8)
        let rn: usize = LlvmExprLower.evalRawArgs(src, tokens, ast, extra, syms, lvars, node: node, maxN: 4, &pk, &ir, &bst, &cpool)
        LlvmExprP1.packEnumPayloads(tagVal: tagVal, pk[0..4], pk[4..8], argc: rn, &ir, &bst)
    }
    private static fun lowerTestAssertCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, kind: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let argOff = AstArena.nodeB(ast, node) as usize
        if AstArena.nodeAux(ast, node) == 0 || argOff >= extra.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        bst[76] = 1
        let _a: LlvmVal = LlvmExprEmit.emitTestAssertBranch(kind: kind, condRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool), failLine: LlvmEmitErr.tokenLineNumber(src, tokens, tokIdx: AstArena.nodeToken(ast, AstArena.nodeA(ast, node))), &ir, &bst, &cpool)
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    private static fun resolveActiveXmodRecv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32, node: u32, tgt: inout Span<u32>) -> u64 {
        let recvN: u32 = AstArena.nodeA(ast, callee)
        var gaBox = Span<u32>(stack: 1)
        var rPref: u64 = LlvmProto.activeParamPref(src, tokens, ast, syms, exprNode: recvN, bst, &gaBox)
        if rPref == 0 && bst.count >= 252 && bst[250] != 0 && (bst[251] & 0x8000_0000) != 0 && AstArena.nodeKind(ast, recvN) == AstKind.member && AstArena.nodeKind(ast, AstArena.nodeA(ast, recvN)) == AstKind.ident {
            var gpTok = Span<u32>(stack: 1)
            if SemaProto.isGenericFieldOfStruct(src, tokens, ast, extra, syms, symCount: bst[25], ownerTok: LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, AstArena.nodeA(ast, recvN)), lvars, bst), fieldTok: AstArena.nodeToken(ast, recvN), &gpTok) { rPref = SemaProto.structPrefixBySym(syms, symIdx: bst[251] & 0x7FFF_FFFF) }
        }
        if rPref == 0 { return 0 }
        let ovH: u64 = LlvmExprP5.tryResolveOverloadTarget(src, tokens, ast, extra, syms, symbolCount: bst[25], ownerToken: 0xFFFF_FFFF, ownerPref: rPref, nameToken: nameToken, node: node, hasRecv: true)
        let effH: u64 = ovH != 0 ? ovH : SemaTable.qualHashFromPrefix(rPref, src, tokens, nameToken: nameToken)
        let mSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], effH)
        if mSym == 0xFFFF_FFFF { return rPref }
        tgt[1] = mSym
        let finalH: u64 = gaBox[0] != 0xFFFF_FFFF ? SemaProto.taggedQualHash(src, tokens, ownerPrefix: rPref, nameToken: nameToken, tag: SemaProto.opaqueSpecTag(LlvmProto.conformerPrefix(src, tokens, syms, confEnc: gaBox[0]))) : effH
        tgt[2] = Wire.calleeTag | ((finalH & Wire.calleeKeyMask) as u32)
        tgt[3] = ((finalH >> 16) & 0xFFFF_FFFF) as u32
        rPref
    }
    private static fun opaqueArgPref(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, ae: u32, node: u32, anyGen: inout Span<u32>) -> u64 {
        var gaBox = Span<u32>(stack: 1)
        let fwdP: u64 = LlvmProto.activeParamPref(src, tokens, ast, syms, exprNode: ae, bst, &gaBox)
        let bp: u64 = fwdP != 0 ? fwdP : LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: ae, depth: 0)
        if bp == 0 { return 0 }
        let ga: u32 = fwdP != 0 ? gaBox[0] : LlvmProto.resolveGenericStructArgTok(src, tokens, ast, extra, syms, symCount: bst[25], exprNode: ae, beforeNode: node, bst)
        if fwdP != 0 || ga != 0xFFFF_FFFF { anyGen[0] = 1 }
        ga == 0xFFFF_FFFF ? bp : ((bp *% 0x9E37_79B9_7F4A_7C15) ^ LlvmProto.conformerPrefix(src, tokens, syms, confEnc: ga))
    }
    private static fun applyCallMultiOpaque(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, nameToken: u32, node: u32, isInst: bool, recvPref: u64, tgt: inout Span<u32>) {
        var opqs = Span<u32>(stack: 4)
        let nOpq: usize = SemaProto.symOpaqueParamIndices(syms, symIdx: tgt[1], &opqs)
        if nOpq == 0 { return }
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        var prefs = Span<u64>(stack: 4)
        var anyGen = Span<u32>(stack: 1)
        for m in 0..nOpq {
            let ai: usize = isInst && opqs[m] > 0 ? ((opqs[m] -% 1) as usize) : (opqs[m] as usize)
            if ai >= argc || argOff +% ai >= extra.count { return }
            prefs[m] = LlvmCallLower.opaqueArgPref(src, tokens, ast, extra, syms, lvars, bst, ae: AstArena.nodeA(ast, extra[argOff +% ai]), node: node, &anyGen)
            if prefs[m] == 0 { return }
        }
        if nOpq >= 2 || anyGen[0] != 0 { LlvmProto.applyMultiOpaqueTarget(src, tokens, nameToken: nameToken, recvPref: recvPref, prefs, nOpq: nOpq, &tgt) }
    }
    private static fun disambiguateCallTarget(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32, node: u32, tgt: inout Span<u32>) {
        let isInstCall: bool = AstArena.nodeA(ast, callee) != 0 && LlvmExprP5.isInstanceMemberCall(src, tokens, ast, callee: callee)
        let xPref: u64 = (isInstCall && tgt[0] == 0xFFFF_FFFF) ? LlvmCallLower.resolveActiveXmodRecv(src, tokens, ast, extra, syms, lvars, bst, callee: callee, nameToken: nameToken, node: node, &tgt) : 0
        let recvPref: u64 = xPref != 0 ? xPref : ((tgt[0] == 0xFFFF_FFFF && isInstCall) ? LlvmExprP1.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: 0) : 0)
        if xPref == 0 { LlvmProto.applyCallDisambiguation(src, tokens, ast, extra, syms, bst, callee: callee, nameToken: nameToken, node: node, isInst: isInstCall, recvPref: recvPref, &tgt) }
        if isInstCall && LlvmProto.applyGenStructInstanceTarget(src, tokens, ast, extra, syms, bst, callee: callee, nameToken: nameToken, node: node, &tgt) { return }
        LlvmCallLower.applyCallMultiOpaque(src, tokens, ast, extra, syms, lvars, bst, nameToken: nameToken, node: node, isInst: isInstCall, recvPref: recvPref, &tgt)
    }
    /// Lowers any call AST node (implicit enum/ctor, `Span`, test asserts, indirect fn-ptr, special builtins, or regular call).
    pub static fun lowerCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        if callee == 0 && bst.count >= 22 && bst[21] != 0xFFFF_FFFF { return LlvmCallLower.lowerStructCtor(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool) }
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        if LlvmExprP5.shouldLowerAsImplicitEnum(src, tokens, ast, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, bst) { return LlvmCallLower.lowerImplicitEnumCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, nameToken: nameToken, node: node, &ir, &bst, &cpool) }
        let ck: u32 = LlvmExprP3.resolveCallKind(src, tokens, ast, extra, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, argumentOffset: argOff, argc: argc)
        if ck == 1 { return LlvmCallLower.lowerCtorOrSpanCall(src, tokens, ast, extra, syms, lvars, nameToken: nameToken, node: node, &ir, &bst, &cpool) }
        if ck == 2 { return LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool) }
        if ck == 3 { return LlvmExprP1.lowerStackbuf(src, tokens, ast, extra, mtok: nameToken, argumentOffset: argOff, &ir, &bst) }
        var tgt = Span<u32>(stack: 4)
        LlvmExprP5.resolveCalleeTarget(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, bst, callee: callee, nameToken: nameToken, node: node, &tgt)
        LlvmCallLower.disambiguateCallTarget(src, tokens, ast, extra, syms, lvars, bst, callee: callee, nameToken: nameToken, node: node, &tgt)
        let rtCand: u32 = LlvmRtHeader.builtinRtKind(src, tokens, ownerToken: tgt[0], mtok: nameToken)
        let rtk: u32 = (tgt[1] == 0xFFFF_FFFF || LlvmSimdOps.isSimdStaticOverride(rtCand)) ? rtCand : 0
        let tk: u32 = LlvmExprP3.testAssertKind(src, tokens, ast, tgt, rtk: rtk, callee: callee, bst)
        if tk != 0 { return LlvmCallLower.lowerTestAssertCall(src, tokens, ast, extra, syms, lvars, kind: tk, node: node, &ir, &bst, &cpool) }
        let res: LlvmVal = LlvmCallLower.lowerCallResolved(src, tokens, ast, extra, syms, lvars, tgt, rtk: rtk, node: node, &ir, &bst, &cpool)
        LlvmArrayMw.noteCallReturn(syms, symIndex: tgt[1], res: res, &bst)
        res
    }
    private static fun lowerInterpToken(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ lvars: Span<u64>, _ seg: Span<usize>, decOut: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var trimEnd = Span<usize>(stack: 1)
        let dec: i32 = StringDecode.splitInterpFixed(src, exprStart: seg[2], exprEnd: seg[3], &trimEnd)
        decOut[0] = dec >= 0 ? (dec as u32) : 0xFFFF_FFFF
        var subToks = Span<u64>(stack: 128)
        let tn: usize = StringDecode.lexInterpExpr(src, exprStart: seg[2], exprEnd: trimEnd[0], &subToks)
        if tn == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        var merged: Span<u64> = LlvmStrOps.mergeSubTokens(tokens, subToks, tn: tn)
        var sAst = Span<u32>(stack: 512)
        var sExt = Span<u32>(stack: 256)
        var sSt = Span<u32>(stack: 8)
        AstArena.initializeState(&sSt)
        sSt[0] = tokens.count as u32
        let prevInterp: u32 = bst.count >= 84 ? bst[83] : 0
        if bst.count >= 84 { bst[83] = 1 }
        let exprN: u32 = AstExprParser.parseExpression(src, merged, &sAst, &sExt, &sSt)
        let ev: LlvmVal = LlvmTextOpt.tryDispatchCustomString(src, merged, sAst, sExt, syms, lvars, exprN: exprN, ev: LlvmExprLower.lower(src, merged, sAst, sExt, syms, symbolCount: bst[25], lvars, exprN, &ir, &bst, &cpool), &ir, &bst, &cpool)
        if bst.count >= 84 { bst[83] = prevInterp }
        merged.deallocate()
        ev
    }
    /// Lowers an interpolated string literal (`"a=\(expr)"`) into an accumulated `Span<u8>` buffer.
    pub static fun lowerInterpLiteral(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ lvars: Span<u64>, litTokIdx: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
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
            let ev: LlvmVal = LlvmCallLower.lowerInterpToken(src, tokens, syms, lvars, seg, &decOut, &ir, &bst, &cpool)
            if ev.ty.id != 0 { acc = decOut[0] != 0xFFFF_FFFF ? LlvmStrOps2.interpAppendFixed(acc: acc, v: ev, dec: decOut[0] as i32, &ir, &bst, &cpool) : LlvmStrOps.interpAppendVal(acc: acc, v: ev, &ir, &bst, &cpool) }
        }
        acc
    }
}
test "LlvmExprInit initializes and LlvmCallLower handles empty special-call dispatch" {
    var tokens = Span<u64>(stack: 8)
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 16)
    var syms = Span<u64>(stack: 16)
    var lvars = Span<u64>(stack: 16)
    var ir = Span<u64>(stack: 32)
    var bst = Span<u32>(stack: 96)
    var cpool = Span<u32>(stack: 16)
    expect(LlvmCallLower.lowerSpecialCall("foo()", tokens, ast, extra, syms, lvars, rtk: 0, node: 0, &ir, &bst, &cpool).ty.id == 0)
}
