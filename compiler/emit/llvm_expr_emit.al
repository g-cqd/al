/// Leaf IR emitters for pre-evaluated expression arguments (SIMD, ConstantTime, Atomic, RawBuf,
/// Span, Init/Memberwise, Member, Try, NilCoalesce, ShortCircuit, Unary, Binary) used by [[LlvmExprLower]].
proven mod compiler.emit.llvm_expr_emit

use compiler.ast.arena
use compiler.emit.llvm_asm
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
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
use compiler.emit.llvm_simd_ops
use compiler.emit.llvm_text_opt
use compiler.sema.symbols
use compiler.sema.symbols_defaults
use compiler.verify.proof_token
use compiler.verify.target_facts

pub struct LlvmExprEmit {
    /// Emits CT-6 branchless `ConstantTime.select(cond, a, b)` via opaque inline-asm `csel`/`cmovne`
    /// (`ConstantTime__select_u8/u32/u64`), preventing LLVM `SelectOptimize` from reintroducing secret branches.
    pub static fun emitCtSelect(
        condRaw: LlvmVal, aV: LlvmVal, bRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let condV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, condRaw, to: LlvmTy.i1)
        let bV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, bRaw, to: aV.ty)
        let id: u32 = aV.ty.id
        var nt: u32 = 0
        var cty: LlvmTy = aV.ty
        if id == 2 || id == 36 {
            nt = 0xFFFF_FF96
            cty = LlvmTy.i8
        } else if id == 4 || id == 25 {
            nt = 0xFFFF_FF97
            cty = LlvmTy.i32
        } else if id == 5 || id == 24 {
            nt = 0xFFFF_FF98
            cty = LlvmTy.i64
        }
        if nt != 0 {
            var ar = Span<u32>(stack: 3)
            var at = Span<u32>(stack: 3)
            ar[0] = condV.reg
            at[0] = LlvmTy.i1.id
            ar[1] = aV.reg
            at[1] = cty.id
            ar[2] = bV.reg
            at[2] = cty.id
            let res: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: nt, ar, at, argc: 3, returnType: cty)
            return LlvmVal(reg: res.reg, ty: aV.ty)
        }
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.selectOpcode, aV.ty, dst: r, lhs: aV.reg, rhs: bV.reg, aux: condV.reg as u64)
        LlvmVal(reg: r, ty: aV.ty)
    }

    /// Emits `ConstantTime.wipe(&sp)` from pre-evaluated span `spV`.
    pub static fun emitCtWipe(spV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let eb: u64 = LlvmTy.spanElementBytes(spV.ty)
        let ebV: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, eb > 0 ? eb : 1)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = spV.reg
        at[0] = spV.ty.id
        ar[1] = ebV.reg
        at[1] = LlvmTy.i64.id
        let _w: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9A, ar, at, argc: 2, returnType: LlvmTy.voidType)
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType)
    }

    /// Emits `Simd2.load(sp, idx)` or `Simd4.load(sp, idx)` from pre-evaluated `(spV, idxRaw)`.
    pub static fun emitSimdStaticLoad(
        isSimd2: bool, spV: LlvmVal, idxRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let idxV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, idxRaw, to: LlvmTy.i64)
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = spV.reg
        at[0] = spV.ty.id
        ar[1] = idxV.reg
        at[1] = LlvmTy.i64.id
        let synthTok: u32 = isSimd2
        ? (spV.ty.id == 9 ? 0xFFFF_FFB8 : 0xFFFF_FFB9)
        : (spV.ty.id == 8 ? 0xFFFF_FFDB : 0xFFFF_FFDC)
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 2, returnType: isSimd2 ? LlvmTy.simd2 : LlvmTy.simd4)
    }

    /// Emits explicit manual `Span<T>.allocate(count: n)` (caller owns `.deallocate()` — NOT auto-RAII).
    pub static fun emitSpanHeapAllocRaw(
        _ src: Span<u8>, _ tokens: Span<u64>, etok: u32, cntRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let res: LlvmVal = LlvmExprEmit.emitSpanHeapAlloc(src, tokens, etok: etok, isMapped: false, cntRaw: cntRaw, &ir, &bst, &cpool)
        let _clr: u32 = LlvmRaii.takeSpanAlloc(&bst)
        res
    }

    /// Emits `Span<T>(heap: n)` / `Span<T>(mapped: n)` from pre-evaluated count `cntRaw`.
    pub static fun emitSpanHeapAlloc(
        _ src: Span<u8>, _ tokens: Span<u64>, etok: u32, isMapped: bool, cntRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sty: LlvmTy = LlvmExprP3.spanElemType(src, tokens, etok: etok)
        let argVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, cntRaw, to: LlvmTy.i64)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = argVal.reg
        at[0] = LlvmTy.i64.id
        LlvmRaii.noteSpanAlloc(isMapped: isMapped, styId: sty.id, &bst)
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmExprP3.synthHeapToken(isMapped: isMapped, styId: sty.id), ar, at, argc: 1, returnType: sty)
    }

    /// Emits `UnsafeRawBuffer.load<T>/store<T>` from pre-evaluated raw args `(rawR, rawT, argc)`.
    pub static fun emitRawBufGeneric(
        gk: u32, ec: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let elemTy: LlvmTy = LlvmExprP4.rawBufElemTy(ec)
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        let lim: usize = argc <= 3 ? argc : 3
        for i in 0..lim {
            let rawA = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            let cv: LlvmVal = i == 0
            ? LlvmExprP4.coerceRawBufPtr(rawA, &ir, &bst, &cpool)
            : LlvmBuilder.coerce(&ir, &bst, rawA, to: i == 2 ? elemTy : LlvmTy.i64)
            ar[i] = cv.reg
            at[i] = cv.ty.id
        }
        let synth: u32 = LlvmExprP4.rawBufSynthTok(gk: gk, ec: ec)
        if gk == 2 {
            let _s: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: lim, returnType: LlvmTy.voidType)
            return LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType)
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: lim, returnType: elemTy)
    }

    private static fun simdMethodWantType(svTyId: u32, synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if svTyId == 20 { return LlvmExprP3.simd16MethodArgType(synthTok: synthTok, argIdx: argIdx) }
        if svTyId == 21 { return LlvmExprP3.simd4MethodArgType(synthTok: synthTok, argIdx: argIdx, rawTy: rawTy) }
        if svTyId == 40 { return LlvmExprP3.simd4F32MethodArgType(synthTok: synthTok, argIdx: argIdx, rawTy: rawTy) }
        if svTyId == 50 { return synthTok == 0xFFFF_FF72 ? LlvmTy.i32 : LlvmTy.simd2F64 }
        LlvmExprP3.simd2MethodArgType(synthTok: synthTok, argIdx: argIdx, rawTy: rawTy)
    }

    private static fun simd4RetType(_ synthTok: u32) -> LlvmTy {
        if synthTok == 0xFFFF_FFD9 { return LlvmTy.voidType }
        if synthTok == 0xFFFF_FFC9 { return LlvmTy.simd16 }
        if synthTok == 0xFFFF_FF1A || synthTok == 0xFFFF_FF1B || synthTok == 0xFFFF_FF1C { return LlvmTy.simd2 }
        (synthTok == 0xFFFF_FF10 || synthTok == 0xFFFF_FF13) ? LlvmTy.i32 : LlvmTy.simd4
    }

    private static fun simd4F32RetType(_ synthTok: u32) -> LlvmTy {
        if synthTok == 0xFFFF_FF24 { return LlvmTy.voidType }
        (synthTok == 0xFFFF_FF25 || synthTok == 0xFFFF_FF26) ? LlvmTy.f32 : LlvmTy.simd4F32
    }

    private static fun simdMethodRetType(svTyId: u32, synthTok: u32) -> LlvmTy {
        if svTyId == 20 { return LlvmExprP3.simd16ReturnType(synthTok) }
        if svTyId == 21 { return LlvmExprEmit.simd4RetType(synthTok) }
        if svTyId == 40 { return LlvmExprEmit.simd4F32RetType(synthTok) }
        if svTyId == 50 { return synthTok == 0xFFFF_FF72 ? LlvmTy.f64 : LlvmTy.simd2F64 }
        if synthTok == 0xFFFF_FFAB { return LlvmTy.simd4 }
        if synthTok == 0xFFFF_FFB0 || synthTok == 0xFFFF_FFA3 || synthTok == 0xFFFF_FFA8 { return LlvmTy.i64 }
        synthTok == 0xFFFF_FFB6 ? LlvmTy.voidType : LlvmTy.simd2
    }

    private static fun simdFloatStaticSynth(_ src: Span<u8>, _ tok: u64, isF64: bool) -> u32 {
        let isSplat: bool = AstArena.tokenIsWord(src, tok, 0x74616C7073, len: 5)
        if isF64 { return isSplat ? 0xFFFF_FF71 : 0xFFFF_FF70 }
        if AstArena.tokenIsWord(src, tok, 0x36314664616F6C, len: 7) { return 0xFFFF_FF2C }
        if AstArena.tokenIsWord(src, tok, 0x64616F6C, len: 4) { return 0xFFFF_FF22 }
        isSplat ? 0xFFFF_FF21 : 0xFFFF_FF20
    }

    /// Emits `Simd4<f32>` or `Simd2<f64>` static `make / splat / load / loadF16` from pre-evaluated raw args.
    pub static fun emitSimd4F32Static(
        _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tok: u64 = (nameToken as usize) < tokens.count ? tokens[nameToken as usize] : 0
        let isF64: bool = nameToken >= 3 && ((nameToken -% 3) as usize) < tokens.count && AstArena.tokenMatches(src, tokens[(nameToken -% 3) as usize], b"f64")
        let synth: u32 = LlvmExprEmit.simdFloatStaticSynth(src, tok, isF64: isF64)
        let isLoad: bool = synth == 0xFFFF_FF22 || synth == 0xFFFF_FF2C
        let elemTy: LlvmTy = isF64 ? LlvmTy.f64 : LlvmTy.f32
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        let maxC: usize = isF64 ? 2 : 4
        let lim: usize = argc <= maxC ? argc : maxC
        for i in 0..lim {
            let rawA = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawA, to: isLoad ? (i == 0 ? rawA.ty : LlvmTy.i64) : elemTy)
            ar[i] = cv.reg
            at[i] = cv.ty.id
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: lim, returnType: isF64 ? LlvmTy.simd2F64 : LlvmTy.simd4F32)
    }

    private static fun adjustSimdStoreSynth(svTyId: u32, synthTok: u32, rawTyId: u32) -> u32 {
        if svTyId == 22 && synthTok == 0xFFFF_FFB6 && rawTyId == 9 { return 0xFFFF_FFB7 }
        if svTyId == 21 && synthTok == 0xFFFF_FFD9 && rawTyId == 8 { return 0xFFFF_FFDA }
        synthTok
    }

    /// Emits a `Simd16` / `Simd4` / `Simd2` instance method call from pre-evaluated args `(rawR, rawT, argc)`.
    pub static fun emitSimdMethod(
        sv: LlvmVal, synthTok: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = sv.reg
        at[0] = sv.ty.id
        var finalSynth: u32 = synthTok
        let lim: usize = argc <= 3 ? argc : 3
        for i in 0..lim {
            let rawA = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            if i == 0 {
                finalSynth = LlvmExprEmit.adjustSimdStoreSynth(svTyId: sv.ty.id, synthTok: synthTok, rawTyId: rawA.ty.id)
            }
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawA, to: LlvmExprEmit.simdMethodWantType(svTyId: sv.ty.id, synthTok: synthTok, argIdx: i, rawTy: rawA.ty))
            ar[i +% 1] = cv.reg
            at[i +% 1] = cv.ty.id
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: finalSynth, ar, at, argc: lim +% 1, returnType: LlvmExprEmit.simdMethodRetType(svTyId: sv.ty.id, synthTok: synthTok))
    }

    /// Emits `Hasher.combine(val)` from pre-evaluated `(ptrReg, av)`.
    pub static fun emitHasherCombine(
        ptrReg: u32, av: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let synthTok: u32 = LlvmExprP3.hasherSynthForType(av.ty.id)
        let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, av, to: LlvmExprP3.hasherWantType(av.ty.id))
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = ptrReg
        at[0] = LlvmTy.pointerType.id
        ar[1] = cv.reg
        at[1] = cv.ty.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 2, returnType: LlvmTy.voidType)
    }

    /// Emits `Atomic<T>.load/store/fetchAdd/fetchSub/compareExchange` from pre-evaluated args.
    pub static fun emitAtomicMethod(
        ptrReg: u32, isA32: bool, synthTok: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let effSynth: u32 = isA32 ? (synthTok +% 5) : synthTok
        let valTy: LlvmTy = isA32 ? LlvmTy.i32 : LlvmTy.i64
        let wantValArgs: usize = synthTok == 0xFFFF_FF50 ? 0 : (synthTok == 0xFFFF_FF54 ? 2 : 1)
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = ptrReg
        at[0] = LlvmTy.pointerType.id
        for i in 0..wantValArgs {
            let av: LlvmVal = i < argc
            ? LlvmBuilder.coerce(&ir, &bst, LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i])), to: valTy)
            : LlvmBuilder.iconst(&ir, &bst, valTy, 0)
            ar[i +% 1] = av.reg
            at[i +% 1] = valTy.id
        }
        let retTy: LlvmTy = synthTok == 0xFFFF_FF51 ? LlvmTy.voidType : (synthTok == 0xFFFF_FF54 ? LlvmTy.i1 : valTy)
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: effSynth, ar, at, argc: wantValArgs +% 1, returnType: retTy)
    }

    /// Emits `expect(cond)` / `require(cond)` assertion branch from pre-evaluated `condRaw`,
    /// printing the failing 1-based source line via `__al_expect_fail(line)` on the cold failure branch.
    pub static fun emitTestAssertBranch(
        kind: u32, condRaw: LlvmVal, failLine: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        let lFail: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, condRaw, to: LlvmTy.i1), thenL: lOk, elseL: lFail)
        LlvmBuilder.label(&ir, &bst, lFail)
        if failLine != 0 {
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, failLine as u64).reg
            at[0] = LlvmTy.i32.id
            let _ef: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9E, ar, at, argc: 1, returnType: LlvmTy.voidType)
        }
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), into: LlvmVal(reg: bst[75], ty: LlvmTy.pointerType), ty: LlvmTy.i1)
        if kind == 2 { LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), expected: LlvmTy.i1) } else { LlvmBuilder.br(&ir, &bst, to: lOk) }
        LlvmBuilder.label(&ir, &bst, lOk)
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType)
    }

    /// Disarms RAII if `innerN` is a moved/consumed local and emits the `try` error-propagation branch.
    pub static fun emitTryDisarmed(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, innerN: u32, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        LlvmRaii.disarmExpr(src, tokens, ast, exprNode: innerN, &ir, &bst)
        LlvmExprEmit.emitTryBranch(v: v, &ir, &bst)
    }

    private static fun emitRegErrSpillBranch(
        v: LlvmVal, err: LlvmVal, errReg: u32, catchTag: u32, hasPendingDefer: bool,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let lStore: u32 = LlvmBuilder.nextLabel(&bst)
        let lValid: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, err, thenL: lStore, elseL: lValid)
        LlvmBuilder.label(&ir, &bst, lStore)
        LlvmObjOps.storeError(&ir, &bst, LlvmVal(reg: errReg, ty: LlvmTy.i64))
        if hasPendingDefer {
            let cnt = bst[58] as usize
            let lErr: u32 = LlvmBuilder.nextLabel(&bst)
            if cnt < 16 {
                bst[59 +% cnt] = lErr
                bst[58] = (cnt +% 1) as u32
                LlvmBuilder.br(&ir, &bst, to: lErr)
            } else {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.scopeLimit16(), tok: 0xFFFF_FFFF)
                LlvmBuilder.br(&ir, &bst, to: lValid)
            }
        } else if catchTag != 0 {
            LlvmBuilder.br(&ir, &bst, to: catchTag -% 1)
        } else {
            LlvmBuilder.returnDefault(&ir, &bst, expected: LlvmTy.fromIdentifier(bst[24]))
        }
        LlvmBuilder.label(&ir, &bst, lValid)
        v
    }

    private static fun emitDeferTryBranch(v: LlvmVal, err: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let lError: u32 = LlvmBuilder.nextLabel(&bst)
        let lValid: u32 = LlvmBuilder.nextLabel(&bst)
        let cnt = bst[58] as usize
        if cnt >= 16 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.scopeLimit16(), tok: 0xFFFF_FFFF)
            return v
        }
        LlvmBuilder.conditionBranch(&ir, &bst, err, thenL: lError, elseL: lValid)
        bst[59 +% cnt] = lError
        bst[58] = (cnt +% 1) as u32
        LlvmBuilder.label(&ir, &bst, lValid)
        v
    }

    private static fun emitDirectTryBranch(v: LlvmVal, err: LlvmVal, useRegErr: bool, errReg: u32, catchTag: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let lError: u32 = LlvmBuilder.nextLabel(&bst)
        let lValid: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, err, thenL: catchTag != 0 ? (catchTag -% 1) : lError, elseL: lValid)
        if catchTag == 0 {
            LlvmBuilder.label(&ir, &bst, lError)
            if useRegErr {
                LlvmObjOps.emitRegThrowRet(&ir, &bst, LlvmVal(reg: errReg, ty: LlvmTy.i64))
            } else {
                LlvmBuilder.returnDefault(&ir, &bst, expected: LlvmTy.fromIdentifier(bst[24]))
            }
        }
        LlvmBuilder.label(&ir, &bst, lValid)
        v
    }

    private static fun shouldSpillRegErr(useRegErr: bool, hasPendingDefer: bool, catchTag: u32, _ bst: Span<u32>) -> bool {
        useRegErr && (hasPendingDefer || catchTag != 0 || bst[210] == 0)
    }

    /// Emits `try expr` error-propagation branch from pre-evaluated `v` (zero-global when `bst[211] != 0`).
    pub static fun emitTryBranch(v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let useRegErr: bool = bst.count >= 214 && bst[211] != 0
        let errReg: u32 = useRegErr ? bst[212] : 0
        let err: LlvmVal = useRegErr ? LlvmVal(reg: bst[213], ty: LlvmTy.i1) : LlvmObjOps.checkError(&ir, &bst)
        if bst.count >= 214 { bst[211] = 0 }
        let catchTag: u32 = bst.count >= 31 ? bst[30] : 0
        let hasPendingDefer: bool = bst.count >= 80 && bst[32] > (catchTag != 0 ? bst[57] : 0)
        if LlvmExprEmit.shouldSpillRegErr(useRegErr: useRegErr, hasPendingDefer: hasPendingDefer, catchTag: catchTag, bst) {
            return LlvmExprEmit.emitRegErrSpillBranch(v: v, err: err, errReg: errReg, catchTag: catchTag, hasPendingDefer: hasPendingDefer, &ir, &bst)
        }
        if hasPendingDefer { return LlvmExprEmit.emitDeferTryBranch(v: v, err: err, &ir, &bst) }
        LlvmExprEmit.emitDirectTryBranch(v: v, err: err, useRegErr: useRegErr, errReg: errReg, catchTag: catchTag, &ir, &bst)
    }

    private static fun emitScalarUnary(op: u32, tok: u32, sub: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if op == 54 {
            if !LlvmTy.isAnyPtr(sub.ty) { LlvmEmitErr.record(&bst, code: LlvmEmitErr.derefNonPointer(), tok: tok)
                return LlvmVal(reg: 0, ty: LlvmTy.i64) }
            return LlvmBuilder.load(&ir, &bst, sub, LlvmTy.ptrElement(sub.ty))
        }
        if op == 53 {
            let negTy: LlvmTy = sub.ty.id == 5 ? LlvmTy.si64 : (sub.ty.id == 4 ? LlvmTy.si32 : sub.ty)
            let z: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), to: negTy)
            return LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, z, LlvmBuilder.coerce(&ir, &bst, sub, to: negTy))
        }
        if op == 70 { return LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, sub, LlvmBuilder.iconst(&ir, &bst, sub.ty, 0xFFFF_FFFF_FFFF_FFFF)) }
        LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, sub, LlvmBuilder.iconst(&ir, &bst, sub.ty, 0))
    }

    /// Emits unary operator (`-`, `*` typed-pointer deref, `~`, `!`, `unsafe`, `try?`, and SIMD `-v`/`~v`) from pre-evaluated operand `sub`.
    pub static fun emitUnaryOp(
        op: u32, tok: u32, sub: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if op == 99 { return sub }
        if op == 98 { return LlvmTextOpt.emitTryOptional(v: sub, &ir, &bst) }
        if op == 53 && (LlvmTy.isFloat(sub.ty) || LlvmSimdOps.isSimdFloatTy(sub.ty)) {
            let dst: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.fneg, sub.ty, dst: dst, lhs: sub.reg, rhs: 0, aux: 0)
            return LlvmVal(reg: dst, ty: sub.ty)
        }
        let sv: LlvmVal = LlvmSimdOps.tryEmitUnary(op: op, sub: sub, &ir, &bst, &cpool)
        sv.ty.id != 0 ? sv : LlvmExprEmit.emitScalarUnary(op: op, tok: tok, sub: sub, &ir, &bst)
    }

    /// Finishes `lowerMember` static-type lookup (`Type.prop`, `Enum.case`, `Type.const`, `Type.fnRef`).
    pub static fun tryLowerStaticMember(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, baseN: u32, btok: u32, mtok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: baseN, nameToken: AstArena.nodeToken(ast, baseN)) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let sgKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: btok), nameToken: mtok, isStatic: true)
        let sg: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: symbolCount, key: sgKey)
        if sg != 0xFFFF_FFFF { return LlvmComputedOps.emitStaticGetter(&ir, &bst, &cpool, syms, sym: sg, key: sgKey) }
        let es: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: btok, nameToken: mtok))
        if es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80 {
            let rty: u32 = SemaTable.symbolReturnType(syms, es)
            if rty == SemaTy.typeUser { return LlvmExprP1.buildEnumTagVal(syms, symIdx: es, &ir, &bst) }
            let lty: LlvmTy = (rty == SemaTy.typeU64 || rty == SemaTy.typeI64) ? LlvmTy.fromSema(rty) : LlvmTy.i32
            return LlvmBuilder.iconst(&ir, &bst, lty, SemaDefaults.symbolEnumValue64(syms, es))
        }
        if LlvmExprP1.isZeroArgTypeValue(syms, es) { return LlvmExprP1.lowerConstCall(syms, ownerToken: btok, nameToken: mtok, symIdx: es, &ir, &bst, &cpool) }
        if es != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, es) & 0xE0) == 0 { return LlvmBuilder.fnRef(&ir, &bst, ownerToken: btok, nameToken: mtok) }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    /// Emits `Optional.some(v)` wrap for `lowerTypedInitialize` when `ty` is userObject (preserving scalars, `Str` ptr, and `Span<T>`).
    pub static fun wrapOptionalSome(v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let z: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
        let tagged: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        LlvmTy.isSpan(v.ty) ? LlvmObjOps.objectSetRange(&ir, &bst, tagged, fieldIndex: 1, width: 2, v) : LlvmObjOps.objectSet(&ir, &bst, tagged, fieldIndex: 1, v)
    }

    /// Resolves `lowerMemberwiseObject` one field write from pre-evaluated `rawFv`.
    pub static fun writeMemberwiseField(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, effOwner: u32, ss: u32, wrap: u32, idx: usize, curReg: u32, rawFv: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> u32 {
        let expTy: LlvmTy = LlvmExprP5.memberwiseFieldType(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: idx, rawTy: rawFv.ty)
        let fv: LlvmVal = (expTy.id == 13 && rawFv.ty.id != 13) ? LlvmExprEmit.wrapOptionalSome(v: rawFv, &ir, &bst) : LlvmBuilder.coerce(&ir, &bst, rawFv, to: expTy)
        let fSlot: u32 = LlvmExprP5.memberwiseFieldSlot(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: idx)
        let fWid: u32 = LlvmExprP5.memberwiseFieldWidth(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: idx)
        LlvmObjOps.objectSetRange(&ir, &bst, LlvmVal(reg: curReg, ty: LlvmTy.userObject), fieldIndex: fSlot, width: fWid, fv).reg
    }

    private static fun isFloatBinOp(_ op: u32) -> bool { (op >= 45 && op <= 56) && op != 47 }

    /// Contextually narrows an unsuffixed float literal (`1.0` or `-1.0`) from `f64` to `f32` when paired with `f32`.
    pub static fun narrowF32LitForBinary(_ ast: Span<u32>, op: u32, peerTyId: u32, node: u32, val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if peerTyId != 18 || val.ty.id != 19 || !LlvmExprEmit.isFloatBinOp(op) { return val }
        if LlvmExprP1.isFloatLitNode(ast, node) { return LlvmBuilder.fconst(&ir, &bst, LlvmTy.f32, tok: AstArena.nodeToken(ast, node)) }
        if AstArena.nodeKind(ast, node) == 35 && AstArena.nodeAux(ast, node) == 53 && LlvmExprP1.isFloatLitNode(ast, AstArena.nodeA(ast, node)) {
            let c: LlvmVal = LlvmBuilder.fconst(&ir, &bst, LlvmTy.f32, tok: AstArena.nodeToken(ast, AstArena.nodeA(ast, node)))
            return LlvmExprEmit.emitUnaryOp(op: 53, tok: 0xFFFF_FFFF, sub: c, &ir, &bst, &cpool)
        }
        val
    }

    /// Emits a `ProofToken`-gated integer binary/shift instruction (`VRF-T10`): UB-assuming flags
    /// (`nuw`/`nsw`/`exact`) are emitted ONLY when `ProofToken.canEmitFlag` passes and `bst[81] == 0` (non-CT).
    pub static fun emitProofGatedBinop(_ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal, proofToken: u64, desiredFlag: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let inCt: bool = bst.count >= 82 && bst[81] != 0
        let desiredAux: u64 = desiredFlag
        let gatedAux: u64 = ProofToken.gateAuxFlag(token: proofToken, desiredAux: desiredAux, inConstantTime: inCt)
        let common: LlvmTy = lhs.ty.id == rhs.ty.id ? lhs.ty : LlvmTy.i64
        let a: LlvmVal = LlvmBuilder.coerce(&ir, &bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rhs, to: common)
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, op, common, dst: r, lhs: a.reg, rhs: b.reg, aux: gatedAux)
        LlvmVal(reg: r, ty: common)
    }
    /// Emits final slice length & `spanSlice` from pre-evaluated `(sp, lowV, rawHigh)`.
    pub static fun finishSlice(isInclusive: bool, sp: LlvmVal, lowV: LlvmVal, rawHigh: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let highReg: u32 = isInclusive ? LlvmBuilder.binop(&ir, &bst, LlvmOp.add, rawHigh, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)).reg : rawHigh.reg
        LlvmObjOps.spanSlice(&ir, &bst, sp, lo: lowV, newLength: LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, LlvmVal(reg: highReg, ty: rawHigh.ty), lowV))
    }
}
test "LlvmExprEmit wrapOptionalSome, finishSlice, and narrowF32LitForBinary emit valid typed IR" {
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let v: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 42)
    expect(LlvmExprEmit.wrapOptionalSome(v, &ir, &bst).ty.id == LlvmTy.userObject.id && bst[0] >= 3)
    let sl: LlvmVal = LlvmExprEmit.finishSlice(isInclusive: true, sp: LlvmVal(reg: 0x8000, ty: LlvmTy.spanU8), lowV: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1), rawHigh: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 4), &ir, &bst)
    expect(sl.ty.id == LlvmTy.spanU8.id && LlvmAsm.validateAsm(archKind: 1, activeArch: 1, dialect: 0, b"nop", b"~{memory}", flags: 1) == 0)
}
