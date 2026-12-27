/// Typed Batch-C HIR Lowering Directly into `HirArena` (`proven`, `no_alloc`, `no_recursion`).
///
/// Replaces raw UTF-8 text splicing (`SynthCore.push*`) for all 5 Batch-C language features with
/// lossless-span, `HirVerifier`-certified `HirArena` synthesis:
///   1. `@threadLocal var` declarations & zero-arg TLS accessors
///   2. KeyPath `\Root.field` descriptors & typed field projection closures
///   3. 2-word `any P` / `inout any P` existential boxing & witness-table dispatch
///   4. `@export("C")` FFI scalar & zero-copy `Span`/`OutputRawSpan` `(ptr, len)` trampolines
///   5. Structured token-tree declarative `#macro` expansion directly over `HirArena` (hygienic, 0 splicing!)
proven mod compiler.hir.hir_batch_c

use compiler.hir.hir_arena
use compiler.hir.hir_types

/// Typed Batch-C lowering & hygienic HIR macro expander (`proven`, zero UTF-8 text splicing).
pub struct HirBatchC {
    // Canonical Batch-C HIR node flag bits (stored in upper 16 bits of `nodes[base]`)
    pub static var flagThreadLocal: u32 spec { effects no_alloc, no_recursion; ensures result == 0x0010 } { 0x0010 }
    pub static var flagKeyPath: u32 spec { effects no_alloc, no_recursion; ensures result == 0x0400 } { 0x0400 }
    pub static var flagExistentialBox: u32 spec { effects no_alloc, no_recursion; ensures result == 0x0800 } { 0x0800 }
    pub static var flagWitnessCall: u32 spec { effects no_alloc, no_recursion; ensures result == 0x1000 } { 0x1000 }
    pub static var flagFfiExport: u32 spec { effects no_alloc, no_recursion; ensures result == 0x2000 } { 0x2000 }
    pub static var flagMacroParam: u32 spec { effects no_alloc, no_recursion; ensures result == 0x4000 } { 0x4000 }
    pub static var flagMacroExpanded: u32 spec { effects no_alloc, no_recursion; ensures result == 0x8000 } { 0x8000 }

