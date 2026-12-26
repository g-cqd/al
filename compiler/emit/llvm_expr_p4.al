/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
proven mod compiler.emit.llvm_expr_p4

use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_str_ops2
use compiler.emit.string_decode
use compiler.parser.cursor
use compiler.sema.layout
use compiler.sema.symbols
use compiler.verify.target_facts

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings).
pub struct LlvmExprP4 {
    pub static fun rawBufElemCode(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count { return 99 }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x3875, len: 2) || AstArena.tokenIsWord(src, t, 0x6C6F6F62, len: 4) { return 0 }
        if AstArena.tokenIsWord(src, t, 0x3869, len: 2) { return 8 }
        if AstArena.tokenIsWord(src, t, 0x323375, len: 3) { return 1 }
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3) || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) { return 2 }
        if AstArena.tokenIsWord(src, t, 0x363175, len: 3) { return 3 }
        if AstArena.tokenIsWord(src, t, 0x363169, len: 3) { return 9 }
        LlvmExprP3.rawBufElemCodeHi(src, t)
    }

    /// Exact element byte stride from `SemaLayout` single ABI authority (`UnsafeRawBuffer.stride<T>()`).
    pub static fun rawBufElemBytes(_ ec: u32) -> u64 {
        SemaLayout.primitiveSize(SemaLayout.semaTyForRawBufCode(ec)) as u64
    }

    pub static fun rawBufElemTy(_ ec: u32) -> LlvmTy {
        switch ec {
            case 1 { LlvmTy.i32() }
            case 2 { LlvmTy.i64() }
            case 3 { LlvmTy.i16() }
            case 4 { LlvmTy.f32() }
            case 5 { LlvmTy.f64() }
            case 6 { LlvmTy.si32() }
            case 7 { LlvmTy.si64() }
            case 8 { LlvmTy.si8() }
            case 9 { LlvmTy.si16() }
            default { LlvmTy.i8() }
        }
    }

    /// Maps an `UnsafeRawBuffer` element code (`0..9`) to its exact `Span<T>` IR type.
    pub static fun rawBufSpanTy(_ ec: u32) -> LlvmTy {
        switch ec {
            case 1 { LlvmTy.spanU32() }
            case 2 { LlvmTy.spanU64() }
            case 3 { LlvmTy.spanU16() }
            case 4 { LlvmTy.spanF32() }
            case 5 { LlvmTy.spanF64() }
            case 6 { LlvmTy.spanI32() }
            case 7 { LlvmTy.spanI64() }
            case 8 { LlvmTy.spanI8() }
            case 9 { LlvmTy.spanI16() }
            default { LlvmTy.spanU8() }
        }
    }

    /// Maps a raw pointer IR type (`*T` ids `30..39` or untyped `ptr` id `6`) to its matching `Span<T>`.
    pub static fun ptrToSpanTy(_ ty: LlvmTy) -> LlvmTy {
        switch ty.id {
            case 31 { LlvmTy.spanU32() }
            case 32 { LlvmTy.spanU64() }
            case 33 { LlvmTy.spanI32() }
            case 34 { LlvmTy.spanI64() }
            case 35 { LlvmTy.spanF32() }
            case 36 { LlvmTy.spanF64() }
            case 37 { LlvmTy.spanU16() }
            case 38 { LlvmTy.spanI16() }
            case 39 { LlvmTy.spanI8() }
            default { LlvmTy.spanU8() }
        }
    }

    /// Resolves `Span<T>(ptr, count:)` (explicit generic arg) vs `Span(ptr, count:)` (inferred from `*T`).
    pub static fun resolveSpanPtrType(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32, ptrTy: LlvmTy) -> LlvmTy {
        let hasTy: bool = (etok as usize) < tokens.count && tokenKind(tokens[etok as usize]) != 35
        hasTy ? LlvmExprP3.spanElemType(src, tokens, etok: etok) : LlvmExprP4.ptrToSpanTy(ptrTy)
    }

    /// Emits universal inline `MK_SPAN` (`insertvalue %al_span` pair, zero runtime call) for any `Span<T>`.
    pub static fun emitMakeSpan(
        ir: inout Span<u64>, bst: inout Span<u32>, ptrVal: LlvmVal, countVal: LlvmVal, spanTy: LlvmTy
    ) -> LlvmVal {
        let cnt64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, countVal, to: LlvmTy.i64())
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.structNew2(), spanTy, dst: r, lhs: ptrVal.reg, rhs: cnt64.reg, aux: 1)
        LlvmVal(reg: r, ty: spanTy)
    }

    pub static fun coerceRawBufPtr(_ rawA: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if LlvmTy.isAnyPtr(rawA.ty) { return LlvmVal(reg: rawA.reg, ty: LlvmTy.pointerType()) }
        var a1 = Span<u32>(stack: 2)
        var t1 = Span<u32>(stack: 2)
        let iv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawA, to: LlvmTy.i64())
        a1[0] = iv.reg
        t1[0] = LlvmTy.i64().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, a1, t1, argc: 1, returnType: LlvmTy.pointerType())
    }

    pub static fun rawBufBaseSlot(_ ec: u32) -> u32 {
        switch ec {
            case 6 { 1 }
            case 7 { 2 }
            case 8 { 0 }
            case 9 { 3 }
            default { ec }
        }
    }

    pub static fun rawBufSynthTok(gk: u32, ec: u32) -> u32 {
        let s: u32 = LlvmExprP4.rawBufBaseSlot(ec)
        if gk == 3 { return 0xFFFF_FF67 +% (s <= 2 ? s : 0) }
        if gk == 1 { return s <= 2 ? (0xFFFF_FF61 +% s) : (0xFFFF_FF6A +% (s -% 3)) }
        s <= 2 ? (0xFFFF_FF64 +% s) : (0xFFFF_FF6D +% (s -% 3))
    }

    pub static fun rawBufGenericKind(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count { return 0 }
        let mt: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, mt, 0x64616F6C, len: 4) { return 1 }
        if AstArena.tokenIsWord(src, mt, 0x65726F7473, len: 5) { return 2 }
        if AstArena.tokenIsWord(src, mt, 0x6E617053656B616D, len: 8) { return 3 }
        AstArena.tokenIsWord(src, mt, 0x656469727473, len: 6) ? 4 : 0
    }

    pub static fun checkArityForDefaults(
        _ ast: Span<u32>, _ syms: Span<u64>, callMeta: inout Span<u32>, bst: inout Span<u32>
    ) -> bool {
        let symIdx: u32 = callMeta[0]
        if symIdx == 0xFFFF_FFFF || callMeta[1] != 0 {
            return false
        }
        let fullP = SemaTable.symbolParameterCount(syms, symIdx) as usize
        let defCnt = SemaTable.symbolDefaultParameterCount(syms, symIdx) as usize
        let givenTotal: usize = (callMeta[4] as usize) +% (AstArena.nodeAux(ast, callMeta[5]) as usize)
        if defCnt > 0 && fullP >= defCnt && givenTotal < fullP {
            if givenTotal < (fullP -% defCnt) {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: AstArena.nodeToken(ast, callMeta[5]))
            }
            callMeta[6] = fullP as u32
            callMeta[7] = (fullP -% defCnt) as u32
            return true
        }
        if defCnt == 0 && fullP > 0 && givenTotal < fullP {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: AstArena.nodeToken(ast, callMeta[5]))
        }
        false
    }

    pub static fun countRemainingRequired(ntMask: u32, fromPi: usize, fullP: usize) -> usize {
        var req: usize = 0
        var k: usize = fromPi +% 1
        for k < fullP && k < 16 limit 16 {
            if (ntMask & (1 << (k as u32))) == 0 {
                req +%= 1
            }
            k +%= 1
        }
        req
    }

    pub static fun shouldSkipDefaultParam(
        _ syms: Span<u64>, symCount: u32, symIdx: u32, pi: usize, minP: usize, fullP: usize, argH: u32
    ) -> bool {
        if pi < minP || argH == 0 { return false }
        let curH: u32 = SemaTable.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symIdx, pi -% minP)
        if curH == argH { return false }
        var pj: usize = pi +% 1
        for pj < fullP limit 12 {
            if SemaTable.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symIdx, pj -% minP) == argH { return true }
            pj +%= 1
        }
        false
    }

    pub static fun shouldFillNonTrailDefault(
        _ syms: Span<u64>, symCount: u32, symIdx: u32, pi: usize, ntMask: u32, defCur: usize, hasArg: bool, argH: u32, remNeeded: usize, remGiven: usize
    ) -> bool {
        if (ntMask & (1 << (pi as u32))) == 0 { return false }
        if !hasArg { return true }
        let paramH: u32 = SemaTable.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symIdx, defCur)
        if argH != 0 { return paramH != argH }
        paramH != 0 && remGiven <= remNeeded
    }

    pub static fun shouldFillDefaultArg(
        _ syms: Span<u64>, symCount: u32, symIdx: u32, pi: usize, minP: usize, fullP: usize,
        ntMask: u32, defCur: usize, hasArg: bool, argH: u32, remGiven: usize
    ) -> bool {
        if ntMask != 0 {
            let remReq: usize = LlvmExprP4.countRemainingRequired(ntMask: ntMask, fromPi: pi, fullP: fullP)
            return LlvmExprP4.shouldFillNonTrailDefault(syms, symCount: symCount, symIdx: symIdx, pi: pi, ntMask: ntMask, defCur: defCur, hasArg: hasArg, argH: argH, remNeeded: remReq, remGiven: remGiven)
        }
        !hasArg || LlvmExprP4.shouldSkipDefaultParam(syms, symCount: symCount, symIdx: symIdx, pi: pi, minP: minP, fullP: fullP, argH: argH)
    }

    pub static fun emitMissingArgFallback(_ syms: Span<u64>, symIdx: u32, pi: usize, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: 0xFFFF_FFFF)
        let expTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, pi))
        LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), to: expTy)
    }

    pub static fun isMutablePtrLocal(_ si: LlvmVal, allowSpanPtr: bool) -> bool {
        si.ty.id != 0 && !LlvmTy.isAnyPtr(si.ty) && (allowSpanPtr || !LlvmTy.isSpan(si.ty)) && si.reg < 0x10000
    }

    pub static fun tryLowerMutPtrArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        argNode: u32, isMutArg: bool, allowSpanPtr: bool, bst: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.nodeKind(ast, argNode) != AstKind.ident() {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, argNode), lvars, bst)
        if si.ty.id == 13 || (isMutArg && LlvmExprP4.isMutablePtrLocal(si, allowSpanPtr: allowSpanPtr)) {
            return LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        }
        if isMutArg && si.ty.id != 0 && !LlvmTy.isAnyPtr(si.ty) && (allowSpanPtr || !LlvmTy.isSpan(si.ty)) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, argNode))
            return LlvmVal(reg: 0, ty: LlvmTy.pointerType())
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers a `ptr`-expected call argument (`&local`, `&field`, or struct ref), keeping `native fun` `Span` as raw `.ptr`.
    pub static fun tryLowerMutCallArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        argNode: u32, isMutArg: bool, isNative: bool, callMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if isMutArg && AstArena.nodeKind(ast, argNode) == AstKind.member() {
            return LlvmExprP4.lowerMutFieldArg(src, tokens, ast, syms, lvars, argNode: argNode, isNative: isNative, &callMeta, &ir, &bst)
        }
        LlvmExprP4.tryLowerMutPtrArg(src, tokens, ast, lvars, argNode: argNode, isMutArg: isMutArg, allowSpanPtr: !isNative, &bst)
    }

    pub static fun tryLowerScopedEnumArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ syms: Span<u64>, symIdx: u32, argIdx: usize, argNode: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if symIdx == 0xFFFF_FFFF || AstArena.nodeKind(ast, argNode) != AstKind.ident() || AstArena.nodeAux(ast, argNode) != 1 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let epSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, argIdx))
        if epSym == 0xFFFF_FFFF { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let prefH: u64 = SemaTable.symbolPackedWord(syms, epSym)
        let ch: u64 = SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: AstArena.nodeToken(ast, argNode))
        let es: u32 = SemaTable.lookup(syms, symbolCount: bst[25], ch)
        (es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80)
        ? LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, es) as u64)
        : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    pub static fun expectedArgumentType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolIndex: u32, rtKind: u32, mtok: u32, argumentIndex: usize, fallbackIdentifier: u32
    ) -> LlvmTy {
        if rtKind != 0 { return LlvmRtHeader.builtinParamType(src, tokens, rtKind: rtKind, mtok: mtok, argIdx: argumentIndex, fallbackId: fallbackIdentifier) }
        if symbolIndex != 0xFFFF_FFFF { return LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symbolIndex, argumentIndex)) }
        LlvmTy.fromIdentifier(fallbackIdentifier)
    }

    pub static fun decodedStringLength(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u64 {
        (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
    }

    pub static fun coercePtrArg(target: LlvmTy, rawV: LlvmVal, isMutArg: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if target.id == 6 && LlvmExprP1.isSpanType(rawV.ty.id) { return LlvmBuilder.spanPointer(&ir, &bst, rawV) }
        if target.id == 6 && !isMutArg && !LlvmTy.isAnyPtr(rawV.ty) { return LlvmExprP4.coerceRawBufPtr(rawV, &ir, &bst, &cpool) }
        LlvmStrOps2.emitCast(val: rawV, target: target, &ir, &bst, &cpool)
    }

    pub static fun coerceCallArgVal(
        exp: LlvmTy, target: LlvmTy, rawV: LlvmVal, isMutArg: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if exp.id == 6 && isMutArg && !LlvmTy.isAnyPtr(rawV.ty) && !LlvmExprP1.isSpanType(rawV.ty.id) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: 0xFFFF_FFFF)
            return LlvmVal(reg: 0, ty: LlvmTy.pointerType())
        }
        if target.id == 13 && rawV.ty.id == 6 {
            return LlvmBuilder.load(&ir, &bst, rawV, LlvmTy.userObject())
        }
        if (target.id == 5 || target.id == 15) && (rawV.ty.id == 13 || (rawV.ty.id >= 45 && rawV.ty.id <= 48)) {
            return LlvmCollections.coerceStructKeyToI64(rawV, &ir, &bst)
        }
        LlvmExprP4.coercePtrArg(target: target, rawV: rawV, isMutArg: isMutArg, &ir, &bst, &cpool)
    }

    pub static fun fieldPlaceRoot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, place: u32,
        _ bst: Span<u32>, info: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmExprP3.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: place, bst, &info) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let slot: LlvmVal = LlvmExprP1.lvarFind(src, tokens, info[0], lvars, bst)
        if slot.ty.id != 6 && slot.reg >= 0x10000 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        LlvmVal(reg: slot.reg & 0xFFFF, ty: LlvmTy.pointerType())
    }

    /// Copies every pending `inout` field temporary back into its place after the call (see `lowerMutFieldArg`).
    pub static fun lowerMutFieldArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        argNode: u32, isNative: bool, callMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        var info = Span<u32>(stack: 4)
        let pending: usize = callMeta.count >= 18 ? (callMeta[9] as usize) : 4
        let rootPtr: LlvmVal = LlvmExprP4.fieldPlaceRoot(src, tokens, ast, syms, lvars, place: argNode, bst, &info)
        if pending >= 4 || rootPtr.ty.id != 6 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, argNode))
            return LlvmVal(reg: 0, ty: LlvmTy.pointerType())
        }
        let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
        if isNative && LlvmTy.isSpan(fty) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let valTy: LlvmTy = (info[2] > 1 && !LlvmTy.isSpan(fty)) ? LlvmTy.userObject() : fty
        let obj: LlvmVal = LlvmBuilder.load(&ir, &bst, rootPtr, LlvmTy.userObject())
        let cur: LlvmVal = LlvmObjOps.objectGetRange(&ir, &bst, obj, fieldIndex: info[1], width: info[2], fieldType: fty)
        let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, valTy)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, cur, to: valTy), into: tmp, ty: valTy)
        callMeta[10 +% pending *% 2] = argNode
        callMeta[11 +% pending *% 2] = tmp.reg
        callMeta[9] = (pending +% 1) as u32
        tmp
    }

    /// Resolves a stored-field place rooted at a mutable local; returns the root's address (or a void value) and fills
    /// `info` like `resolveNestedFieldChain`.
    pub static fun pow10U64(_ e: u32) -> u64 {
        var r: u64 = 1
        var n: u32 = e <= 9 ? e : 9
        for n > 0 limit 10 {
            r *%= 10
            n -%= 1
        }
        r
    }

    pub static fun emitFloatDefaultVal(_ raw32: u32, _ expTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let rawM: u32 = raw32 >> 8
        let sm64: u64 = (rawM & 0x0080_0000) != 0 ? (((rawM | 0xFF00_0000) as u64) | 0xFFFF_FFFF_0000_0000) : (rawM as u64)
        let mv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.si32(), sm64), to: expTy)
        let rawE: u32 = raw32 & 0xFF
        if rawE == 0 {
            return mv
        }
        let negExp: bool = (rawE & 0x80) != 0
        let absExp: u32 = negExp ? ((0x100 -% rawE) & 0xFF) : rawE
        let sv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.si32(), LlvmExprP4.pow10U64(absExp)), to: expTy)
        negExp ? LlvmBuilder.binop(&ir, &bst, LlvmOp.udiv(), mv, sv) : LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), mv, sv)
    }

    /// Returns `true` for integer literals or negated integer literals (`-42`).
    pub static fun isIntOrNegIntLiteral(_ ast: Span<u32>, _ node: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() {
            return true
        }
        k == AstKind.unary() && AstArena.nodeAux(ast, node) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral()
    }

    /// Lowers a direct `f64` or negated `f64` literal initializer.
    pub static fun lowerF64LiteralInit(_ ast: Span<u32>, initializeN: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if ik == AstKind.intLiteral() && AstArena.nodeAux(ast, initializeN) == 1 {
            return LlvmBuilder.fconst(&ir, &bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, initializeN))
        }
        if ik == AstKind.unary() && AstArena.nodeAux(ast, initializeN) == 53 {
            let subN: u32 = AstArena.nodeA(ast, initializeN)
            if AstArena.nodeKind(ast, subN) == AstKind.intLiteral() && AstArena.nodeAux(ast, subN) == 1 {
                let fv: LlvmVal = LlvmBuilder.fconst(&ir, &bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, subN))
                let z: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0), to: LlvmTy.f64())
                return LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), z, fv)
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers a leading-dot static constant or static computed property initializer (`let x: T = .zero`).
    pub static fun lowerDotStructConstInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        initializeN: u32, ownerToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ck: u32 = AstArena.nodeKind(ast, initializeN)
        let isDot: bool = (ck == AstKind.ident() && AstArena.nodeAux(ast, initializeN) == 1)
            || (ck == AstKind.member() && AstArena.nodeA(ast, initializeN) == 0)
        if !isDot {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let dtok: u32 = AstArena.nodeToken(ast, initializeN)
        let sgKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken), nameToken: dtok, isStatic: true)
        let sg: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: sgKey)
        if sg != 0xFFFF_FFFF {
            return LlvmComputedOps.emitStaticGetter(&ir, &bst, &cpool, syms, sym: sg, key: sgKey)
        }
        let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: dtok))
        if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) {
            return LlvmExprP1.lowerConstCall(syms, ownerToken: ownerToken, nameToken: dtok, symIdx: cs, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers an initialized default-argument factory call if encoded in `syms`.
    pub static fun tryEmitDefaultFactoryCall(
        _ syms: Span<u64>, symIdx: u32, defSlot: usize, expTy: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let factorySlot: usize = defSlot >= 6 ? (defSlot +% 16) : defSlot
        var dfSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.defaultFactoryKey(fnKey, factorySlot))
        if dfSym == 0xFFFF_FFFF {
            let tSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.overloadAliasTargetKey(fnKey))
            if tSym != 0xFFFF_FFFF {
                fnKey = SemaTable.symbolPackedWord(syms, tSym)
                dfSym = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.defaultFactoryKey(fnKey, factorySlot))
            }
        }
        if dfSym == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let fl: u32 = SemaTable.symbolFlags(syms, dfSym)
        if fl == 0x82 {
            let sid: u32 = bst.count >= 27 ? bst[26] : 0
            if bst.count >= 27 {
                bst[26] = sid +% 1
            }
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            let bLen: u32 = SemaTable.symbolParameterCount(syms, dfSym)
            LlvmBuilder.push(&ir, &bst, LlvmOp.stringLiteral(), LlvmTy.pointerType(), dst: r, lhs: 0xFFFF_0000 | (bLen & 15), rhs: sid, aux: SemaTable.symbolPackedWord(syms, dfSym))
            return LlvmVal(reg: r, ty: LlvmTy.pointerType())
        }
        if fl != 0x80 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let ch: u64 = SemaTable.symbolPackedWord(syms, dfSym)
        let rTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, dfSym))
        let tgtSym: u32 = rTy.id == 13 ? SemaTable.lookup(syms, symbolCount: bst[25], ch) : 0xFFFF_FFFF
        let effTy: LlvmTy = tgtSym != 0xFFFF_FFFF ? LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], tgtSym)) : rTy
        let emptyA = Span<u32>(stack: 1)
        let callV: LlvmVal = LlvmObjOps.unpackCompactToObj(
            &ir, &bst,
            LlvmBuilder.callDirect(
                &ir, &bst, &cpool,
                ownerToken: Wire.calleeTag() | ((ch & Wire.calleeKeyMask()) as u32),
                nameToken: ((ch >> 16) & 0xFFFF_FFFF) as u32,
                emptyA, emptyA, argc: 0, returnType: effTy
            )
        )
        LlvmBuilder.coerce(&ir, &bst, callV, to: expTy)
    }
}

