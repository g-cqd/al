/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
proven mod compiler.emit.llvm_expr_p5

use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p4

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_proto
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_simd_ops
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_sync
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings).
pub struct LlvmExprP5 {
    pub static fun emitDefaultArgVal(
        _ syms: Span<u64>, symIdx: u32, pi: usize, defSlot: usize, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let expTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, pi))
        if expTy.id == 6 {
            let sv: LlvmVal = LlvmExprP4.tryEmitDefaultFactoryCall(syms, symIdx: symIdx, defSlot: defSlot, expTy: expTy, &ir, &bst, &cpool)
            if sv.ty.id != 0 {
                return sv
            }
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: 0xFFFF_FFFF)
            return LlvmBuilder.fnRef(&ir, &bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
        }
        if !SemaTable.symbolDefaultIsValidWithCount(syms, symCount: bst[25], symIdx, defSlot) {
            let fv: LlvmVal = LlvmExprP4.tryEmitDefaultFactoryCall(syms, symIdx: symIdx, defSlot: defSlot, expTy: expTy, &ir, &bst, &cpool)
            if fv.ty.id != 0 {
                return fv
            }
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: 0xFFFF_FFFF)
            return LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), to: expTy)
        }
        let raw32: u32 = SemaTable.symbolDefaultValueWithCount(syms, symCount: bst[25], symIdx, defSlot)
        if LlvmTy.isFloat(expTy) {
            return LlvmExprP4.emitFloatDefaultVal(raw32, expTy, &ir, &bst)
        }
        if LlvmTy.isSigned(expTy) {
            let v64: u64 = (raw32 & 0x8000_0000) != 0 ? ((raw32 as u64) | 0xFFFF_FFFF_0000_0000) : (raw32 as u64)
            return LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.si64, v64), to: expTy)
        }
        LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, raw32 as u64), to: expTy)
    }

    pub static fun tryResolveOverloadTarget(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, ownerPref: u64,
        nameToken: u32, node: u32, hasRecv: bool
    ) -> u64 {
        let pref: u64 = ownerPref != 0 ? ownerPref : (ownerToken != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken) : 0)
        if pref == 0 {
            return 0
        }
        let argc = AstArena.nodeAux(ast, node) as usize
        let argOff = AstArena.nodeB(ast, node) as usize
        let totArgs = (argc +% (hasRecv ? 1 : 0)) as u32
        let allLblH: u32 = SemaTable.callArgLabelsHash16(src, tokens, ast, extra, argOffset: argOff, argc: argc)
        let ovH: u64 = SemaTable.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: nameToken, pCount: totArgs, allLblHash: allLblH)
        let ovSym: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, ovH)
        // Computed-property accessors are never call targets: a same-named method keeps its plain symbol.
        if ovSym == 0xFFFF_FFFF || SemaTable.symbolIsComputedAccessor(syms, ovSym) {
            return 0
        }
        let targetSym: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.overloadAliasTargetKey(ovH))
        targetSym != 0xFFFF_FFFF ? SemaTable.symbolPackedWord(syms, targetSym) : ovH
    }

    pub static fun isInstanceMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        AstArena.nodeKind(ast, callee) == AstKind.member && !LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: AstArena.nodeA(ast, callee), nameToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)))
    }
    private static fun resolveCalleeOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, outFlags: inout Span<u32>
    ) -> u32 {
        let rawOwner: u32 = LlvmExprP2.resolveCallOwner(src, tokens, ast, syms, lvars, bst, callee: callee)
        let isDotFactory: bool = rawOwner == 0xFFFF_FFFF
            && LlvmExprP5.isImplicitEnumCall(ast, callee: callee)
            && bst.count >= 22 && bst[21] != 0xFFFF_FFFF
        outFlags[0] = isDotFactory ? 1 : 0
        isDotFactory ? bst[21] : rawOwner
    }

    private static fun shouldUseCalleeHash(effH: u64, symIdx: u32, ovH: u64, crossH: u64, _ bst: Span<u32>) -> bool {
        effH != 0 && symIdx != 0xFFFF_FFFF && (ovH != 0 || crossH != 0 || (bst.count >= 84 && bst[83] != 0))
    }

    private static fun resolveOpaqueCallHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        _ info: Span<u32>, recvPref: u64
    ) -> u64 {
        let opqParam: u32 = LlvmProto.symOpaqueParamIndex(syms, symIdx: info[0])
        if opqParam == 0xFFFF_FFFF {
            return 0
        }
        let ai: usize = info[4] != 0 ? (opqParam > 0 ? ((opqParam -% 1) as usize) : 0) : (opqParam as usize)
        let argOff = AstArena.nodeB(ast, info[3]) as usize
        let argc = AstArena.nodeAux(ast, info[3]) as usize
        if ai >= argc || argOff +% ai >= extra.count {
            return 0
        }
        let argPref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, extra[argOff +% ai]), depth: 0)
        LlvmProto.opaqueCallHash(src, tokens, ownerToken: info[1], ownerPref: recvPref, nameToken: info[2], argPref: argPref)
    }

    private static fun writeCalleeOut(ownerToken: u32, symIdx: u32, nameToken: u32, effH: u64, useH: bool, out: inout Span<u32>) {
        out[0] = ownerToken
        out[1] = symIdx
        out[2] = useH ? (Wire.calleeTag | ((effH & Wire.calleeKeyMask) as u32)) : ownerToken
        out[3] = useH ? (((effH >> 16) & 0xFFFF_FFFF) as u32) : nameToken
    }

    pub static fun resolveCalleeTarget(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ bst: Span<u32>,
        callee: u32, nameToken: u32, node: u32, out: inout Span<u32>
    ) {
        var df = Span<u32>(stack: 1)
        let ownerToken: u32 = LlvmProto.substGenericOwner(src, tokens, bst, rawOwner: LlvmExprP5.resolveCalleeOwner(src, tokens, ast, syms, lvars, bst, callee: callee, &df))
        let genH: u64 = LlvmProto.resolveGenericCallHash(src, tokens, ast, syms, bst, callee: callee, ownerToken: ownerToken, nameToken: nameToken)
        let isInst: bool = df[0] == 0 && LlvmExprP5.isInstanceMemberCall(src, tokens, ast, callee: callee)
        let recvPref: u64 = ownerToken == 0xFFFF_FFFF && isInst
        ? LlvmExprP1.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: 0)
        : 0
        let crossH: u64 = recvPref != 0 ? SemaTable.qualHashFromPrefix(recvPref, src, tokens, nameToken: nameToken) : 0
        let qh: u64 = crossH != 0 ? crossH : SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken)
        let baseSym: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, qh)
        let ovH: u64 = LlvmExprP5.tryResolveOverloadTarget(src, tokens, ast, extra, syms, symbolCount: symbolCount, ownerToken: ownerToken, ownerPref: recvPref, nameToken: nameToken, node: node, hasRecv: isInst)
        let symIdx: u32 = ovH != 0 ? SemaTable.lookup(syms, symbolCount: symbolCount, ovH) : baseSym
        var oi = Span<u32>(stack: 5)
        oi[0] = symIdx
        oi[1] = ownerToken
        oi[2] = nameToken
        oi[3] = node
        oi[4] = isInst ? 1 : 0
        let opqH: u64 = genH != 0 ? genH : LlvmExprP5.resolveOpaqueCallHash(src, tokens, ast, extra, syms, lvars, bst, oi, recvPref: recvPref)
        let effH: u64 = opqH != 0 ? opqH : (ovH != 0 ? ovH : qh)
        let useH: bool = opqH != 0 || LlvmExprP5.shouldUseCalleeHash(effH: effH, symIdx: symIdx, ovH: ovH, crossH: crossH, bst)
        LlvmExprP5.writeCalleeOut(ownerToken: ownerToken, symIdx: symIdx, nameToken: nameToken, effH: effH, useH: useH, &out)
    }

    pub static fun writeBackMutFieldArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ callMeta: Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if callMeta.count < 18 { return }
        for k in 0..(callMeta[9] as usize) {
            var info = Span<u32>(stack: 4)
            let rootPtr: LlvmVal = LlvmExprP4.fieldPlaceRoot(src, tokens, ast, syms, lvars, place: callMeta[10 +% k *% 2], bst, &info)
            if rootPtr.ty.id != 6 { continue }
            let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
            let valTy: LlvmTy = (info[2] > 1 && !LlvmTy.isSpan(fty)) ? LlvmTy.userObject : fty
            let updated: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: callMeta[11 +% k *% 2], ty: LlvmTy.pointerType), valTy)
            let obj: LlvmVal = LlvmBuilder.load(&ir, &bst, rootPtr, LlvmTy.userObject)
            LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectSetRange(&ir, &bst, obj, fieldIndex: info[1], width: info[2], updated), into: rootPtr, ty: LlvmTy.userObject)
        }
    }

    pub static fun resolveReturnId(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolIndex: u32, rtk: u32, nameToken: u32) -> u32 {
        rtk != 0 ? LlvmRtHeader.builtinReturnId(src, tokens, rtKind: rtk, mtok: nameToken) : (symbolIndex != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symbolIndex)).id : 5)
    }
    pub static fun isHeapSpanLabel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, labelTok: u32, argExpr: u32) -> bool {
        if (labelTok as usize) >= tokens.count { return false }
        let lt: u64 = tokens[labelTok as usize]
        if AstArena.tokenIsWord(src, lt, 0x70616568, len: 4) { return true }
        if !AstArena.tokenIsWord(src, lt, 0x7974696361706163, len: 8) { return false }
        AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral || LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argExpr)) > 4096
    }

    pub static fun isStructFieldLabel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, argWrap: u32) -> bool {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl == 0 { return false }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
        fs != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, fs) & 0x40) != 0
    }

    pub static fun isMemberwiseCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, argOff: usize, argc: usize) -> bool {
        let ss: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        if ss != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, ss) == 0x20 && (SemaTable.symbolParameterCount(syms, ss) as usize) != argc {
            return false
        }
        if argc == 0 || argOff +% argc > extra.count {
            return false
        }
        for i in 0..argc {
            if !LlvmExprP5.isStructFieldLabel(src, tokens, ast, syms, symbolCount: symbolCount, ownerToken: ownerToken, argWrap: extra[argOff +% i]) {
                return false
            }
        }
        true
    }

    pub static fun hasStructInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, argOff: usize, argc: usize) -> u32 {
        if argc >= 16 {
            return 0xFFFF_FFFF
        }
        let rawLbl: u32 = (argc > 0 && argOff < extra.count) ? AstArena.nodeToken(ast, extra[argOff]) : 0
        let firstLbl: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: argc as u32, firstLabelTok: firstLbl))
    }

    pub static fun isInsideOwnInit(_ src: Span<u8>, _ tokens: Span<u64>, _ bst: Span<u32>, ownerToken: u32) -> bool {
        if bst.count < 29 || bst[22] == 0 {
            return false
        }
        let curO: u32 = bst[28]
        if curO == 0xFFFF_FFFF || (curO as usize) >= tokens.count || (ownerToken as usize) >= tokens.count {
            return false
        }
        AstArena.tokenHash(src, tokens[curO as usize]) == AstArena.tokenHash(src, tokens[ownerToken as usize])
    }

    pub static fun shouldDispatchInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ bst: Span<u32>, ownerToken: u32, argOff: usize, argc: usize
    ) -> u32 {
        let initSym: u32 = LlvmExprP5.hasStructInit(src, tokens, ast, extra, syms, symbolCount: bst[25], ownerToken: ownerToken, argOff: argOff, argc: argc)
        if initSym == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let selfRec: bool = LlvmExprP5.isInsideOwnInit(src, tokens, bst, ownerToken: ownerToken)
            && LlvmExprP5.isMemberwiseCall(src, tokens, ast, extra, syms, symbolCount: bst[25], ownerToken: ownerToken, argOff: argOff, argc: argc)
        selfRec ? 0xFFFF_FFFF : initSym
    }

    pub static fun memberwiseFieldSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, structSym: u32, argWrap: u32, idx: usize) -> u32 {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl > 0 {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
            if fs != 0xFFFF_FFFF {
                return SemaTable.symbolParameterCount(syms, fs)
            }
        }
        structSym != 0xFFFF_FFFF ? SemaTable.symbolStructFieldOffset(syms, structSym, idx) : (idx as u32)
    }

    pub static fun memberwiseFieldWidth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, structSym: u32, argWrap: u32, idx: usize) -> u32 {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl > 0 {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
            if fs != 0xFFFF_FFFF {
                return SemaTable.symbolFieldWordWidth(syms, fs)
            }
        }
        structSym != 0xFFFF_FFFF ? SemaTable.symbolStructFieldWidth(syms, structSym, idx) : 1
    }

    pub static fun memberwiseFieldType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, structSym: u32, argWrap: u32, idx: usize, rawTy: LlvmTy) -> LlvmTy {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl > 0 {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
            if fs != 0xFFFF_FFFF {
                return LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs))
            }
        }
        if structSym != 0xFFFF_FFFF && idx < 8 {
            let ft: u32 = SemaTable.symbolParameterType(syms, structSym, idx)
            if ft != 0 {
                return LlvmTy.fromSema(ft)
            }
        }
        rawTy
    }

    /// Handles memberwise struct-field sugar: leading-dot enum (`.case`) AND string literal -> `Substring` / `Span<u8>` coercion.
    pub static fun tryLowerMemberwiseEnumArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        ownerToken: u32, argWrap: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let valNode: u32 = AstArena.nodeA(ast, argWrap)
        let vk: u32 = AstArena.nodeKind(ast, valNode)
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
        if fs == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        if vk == AstKind.stringLiteral {
            if SemaTable.symbolReturnType(syms, fs) == SemaTy.typeSpanU8 {
                return LlvmStrOps.tryEmitTypedStringLit(src, tokens, ast, syms, litNode: valNode, tyId: 7, &ir, &bst, &cpool)
            }
            return LlvmStrOps.tryEmitExpressibleByStringLit(src, tokens, ast, syms, litNode: valNode, ownerToken: 0xFFFF_FFFF, ownerPrefix: SemaTable.symbolReturnOwnerHash(syms, fs), &ir, &bst, &cpool)
        }
        if vk != AstKind.ident || AstArena.nodeAux(ast, valNode) != 1 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let prefH: u64 = SemaTable.symbolReturnOwnerHash(syms, fs)
        if prefH == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let ch: u64 = SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: AstArena.nodeToken(ast, valNode))
        let es: u32 = SemaTable.lookup(syms, symbolCount: bst[25], ch)
        (es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80)
        ? LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, SemaTable.symbolParameterCount(syms, es) as u64)
        : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    pub static fun isImplicitEnumCall(_ ast: Span<u32>, callee: u32) -> bool {
        let ck: u32 = AstArena.nodeKind(ast, callee)
        (ck == AstKind.ident && AstArena.nodeAux(ast, callee) == 1)
            || (ck == AstKind.member && AstArena.nodeA(ast, callee) == 0)
    }

    pub static fun isLaneDispatch(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, symbolIndex: u32, nameToken: u32) -> bool {
        if (sv.ty.id != 5 && sv.ty.id != 4 && sv.ty.id != 3 && sv.ty.id != 18 && sv.ty.id != 19) || symbolIndex != 0xFFFF_FFFF || (nameToken as usize) >= tokens.count {
            return false
        }
        let tok: u64 = tokens[nameToken as usize]
        AstArena.tokenIsWord(src, tok, 0x656E616C, len: 4)
            || AstArena.tokenMatches(src, tok, b"reduceXor")
            || AstArena.tokenMatches(src, tok, b"reduceAdd")
    }

    private static fun isSimd4ToSimd2Tok(_ s4: u32) -> bool {
        s4 == 0xFFFF_FF1A || s4 == 0xFFFF_FF1B || s4 == 0xFFFF_FF1C
    }

    /// Maps `Simd8<u16>` instance method token (`lane`, `add`, `sub`, `mul`, `and`, `or`, `xor`) to `0xFFFF_FF7A..0xFFFF_FF80`.
    pub static fun synthSimd8Method(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x656E616C, len: 4) { return 0xFFFF_FF7A }
        if AstArena.tokenIsWord(src, t, 0x646461, len: 3) { return 0xFFFF_FF7B }
        if AstArena.tokenIsWord(src, t, 0x627573, len: 3) { return 0xFFFF_FF7C }
        if AstArena.tokenIsWord(src, t, 0x6C756D, len: 3) { return 0xFFFF_FF7D }
        if AstArena.tokenIsWord(src, t, 0x646E61, len: 3) { return 0xFFFF_FF7E }
        if AstArena.tokenIsWord(src, t, 0x726F, len: 2) { return 0xFFFF_FF7F }
        AstArena.tokenIsWord(src, t, 0x726F78, len: 3) ? 0xFFFF_FF80 : 0
    }

    /// Emits `Simd8<u16>` instance method call (`lane`, `add`, `sub`, `mul`, `and`, `or`, `xor`).
    pub static fun emitSimd8Method(
        sv: LlvmVal, synthTok: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let isLane: bool = synthTok == 0xFFFF_FF7A
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = sv.reg
        at[0] = sv.ty.id
        let lim: usize = argc >= 1 ? 1 : 0
        if lim == 1 {
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmVal(reg: rawR[0], ty: LlvmTy.fromIdentifier(rawT[0])), to: isLane ? LlvmTy.i32 : LlvmTy.simd8U16)
            ar[1] = cv.reg
            at[1] = cv.ty.id
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 1 +% lim, returnType: isLane ? LlvmTy.i16 : LlvmTy.simd8U16)
    }

    private static fun isSimd2F64BinTok(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> bool {
        if (nameToken as usize) >= tokens.count { return false }
        let t: u64 = tokens[nameToken as usize]
        AstArena.tokenIsWord(src, t, 0x646461, len: 3) || AstArena.tokenIsWord(src, t, 0x627573, len: 3)
            || AstArena.tokenIsWord(src, t, 0x6C756D, len: 3) || AstArena.tokenIsWord(src, t, 0x766964, len: 3)
    }

    pub static fun wasHandledBySimdDispatch(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32) -> bool {
        if sv.ty.id == 4 && LlvmExprP3.synthSimd16Token(src, tokens, nameToken: nameToken) == 0xFFFF_FFC3 { return true }
        if sv.ty.id == 5 && LlvmExprP3.synthSimd16Token(src, tokens, nameToken: nameToken) == 0xFFFF_FFC7 { return true }
        switch sv.ty.id {
            case 20 { LlvmExprP3.synthSimd16Token(src, tokens, nameToken: nameToken) != 0 || LlvmExprP2.synthSimd4Token(src, tokens, nameToken: nameToken) == 0xFFFF_FFC9 }
            case 21 { LlvmExprP2.synthSimd4Token(src, tokens, nameToken: nameToken) != 0 || LlvmExprP3.synthSimd2Token(src, tokens, nameToken: nameToken) == 0xFFFF_FFAB || LlvmExprP3.synthSimd16Token(src, tokens, nameToken: nameToken) == 0xFFFF_FFC8 }
            case 40 { LlvmExprP2.synthSimd4F32Token(src, tokens, nameToken: nameToken) != 0 }
            case 22 { LlvmExprP3.synthSimd2Token(src, tokens, nameToken: nameToken) != 0 || LlvmExprP5.isSimd4ToSimd2Tok(LlvmExprP2.synthSimd4Token(src, tokens, nameToken: nameToken)) }
            case 50 { LlvmExprP5.isSimd2F64BinTok(src, tokens, nameToken: nameToken) }
            case 51 { (nameToken as usize) < tokens.count && LlvmExprP5.synthSimd8Method(src, tokens[nameToken as usize]) != 0 }
            case 52 { (nameToken as usize) < tokens.count && LlvmSimdOps.synthSimd8F32Method(src, tokens[nameToken as usize]) != 0 }
            case 53 { (nameToken as usize) < tokens.count && LlvmSimdOps.synthSimd8U32Method(src, tokens[nameToken as usize]) != 0 }
            default { false }
        }
    }

    pub static fun wasHandledByInstanceDispatch(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, rtk: u32, symbolIndex: u32, ownerToken: u32, nameToken: u32) -> bool {
        if sv.ty.id == 0 || LlvmExprP5.isLaneDispatch(src, tokens, sv: sv, symbolIndex: symbolIndex, nameToken: nameToken) {
            return true
        }
        if (LlvmExprP3.isAtomicOwner(src, tokens, ownerToken: ownerToken) && LlvmExprP2.synthAtomicMethodToken(src, tokens, nameToken: nameToken) != 0)
            || LlvmSync.isMutexWithLock(src, tokens, ownerToken: ownerToken, nameToken: nameToken) {
            return true
        }
        if sv.ty.id == 1 && rtk == 0 && symbolIndex == 0xFFFF_FFFF {
            return true
        }
        LlvmExprP5.wasHandledBySimdDispatch(src, tokens, sv: sv, nameToken: nameToken)
    }

    pub static fun memberRootToken(_ ast: Span<u32>, _ node: u32) -> u32 {
        var cur: u32 = node
        while AstArena.nodeKind(ast, cur) == AstKind.member limit 8 {
            cur = AstArena.nodeA(ast, cur)
        }
        AstArena.nodeKind(ast, cur) == AstKind.ident ? AstArena.nodeToken(ast, cur) : 0xFFFF_FFFF
    }

    /// Lowers `base.path.name = v` / `op=` where `name` is a computed property of `base.path`'s type: the setter runs
    /// on a temporary copy of `base.path`, which is then written back into the root (like a nested `mutating` call).
    pub static fun lowerNestedFieldAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        var info = Span<u32>(stack: 4)
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, LlvmExprP5.memberRootToken(ast, lhs), lvars, bst)
        let isPlace: bool = si.ty.id == 6 || si.reg < 0x10000
        if !isPlace || !LlvmExprP3.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: lhs, bst, &info) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, lhs))
            return
        }
        let ptr = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType)
        let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
        let curObj: LlvmVal = LlvmBuilder.load(&ir, &bst, ptr, LlvmTy.userObject)
        let nv: LlvmVal = ak == 47 ? LlvmBuilder.coerce(&ir, &bst, v, to: (info[2] > 1 && !LlvmTy.isSpan(fty)) ? LlvmTy.userObject : fty) : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(&ir, &bst, curObj, fieldIndex: info[1], width: info[2], fieldType: fty), v)
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectSetRange(&ir, &bst, curObj, fieldIndex: info[1], width: info[2], nv), into: ptr, ty: LlvmTy.userObject)
    }

    pub static fun resolveCrossFileCallHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32
    ) -> u64 {
        if AstArena.nodeKind(ast, callee) != AstKind.member {
            return 0
        }
        let recvPfx: u64 = LlvmExprP1.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: 0)
        recvPfx != 0 ? SemaTable.qualHashFromPrefix(recvPfx, src, tokens, nameToken: nameToken) : 0
    }

    /// Returns `true` iff a leading-dot call should lower as an implicit enum case rather than a static factory method.
    pub static fun shouldLowerAsImplicitEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, callee: u32, nameToken: u32, _ bst: Span<u32>
    ) -> bool {
        if !LlvmExprP5.isImplicitEnumCall(ast, callee: callee) {
            return false
        }
        let expOwner: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if expOwner == 0xFFFF_FFFF {
            return true
        }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: expOwner, nameToken: nameToken))
        s == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, s) == 0x80
    }

    /// Saves `(bst[21], bst[239], bst[240])` into `saved[0..3]` and pushes comparison peer's owner type/prefix for `expr == .member`.
    pub static fun pushBinaryPeerOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        op: u32, peerNode: u32, saved: inout Span<u32>, bst: inout Span<u32>
    ) {
        saved[0] = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        saved[1] = bst.count >= 241 ? bst[239] : 0
        saved[2] = bst.count >= 241 ? bst[240] : 0
        if bst.count < 22 || !LlvmComputedOps.isComparisonOp(op) {
            return
        }
        let po: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: peerNode, depth: 0)
        if po != 0xFFFF_FFFF {
            bst[21] = po
            if bst.count >= 241 {
                bst[239] = 0
                bst[240] = 0
            }
            return
        }
        let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: peerNode, depth: 0)
        if pref != 0 && bst.count >= 241 {
            bst[21] = 0xFFFF_FFFF
            bst[239] = (pref & 0xFFFF_FFFF) as u32
            bst[240] = (pref >> 32) as u32
        }
    }

    /// Restores `(bst[21], bst[239], bst[240])` from `saved[0..3]`.
    pub static fun restoreBinaryPeerOwner(_ saved: Span<u32>, bst: inout Span<u32>) {
        if bst.count >= 22 {
            bst[21] = saved[0]
        }
        if bst.count >= 241 {
            bst[239] = saved[1]
            bst[240] = saved[2]
        }
    }
}
