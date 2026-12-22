/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation!) (SH12).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
proven mod compiler.emit.llvm_expr_p1

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_proto
use compiler.emit.llvm_rt_hdr
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings!).
pub struct LlvmExprP1 {
    pub static fun parseInt(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        LlvmObjOps.parseInt(src, tokens, ti)
    }

    pub static fun lvarBind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>) {
        LlvmObjOps.lvarBindOwner(src, tokens, nameToken, slot, valueType, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
    }
    pub static fun lvarBindSSA(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>) {
        LlvmObjOps.lvarBindSSAOwner(src, tokens, nameToken, val, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
    }
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        LlvmObjOps.lvarFind(src, tokens, nameToken, lvars, bst)
    }

    pub static fun lowerStackbuf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mtok: u32, argumentOffset: usize, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let argumentE: u32 = argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0
        let cnt: u64 = AstArena.nodeKind(ast, argumentE) == AstKind.intLiteral() ? LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argumentE)) : 64
        LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmRtHeader.spanTypeFromName(src, tokens, mtok), count: cnt)
    }

    /// Builds a tagged enum value (`i32` for plain enum, `%al_obj` `{ tag, payload... }` for payload enum).
    pub static fun buildEnumTagVal(_ syms: Span<u64>, symIdx: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let tagV = SemaTable.symbolParameterCount(syms, symIdx) as u64
        if SemaTable.symbolReturnType(syms, symIdx) == SemaTy.typeUser() {
            let obj: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
            return LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: 0, value: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), tagV))
        }
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), tagV)
    }

    pub static fun packEnumPayloads(
        tagVal: LlvmVal, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if argc == 0 || tagVal.ty.id != 13 {
            return tagVal
        }
        var obj: LlvmVal = tagVal
        let lim: usize = argc <= 4 ? argc : 4
        for ai in 0..lim {
            let pv = LlvmVal(reg: rawR[ai], ty: LlvmTy.fromIdentifier(rawT[ai]))
            obj = LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: (ai +% 1) as u32, value: pv)
        }
        obj
    }

    pub static fun tryLowerExpectedEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, etok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let expOwner: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if expOwner == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let sgKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: expOwner), nameToken: etok, isStatic: true)
        let sg: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: symbolCount, key: sgKey)
        if sg != 0xFFFF_FFFF {
            return LlvmComputedOps.emitStaticGetter(&ir, &bst, &cpool, syms, sym: sg, key: sgKey)
        }
        let scoped: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: expOwner, nameToken: etok))
        if scoped != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, scoped) == 0x80 {
            return LlvmExprP1.buildEnumTagVal(syms, symIdx: scoped, &ir, &bst)
        }
        if scoped != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, scoped) {
            return LlvmExprP1.lowerConstCall(syms, ownerToken: expOwner, nameToken: etok, symIdx: scoped, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    pub static fun lowerConstCall(
        _ syms: Span<u64>, ownerToken: u32, nameToken: u32, symIdx: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        let rty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symIdx))
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ownerToken, nameToken: nameToken, ar, at, argc: 0, returnType: rty)
    }

    pub static fun lowerImplicitEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, etok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ev: LlvmVal = LlvmExprP1.tryLowerExpectedEnum(src, tokens, syms, symbolCount: symbolCount, etok: etok, &ir, &bst, &cpool)
        if ev.ty.id != 0 {
            return ev
        }
        let ds: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.dotHash(src, tokens, nameToken: etok))
        if ds != 0xFFFF_FFFF {
            if SemaTable.symbolIsAmbiguousDot(syms, ds) {
                if bst.count >= 32 {
                    bst[31] = bst[31] +% 1
                }
                return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 0)
            }
            if SemaTable.symbolIsConstant(syms, ds) && SemaTable.symbolFileIdentifier(syms, ds) == bst[78] {
                return LlvmExprP1.lowerConstCall(syms, ownerToken: SemaTable.symbolOwnerToken(syms, ds), nameToken: etok, symIdx: ds, &ir, &bst, &cpool)
            }
            if SemaTable.symbolFlags(syms, ds) == 0x80 {
                return LlvmExprP1.buildEnumTagVal(syms, symIdx: ds, &ir, &bst)
            }
        }
        let es: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: etok))
        let h: u64 = (etok as usize) < tokens.count ? (AstArena.tokenHash(src, tokens[etok as usize]) & 0x7FFF_FFFF) : 1
        let tag: u64 = es != 0xFFFF_FFFF ? (SemaTable.symbolParameterCount(syms, es) as u64) : h
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), tag)
    }

    pub static fun isZeroArgTypeValue(_ syms: Span<u64>, _ es: u32) -> bool {
        if es == 0xFFFF_FFFF {
            return false
        }
        SemaTable.symbolIsConstant(syms, es)
    }

    /// Bases whose members are built in (`LlvmTy`/`LlvmOp`/`LlvmVal` values and spans), never computed properties.
    pub static fun isUpperIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, nameToken: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || (nameToken as usize) >= tokens.count {
            return false
        }
        let off: usize = tokenOffset(tokens[nameToken as usize])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    pub static fun resolveSelfType(_ src: Span<u8>, _ tokens: Span<u64>, _ bst: Span<u32>, tok: u32) -> u32 {
        let isSelf: bool = (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6553, len: 4)
        (isSelf && bst.count >= 29 && bst[28] != 0xFFFF_FFFF) ? bst[28] : tok
    }

    pub static fun isSpanType(_ id: u32) -> bool {
        (id >= 7 && id <= 9) || (id >= 23 && id <= 27) || (id >= 41 && id <= 43)
    }

    pub static fun isBuiltinMemberBase(_ id: u32) -> bool {
        id == 10 || id == 11 || id == 12 || LlvmExprP1.isSpanType(id)
    }

    /// Lowers `x.name` to the computed getter `Owner__name(x)` when `name` is a computed property of `x`'s type.
    pub static fun inferIdentOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, nameTok: u32
    ) -> u64 {
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, nameTok, lvars, bst)
        if otok != 0xFFFF_FFFF {
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        }
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF {
            let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: curO, nameToken: nameTok))
            if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) {
                return SemaTable.symbolReturnOwnerHash(syms, cs)
            }
        }
        let ms: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nameTok))
        if ms != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, ms) {
            return SemaTable.symbolReturnOwnerHash(syms, ms)
        }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, nameTok, lvars, bst)
        si.ty.id != 0 ? LlvmProto.primitivePrefixHash(si.ty.id) : 0
    }

    pub static fun inferTernaryOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        exprNode: u32, depth: u32
    ) -> u64 {
        let pair = AstArena.nodeB(ast, exprNode) as usize
        let tp: u64 = pair < extra.count ? LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair], depth: depth +% 1) : 0
        tp != 0 ? tp : (pair +% 1 < extra.count ? LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair +% 1], depth: depth +% 1) : 0)
    }

    pub static fun inferCallOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        exprNode: u32, depth: u32
    ) -> u64 {
        let callee: u32 = AstArena.nodeA(ast, exprNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if ck == AstKind.ident() && LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: ctok) {
            let s0: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ctok))
            if s0 != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s0) != 0x20 {
                return SemaTable.symbolReturnOwnerHash(syms, s0)
            }
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: ctok)
        }
        let rPfx: u64 = ck == AstKind.member()
        ? LlvmExprP1.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: depth +% 1)
        : 0
        let sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(rPfx, src, tokens, nameToken: ctok))
        if sym != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, sym) & 0x40) == 0 {
            return SemaTable.symbolReturnOwnerHash(syms, sym)
        }
        if rPfx != 0 {
            let argc = AstArena.nodeAux(ast, exprNode) as usize
            let argOff = AstArena.nodeB(ast, exprNode) as usize
            let allLblH: u32 = SemaTable.callArgLabelsHash16(src, tokens, ast, extra, argOffset: argOff, argc: argc)
            let ovH: u64 = SemaTable.overloadQualHash(src, tokens, ownerPrefix: rPfx, nameToken: ctok, pCount: (argc +% 1) as u32, allLblHash: allLblH)
            let ovSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], ovH)
            if ovSym != 0xFFFF_FFFF {
                let ts: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.overloadAliasTargetKey(ovH))
                let effSym: u32 = ts != 0xFFFF_FFFF ? SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.symbolPackedWord(syms, ts)) : ovSym
                if effSym != 0xFFFF_FFFF { return SemaTable.symbolReturnOwnerHash(syms, effSym) }
            }
        }
        0
    }

    pub static fun inferMemberBasePrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        recvN: u32, depth: u32
    ) -> u64 {
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: recvN, nameToken: btok) {
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: btok)
        }
        LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: recvN, depth: depth)
    }

    pub static fun inferExprOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        exprNode: u32, depth: u32
    ) -> u64 {
        if exprNode == 0 || depth > 8 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.castExpression() {
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, AstArena.nodeB(ast, exprNode)))
        }
        if k == AstKind.ident() {
            return LlvmExprP1.inferIdentOwnerPrefix(src, tokens, syms, lvars, bst, nameTok: AstArena.nodeToken(ast, exprNode))
        }
        if k == AstKind.call() {
            return LlvmExprP1.inferCallOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: exprNode, depth: depth)
        }
        if k == AstKind.ternary() {
            return LlvmExprP1.inferTernaryOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: exprNode, depth: depth)
        }
        if k == AstKind.member() {
            let baseN: u32 = AstArena.nodeA(ast, exprNode)
            let bPfx: u64 = LlvmExprP1.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: baseN, depth: depth +% 1)
            if bPfx == 0 {
                return 0
            }
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(bPfx, src, tokens, nameToken: AstArena.nodeToken(ast, exprNode)))
            return fs != 0xFFFF_FFFF ? SemaTable.symbolReturnOwnerHash(syms, fs) : 0
        }
        0
    }

    private static fun lookupZeroArgGetter(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, prefix: u64, mtok: u32, outKey: inout Span<u64>) -> u32 {
        let key: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: prefix, nameToken: mtok, isStatic: false)
        let gSym: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: symCount, key: key)
        if gSym != 0xFFFF_FFFF {
            outKey[0] = key
            return gSym
        }
        let mKey: u64 = SemaTable.qualHashFromPrefix(prefix, src, tokens, nameToken: mtok)
        let mSym: u32 = SemaTable.lookup(syms, symbolCount: symCount, mKey)
        if mSym != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, mSym) & 0x40) == 0 && SemaTable.symbolParameterCount(syms, mSym) == 1 {
            outKey[0] = mKey
            return mSym
        }
        0xFFFF_FFFF
    }

    pub static fun tryLowerComputedGet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        _ base: LlvmVal, baseN: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let none = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        if LlvmExprP1.isBuiltinMemberBase(base.ty.id) { return none }
        let otok: u32 = AstArena.nodeKind(ast, baseN) == AstKind.ident() ? LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst) : 0xFFFF_FFFF
        let prefix: u64 = otok != 0xFFFF_FFFF
        ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        : LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0)
        if prefix == 0 { return none }
        if prefix == LlvmCollections.stringPrefixHash() && (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x38667475, len: 4) {
            return LlvmCollections.emitStringUtf8(base: base, &ir, &bst, &cpool)
        }
        var callKey = Span<u64>(stack: 1)
        let sym: u32 = LlvmExprP1.lookupZeroArgGetter(src, tokens, syms, symCount: bst[25], prefix: prefix, mtok: mtok, &callKey)
        sym != 0xFFFF_FFFF ? LlvmComputedOps.emitGetter(&ir, &bst, &cpool, syms, sym: sym, key: callKey[0], recv: base) : none
    }

    /// Resolves the `Self` type token to the enclosing type's name token (`bst[28]`); other tokens are returned as is.
    pub static fun lowerTargetMember(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let fk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: node)
        if fk == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let tc: u32 = bst.count >= 80 ? bst[79] : 0
        if fk == 4 {
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), TargetFactsEval.activeScalar(4, targetCode: tc))
        }
        if fk == 5 {
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), TargetFactsEval.activeScalar(5, targetCode: tc))
        }
        // Target.os/arch/environment as a runtime value, or unknown/minimumOS fact -> fail loud rc=22!
        if bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
    }

    pub static fun lowerObjectField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        let fHash: u64 = (otok != 0xFFFF_FFFF && (otok as usize) < tokens.count)
        ? SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: mtok)
        : SemaTable.qualHashFromPrefix(LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0), src, tokens, nameToken: mtok)
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], fHash)
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let fwid: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolFieldWordWidth(syms, fs) : 1
        let fty = LlvmTy.fromIdentifier(fs != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)).id : 5)
        if base.ty.id == 6 {
            if fidx < 64 && LlvmObjOps.isSingleWordScalar(fty.id) {
                return LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: base, fieldIndex: fidx, fieldType: fty)
            }
            return LlvmObjOps.objectGetRange(&ir, &bst, LlvmBuilder.load(&ir, &bst, base, LlvmTy.userObject()), fieldIndex: fidx, width: fwid, fieldType: fty)
        }
        LlvmObjOps.objectGetRange(&ir, &bst, base, fieldIndex: fidx, width: fwid, fieldType: fty)
    }

    /// Lowers `span.ptr` / `span.count`; any other member, or a member of a scalar, is rejected (never the base value).
    pub static fun lowerObjectOrTupleField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if (mtok as usize) < tokens.count && tokenKind(tokens[mtok as usize]) == 26 {
            let tidx: u64 = LlvmExprP1.parseInt(src, tokens, mtok)
            if tidx < 8 {
                return LlvmObjOps.objectGet(&ir, &bst, base, fieldIndex: tidx as u32, fieldType: LlvmTy.i64())
            }
        }
        LlvmExprP1.lowerObjectField(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
    }

    pub static fun lowerSpanMember(_ src: Span<u8>, _ tokens: Span<u64>, _ base: LlvmVal, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if LlvmExprP1.isSpanType(base.ty.id) && (mtok as usize) < tokens.count {
            let t: u64 = tokens[mtok as usize]
            if AstArena.tokenIsWord(src, t, 0x727470, len: 3) { return LlvmBuilder.spanPointer(&ir, &bst, base) }
            if AstArena.tokenIsWord(src, t, 0x727450776172, len: 6) {
                return LlvmVal(reg: LlvmBuilder.spanPointer(&ir, &bst, base).reg, ty: LlvmTy.spanToPtr(base.ty))
            }
            if AstArena.tokenIsWord(src, t, 0x746E756F63, len: 5) { return LlvmBuilder.spanLength(&ir, &bst, base) }
            if AstArena.tokenIsWord(src, t, 0x38667475, len: 4) { return base }
        }
        if bst.count >= 32 { bst[31] = bst[31] +% 1 }
        base
    }

    pub static fun lowerMemberValue(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if base.ty.id == 10 || base.ty.id == 11 {
            return LlvmBuilder.getField(&ir, &bst, base, fieldIndex: 0, fieldType: LlvmTy.i32())
        }
        if base.ty.id == 12 {
            let isType: bool = (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x7974, len: 2)
            return LlvmBuilder.getField(&ir, &bst, base, fieldIndex: isType ? 1 : 0, fieldType: isType ? LlvmTy.llvmType() : LlvmTy.i32())
        }
        if base.ty.id == 13 {
            return LlvmExprP1.lowerObjectOrTupleField(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
        }
        if base.ty.id == 6 {
            return LlvmExprP1.lowerObjectField(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, &ir, &bst)
        }
        LlvmExprP1.lowerSpanMember(src, tokens, base, mtok: mtok, &ir, &bst)
    }

    pub static fun isFloatLitNode(_ ast: Span<u32>, _ node: u32) -> bool {
        AstArena.nodeKind(ast, node) == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 1
    }

    pub static fun promoteF64Lit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, peerTyId: u32, node: u32, val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if peerTyId == 19 && LlvmExprP1.isFloatLitNode(ast, node) {
            return LlvmBuilder.fconst(&ir, &bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, node))
        }
        if peerTyId == 4 && val.ty.id == 5 && AstArena.nodeKind(ast, node) == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            let v64: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
            if v64 <= 0xFFFF_FFFF { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), v64) }
        }
        val
    }

    pub static fun isNegatedStructOp(_ op: u32) -> bool { op == 49 || op == 50 || op == 51 }

    pub static fun resolveFieldRecvOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, recvN: u32) -> u32 {
        if AstArena.nodeKind(ast, recvN) != AstKind.member() {
            return 0xFFFF_FFFF
        }
        let baseN: u32 = AstArena.nodeA(ast, recvN)
        if AstArena.nodeKind(ast, baseN) != AstKind.ident() {
            return 0xFFFF_FFFF
        }
        let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst)
        if lo == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: lo, nameToken: AstArena.nodeToken(ast, recvN)))
        if fs == 0xFFFF_FFFF || SemaTable.symbolFileIdentifier(syms, fs) != bst[78] {
            return 0xFFFF_FFFF
        }
        let fNode: u32 = SemaTable.symbolNode(syms, fs)
        let ftn: u32 = fNode != 0 ? AstArena.nodeA(ast, fNode) : 0
        ftn != 0 ? AstArena.nodeToken(ast, ftn) : 0xFFFF_FFFF
    }

    pub static fun resolveEnumCaseRecvOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, recvN: u32) -> u32 {
        if AstArena.nodeKind(ast, recvN) != AstKind.member() {
            return 0xFFFF_FFFF
        }
        let baseN: u32 = AstArena.nodeA(ast, recvN)
        let etok: u32 = AstArena.nodeToken(ast, baseN)
        if !LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: baseN, nameToken: etok) {
            return 0xFFFF_FFFF
        }
        let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: etok, nameToken: AstArena.nodeToken(ast, recvN)))
        (cs != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, cs) == 0x80) ? etok : 0xFFFF_FFFF
    }

    pub static fun resolveIdentConstOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, btok: u32) -> u32 {
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF {
            let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: curO, nameToken: btok))
            if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) && SemaTable.symbolFileIdentifier(syms, cs) == bst[78] {
                return SemaTable.symbolConstReturnOwnerToken(syms, cs)
            }
        }
        let ms: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: btok))
        (ms != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, ms) && SemaTable.symbolFileIdentifier(syms, ms) == bst[78]) ? SemaTable.symbolConstReturnOwnerToken(syms, ms) : 0xFFFF_FFFF
    }

    pub static fun resolveConstRecvOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, recvN: u32) -> u32 {
        let rk: u32 = AstArena.nodeKind(ast, recvN)
        if rk == AstKind.member() {
            let ib: u32 = AstArena.nodeA(ast, recvN)
            let itok: u32 = AstArena.nodeToken(ast, ib)
            if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: ib, nameToken: itok) {
                let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: itok, nameToken: AstArena.nodeToken(ast, recvN)))
                if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) {
                    if SemaTable.symbolReturnOwnerHash(syms, cs) == SemaTable.ownerPrefixHash(src, tokens, ownerToken: itok) {
                        return itok
                    }
                    return SemaTable.symbolFileIdentifier(syms, cs) == bst[78] ? SemaTable.symbolConstReturnOwnerToken(syms, cs) : 0xFFFF_FFFF
                }
            }
        }
        rk == AstKind.ident() ? LlvmExprP1.resolveIdentConstOwner(src, tokens, syms, bst, btok: AstArena.nodeToken(ast, recvN)) : 0xFFFF_FFFF
    }

    pub static fun matchChainedRetOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, isym: u32, innerO: u32) -> u32 {
        let rh: u64 = SemaTable.symbolReturnOwnerHash(syms, isym)
        if rh == 0 {
            return 0xFFFF_FFFF
        }
        if rh == SemaTable.ownerPrefixHash(src, tokens, ownerToken: innerO) {
            return innerO
        }
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF && rh == SemaTable.ownerPrefixHash(src, tokens, ownerToken: curO) {
            return curO
        }
        if SemaTable.symbolDefaultParameterCount(syms, isym) == 0 && SemaTable.symbolFileIdentifier(syms, isym) == bst[78] {
            return SemaTable.symbolConstReturnOwnerToken(syms, isym)
        }
        0xFFFF_FFFF
    }
}