    private static fun wrapSingleStmtFn(
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        stmtH: u32, flags: u32, retTy: u32, paramCount: u32, fnDef: u32, spanOff: u32, spanLen: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && hirNodes.count <= 4_000_000 } {
        let bOff: u32 = hirState[1]
        let _p: bool = HirArena.pushExtra(&hirExtra, &hirState, stmtH)
        let blkH: u32 = HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.block, flags: 0, typeID: HirTypePool.tyVoid,
            spanOff: spanOff, spanLen: spanLen, lhs: bOff, rhs: 1, aux: 0, defID: 0
        )
        hirState[3] +%= 1
        HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.fnDecl, flags: flags, typeID: retTy,
            spanOff: spanOff, spanLen: spanLen, lhs: paramCount, rhs: blkH, aux: 0, defID: fnDef
        )
    }

    /// 1. Lowers `@threadLocal var <name>: T = <initHir>` into a TLS `varBinding` + zero-arg accessor `fnDecl`.
    /// Writes `[tlsVarHir, getterFnHir]` into `outPair[0..2]` and returns `tlsVarDef`.
    pub static fun lowerThreadLocal(
        nameHash: u32, valTy: u32, initHir: u32, tlsSlot: u32, spanOff: u32, spanLen: u32,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>, outPair: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires hirState.count >= 4 && defCount.count >= 1 && outPair.count >= 2
        requires hirNodes.count <= 4_000_000 && defs.count <= 2_000_000
    } {
        let ty: u32 = valTy != 0 ? valTy : HirTypePool.tyU64
        let tlsDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defLocal, flags: HirBatchC.flagThreadLocal, nameHash: nameHash, typeID: ty, spanOff: spanOff)
        let varH: u32 = HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.varBinding, flags: HirBatchC.flagThreadLocal, typeID: ty,
            spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: initHir, aux: tlsSlot, defID: tlsDef
        )
        let getDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: HirBatchC.flagThreadLocal, nameHash: nameHash ^ 0x544C_5300, typeID: ty, spanOff: spanOff)
        let refH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: HirBatchC.flagThreadLocal, typeID: ty, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: nameHash, defID: tlsDef)
        let retH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: spanOff, spanLen: spanLen, lhs: refH, rhs: 0, aux: 0, defID: 0)
        let getFn: u32 = HirBatchC.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: retH, flags: HirBatchC.flagThreadLocal, retTy: ty, paramCount: 0, fnDef: getDef, spanOff: spanOff, spanLen: spanLen)
        outPair[0] = varH
        outPair[1] = getFn
        tlsDef
    }

    /// 2. Lowers KeyPath `\Root.field` into a typed projection `HirKind.closureExpr` (`flags = flagKeyPath`)
    /// carrying a canonical `Fn(Root) -> Field` `TypeID` and exact lossless source span.
    pub static fun lowerKeyPath(
        rootTy: u32, fieldTy: u32, fieldHash: u32, spanOff: u32, spanLen: u32,
        hirNodes: inout Span<u32>, hirState: inout Span<u32>,
        typeTable: inout Span<u64>, typeCount: inout Span<u32>,
        fnMeta: inout Span<u32>, fnMetaCount: inout Span<u32>, defs: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires hirState.count >= 4 && typeCount.count >= 1 && fnMetaCount.count >= 1
        requires hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000
    } {
        let rTy: u32 = rootTy != 0 ? rootTy : HirTypePool.tyU64
        let fTy: u32 = fieldTy != 0 ? fieldTy : HirTypePool.tyU64
        var pTys = Span<u32>(stack: 1)
        pTys[0] = rTy
        let kpFnTy: u32 = HirTypePool.internFn(&typeTable, &typeCount, &fnMeta, &fnMetaCount, pTys, paramCount: 1, retType: fTy, effectMask: 3)
        let effKpTy: u32 = kpFnTy != 0xFFFF_FFFF ? kpFnTy : HirTypePool.tyU64
        let baseRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: rTy, spanOff: spanOff, spanLen: spanLen, lhs: 0, rhs: 0, aux: 0, defID: 0)
        let projH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.memberExpr, flags: HirBatchC.flagKeyPath, typeID: fTy, spanOff: spanOff, spanLen: spanLen, lhs: baseRef, rhs: 0, aux: fieldHash, defID: 0)
        hirState[3] +%= 1
        let _dCnt: usize = defs.count
        HirArena.alloc(&hirNodes, &hirState, kind: HirKind.closureExpr, flags: HirBatchC.flagKeyPath, typeID: effKpTy, spanOff: spanOff, spanLen: spanLen, lhs: 1, rhs: projH, aux: fieldHash, defID: 0)
    }

    /// 3a. Lowers 2-word `any P` / `inout any P` existential boxing (`AlRefAnyP`: `(dataPtr, witnessTable)`).
    pub static fun lowerExistentialBox(
        concreteHir: u32, concreteTy: u32, protoTy: u32, isInout: bool, spanOff: u32, spanLen: u32,
        hirNodes: inout Span<u32>, hirState: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && hirNodes.count <= 4_000_000 } {
        let flg: u32 = HirBatchC.flagExistentialBox | (isInout ? 1 : 0)
        hirState[3] +%= 1
        HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.castExpr, flags: flg,
            typeID: protoTy != 0 ? protoTy : HirTypePool.tyU64,
            spanOff: spanOff, spanLen: spanLen, lhs: concreteHir, rhs: 0, aux: concreteTy, defID: 0
        )
    }

    /// 3b. Lowers witness-table dispatch on a 2-word `any P` existential receiver (`receiver.method(args...)`).
    pub static fun lowerExistentialDispatch(
        receiverHir: u32, witnessSlot: u32, retTy: u32, _ argHirs: Span<u32>, argCount: usize,
        spanOff: u32, spanLen: u32, hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires hirState.count >= 4 && hirNodes.count <= 4_000_000 && argCount <= 32 } {
        let eOff: u32 = HirArena.commitExtra(&hirExtra, &hirState, argHirs, count: argCount)
        hirState[3] +%= 1
        HirArena.alloc(
            &hirNodes, &hirState, kind: HirKind.callExpr, flags: HirBatchC.flagWitnessCall,
            typeID: retTy != 0 ? retTy : HirTypePool.tyU64,
            spanOff: spanOff, spanLen: spanLen, lhs: receiverHir, rhs: eOff, aux: argCount as u32, defID: witnessSlot
        )
    }

    /// 4. Lowers `@export("C")` FFI scalar & zero-copy `Span`/`OutputRawSpan` (`(ptr, len)`) trampoline in `HirArena`.
    /// `ffiSpec[0..5]` = `[exportNameHash, innerFnDef, retTy, spanOff, spanLen]`; `spanParamMask` marks `Span` params (bit `i`).
    /// Writes `[trampolineFnHir, cAbiParamCount]` into `outInfo[0..2]`.
    pub static fun lowerFfiExport(
        _ ffiSpec: Span<u32>, _ paramTypes: Span<u32>, paramCount: usize, spanParamMask: u32,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>, hirState: inout Span<u32>,
        defs: inout Span<u32>, defCount: inout Span<u32>, outInfo: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ffiSpec.count >= 5 && hirState.count >= 4 && defCount.count >= 1 && outInfo.count >= 2
        requires paramCount <= 16 && hirNodes.count <= 4_000_000 && defs.count <= 2_000_000
    } {
        let nameHash: u32 = ffiSpec[0]
        let innerFnDef: u32 = ffiSpec[1]
        let retTy: u32 = ffiSpec[2] != 0 ? ffiSpec[2] : HirTypePool.tyU64
        let sOff: u32 = ffiSpec[3]
        let sLen: u32 = ffiSpec[4]
        let expDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defFn, flags: HirBatchC.flagFfiExport, nameHash: nameHash, typeID: retTy, spanOff: sOff)
        var callArgs = Span<u32>(stack: 16)
        var cParams: u32 = 0
        for i in 0..paramCount {
            let pTy: u32 = i < paramTypes.count && paramTypes[i] != 0 ? paramTypes[i] : HirTypePool.tyU64
            let isSpan: bool = ((spanParamMask >> (i as u32)) & 1) != 0
            if isSpan {
                let ptrDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: HirBatchC.flagFfiExport, nameHash: (i as u32) *% 2 +% 1, typeID: HirTypePool.tyUsize, spanOff: sOff)
                let lenDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: HirBatchC.flagFfiExport, nameHash: (i as u32) *% 2 +% 2, typeID: HirTypePool.tyUsize, spanOff: sOff)
                let ptrRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: HirBatchC.flagFfiExport, typeID: HirTypePool.tyUsize, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: 1, defID: ptrDef)
                let lenRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: HirBatchC.flagFfiExport, typeID: HirTypePool.tyUsize, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: 2, defID: lenDef)
                callArgs[i] = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.binaryOp, flags: HirBatchC.flagFfiExport, typeID: pTy, spanOff: sOff, spanLen: sLen, lhs: ptrRef, rhs: lenRef, aux: 0, defID: 0)
                cParams +%= 2
            } else {
                let pDef: u32 = HirDefTable.addDef(&defs, &defCount, kind: HirDefTable.defParam, flags: HirBatchC.flagFfiExport, nameHash: (i as u32) +% 1, typeID: pTy, spanOff: sOff)
                callArgs[i] = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: pTy, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: i as u32, defID: pDef)
                cParams +%= 1
            }
        }
        let aOff: u32 = HirArena.commitExtra(&hirExtra, &hirState, callArgs, count: paramCount)
        let calleeRef: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.localRef, flags: 0, typeID: retTy, spanOff: sOff, spanLen: sLen, lhs: 0, rhs: 0, aux: nameHash, defID: innerFnDef)
        let callH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.callExpr, flags: HirBatchC.flagFfiExport, typeID: retTy, spanOff: sOff, spanLen: sLen, lhs: calleeRef, rhs: aOff, aux: paramCount as u32, defID: innerFnDef)
        let retH: u32 = HirArena.alloc(&hirNodes, &hirState, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: sOff, spanLen: sLen, lhs: callH, rhs: 0, aux: 0, defID: 0)
        let fnH: u32 = HirBatchC.wrapSingleStmtFn(&hirNodes, &hirExtra, &hirState, stmtH: retH, flags: HirBatchC.flagFfiExport, retTy: retTy, paramCount: cParams, fnDef: expDef, spanOff: sOff, spanLen: sLen)
        outInfo[0] = fnH
        outInfo[1] = cParams
        fnH
    }

    private static fun remapChild(_ child: u32, _ idMap: Span<u32>, tplStart: u32, tplCount: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if child == 0 || child < tplStart { return child }
        let rel = (child -% tplStart) as usize
        (rel < tplCount && rel < idMap.count && idMap[rel] != 0) ? idMap[rel] : child
    }

    /// 5. Hygienic structured token-tree `#macro` expansion directly over `HirArena` (NO raw UTF-8 splicing!).
    /// Clones `tplStart ..< tplStart + tplCount` bottom-up, substituting any placeholder `HirKind.localRef`
    /// carrying `flagMacroParam` (`aux = paramIndex`) with `argHirs[paramIndex]` and stamping call-site spans.
    /// Returns the expanded root `HirId` (`0` on invalid bounds).
    pub static fun expandMacroTree(
        tplStart: u32, tplCount: usize, _ argHirs: Span<u32>, argCount: usize,
        callSpanOff: u32, callSpanLen: u32,
        hirNodes: inout Span<u32>, hirState: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires hirState.count >= 4 && tplStart >= 1 && tplCount >= 1 && tplCount <= 64
        requires hirNodes.count <= 4_000_000
    } {
        if (tplStart as usize) +% tplCount > (hirState[0] as usize) { return 0 }
        var idMap = Span<u32>(stack: 64)
        var lastId: u32 = 0
        for i in 0..tplCount {
            let srcId: u32 = tplStart +% (i as u32)
            let k: u32 = HirArena.kind(hirNodes, srcId)
            let flg: u32 = HirArena.flags(hirNodes, srcId)
            let aux: u32 = HirArena.aux(hirNodes, srcId)
            if k == HirKind.localRef && (flg & HirBatchC.flagMacroParam) != 0 && (aux as usize) < argCount && (aux as usize) < argHirs.count {
                idMap[i] = argHirs[aux as usize]
                lastId = idMap[i]
                continue
            }
            let newL: u32 = HirBatchC.remapChild(HirArena.lhs(hirNodes, srcId), idMap, tplStart: tplStart, tplCount: tplCount)
            let newR: u32 = HirBatchC.remapChild(HirArena.rhs(hirNodes, srcId), idMap, tplStart: tplStart, tplCount: tplCount)
            let ty: u32 = HirArena.typeID(hirNodes, srcId)
            let cloned: u32 = HirArena.alloc(
                &hirNodes, &hirState, kind: k, flags: flg | HirBatchC.flagMacroExpanded, typeID: ty,
                spanOff: callSpanOff, spanLen: callSpanLen, lhs: newL, rhs: newR, aux: aux, defID: HirArena.defID(hirNodes, srcId)
            )
            idMap[i] = cloned
            lastId = cloned
        }
        hirState[3] +%= 1
        lastId
    }
}