test "LlvmExprP4 raw buffer element sizes, types, ptrToSpanTy, and MK_SPAN are consistent" {
    expect(LlvmExprP4.rawBufElemBytes(0) == 1 && LlvmExprP4.rawBufElemBytes(8) == 1 && LlvmExprP4.rawBufElemBytes(3) == 2 && LlvmExprP4.rawBufElemBytes(9) == 2)
    expect(LlvmExprP4.rawBufElemBytes(1) == 4 && LlvmExprP4.rawBufElemBytes(4) == 4 && LlvmExprP4.rawBufElemBytes(2) == 8 && LlvmExprP4.rawBufElemBytes(5) == 8)
    expect(LlvmExprP4.rawBufSpanTy(3).id == LlvmTy.spanU16().id && LlvmExprP4.rawBufSpanTy(4).id == LlvmTy.spanF32().id && LlvmExprP4.rawBufSpanTy(5).id == LlvmTy.spanF64().id)
    expect(LlvmExprP4.rawBufSpanTy(6).id == LlvmTy.spanI32().id && LlvmExprP4.rawBufSpanTy(7).id == LlvmTy.spanI64().id && LlvmExprP4.rawBufSpanTy(8).id == LlvmTy.spanI8().id)
    expect(LlvmExprP4.ptrToSpanTy(LlvmTy(id: 32)).id == LlvmTy.spanU64().id && LlvmExprP4.ptrToSpanTy(LlvmTy(id: 35)).id == LlvmTy.spanF32().id)
    expect(LlvmExprP4.rawBufBaseSlot(6) == 1 && LlvmExprP4.rawBufBaseSlot(7) == 2 && LlvmExprP4.rawBufSynthTok(1, 0) != LlvmExprP4.rawBufSynthTok(2, 0))
    var ir = Span<u64>(stack: 32)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let ms: LlvmVal = LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: LlvmVal(reg: 0x8000, ty: LlvmTy.pointerType()), countVal: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 4), spanTy: LlvmTy.spanF32())
    expect(ms.ty.id == LlvmTy.spanF32().id && bst[0] == 1 && (ir[0] & 0xFF) == 37 && ir[1] == 1)
}