test "HirBatchC lowers TLS, KeyPath, any-P existential, @export(C) Span FFI, and hygienic token-tree #macro in HirArena" {
    var nodes = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 64)
    var hst = Span<u32>(stack: 4)
    HirArena.initState(&hst)
    var typeTbl = Span<u64>(stack: 64)
    var tCnt = Span<u32>(stack: 1)
    HirTypePool.initPool(&typeTbl, &tCnt)
    var fnMeta = Span<u32>(stack: 32)
    var fnMetaCnt = Span<u32>(stack: 1)
    fnMetaCnt[0] = 0
    var defs = Span<u32>(stack: 128)
    var dCnt = Span<u32>(stack: 1)
    HirDefTable.initDefs(&dCnt)

    // 1. @threadLocal var
    let initZ: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: 2, spanLen: 1, lhs: 0, rhs: 0, aux: 0, defID: 0)
    var tlsPair = Span<u32>(stack: 2)
    let tlsDef: u32 = HirBatchC.lowerThreadLocal(nameHash: 0xAA, valTy: HirTypePool.tyU64, initHir: initZ, tlsSlot: 0, spanOff: 4, spanLen: 3, &nodes, &extra, &hst, &defs, &dCnt, &tlsPair)
    expect(tlsDef != 0 && tlsPair[0] != 0 && tlsPair[1] != 0)

    // 2. KeyPath \Box.val
    let kpH: u32 = HirBatchC.lowerKeyPath(rootTy: HirTypePool.tyU64, fieldTy: HirTypePool.tyU32, fieldHash: 0x76616C, spanOff: 8, spanLen: 7, &nodes, &hst, &typeTbl, &tCnt, &fnMeta, &fnMetaCnt, &defs)
    expect(kpH != 0 && (HirArena.flags(nodes, kpH) & HirBatchC.flagKeyPath) != 0)

    // 3. Existential box + witness dispatch
    let protoTy: u32 = HirTypePool.internProtocol(&typeTbl, &tCnt, defId: 5, isSealed: true)
    let boxH: u32 = HirBatchC.lowerExistentialBox(concreteHir: initZ, concreteTy: HirTypePool.tyU64, protoTy: protoTy, isInout: true, spanOff: 16, spanLen: 5, &nodes, &hst)
    var dArgs = Span<u32>(stack: 1)
    dArgs[0] = initZ
    let callW: u32 = HirBatchC.lowerExistentialDispatch(receiverHir: boxH, witnessSlot: 2, retTy: HirTypePool.tyU64, dArgs, argCount: 1, spanOff: 22, spanLen: 4, &nodes, &extra, &hst)
    expect((HirArena.flags(nodes, boxH) & HirBatchC.flagExistentialBox) != 0 && (HirArena.flags(nodes, callW) & HirBatchC.flagWitnessCall) != 0)

    // 4. @export("C") with 1 Span param + 1 scalar param -> 3 C-ABI params!
    var ffiSpec = Span<u32>(stack: 5)
    ffiSpec[0] = 0x4646_4931
    ffiSpec[1] = 1
    ffiSpec[2] = HirTypePool.tyU64
    ffiSpec[3] = 28
    ffiSpec[4] = 6
    var pTys = Span<u32>(stack: 2)
    pTys[0] = HirTypePool.internSpan(&typeTbl, &tCnt, elemType: HirTypePool.tyU8, isMut: false, qualifiers: 0)
    pTys[1] = HirTypePool.tyU64
    var ffiOut = Span<u32>(stack: 2)
    let expFn: u32 = HirBatchC.lowerFfiExport(ffiSpec, pTys, paramCount: 2, spanParamMask: 1, &nodes, &extra, &hst, &defs, &dCnt, &ffiOut)
    expect(expFn != 0 && ffiOut[1] == 3)

    // 5. Hygienic token-tree #macro expansion: template `$0 +% $0` instantiated with `initZ`
    let tplStart: u32 = hst[0]
    let pRef: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.localRef, flags: HirBatchC.flagMacroParam, typeID: HirTypePool.tyU64, spanOff: 0, spanLen: 2, lhs: 0, rhs: 0, aux: 0, defID: 0)
    let _tplAdd: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: 0, spanLen: 5, lhs: pRef, rhs: pRef, aux: 57, defID: 0)
    var mArgs = Span<u32>(stack: 1)
    mArgs[0] = initZ
    let expRoot: u32 = HirBatchC.expandMacroTree(tplStart: tplStart, tplCount: 2, mArgs, argCount: 1, callSpanOff: 36, callSpanLen: 8, &nodes, &hst)
    expect(expRoot != 0 && HirArena.lhs(nodes, expRoot) == initZ && HirArena.rhs(nodes, expRoot) == initZ)
    expect(HirArena.spanOff(nodes, expRoot) == 36 && HirArena.spanLen(nodes, expRoot) == 8)

    var diag = Span<u32>(stack: 2)
    expect(HirVerifier.verifyArena(nodes, extra, hst, typeCount: tCnt[0], srcLen: 64, &diag) == HirVerifier.diagOk)
}
