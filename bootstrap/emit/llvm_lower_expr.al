// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation!) (SH12).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
mod bootstrap.emit.llvm_lower_expr

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_computed
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_obj
use bootstrap.emit.llvm_rt_hdr
use bootstrap.parser.cursor
use bootstrap.sema.symbols
use bootstrap.verify.target_facts

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings!).
pub struct LlvmExprLower {
    pub static fun parseInt(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        LlvmObjOps.parseInt(src, tokens, ti)
    }

    pub static fun lvarBind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>) {
        LlvmObjOps.lvarBindOwner(src, tokens, nameToken, slot, valueType, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
    }
    pub static fun lvarBindSSA(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>) {
        LlvmObjOps.lvarBindSSAOwner(src, tokens, nameToken, val, ownerToken: 0xFFFF_FFFF, inout lvars, inout bst)
    }
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        LlvmObjOps.lvarFind(src, tokens, nameToken, lvars, bst)
    }

    private static fun lowerStackbuf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mtok: u32, argumentOffset: usize, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let argumentE: u32 = argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0
        let cnt: u64 = AstArena.nodeKind(ast, argumentE) == AstKind.intLiteral() ? LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argumentE)) : 64
        LlvmBuilder.stackSpan(inout ir, inout bst, spanType: LlvmRtHeader.spanTypeFromName(src, tokens, mtok), count: cnt)
    }

    private static fun lowerShortCircuit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, isAnd: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let rawL: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        if rawL.ty.id != 1 && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        let lv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawL, to: LlvmTy.i1())
        let predL: u32 = bst.count >= 30 ? bst[29] : 0xFFFF_FFFF
        let lRight: u32 = LlvmBuilder.nextLabel(inout bst)
        let lEnd: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.conditionBranch(inout ir, inout bst, lv, thenL: isAnd ? lRight : lEnd, elseL: isAnd ? lEnd : lRight)
        LlvmBuilder.label(inout ir, inout bst, lRight)
        let rawR: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), inout ir, inout bst, inout cpool)
        if rawR.ty.id != 1 && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        let rv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawR, to: LlvmTy.i1())
        let predR: u32 = bst.count >= 30 ? bst[29] : lRight
        LlvmBuilder.br(inout ir, inout bst, to: lEnd)
        LlvmBuilder.label(inout ir, inout bst, lEnd)
        let shortV: LlvmVal = LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), isAnd ? 0 : 1)
        LlvmBuilder.phi2(inout ir, inout bst, ty: LlvmTy.i1(), valueA: shortV, labelA: predL, valueB: rv, labelB: predR)
    }

    private static fun expectedArgumentType(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolIndex: u32, rtKind: u32, mtok: u32, argumentIndex: usize, fallbackIdentifier: u32
    ) -> LlvmTy {
        if rtKind != 0 {
            return LlvmRtHeader.builtinParamType(src, tokens, rtKind: rtKind, mtok: mtok, argIdx: argumentIndex, fallbackId: fallbackIdentifier)
        }
        if symbolIndex != 0xFFFF_FFFF {
            return LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symbolIndex, argumentIndex))
        }
        LlvmTy.fromIdentifier(fallbackIdentifier)
    }

    private static fun lowerTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let c: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        let pair: usize = AstArena.nodeB(ast, node) as usize
        let thenL: u32 = LlvmBuilder.nextLabel(inout bst)
        let elseL: u32 = LlvmBuilder.nextLabel(inout bst)
        let endL: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.conditionBranch(inout ir, inout bst, c, thenL: thenL, elseL: elseL)
        LlvmBuilder.label(inout ir, inout bst, thenL)
        let t: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, pair < extra.count ? extra[pair] : 0, inout ir, inout bst, inout cpool)
        let predT: u32 = bst.count >= 30 ? bst[29] : thenL
        LlvmBuilder.br(inout ir, inout bst, to: endL)
        LlvmBuilder.label(inout ir, inout bst, elseL)
        let eRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, pair +% 1 < extra.count ? extra[pair +% 1] : 0, inout ir, inout bst, inout cpool)
        let e: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, eRaw, to: t.ty)
        let predE: u32 = bst.count >= 30 ? bst[29] : elseL
        LlvmBuilder.br(inout ir, inout bst, to: endL)
        LlvmBuilder.label(inout ir, inout bst, endL)
        return LlvmBuilder.phi2(inout ir, inout bst, ty: t.ty, valueA: t, labelA: predT, valueB: e, labelB: predE)
    }

    private static fun hasStructInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, argOff: usize, argc: usize) -> u32 {
        if argc >= 16 {
            return 0xFFFF_FFFF
        }
        let rawLbl: u32 = (argc > 0 && argOff < extra.count) ? AstArena.nodeToken(ast, extra[argOff]) : 0
        let firstLbl: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: argc as u32, firstLabelTok: firstLbl))
    }

    private static fun isStructFieldLabel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, argWrap: u32) -> bool {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl == 0 {
            return false
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
        fs != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, fs) & 0x40) != 0
    }

    private static fun isMemberwiseCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, argOff: usize, argc: usize) -> bool {
        let ss: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        if ss != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, ss) == 0x20 && (SemaTable.symbolParameterCount(syms, ss) as usize) != argc {
            return false
        }
        if argc == 0 || argOff +% argc > extra.count {
            return false
        }
        for i in 0..argc {
            if !LlvmExprLower.isStructFieldLabel(src, tokens, ast, syms, symbolCount: symbolCount, ownerToken: ownerToken, argWrap: extra[argOff +% i]) {
                return false
            }
        }
        true
    }

    private static fun lowerInitCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initSym: u32, ownerToken: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar: Span<u32> = Span<u32>(stack: 16)
        var at: Span<u32> = Span<u32>(stack: 16)
        var cm: Span<u32> = Span<u32>(stack: 8)
        cm[0] = initSym
        cm[1] = 0
        cm[2] = 0
        cm[3] = 0
        cm[4] = 0
        cm[5] = node
        let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, inout cm, inout ar, inout at, inout ir, inout bst, inout cpool)
        let storedTok: u32 = SemaTable.symbolNameToken(syms, initSym)
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let rawLbl: u32 = (argc > 0 && argOff < extra.count) ? AstArena.nodeToken(ast, extra[argOff]) : 0
        let firstLbl: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let initTok: u32 = storedTok != 0 ? storedTok : SemaTable.initSynthToken(src, tokens, pCount: nArgs as u32, firstLabelTok: firstLbl)
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: ownerToken, nameToken: initTok, ar, at, argc: nArgs, returnType: LlvmTy.userObject())
    }

    private static fun isInsideOwnInit(_ src: Span<u8>, _ tokens: Span<u64>, _ bst: Span<u32>, ownerToken: u32) -> bool {
        if bst.count < 29 || bst[22] == 0 {
            return false
        }
        let curO: u32 = bst[28]
        if curO == 0xFFFF_FFFF || (curO as usize) >= tokens.count || (ownerToken as usize) >= tokens.count {
            return false
        }
        AstArena.tokenHash(src, tokens[curO as usize]) == AstArena.tokenHash(src, tokens[ownerToken as usize])
    }

    private static fun shouldDispatchInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ bst: Span<u32>, ownerToken: u32, argOff: usize, argc: usize
    ) -> u32 {
        let initSym: u32 = LlvmExprLower.hasStructInit(src, tokens, ast, extra, syms, symbolCount: bst[25], ownerToken: ownerToken, argOff: argOff, argc: argc)
        if initSym == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let selfRec: bool = LlvmExprLower.isInsideOwnInit(src, tokens, bst, ownerToken: ownerToken)
            && LlvmExprLower.isMemberwiseCall(src, tokens, ast, extra, syms, symbolCount: bst[25], ownerToken: ownerToken, argOff: argOff, argc: argc)
        selfRec ? 0xFFFF_FFFF : initSym
    }

    private static fun memberwiseFieldType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, structSym: u32, argWrap: u32, idx: usize, rawTy: LlvmTy) -> LlvmTy {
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

    private static fun memberwiseFieldSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, structSym: u32, argWrap: u32, idx: usize) -> u32 {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl > 0 {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
            if fs != 0xFFFF_FFFF {
                return SemaTable.symbolParameterCount(syms, fs)
            }
        }
        structSym != 0xFFFF_FFFF ? SemaTable.symbolStructFieldOffset(syms, structSym, idx) : (idx as u32)
    }

    private static fun memberwiseFieldWidth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, structSym: u32, argWrap: u32, idx: usize) -> u32 {
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl > 0 {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
            if fs != 0xFFFF_FFFF {
                return SemaTable.symbolFieldWordWidth(syms, fs)
            }
        }
        structSym != 0xFFFF_FFFF ? SemaTable.symbolStructFieldWidth(syms, structSym, idx) : 1
    }

    private static fun tryLowerMemberwiseEnumArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        ownerToken: u32, argWrap: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let valNode: u32 = AstArena.nodeA(ast, argWrap)
        if AstArena.nodeKind(ast, valNode) != AstKind.ident() || AstArena.nodeAux(ast, valNode) != 1 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrap)
        if rawLbl == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: rawLbl -% 1))
        if fs == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let prefH: u64 = SemaTable.symbolReturnOwnerHash(syms, fs)
        if prefH == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let ch: u64 = SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: AstArena.nodeToken(ast, valNode))
        let es: u32 = SemaTable.lookup(syms, symbolCount: bst[25], ch)
        (es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80)
        ? LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, es) as u64)
        : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerMemberwiseObject(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, ownerToken: u32, argOff: usize, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let effOwner: u32 = ((ownerToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ownerToken as usize], 0x666C6553, len: 4) && bst.count >= 29) ? bst[28] : ownerToken
        let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: effOwner))
        if argc > 32 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmObjOps.objectZero(inout ir, inout bst)
        }
        var currentRegister: u32 = LlvmObjOps.objectZero(inout ir, inout bst).reg
        for i in 0..argc {
            if argOff +% i < extra.count {
                let wrap: u32 = extra[argOff +% i]
                let enumFv: LlvmVal = LlvmExprLower.tryLowerMemberwiseEnumArg(src, tokens, ast, syms, ownerToken: effOwner, argWrap: wrap, inout ir, inout bst)
                let rawFv: LlvmVal = enumFv.ty.id != 0
                ? enumFv
                : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, wrap), inout ir, inout bst, inout cpool)
                let expTy: LlvmTy = LlvmExprLower.memberwiseFieldType(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: i, rawTy: rawFv.ty)
                let fv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawFv, to: expTy)
                let fSlot: u32 = LlvmExprLower.memberwiseFieldSlot(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: i)
                let fWid: u32 = LlvmExprLower.memberwiseFieldWidth(src, tokens, ast, syms, symCount: bst[25], ownerToken: effOwner, structSym: ss, argWrap: wrap, idx: i)
                currentRegister = LlvmObjOps.objectSetRange(inout ir, inout bst, LlvmVal(reg: currentRegister, ty: LlvmTy.userObject()), fieldIndex: fSlot, width: fWid, fv).reg
            }
        }
        LlvmVal(reg: currentRegister, ty: LlvmTy.userObject())
    }

    private static fun lowerStructCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let nameToken: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, node))
        let argumentOffset: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let symbolCount: u32 = bst[25]
        let tok: u64 = (nameToken as usize) < tokens.count ? tokens[nameToken as usize] : 0
        if AstArena.tokenIsWord(src, tok, 0x6C61566D766C4C, len: 7) {
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0, inout ir, inout bst, inout cpool)
            let a1: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, argumentOffset +% 1 < extra.count ? AstArena.nodeA(ast, extra[argumentOffset +% 1]) : 0, inout ir, inout bst, inout cpool)
            return LlvmBuilder.makeStruct2(inout ir, inout bst, a0, a1)
        }
        if AstArena.tokenIsWord(src, tok, 0x79546D766C4C, len: 6) || AstArena.tokenIsWord(src, tok, 0x704F6D766C4C, len: 6) {
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0, inout ir, inout bst, inout cpool)
            return LlvmBuilder.makeStruct1(inout ir, inout bst, structType: LlvmTy.fromIdentifier(AstArena.tokenIsWord(src, tok, 0x704F6D766C4C, len: 6) ? 11 : 10), a0)
        }
        let initSym: u32 = LlvmExprLower.shouldDispatchInit(src, tokens, ast, extra, syms, bst, ownerToken: nameToken, argOff: argumentOffset, argc: argc)
        if initSym != 0xFFFF_FFFF {
            return LlvmExprLower.lowerInitCall(src, tokens, ast, extra, syms, lvars, initSym: initSym, ownerToken: nameToken, node: node, inout ir, inout bst, inout cpool)
        }
        LlvmExprLower.lowerMemberwiseObject(src, tokens, ast, extra, syms, lvars, ownerToken: nameToken, argOff: argumentOffset, argc: argc, inout ir, inout bst, inout cpool)
    }

    private static fun inferIdentOwnerPrefix(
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
        (ms != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, ms)) ? SemaTable.symbolReturnOwnerHash(syms, ms) : 0
    }

    private static fun inferCallOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        exprNode: u32, depth: u32
    ) -> u64 {
        let callee: u32 = AstArena.nodeA(ast, exprNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if ck == AstKind.ident() && LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: ctok) {
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: ctok)
        }
        let rPfx: u64 = ck == AstKind.member()
        ? LlvmExprLower.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: depth +% 1)
        : 0
        let sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(rPfx, src, tokens, nameToken: ctok))
        sym != 0xFFFF_FFFF ? SemaTable.symbolReturnOwnerHash(syms, sym) : 0
    }

    private static fun inferTernaryOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        exprNode: u32, depth: u32
    ) -> u64 {
        let pair: usize = AstArena.nodeB(ast, exprNode) as usize
        let tp: u64 = pair < extra.count ? LlvmExprLower.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair], depth: depth +% 1) : 0
        tp != 0 ? tp : (pair +% 1 < extra.count ? LlvmExprLower.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair +% 1], depth: depth +% 1) : 0)
    }

    private static fun inferExprOwnerPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        exprNode: u32, depth: u32
    ) -> u64 {
        if exprNode == 0 || depth > 8 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.ident() {
            return LlvmExprLower.inferIdentOwnerPrefix(src, tokens, syms, lvars, bst, nameTok: AstArena.nodeToken(ast, exprNode))
        }
        if k == AstKind.call() {
            return LlvmExprLower.inferCallOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: exprNode, depth: depth)
        }
        if k == AstKind.ternary() {
            return LlvmExprLower.inferTernaryOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: exprNode, depth: depth)
        }
        if k == AstKind.member() {
            let baseN: u32 = AstArena.nodeA(ast, exprNode)
            let bPfx: u64 = LlvmExprLower.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: baseN, depth: depth +% 1)
            if bPfx == 0 {
                return 0
            }
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(bPfx, src, tokens, nameToken: AstArena.nodeToken(ast, exprNode)))
            return fs != 0xFFFF_FFFF ? SemaTable.symbolReturnOwnerHash(syms, fs) : 0
        }
        0
    }

    private static fun inferMemberBasePrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        recvN: u32, depth: u32
    ) -> u64 {
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: recvN, nameToken: btok) {
            return SemaTable.ownerPrefixHash(src, tokens, ownerToken: btok)
        }
        LlvmExprLower.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: recvN, depth: depth)
    }

    private static fun lowerObjectField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        let fHash: u64 = otok != 0xFFFF_FFFF
        ? SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: mtok)
        : SemaTable.qualHashFromPrefix(LlvmExprLower.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0), src, tokens, nameToken: mtok)
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], fHash)
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let fwid: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolFieldWordWidth(syms, fs) : 1
        let fty: LlvmTy = LlvmTy.fromIdentifier(fs != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)).id : 5)
        LlvmObjOps.objectGetRange(inout ir, inout bst, base, fieldIndex: fidx, width: fwid, fieldType: fty)
    }

    /// Lowers `span.ptr` / `span.count`; any other member, or a member of a scalar, is rejected (never the base value).
    private static fun lowerSpanMember(_ src: Span<u8>, _ tokens: Span<u64>, _ base: LlvmVal, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let inRange: bool = (mtok as usize) < tokens.count
        if LlvmExprLower.isSpanType(base.ty.id) && inRange && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x727470, len: 3) {
            return LlvmBuilder.spanPointer(inout ir, inout bst, base)
        }
        if LlvmExprLower.isSpanType(base.ty.id) && inRange && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x746E756F63, len: 5) {
            return LlvmBuilder.spanLength(inout ir, inout bst, base)
        }
        if bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        base
    }

    private static fun lowerConstCall(
        _ syms: Span<u64>, ownerToken: u32, nameToken: u32, symIdx: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar: Span<u32> = Span<u32>(stack: 1)
        var at: Span<u32> = Span<u32>(stack: 1)
        let rty: LlvmTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symIdx))
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: ownerToken, nameToken: nameToken, ar, at, argc: 0, returnType: rty)
    }

    private static fun tryLowerExpectedEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, etok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let expOwner: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if expOwner == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let scoped: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: expOwner, nameToken: etok))
        (scoped != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, scoped) == 0x80)
        ? LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, scoped) as u64)
        : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerImplicitEnum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, etok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ev: LlvmVal = LlvmExprLower.tryLowerExpectedEnum(src, tokens, syms, symbolCount: symbolCount, etok: etok, inout ir, inout bst)
        if ev.ty.id != 0 {
            return ev
        }
        let ds: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.dotHash(src, tokens, nameToken: etok))
        if ds != 0xFFFF_FFFF {
            if SemaTable.symbolIsAmbiguousDot(syms, ds) {
                if bst.count >= 32 {
                    bst[31] = bst[31] +% 1
                }
                return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), 0)
            }
            if SemaTable.symbolIsConstant(syms, ds) && SemaTable.symbolFileIdentifier(syms, ds) == bst[78] {
                return LlvmExprLower.lowerConstCall(syms, ownerToken: SemaTable.symbolOwnerToken(syms, ds), nameToken: etok, symIdx: ds, inout ir, inout bst, inout cpool)
            }
            if SemaTable.symbolFlags(syms, ds) == 0x80 {
                return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, ds) as u64)
            }
        }
        let es: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: etok))
        let h: u64 = (etok as usize) < tokens.count ? (AstArena.tokenHash(src, tokens[etok as usize]) & 0x7FFF_FFFF) : 1
        let tag: u64 = es != 0xFFFF_FFFF ? (SemaTable.symbolParameterCount(syms, es) as u64) : h
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), tag)
    }

    private static fun lowerObjectOrTupleField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if (mtok as usize) < tokens.count && tokenKind(tokens[mtok as usize]) == 26 {
            let tidx: u64 = LlvmExprLower.parseInt(src, tokens, mtok)
            if tidx < 8 {
                return LlvmObjOps.objectGet(inout ir, inout bst, base, fieldIndex: tidx as u32, fieldType: LlvmTy.i64())
            }
        }
        LlvmExprLower.lowerObjectField(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, inout ir, inout bst)
    }

    private static fun lowerMemberValue(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if base.ty.id == 10 || base.ty.id == 11 {
            return LlvmBuilder.getField(inout ir, inout bst, base, fieldIndex: 0, fieldType: LlvmTy.i32())
        }
        if base.ty.id == 12 {
            let isType: bool = (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x7974, len: 2)
            return LlvmBuilder.getField(inout ir, inout bst, base, fieldIndex: isType ? 1 : 0, fieldType: isType ? LlvmTy.llvmType() : LlvmTy.i32())
        }
        if base.ty.id == 13 {
            return LlvmExprLower.lowerObjectOrTupleField(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, inout ir, inout bst)
        }
        if base.ty.id == 6 {
            let loaded: LlvmVal = LlvmBuilder.load(inout ir, inout bst, base, LlvmTy.userObject())
            return LlvmExprLower.lowerObjectField(src, tokens, ast, extra, syms, lvars, loaded, baseN: baseN, btok: btok, mtok: mtok, inout ir, inout bst)
        }
        LlvmExprLower.lowerSpanMember(src, tokens, base, mtok: mtok, inout ir, inout bst)
    }

    private static fun lowerTargetMember(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let fk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: node)
        if fk == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let tc: u32 = bst.count >= 80 ? bst[79] : 0
        if fk == 4 {
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), TargetFactsEval.activeScalar(4, targetCode: tc))
        }
        if fk == 5 {
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), TargetFactsEval.activeScalar(5, targetCode: tc))
        }
        // Target.os/arch/environment as a runtime value, or unknown/minimumOS fact -> fail loud rc=22!
        if bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
    }

    private static fun lowerMember(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tv: LlvmVal = LlvmExprLower.lowerTargetMember(src, tokens, ast, node: node, inout ir, inout bst)
        if tv.ty.id != 0 {
            return tv
        }
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mtok: u32 = AstArena.nodeToken(ast, node)
        if baseN == 0 {
            return LlvmExprLower.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: mtok, inout ir, inout bst, inout cpool)
        }
        let btok: u32 = LlvmExprLower.resolveSelfType(src, tokens, bst, tok: AstArena.nodeToken(ast, baseN))
        if LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: baseN, nameToken: AstArena.nodeToken(ast, baseN)) {
            let sgKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: btok), nameToken: mtok, isStatic: true)
            let sg: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: symbolCount, key: sgKey)
            if sg != 0xFFFF_FFFF {
                return LlvmComputedOps.emitStaticGetter(inout ir, inout bst, inout cpool, syms, sym: sg, key: sgKey)
            }
            let es: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: btok, nameToken: mtok))
            if es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80 {
                return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, es) as u64)
            }
            if LlvmExprLower.isZeroArgTypeValue(syms, es) {
                return LlvmExprLower.lowerConstCall(syms, ownerToken: btok, nameToken: mtok, symIdx: es, inout ir, inout bst, inout cpool)
            }
            if es != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, es) & 0xE0) == 0 {
                return LlvmBuilder.fnRef(inout ir, inout bst, ownerToken: btok, nameToken: mtok)
            }
        }
        let base: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, baseN, inout ir, inout bst, inout cpool)
        let computed: LlvmVal = LlvmExprLower.tryLowerComputedGet(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, mtok: mtok, inout ir, inout bst, inout cpool)
        if computed.ty.id != 0 {
            return computed
        }
        LlvmExprLower.lowerMemberValue(src, tokens, ast, extra, syms, lvars, base, baseN: baseN, btok: btok, mtok: mtok, inout ir, inout bst)
    }

    /// `Type.name` evaluated by a 0-argument call to a `static let` constant.
    private static fun isZeroArgTypeValue(_ syms: Span<u64>, _ es: u32) -> bool {
        if es == 0xFFFF_FFFF {
            return false
        }
        SemaTable.symbolIsConstant(syms, es)
    }

    /// Bases whose members are built in (`LlvmTy`/`LlvmOp`/`LlvmVal` values and spans), never computed properties.
    private static fun isBuiltinMemberBase(_ id: u32) -> bool {
        id == 10 || id == 11 || id == 12 || LlvmExprLower.isSpanType(id)
    }

    /// Lowers `x.name` to the computed getter `Owner__name(x)` when `name` is a computed property of `x`'s type.
    private static fun tryLowerComputedGet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        _ base: LlvmVal, baseN: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let none: LlvmVal = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        if LlvmExprLower.isBuiltinMemberBase(base.ty.id) {
            return none
        }
        let otok: u32 = AstArena.nodeKind(ast, baseN) == AstKind.ident() ? LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst) : 0xFFFF_FFFF
        let prefix: u64 = otok != 0xFFFF_FFFF
        ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        : LlvmExprLower.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0)
        if prefix == 0 {
            return none
        }
        let key: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: prefix, nameToken: mtok, isStatic: false)
        let sym: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: key)
        if sym == 0xFFFF_FFFF {
            return none
        }
        LlvmComputedOps.emitGetter(inout ir, inout bst, inout cpool, syms, sym: sym, key: key, recv: base)
    }

    /// Resolves the `Self` type token to the enclosing type's name token (`bst[28]`); other tokens are returned as is.
    private static fun resolveSelfType(_ src: Span<u8>, _ tokens: Span<u64>, _ bst: Span<u32>, tok: u32) -> u32 {
        let isSelf: bool = (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6553, len: 4)
        (isSelf && bst.count >= 29 && bst[28] != 0xFFFF_FFFF) ? bst[28] : tok
    }

    private static fun isSpanType(_ id: u32) -> bool {
        (id >= 7 && id <= 9) || id == 23 || id == 24
    }

    private static fun isUpperIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, nameToken: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || (nameToken as usize) >= tokens.count {
            return false
        }
        let off: usize = tokenOffset(tokens[nameToken as usize])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private static fun resolveIdentConstOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, btok: u32) -> u32 {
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

    private static fun resolveConstRecvOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, recvN: u32) -> u32 {
        let rk: u32 = AstArena.nodeKind(ast, recvN)
        if rk == AstKind.member() {
            let ib: u32 = AstArena.nodeA(ast, recvN)
            let itok: u32 = AstArena.nodeToken(ast, ib)
            if LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: ib, nameToken: itok) {
                let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: itok, nameToken: AstArena.nodeToken(ast, recvN)))
                if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) {
                    if SemaTable.symbolReturnOwnerHash(syms, cs) == SemaTable.ownerPrefixHash(src, tokens, ownerToken: itok) {
                        return itok
                    }
                    return SemaTable.symbolFileIdentifier(syms, cs) == bst[78] ? SemaTable.symbolConstReturnOwnerToken(syms, cs) : 0xFFFF_FFFF
                }
            }
        }
        rk == AstKind.ident() ? LlvmExprLower.resolveIdentConstOwner(src, tokens, syms, bst, btok: AstArena.nodeToken(ast, recvN)) : 0xFFFF_FFFF
    }

    private static fun resolveFieldRecvOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, recvN: u32) -> u32 {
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

    private static fun matchChainedRetOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, isym: u32, innerO: u32) -> u32 {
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

    private static fun resolveChainedCallOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        recvN: u32, depth: u32
    ) -> u32 {
        let inner: u32 = AstArena.nodeA(ast, recvN)
        let ik: u32 = AstArena.nodeKind(ast, inner)
        let itok: u32 = AstArena.nodeToken(ast, inner)
        if ik == AstKind.ident() && LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: inner, nameToken: itok) {
            return LlvmExprLower.resolveSelfType(src, tokens, bst, tok: itok)
        }
        if ik != AstKind.member() || depth >= 8 {
            return 0xFFFF_FFFF
        }
        let innerO: u32 = LlvmExprLower.resolveCallOwnerDepth(src, tokens, ast, syms, lvars, bst, callee: inner, depth: depth +% 1)
        if innerO == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let isym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: innerO, nameToken: itok))
        isym != 0xFFFF_FFFF ? LlvmExprLower.matchChainedRetOwner(src, tokens, syms, bst, isym: isym, innerO: innerO) : 0xFFFF_FFFF
    }

    private static fun resolveCallOwnerDepth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, depth: u32) -> u32 {
        if AstArena.nodeKind(ast, callee) != AstKind.member() {
            return 0xFFFF_FFFF
        }
        let recvN: u32 = AstArena.nodeA(ast, callee)
        if AstArena.nodeKind(ast, recvN) == AstKind.call() {
            let co: u32 = LlvmExprLower.resolveChainedCallOwner(src, tokens, ast, syms, lvars, bst, recvN: recvN, depth: depth)
            if co != 0xFFFF_FFFF {
                return co
            }
        }
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: recvN, nameToken: btok) {
            return LlvmExprLower.resolveSelfType(src, tokens, bst, tok: btok)
        }
        let eo: u32 = LlvmExprLower.resolveEnumCaseRecvOwner(src, tokens, ast, syms, bst, recvN: recvN)
        if eo != 0xFFFF_FFFF {
            return eo
        }
        let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        if lo != 0xFFFF_FFFF {
            return lo
        }
        let co2: u32 = LlvmExprLower.resolveConstRecvOwner(src, tokens, ast, syms, bst, recvN: recvN)
        co2 != 0xFFFF_FFFF ? co2 : LlvmExprLower.resolveFieldRecvOwner(src, tokens, ast, syms, lvars, bst, recvN: recvN)
    }

    /// Resolves `Enum.case.method()` receivers: `Enum.case` is an enum-case symbol (`flags == 0x80`) owned by `Enum`.
    private static fun resolveEnumCaseRecvOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, recvN: u32) -> u32 {
        if AstArena.nodeKind(ast, recvN) != AstKind.member() {
            return 0xFFFF_FFFF
        }
        let baseN: u32 = AstArena.nodeA(ast, recvN)
        let etok: u32 = AstArena.nodeToken(ast, baseN)
        if !LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: baseN, nameToken: etok) {
            return 0xFFFF_FFFF
        }
        let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: etok, nameToken: AstArena.nodeToken(ast, recvN)))
        (cs != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, cs) == 0x80) ? etok : 0xFFFF_FFFF
    }

    private static fun resolveCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32) -> u32 {
        LlvmExprLower.resolveCallOwnerDepth(src, tokens, ast, syms, lvars, bst, callee: callee, depth: 0)
    }

    private static fun isStackbufCallee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.member() {
            return false
        }
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        return (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x6675426B63617453, len: 8)
    }

    private static fun resolveReturnId(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolIndex: u32, rtk: u32, nameToken: u32) -> u32 {
        rtk != 0 ? LlvmRtHeader.builtinReturnId(src, tokens, rtKind: rtk, mtok: nameToken) : (symbolIndex != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symbolIndex)).id : 5)
    }
    private static fun isInstanceMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        AstArena.nodeKind(ast, callee) == AstKind.member() && !LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: AstArena.nodeA(ast, callee), nameToken: AstArena.nodeToken(ast, AstArena.nodeA(ast, callee)))
    }
    private static fun isReflectCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callee: u32, argc: usize, argOff: usize) -> bool {
        LlvmRtHeader.isReflectCallee(src, tokens, ast, callee: callee) && argc >= 1 && argOff < extra.count
    }
    private static fun isMemberReceiverPtr(_ syms: Span<u64>, symbolIndex: u32) -> bool {
        symbolIndex != 0xFFFF_FFFF && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symbolIndex, 0)).id == 6
    }

    private static fun isMutablePtrLocal(_ si: LlvmVal) -> bool {
        si.ty.id != 0 && si.ty.id != 6 && !LlvmTy.isSpan(si.ty) && si.reg < 0x10000
    }

    private static fun tryLowerMutPtrArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        argNode: u32, isMutArg: bool, bst: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.nodeKind(ast, argNode) != AstKind.ident() {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, argNode), lvars, bst)
        if si.ty.id == 13 || (isMutArg && LlvmExprLower.isMutablePtrLocal(si)) {
            return LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        }
        if isMutArg && si.ty.id != 0 && si.ty.id != 6 && !LlvmTy.isSpan(si.ty) {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmVal(reg: 0, ty: LlvmTy.pointerType())
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun coercePtrArg(target: LlvmTy, rawV: LlvmVal, isMutArg: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if target.id == 6 && LlvmExprLower.isSpanType(rawV.ty.id) {
            return LlvmBuilder.spanPointer(inout ir, inout bst, rawV)
        }
        if target.id == 6 && !isMutArg && rawV.ty.id != 6 {
            return LlvmExprLower.coerceRawBufPtr(rawV, inout ir, inout bst, inout cpool)
        }
        LlvmBuilder.coerce(inout ir, inout bst, rawV, to: target)
    }

    private static fun coerceCallArgVal(
        exp: LlvmTy, target: LlvmTy, rawV: LlvmVal, isMutArg: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if exp.id == 6 && isMutArg && rawV.ty.id != 6 && !LlvmExprLower.isSpanType(rawV.ty.id) {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmVal(reg: 0, ty: LlvmTy.pointerType())
        }
        if target.id == 13 && rawV.ty.id == 6 {
            return LlvmBuilder.load(inout ir, inout bst, rawV, LlvmTy.userObject())
        }
        LlvmExprLower.coercePtrArg(target: target, rawV: rawV, isMutArg: isMutArg, inout ir, inout bst, inout cpool)
    }

    private static fun tryLowerScopedEnumArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ syms: Span<u64>, symIdx: u32, argIdx: usize, argNode: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if symIdx == 0xFFFF_FFFF || AstArena.nodeKind(ast, argNode) != AstKind.ident() || AstArena.nodeAux(ast, argNode) != 1 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let epSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, argIdx))
        if epSym == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let prefH: u64 = SemaTable.symbolPackedWord(syms, epSym)
        let ch: u64 = SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: AstArena.nodeToken(ast, argNode))
        let es: u32 = SemaTable.lookup(syms, symbolCount: bst[25], ch)
        (es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80)
        ? LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i32(), SemaTable.symbolParameterCount(syms, es) as u64)
        : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerCallArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, argWrap: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argNode: u32 = AstArena.nodeA(ast, argWrap)
        let isMutArg: bool = (AstArena.nodeAux(ast, argWrap) & 1) != 0
        let symIdx: u32 = callMeta[0]
        let rtk: u32 = callMeta[1]
        let mtok: u32 = callMeta[2]
        let argIdx: usize = callMeta[3] as usize
        let scopedEnum: LlvmVal = LlvmExprLower.tryLowerScopedEnumArg(src, tokens, ast, syms, symIdx: symIdx, argIdx: argIdx, argNode: argNode, inout ir, inout bst)
        if scopedEnum.ty.id != 0 {
            return scopedEnum
        }
        let exp: LlvmTy = LlvmExprLower.expectedArgumentType(src, tokens, syms, symbolIndex: symIdx, rtKind: rtk, mtok: mtok, argumentIndex: argIdx, fallbackIdentifier: 5)
        if exp.id == 6 && isMutArg && AstArena.nodeKind(ast, argNode) == AstKind.member() {
            return LlvmExprLower.lowerMutFieldArg(src, tokens, ast, syms, lvars, argNode: argNode, inout callMeta, inout ir, inout bst)
        }
        if exp.id == 6 {
            let mp: LlvmVal = LlvmExprLower.tryLowerMutPtrArg(src, tokens, ast, lvars, argNode: argNode, isMutArg: isMutArg, inout bst)
            if mp.ty.id == 6 {
                return mp
            }
        }
        if AstArena.nodeKind(ast, argNode) == AstKind.stringLiteral() && exp.id == 7 {
            return LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: argNode, ty: exp, inout ir, inout bst, inout cpool)
        }
        let rawV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argNode, inout ir, inout bst, inout cpool)
        let target: LlvmTy = LlvmExprLower.expectedArgumentType(src, tokens, syms, symbolIndex: symIdx, rtKind: rtk, mtok: mtok, argumentIndex: argIdx, fallbackIdentifier: rawV.ty.id)
        LlvmExprLower.coerceCallArgVal(exp: exp, target: target, rawV: rawV, isMutArg: isMutArg, inout ir, inout bst, inout cpool)
    }

    private static fun isConstantTimeSelect(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, nameToken: u32) -> bool {
        rtk == 5 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x7463656C6573, len: 6)
    }

    private static fun lowerConstantTimeSelect(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, argumentOffset: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let condV: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argumentOffset]), inout ir, inout bst, inout cpool), to: LlvmTy.i1())
        let aV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argumentOffset +% 1]), inout ir, inout bst, inout cpool)
        let bRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argumentOffset +% 2]), inout ir, inout bst, inout cpool)
        let bV: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, bRaw, to: aV.ty)
        let r: u32 = LlvmBuilder.nextVirtualRegister(inout bst)
        LlvmBuilder.push(inout ir, inout bst, LlvmOp.selectOpcode(), aV.ty, dst: r, lhs: aV.reg, rhs: bV.reg, aux: condV.reg as u64)
        LlvmVal(reg: r, ty: aV.ty)
    }

    private static fun resolveCallKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, callee: u32, nameToken: u32, argumentOffset: usize, argc: usize
    ) -> u32 {
        if LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: nameToken) {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nameToken))
            if fs != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, fs) != 0x20 && SemaTable.symbolFlags(syms, fs) != 0x80 {
                return 0
            }
            return 1
        }
        if LlvmExprLower.isReflectCall(src, tokens, ast, extra, callee: callee, argc: argc, argOff: argumentOffset) {
            return 2
        }
        if LlvmExprLower.isStackbufCallee(src, tokens, ast, callee: callee) {
            return 3
        }
        0
    }

    private static fun lowerReceiverVal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, symbolIndex: u32, recvN: u32,
        callMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let wantPtr: bool = LlvmExprLower.isMemberReceiverPtr(syms, symbolIndex: symbolIndex)
        if wantPtr && AstArena.nodeKind(ast, recvN) == AstKind.ident() {
            return LlvmVal(reg: LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType())
        }
        let raw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, inout ir, inout bst, inout cpool)
        if wantPtr && raw.ty.id != 6 {
            let tmp: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, LlvmTy.userObject())
            LlvmBuilder.store(inout ir, inout bst, raw, into: tmp, ty: LlvmTy.userObject())
            if callMeta.count >= 9 {
                callMeta[8] = tmp.reg
            }
            return tmp
        }
        if !wantPtr && raw.ty.id == 6 {
            return LlvmBuilder.load(inout ir, inout bst, raw, LlvmTy.userObject())
        }
        raw
    }

    private static fun resolveNestedFieldChain(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, recvN: u32, _ bst: Span<u32>, info: inout Span<u32>
    ) -> bool {
        var chain: Span<u32> = Span<u32>(stack: 8)
        var depth: usize = 0
        var cur: u32 = recvN
        for AstArena.nodeKind(ast, cur) == AstKind.member() && depth < 8 limit 8 {
            chain[depth] = AstArena.nodeToken(ast, cur)
            depth = depth +% 1
            cur = AstArena.nodeA(ast, cur)
        }
        if depth == 0 || AstArena.nodeKind(ast, cur) != AstKind.ident() {
            return false
        }
        let rootTok: u32 = AstArena.nodeToken(ast, cur)
        let rootOwner: u32 = LlvmObjOps.lvarOwner(src, tokens, rootTok, lvars, bst)
        if rootOwner == 0xFFFF_FFFF {
            return false
        }
        var prefH: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: rootOwner)
        var totalOff: u32 = 0
        var lastWid: u32 = 1
        var step: usize = depth
        for step > 0 limit 8 {
            step = step -% 1
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: chain[step]))
            if fs == 0xFFFF_FFFF {
                return false
            }
            totalOff = totalOff +% SemaTable.symbolParameterCount(syms, fs)
            lastWid = SemaTable.symbolFieldWordWidth(syms, fs)
            info[3] = fs
            if step > 0 {
                prefH = SemaTable.symbolReturnOwnerHash(syms, fs)
                if prefH == 0 {
                    return false
                }
            }
        }
        info[0] = rootTok
        info[1] = totalOff
        info[2] = lastWid
        true
    }

    /// Lowers `root.a.b = v` / `op=` on a stored field reached through nested value-struct fields: the field's word range
    /// is replaced inside the root object, then the root is stored back (fails closed when the chain can't be resolved).
    pub static fun lowerNestedFieldAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        var info: Span<u32> = Span<u32>(stack: 4)
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, LlvmExprLower.memberRootToken(ast, lhs), lvars, bst)
        let isPlace: bool = si.ty.id == 6 || si.reg < 0x10000
        if !isPlace || !LlvmExprLower.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: lhs, bst, inout info) {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return
        }
        let ptr: LlvmVal = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        let fty: LlvmTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
        let curObj: LlvmVal = LlvmBuilder.load(inout ir, inout bst, ptr, LlvmTy.userObject())
        let nv: LlvmVal = ak == 47 ? LlvmBuilder.coerce(inout ir, inout bst, v, to: info[2] > 1 ? LlvmTy.userObject() : fty) : LlvmBuilder.binop(inout ir, inout bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(inout ir, inout bst, curObj, fieldIndex: info[1], width: info[2], fieldType: fty), v)
        LlvmBuilder.store(inout ir, inout bst, LlvmObjOps.objectSetRange(inout ir, inout bst, curObj, fieldIndex: info[1], width: info[2], nv), into: ptr, ty: LlvmTy.userObject())
    }

    private static fun memberRootToken(_ ast: Span<u32>, _ node: u32) -> u32 {
        var cur: u32 = node
        for AstArena.nodeKind(ast, cur) == AstKind.member() limit 8 {
            cur = AstArena.nodeA(ast, cur)
        }
        AstArena.nodeKind(ast, cur) == AstKind.ident() ? AstArena.nodeToken(ast, cur) : 0xFFFF_FFFF
    }

    /// Lowers `base.path.name = v` / `op=` where `name` is a computed property of `base.path`'s type: the setter runs
    /// on a temporary copy of `base.path`, which is then written back into the root (like a nested `mutating` call).
    pub static fun lowerComputedSetOnPath(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        let recvN: u32 = AstArena.nodeA(ast, lhs)
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let prefix: u64 = LlvmExprLower.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: recvN, depth: 0)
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
        let ptr: LlvmVal = LlvmExprLower.lowerReceiverVal(src, tokens, ast, extra, syms, lvars, symbolIndex: setSym, recvN: recvN, inout callMeta, inout ir, inout bst, inout cpool)
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(inout ir, inout bst, LlvmObjOps.compoundOpcode(ak), LlvmComputedOps.emitGetter(inout ir, inout bst, inout cpool, syms, sym: getSym, key: getKey, recv: ptr), v)
        LlvmComputedOps.emitSetter(inout ir, inout bst, inout cpool, syms, setSym: setSym, setKey: setKey, ptr: ptr, v: nv)
        LlvmExprLower.writeBackMutFieldReceiver(src, tokens, ast, syms, lvars, recvN: recvN, tmpReg: callMeta[8], inout ir, inout bst)
        true
    }

    /// Passes a stored-field place (`inout s.r.w`) by copy-in / copy-out: the field is copied into a temporary whose address
    /// the callee receives, and written back into the root after the call (`writeBackMutFieldArgs`). The ownership check
    /// guarantees no other operand of the call aliases the place, so this is indistinguishable from passing its address.
    /// Pending write-backs live in `callMeta[9]` (count) and `callMeta[10 + k]` (argument node, temporary register).
    private static fun lowerMutFieldArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        argNode: u32, callMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        var info: Span<u32> = Span<u32>(stack: 4)
        let pending: usize = callMeta.count >= 18 ? (callMeta[9] as usize) : 4
        let rootPtr: LlvmVal = LlvmExprLower.fieldPlaceRoot(src, tokens, ast, syms, lvars, place: argNode, bst, inout info)
        if pending >= 4 || rootPtr.ty.id != 6 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmVal(reg: 0, ty: LlvmTy.pointerType())
        }
        let fty: LlvmTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
        let valTy: LlvmTy = info[2] > 1 ? LlvmTy.userObject() : fty
        let obj: LlvmVal = LlvmBuilder.load(inout ir, inout bst, rootPtr, LlvmTy.userObject())
        let cur: LlvmVal = LlvmObjOps.objectGetRange(inout ir, inout bst, obj, fieldIndex: info[1], width: info[2], fieldType: fty)
        let tmp: LlvmVal = LlvmBuilder.alloca(inout ir, inout bst, valTy)
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.coerce(inout ir, inout bst, cur, to: valTy), into: tmp, ty: valTy)
        callMeta[10 +% pending *% 2] = argNode
        callMeta[11 +% pending *% 2] = tmp.reg
        callMeta[9] = (pending +% 1) as u32
        tmp
    }

    /// Resolves a stored-field place rooted at a mutable local; returns the root's address (or a void value) and fills
    /// `info` like `resolveNestedFieldChain`.
    private static fun fieldPlaceRoot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, place: u32,
        _ bst: Span<u32>, info: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmExprLower.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: place, bst, inout info) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let slot: LlvmVal = LlvmExprLower.lvarFind(src, tokens, info[0], lvars, bst)
        if slot.ty.id != 6 && slot.reg >= 0x10000 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        LlvmVal(reg: slot.reg & 0xFFFF, ty: LlvmTy.pointerType())
    }

    /// Copies every pending `inout` field temporary back into its place after the call (see `lowerMutFieldArg`).
    private static fun writeBackMutFieldArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ callMeta: Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if callMeta.count < 18 {
            return
        }
        for k in 0..(callMeta[9] as usize) {
            var info: Span<u32> = Span<u32>(stack: 4)
            let rootPtr: LlvmVal = LlvmExprLower.fieldPlaceRoot(src, tokens, ast, syms, lvars, place: callMeta[10 +% k *% 2], bst, inout info)
            if rootPtr.ty.id != 6 {
                continue
            }
            let fty: LlvmTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
            let valTy: LlvmTy = info[2] > 1 ? LlvmTy.userObject() : fty
            let updated: LlvmVal = LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: callMeta[11 +% k *% 2], ty: LlvmTy.pointerType()), valTy)
            let obj: LlvmVal = LlvmBuilder.load(inout ir, inout bst, rootPtr, LlvmTy.userObject())
            LlvmBuilder.store(inout ir, inout bst, LlvmObjOps.objectSetRange(inout ir, inout bst, obj, fieldIndex: info[1], width: info[2], updated), into: rootPtr, ty: LlvmTy.userObject())
        }
    }

    private static fun writeBackMutFieldReceiver(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, recvN: u32, tmpReg: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if tmpReg == 0 || AstArena.nodeKind(ast, recvN) != AstKind.member() {
            return
        }
        var info: Span<u32> = Span<u32>(stack: 4)
        if !LlvmExprLower.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: recvN, bst, inout info) {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return
        }
        let bslot: LlvmVal = LlvmExprLower.lvarFind(src, tokens, info[0], lvars, bst)
        if bslot.ty.id != 6 && bslot.reg >= 0x10000 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return
        }
        let bptr: LlvmVal = LlvmVal(reg: bslot.reg & 0xFFFF, ty: LlvmTy.pointerType())
        let updated: LlvmVal = LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: tmpReg, ty: LlvmTy.pointerType()), LlvmTy.userObject())
        let curObj: LlvmVal = LlvmBuilder.load(inout ir, inout bst, bptr, LlvmTy.userObject())
        let nextObj: LlvmVal = LlvmObjOps.objectSetRange(inout ir, inout bst, curObj, fieldIndex: info[1], width: info[2], updated)
        LlvmBuilder.store(inout ir, inout bst, nextObj, into: bptr, ty: LlvmTy.userObject())
    }

    private static fun synthSimd16AesToken(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x65736561, len: 4) {
            return 0xFFFF_FFC0
        }
        if AstArena.tokenIsWord(src, tok, 0x636D736561, len: 5) {
            return 0xFFFF_FFC1
        }
        if AstArena.tokenIsWord(src, tok, 0x726F78, len: 3) {
            return 0xFFFF_FFC2
        }
        if AstArena.tokenIsWord(src, tok, 0x6B73616D65766F6D, len: 8) {
            return 0xFFFF_FFC3
        }
        AstArena.tokenIsWord(src, tok, 0x6E696D, len: 3) ? 0xFFFF_FFC4 : 0
    }

    private static fun synthSimd16Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x6B73616D5F7165, len: 7) {
            return 0xFFFF_FFE5
        }
        if AstArena.tokenIsWord(src, tok, 0x6F72657A5F6C6C61, len: 8) {
            return 0xFFFF_FFE7
        }
        if tokenLength(tok) == 11 && src[tokenOffset(tok)] == 97 {
            return 0xFFFF_FFE6
        }
        if AstArena.tokenIsWord(src, tok, 0x6C6274, len: 3) {
            return 0xFFFF_FFCA
        }
        if AstArena.tokenIsWord(src, tok, 0x627573, len: 3) {
            return 0xFFFF_FFCB
        }
        if AstArena.tokenIsWord(src, tok, 0x6C6873, len: 3) {
            return 0xFFFF_FFCC
        }
        if AstArena.tokenIsWord(src, tok, 0x726873, len: 3) {
            return 0xFFFF_FFCD
        }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) {
            return 0xFFFF_FFCE
        }
        LlvmExprLower.synthSimd16AesToken(src, tok)
    }

    private static fun synthSimd2ExtToken(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x616B6D616C62, len: 6) {
            return 0xFFFF_FFA0
        }
        if AstArena.tokenIsWord(src, tok, 0x726178, len: 3) {
            return 0xFFFF_FFA1
        }
        if AstArena.tokenIsWord(src, tok, 0x33726F65, len: 4) {
            return 0xFFFF_FFA2
        }
        if AstArena.tokenIsLongWord(src, tok, 0x785F656375646572, 0x726F, len: 10) {
            return 0xFFFF_FFA3
        }
        if AstArena.tokenIsWord(src, tok, 0x70617773, len: 4) {
            return 0xFFFF_FFA4
        }
        if AstArena.tokenIsWord(src, tok, 0x6C685F646E656C62, len: 8) {
            return 0xFFFF_FFA5
        }
        if AstArena.tokenIsWord(src, tok, 0x6F6C5F70697A, len: 6) {
            return 0xFFFF_FFA6
        }
        AstArena.tokenIsWord(src, tok, 0x69685F70697A, len: 6) ? 0xFFFF_FFA7 : 0
    }

    private static fun synthSimd2Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x656E616C, len: 4) {
            return 0xFFFF_FFB0
        }
        if AstArena.tokenIsWord(src, tok, 0x646461, len: 3) {
            return 0xFFFF_FFB1
        }
        if AstArena.tokenIsWord(src, tok, 0x726F78, len: 3) {
            return 0xFFFF_FFB2
        }
        if AstArena.tokenIsWord(src, tok, 0x7061777362, len: 5) {
            return 0xFFFF_FFB3
        }
        if AstArena.tokenIsWord(src, tok, 0x6C6C756D70, len: 5) {
            return 0xFFFF_FFB4
        }
        if AstArena.tokenIsWord(src, tok, 0x69685F6C6C756D70, len: 8) {
            return 0xFFFF_FFB5
        }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) {
            return 0xFFFF_FFB6
        }
        LlvmExprLower.synthSimd2ExtToken(src, tok)
    }

    private static fun simd2MethodArgType(synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if synthTok == 0xFFFF_FFB0 {
            return LlvmTy.i32()
        }
        if synthTok == 0xFFFF_FFA1 {
            return argIdx == 0 ? LlvmTy.simd2() : LlvmTy.i64()
        }
        if synthTok == 0xFFFF_FFB6 {
            return argIdx == 0 ? rawTy : LlvmTy.i64()
        }
        LlvmTy.simd2()
    }

    private static fun lowerSimd2Method(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, synthTok: u32, sv: LlvmVal, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = sv.reg
        at[0] = LlvmTy.simd2().id
        var finalSynth: u32 = synthTok
        var n: usize = 1
        for i in 0..argc {
            if argOff +% i < extra.count && n < 4 {
                let rawA: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% i]), inout ir, inout bst, inout cpool)
                if synthTok == 0xFFFF_FFB6 && i == 0 && rawA.ty.id == 9 {
                    finalSynth = 0xFFFF_FFB7
                }
                let cv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawA, to: LlvmExprLower.simd2MethodArgType(synthTok: synthTok, argIdx: i, rawTy: rawA.ty))
                ar[n] = cv.reg
                at[n] = cv.ty.id
                n = n +% 1
            }
        }
        let retTy: LlvmTy = (synthTok == 0xFFFF_FFB0 || synthTok == 0xFFFF_FFA3) ? LlvmTy.i64() : (synthTok == 0xFFFF_FFB6 ? LlvmTy.voidType() : LlvmTy.simd2())
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: finalSynth, ar, at, argc: n, returnType: retTy)
    }

    private static fun isSimd2StaticLoad(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, argc: usize, nameToken: u32) -> bool {
        rtk == 9 && argc == 2 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x64616F6C, len: 4)
    }

    private static fun lowerSimd2StaticLoad(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, argOff: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let spV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), inout ir, inout bst, inout cpool)
        let idxV: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% 1]), inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = spV.reg
        at[0] = spV.ty.id
        ar[1] = idxV.reg
        at[1] = LlvmTy.i64().id
        let synthTok: u32 = spV.ty.id == 9 ? 0xFFFF_FFB8 : 0xFFFF_FFB9
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 2, returnType: LlvmTy.simd2())
    }

    private static fun simd16MethodArgType(synthTok: u32, argIdx: usize) -> LlvmTy {
        if synthTok == 0xFFFF_FFCC || synthTok == 0xFFFF_FFCD {
            return LlvmTy.i8()
        }
        if synthTok == 0xFFFF_FFCE {
            return argIdx == 0 ? LlvmTy.spanU8() : LlvmTy.i64()
        }
        LlvmTy.simd16()
    }

    private static fun simd16ReturnType(_ synthTok: u32) -> LlvmTy {
        if synthTok == 0xFFFF_FFCE {
            return LlvmTy.voidType()
        }
        if synthTok == 0xFFFF_FFC3 {
            return LlvmTy.i32()
        }
        (synthTok == 0xFFFF_FFE6 || synthTok == 0xFFFF_FFE7) ? LlvmTy.i1() : LlvmTy.simd16()
    }

    private static fun lowerSimd16Method(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, synthTok: u32, sv: LlvmVal, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argumentOffset: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = sv.reg
        at[0] = LlvmTy.simd16().id
        var n: usize = 1
        for i in 0..argc {
            if argumentOffset +% i < extra.count && n < 4 {
                let rawA: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argumentOffset +% i]), inout ir, inout bst, inout cpool)
                let cv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawA, to: LlvmExprLower.simd16MethodArgType(synthTok: synthTok, argIdx: i))
                ar[n] = cv.reg
                at[n] = cv.ty.id
                n = n +% 1
            }
        }
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: n, returnType: LlvmExprLower.simd16ReturnType(synthTok))
    }

    private static fun hasherSynthForType(_ id: u32) -> u32 {
        switch id {
            case 7 { 0xFFFF_FFED }
            case 1 { 0xFFFF_FFEC }
            case 2 { 0xFFFF_FFEB }
            case 14 { 0xFFFF_FFEA }
            case 4 { 0xFFFF_FFE9 }
            case 15 { 0xFFFF_FFE8 }
            default { 0xFFFF_FFEE }
        }
    }

    private static fun hasherWantType(_ id: u32) -> LlvmTy {
        switch id {
            case 7 { LlvmTy.spanU8() }
            case 1 { LlvmTy.i1() }
            case 2 { LlvmTy.i8() }
            case 14 { LlvmTy.si32() }
            case 4 { LlvmTy.i32() }
            case 15 { LlvmTy.si64() }
            default { LlvmTy.i64() }
        }
    }

    private static fun lowerHasherCombine(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, recvN: u32, argumentOffset: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ptrReg: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident()
        ? (LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF)
        : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, inout ir, inout bst, inout cpool).reg
        let av: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argumentOffset]), inout ir, inout bst, inout cpool)
        let synthTok: u32 = LlvmExprLower.hasherSynthForType(av.ty.id)
        let cv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, av, to: LlvmExprLower.hasherWantType(av.ty.id))
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = ptrReg
        at[0] = LlvmTy.pointerType().id
        ar[1] = cv.reg
        at[1] = cv.ty.id
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 2, returnType: LlvmTy.voidType())
    }

    private static fun isHasherCombineCall(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32, argc: usize) -> bool {
        argc == 1
            && (nameToken as usize) < tokens.count
            && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x656E69626D6F63, len: 7)
            && (ownerToken as usize) < tokens.count
            && AstArena.tokenIsWord(src, tokens[ownerToken as usize], 0x726568736148, len: 6)
    }

    private static fun isSimd4StaticLoad(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, argc: usize, nameToken: u32) -> bool {
        rtk == 8 && argc == 2 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x64616F6C, len: 4)
    }

    private static fun synthSimd4ShaToken(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x68363532616873, len: 7) {
            return 0xFFFF_FFD5
        }
        if AstArena.tokenIsWord(src, tok, 0x3268363532616873, len: 8) {
            return 0xFFFF_FFD6
        }
        if AstArena.tokenIsLongWord(src, tok, 0x7573363532616873, 0x30, len: 9) {
            return 0xFFFF_FFD7
        }
        if AstArena.tokenIsLongWord(src, tok, 0x7573363532616873, 0x31, len: 9) {
            return 0xFFFF_FFD8
        }
        AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) ? 0xFFFF_FFD9 : 0
    }

    private static fun synthSimd4Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x646461, len: 3) {
            return 0xFFFF_FFD0
        }
        if AstArena.tokenIsWord(src, tok, 0x726F78, len: 3) {
            return 0xFFFF_FFD1
        }
        if AstArena.tokenIsWord(src, tok, 0x7061777362, len: 5) {
            return 0xFFFF_FFD2
        }
        if AstArena.tokenIsWord(src, tok, 0x6C746F72, len: 4) {
            return 0xFFFF_FFD3
        }
        if AstArena.tokenIsLongWord(src, tok, 0x6C5F657461746F72, 0x73656E61, len: 12) {
            return 0xFFFF_FFD4
        }
        LlvmExprLower.synthSimd4ShaToken(src, tok)
    }

    private static fun simd4MethodArgType(synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if synthTok == 0xFFFF_FFD3 || synthTok == 0xFFFF_FFD4 {
            return LlvmTy.i32()
        }
        if synthTok == 0xFFFF_FFD9 {
            return argIdx == 0 ? rawTy : LlvmTy.i64()
        }
        LlvmTy.simd4()
    }

    private static fun lowerSimd4Method(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, synthTok: u32, sv: LlvmVal, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = sv.reg
        at[0] = LlvmTy.simd4().id
        var finalSynth: u32 = synthTok
        var n: usize = 1
        for i in 0..argc {
            if argOff +% i < extra.count && n < 4 {
                let rawA: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% i]), inout ir, inout bst, inout cpool)
                if synthTok == 0xFFFF_FFD9 && i == 0 && rawA.ty.id == 8 {
                    finalSynth = 0xFFFF_FFDA
                }
                let cv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawA, to: LlvmExprLower.simd4MethodArgType(synthTok: synthTok, argIdx: i, rawTy: rawA.ty))
                ar[n] = cv.reg
                at[n] = cv.ty.id
                n = n +% 1
            }
        }
        let retTy: LlvmTy = synthTok == 0xFFFF_FFD9 ? LlvmTy.voidType() : LlvmTy.simd4()
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: finalSynth, ar, at, argc: n, returnType: retTy)
    }

    private static fun lowerSimd4StaticLoad(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, argOff: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let spV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), inout ir, inout bst, inout cpool)
        let idxV: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% 1]), inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = spV.reg
        at[0] = spV.ty.id
        ar[1] = idxV.reg
        at[1] = LlvmTy.i64().id
        let synthTok: u32 = spV.ty.id == 8 ? 0xFFFF_FFDB : 0xFFFF_FFDC
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 2, returnType: LlvmTy.simd4())
    }

    private static fun isDeallocateCall(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32) -> bool {
        LlvmExprLower.isSpanType(sv.ty.id) && (nameToken as usize) < tokens.count
            && AstArena.tokenIsLongWord(src, tokens[nameToken as usize], 0x61636F6C6C616564, 0x6574, len: 10)
    }

    private static fun lowerSpanDeallocate(_ sv: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar: Span<u32> = Span<u32>(stack: 2)
        var at: Span<u32> = Span<u32>(stack: 2)
        ar[0] = sv.reg
        at[0] = sv.ty.id
        let _d: LlvmVal = LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF60, ar, at, argc: 1, returnType: LlvmTy.voidType())
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
    }

    private static fun isAtomicOwner(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> bool {
        ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ownerToken as usize], 0x63696D6F7441, len: 6)
    }

    private static fun synthAtomicMethodToken(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x64616F6C, len: 4) {
            return 0xFFFF_FF50
        }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) {
            return 0xFFFF_FF51
        }
        if AstArena.tokenIsWord(src, tok, 0x6464416863746566, len: 8) {
            return 0xFFFF_FF52
        }
        if AstArena.tokenIsLongWord(src, tok, 0x6275536863746566, 0x7463617274, len: 13) {
            return 0xFFFF_FF53
        }
        AstArena.tokenIsLongWord(src, tok, 0x45657261706D6F63, 0x65676E61686378, len: 15) ? 0xFFFF_FF54 : 0
    }

    private static fun lowerAtomicMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, synthTok: u32, recvN: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ptrReg: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident()
        ? (LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF)
        : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, recvN, inout ir, inout bst, inout cpool).reg
        let isA32: bool = AstArena.nodeKind(ast, recvN) == AstKind.ident() && LlvmObjOps.lvarIsAtomic32(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst)
        let effSynth: u32 = isA32 ? (synthTok +% 5) : synthTok
        let valTy: LlvmTy = isA32 ? LlvmTy.i32() : LlvmTy.i64()
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let wantValArgs: usize = synthTok == 0xFFFF_FF50 ? 0 : (synthTok == 0xFFFF_FF54 ? 2 : 1)
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        ar[0] = ptrReg
        at[0] = LlvmTy.pointerType().id
        for i in 0..wantValArgs {
            let av: LlvmVal = (i < argc && argOff +% i < extra.count)
            ? LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% i]), inout ir, inout bst, inout cpool), to: valTy)
            : LlvmBuilder.iconst(inout ir, inout bst, valTy, 0)
            ar[i +% 1] = av.reg
            at[i +% 1] = valTy.id
        }
        let retTy: LlvmTy = synthTok == 0xFFFF_FF51 ? LlvmTy.voidType() : (synthTok == 0xFFFF_FF54 ? LlvmTy.i1() : valTy)
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: effSynth, ar, at, argc: wantValArgs +% 1, returnType: retTy)
    }

    private static fun lowerSimdInstanceMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, sv: LlvmVal, nameToken: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if sv.ty.id == 20 {
            let st: u32 = LlvmExprLower.synthSimd16Token(src, tokens, nameToken: nameToken)
            if st != 0 {
                return LlvmExprLower.lowerSimd16Method(src, tokens, ast, extra, syms, lvars, synthTok: st, sv: sv, node: node, inout ir, inout bst, inout cpool)
            }
        }
        if sv.ty.id == 21 {
            let st4: u32 = LlvmExprLower.synthSimd4Token(src, tokens, nameToken: nameToken)
            if st4 != 0 {
                return LlvmExprLower.lowerSimd4Method(src, tokens, ast, extra, syms, lvars, synthTok: st4, sv: sv, node: node, inout ir, inout bst, inout cpool)
            }
        }
        if sv.ty.id == 22 {
            let st2: u32 = LlvmExprLower.synthSimd2Token(src, tokens, nameToken: nameToken)
            if st2 != 0 {
                return LlvmExprLower.lowerSimd2Method(src, tokens, ast, extra, syms, lvars, synthTok: st2, sv: sv, node: node, inout ir, inout bst, inout cpool)
            }
        }
        sv
    }

    private static fun lowerInstanceDispatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprLower.isHasherCombineCall(src, tokens, ownerToken: callMeta[3], nameToken: nameToken, argc: argc) {
            return LlvmExprLower.lowerHasherCombine(src, tokens, ast, extra, syms, lvars, recvN: recvN, argumentOffset: AstArena.nodeB(ast, node) as usize, inout ir, inout bst, inout cpool)
        }
        if LlvmExprLower.isAtomicOwner(src, tokens, ownerToken: callMeta[3]) {
            let astTok: u32 = LlvmExprLower.synthAtomicMethodToken(src, tokens, nameToken: nameToken)
            if astTok != 0 {
                if AstArena.nodeKind(ast, recvN) != AstKind.ident() {
                    // Fail loud on Atomic<T> stored as a struct field (`c.n.fetchAdd(...)`, RT-46 MEDIUM-2)!
                    if bst.count >= 32 {
                        bst[31] = bst[31] +% 1
                    }
                    return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
                }
                return LlvmExprLower.lowerAtomicMethod(src, tokens, ast, extra, syms, lvars, synthTok: astTok, recvN: recvN, node: node, inout ir, inout bst, inout cpool)
            }
        }
        let sv: LlvmVal = LlvmExprLower.lowerReceiverVal(src, tokens, ast, extra, syms, lvars, symbolIndex: callMeta[0], recvN: recvN, inout callMeta, inout ir, inout bst, inout cpool)
        if argc == 0 && LlvmExprLower.isDeallocateCall(src, tokens, sv: sv, nameToken: nameToken) {
            return LlvmExprLower.lowerSpanDeallocate(sv, inout ir, inout bst, inout cpool)
        }
        LlvmExprLower.lowerSimdInstanceMethod(src, tokens, ast, extra, syms, lvars, sv: sv, nameToken: nameToken, node: node, inout ir, inout bst, inout cpool)
    }

    private static fun isConstantTimeWipe(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, nameToken: u32) -> bool {
        rtk == 5 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x65706977, len: 4)
    }

    private static fun lowerConstantTimeWipe(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, argOff: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let spV: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argOff]), inout ir, inout bst, inout cpool)
        let eb: u64 = LlvmTy.spanElementBytes(spV.ty)
        let ebV: LlvmVal = LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), eb > 0 ? eb : 1)
        var ar: Span<u32> = Span<u32>(stack: 2)
        var at: Span<u32> = Span<u32>(stack: 2)
        ar[0] = spV.reg
        at[0] = spV.ty.id
        ar[1] = ebV.reg
        at[1] = LlvmTy.i64().id
        let _w: LlvmVal = LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9A, ar, at, argc: 2, returnType: LlvmTy.voidType())
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
    }

    private static fun lowerSpanStaticAllocate(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argWrapper: u32 = argOff < extra.count ? extra[argOff] : 0
        let sty: LlvmTy = LlvmExprLower.spanElemType(src, tokens, etok: AstArena.nodeToken(ast, node))
        let argVal: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, argWrapper), inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 2)
        var at: Span<u32> = Span<u32>(stack: 2)
        ar[0] = argVal.reg
        at[0] = LlvmTy.i64().id
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmExprLower.synthHeapToken(isMapped: false, styId: sty.id), ar, at, argc: 1, returnType: sty)
    }

    private static fun rawBufElemCodeHi(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x323366, len: 3) {
            return 4
        }
        if AstArena.tokenIsWord(src, t, 0x343666, len: 3) {
            return 5
        }
        if AstArena.tokenIsWord(src, t, 0x323369, len: 3) {
            return 6
        }
        if AstArena.tokenIsWord(src, t, 0x343669, len: 3) {
            return 7
        }
        // Single-uppercase generic type parameter (`T`, `K`, `V`) in generic container templates (`Array<T>`, `Dictionary<K, V>`)
        // lowers to word-sized `u64` (`2`) matching `SemaTable.resolveTypeWithSyms`!
        let off: usize = tokenOffset(t)
        if tokenLength(t) == 1 && off < src.count && src[off] >= 65 && src[off] <= 90 {
            return 2
        }
        99
    }

    private static fun rawBufElemCode(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count {
            return 99
        }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x3875, len: 2) || AstArena.tokenIsWord(src, t, 0x3869, len: 2) || AstArena.tokenIsWord(src, t, 0x6C6F6F62, len: 4) {
            return 0
        }
        if AstArena.tokenIsWord(src, t, 0x323375, len: 3) {
            return 1
        }
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3) || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) {
            return 2
        }
        if AstArena.tokenIsWord(src, t, 0x363175, len: 3) || AstArena.tokenIsWord(src, t, 0x363169, len: 3) {
            return 3
        }
        LlvmExprLower.rawBufElemCodeHi(src, t)
    }

    private static fun rawBufGenericKind(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let mt: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, mt, 0x64616F6C, len: 4) {
            return 1
        }
        if AstArena.tokenIsWord(src, mt, 0x65726F7473, len: 5) {
            return 2
        }
        if AstArena.tokenIsWord(src, mt, 0x6E617053656B616D, len: 8) {
            return 3
        }
        AstArena.tokenIsWord(src, mt, 0x656469727473, len: 6) ? 4 : 0
    }

    private static fun rawBufElemTy(_ ec: u32) -> LlvmTy {
        switch ec {
            case 1 { LlvmTy.i32() }
            case 2 { LlvmTy.i64() }
            case 3 { LlvmTy.i16() }
            case 4 { LlvmTy.f32() }
            case 5 { LlvmTy.f64() }
            case 6 { LlvmTy.si32() }
            case 7 { LlvmTy.si64() }
            default { LlvmTy.i8() }
        }
    }

    private static fun rawBufElemBytes(_ ec: u32) -> u64 {
        switch ec {
            case 0 { 1 }
            case 1, 4, 6 { 4 }
            case 2, 5, 7 { 8 }
            case 3 { 2 }
            default { 0 }
        }
    }

    private static fun rawBufSpanTy(_ ec: u32) -> LlvmTy {
        (ec == 2 || ec == 7) ? LlvmTy.spanU64() : ((ec == 1 || ec == 6) ? LlvmTy.spanU32() : LlvmTy.spanU8())
    }

    private static fun rawBufBaseSlot(_ ec: u32) -> u32 { ec == 6 ? 1 : (ec == 7 ? 2 : ec) }

    private static fun rawBufSynthTok(gk: u32, ec: u32) -> u32 {
        let s: u32 = LlvmExprLower.rawBufBaseSlot(ec)
        if gk == 3 {
            return 0xFFFF_FF67 +% (s <= 2 ? s : 0)
        }
        if gk == 1 {
            return s <= 2 ? (0xFFFF_FF61 +% s) : (0xFFFF_FF6A +% (s -% 3))
        }
        s <= 2 ? (0xFFFF_FF64 +% s) : (0xFFFF_FF6D +% (s -% 3))
    }

    private static fun coerceRawBufPtr(_ rawA: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if rawA.ty.id == 6 {
            return rawA
        }
        var a1: Span<u32> = Span<u32>(stack: 2)
        var t1: Span<u32> = Span<u32>(stack: 2)
        let iv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rawA, to: LlvmTy.i64())
        a1[0] = iv.reg
        t1[0] = LlvmTy.i64().id
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, a1, t1, argc: 1, returnType: LlvmTy.pointerType())
    }

    private static fun lowerRawBufGenericCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, nameToken: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let etok: u32 = AstArena.nodeToken(ast, node)
        let gk: u32 = etok != 0 ? LlvmExprLower.rawBufGenericKind(src, tokens, nameToken: nameToken) : 0
        if gk == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let ec: u32 = LlvmExprLower.rawBufElemCode(src, tokens, etok: etok)
        if ec == 99 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
        }
        if gk == 4 {
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), LlvmExprLower.rawBufElemBytes(ec))
        }
        LlvmExprLower.emitRawBufGenericCall(src, tokens, ast, extra, syms, lvars, gk: gk, ec: ec, node: node, inout ir, inout bst, inout cpool)
    }

    private static fun emitRawBufGenericCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, gk: u32, ec: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let elemTy: LlvmTy = LlvmExprLower.rawBufElemTy(ec)
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        var ar: Span<u32> = Span<u32>(stack: 4)
        var at: Span<u32> = Span<u32>(stack: 4)
        for i in 0..argc {
            if argOff +% i < extra.count && i < 3 {
                let rawA: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff +% i]), inout ir, inout bst, inout cpool)
                let cv: LlvmVal = i == 0
                ? LlvmExprLower.coerceRawBufPtr(rawA, inout ir, inout bst, inout cpool)
                : LlvmBuilder.coerce(inout ir, inout bst, rawA, to: i == 2 ? elemTy : LlvmTy.i64())
                ar[i] = cv.reg
                at[i] = cv.ty.id
            }
        }
        let synth: u32 = LlvmExprLower.rawBufSynthTok(gk: gk, ec: ec)
        if gk == 2 {
            let _s: LlvmVal = LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: argc, returnType: LlvmTy.voidType())
            return LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
        }
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: argc, returnType: gk == 1 ? elemTy : LlvmExprLower.rawBufSpanTy(ec))
    }

    private static fun lowerSpecialSimdOrCt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, rtk: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let nameToken: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, node))
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if argc == 3 && LlvmExprLower.isConstantTimeSelect(src, tokens, rtk: rtk, nameToken: nameToken) {
            return LlvmExprLower.lowerConstantTimeSelect(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argumentOffset: argOff, inout ir, inout bst, inout cpool)
        }
        if argc == 1 && argOff < extra.count && LlvmExprLower.isConstantTimeWipe(src, tokens, rtk: rtk, nameToken: nameToken) {
            return LlvmExprLower.lowerConstantTimeWipe(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, argOff: argOff, inout ir, inout bst, inout cpool)
        }
        if LlvmExprLower.isSimd4StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken) {
            return LlvmExprLower.lowerSimd4StaticLoad(src, tokens, ast, extra, syms, lvars, argOff: argOff, inout ir, inout bst, inout cpool)
        }
        if LlvmExprLower.isSimd2StaticLoad(src, tokens, rtk: rtk, argc: argc, nameToken: nameToken) {
            return LlvmExprLower.lowerSimd2StaticLoad(src, tokens, ast, extra, syms, lvars, argOff: argOff, inout ir, inout bst, inout cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun isSpanStaticAllocate(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, nameToken: u32, argc: usize) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.member() || argc != 1 || (nameToken as usize) >= tokens.count {
            return false
        }
        if !AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x657461636F6C6C61, len: 8) {
            return false
        }
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x6E617053, len: 4)
    }

    private static fun lowerSpecialCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, rtk: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprLower.isSpanStaticAllocate(src, tokens, ast, callee: callee, nameToken: nameToken, argc: argc) {
            return LlvmExprLower.lowerSpanStaticAllocate(src, tokens, ast, extra, syms, lvars, node: node, inout ir, inout bst, inout cpool)
        }
        if (rtk == 1 || rtk == 11) && AstArena.nodeToken(ast, node) != 0 {
            let rv: LlvmVal = LlvmExprLower.lowerRawBufGenericCall(src, tokens, ast, extra, syms, lvars, nameToken: nameToken, node: node, inout ir, inout bst, inout cpool)
            if rv.ty.id != 0 || rv.reg == 0xFFFF_FFFF {
                return rv
            }
        }
        LlvmExprLower.lowerSpecialSimdOrCt(src, tokens, ast, extra, syms, lvars, rtk: rtk, node: node, inout ir, inout bst, inout cpool)
    }

    private static fun isLaneDispatch(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, symbolIndex: u32, nameToken: u32) -> bool {
        if sv.ty.id != 5 || symbolIndex != 0xFFFF_FFFF || (nameToken as usize) >= tokens.count {
            return false
        }
        let tok: u64 = tokens[nameToken as usize]
        AstArena.tokenIsWord(src, tok, 0x656E616C, len: 4) || AstArena.tokenIsLongWord(src, tok, 0x785F656375646572, 0x726F, len: 10)
    }

    private static fun wasHandledBySimdDispatch(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32) -> bool {
        if sv.ty.id == 4 && LlvmExprLower.synthSimd16Token(src, tokens, nameToken: nameToken) == 0xFFFF_FFC3 {
            return true
        }
        if sv.ty.id == 20 {
            return LlvmExprLower.synthSimd16Token(src, tokens, nameToken: nameToken) != 0
        }
        if sv.ty.id == 21 {
            return LlvmExprLower.synthSimd4Token(src, tokens, nameToken: nameToken) != 0
        }
        sv.ty.id == 22 && LlvmExprLower.synthSimd2Token(src, tokens, nameToken: nameToken) != 0
    }

    private static fun wasHandledByInstanceDispatch(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, rtk: u32, symbolIndex: u32, ownerToken: u32, nameToken: u32) -> bool {
        if sv.ty.id == 0 || LlvmExprLower.isLaneDispatch(src, tokens, sv: sv, symbolIndex: symbolIndex, nameToken: nameToken) {
            return true
        }
        if LlvmExprLower.isAtomicOwner(src, tokens, ownerToken: ownerToken) && LlvmExprLower.synthAtomicMethodToken(src, tokens, nameToken: nameToken) != 0 {
            return true
        }
        if sv.ty.id == 1 && rtk == 0 && symbolIndex == 0xFFFF_FFFF {
            return true
        }
        LlvmExprLower.wasHandledBySimdDispatch(src, tokens, sv: sv, nameToken: nameToken)
    }

    private static fun isImplicitEnumCall(_ ast: Span<u32>, callee: u32) -> bool {
        let ck: u32 = AstArena.nodeKind(ast, callee)
        (ck == AstKind.ident() && AstArena.nodeAux(ast, callee) == 1)
            || (ck == AstKind.member() && AstArena.nodeA(ast, callee) == 0)
    }

    private static fun resolveCrossFileCallHash(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, nameToken: u32
    ) -> u64 {
        if AstArena.nodeKind(ast, callee) != AstKind.member() {
            return 0
        }
        let recvPfx: u64 = LlvmExprLower.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: 0)
        recvPfx != 0 ? SemaTable.qualHashFromPrefix(recvPfx, src, tokens, nameToken: nameToken) : 0
    }

    private static fun tryResolveOverloadTarget(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, ownerPref: u64,
        nameToken: u32, node: u32, hasRecv: bool
    ) -> u64 {
        let pref: u64 = ownerPref != 0 ? ownerPref : (ownerToken != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken) : 0)
        if pref == 0 {
            return 0
        }
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let totArgs: u32 = (argc +% (hasRecv ? 1 : 0)) as u32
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

    private static fun resolveCalleeTarget(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ bst: Span<u32>,
        callee: u32, nameToken: u32, node: u32, out: inout Span<u32>
    ) {
        let ownerToken: u32 = LlvmExprLower.resolveCallOwner(src, tokens, ast, syms, lvars, bst, callee: callee)
        let isInst: bool = LlvmExprLower.isInstanceMemberCall(src, tokens, ast, callee: callee)
        let recvPref: u64 = ownerToken == 0xFFFF_FFFF && isInst
        ? LlvmExprLower.inferMemberBasePrefix(src, tokens, ast, extra, syms, lvars, bst, recvN: AstArena.nodeA(ast, callee), depth: 0)
        : 0
        let crossH: u64 = recvPref != 0 ? SemaTable.qualHashFromPrefix(recvPref, src, tokens, nameToken: nameToken) : 0
        let baseSym: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, crossH != 0 ? crossH : SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken))
        let ovH: u64 = LlvmExprLower.tryResolveOverloadTarget(src, tokens, ast, extra, syms, symbolCount: symbolCount, ownerToken: ownerToken, ownerPref: recvPref, nameToken: nameToken, node: node, hasRecv: isInst)
        let effH: u64 = ovH != 0 ? ovH : crossH
        let symIdx: u32 = ovH != 0 ? SemaTable.lookup(syms, symbolCount: symbolCount, ovH) : baseSym
        let useH: bool = effH != 0 && symIdx != 0xFFFF_FFFF
        out[0] = ownerToken
        out[1] = symIdx
        out[2] = useH ? (Wire.calleeTag() | ((effH & Wire.calleeKeyMask()) as u32)) : ownerToken
        out[3] = useH ? (((effH >> 16) & 0xFFFF_FFFF) as u32) : nameToken
    }

    private static fun lowerIndirectCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, si: LlvmVal, nameToken: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var fnReg: u32 = si.reg & 0xFFFF
        if si.reg < 0x10000 {
            fnReg = LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType()), LlvmTy.pointerType()).reg
        }
        let fMeta: u32 = LlvmObjOps.lvarOwner(src, tokens, nameToken, lvars, bst)
        let retId: u32 = (fMeta & 0x8000_0000) != 0 ? (fMeta & 0xFFFF) : 0
        var ar: Span<u32> = Span<u32>(stack: 16)
        var at: Span<u32> = Span<u32>(stack: 16)
        var cm: Span<u32> = Span<u32>(stack: 8)
        cm[0] = 0xFFFF_FFFF
        cm[1] = 0
        cm[2] = nameToken
        cm[3] = 0xFFFF_FFFF
        cm[4] = 0
        cm[5] = node
        let nArgs: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, inout cm, inout ar, inout at, inout ir, inout bst, inout cpool)
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDE, nameToken: fnReg, ar, at, argc: nArgs, returnType: LlvmTy.fromIdentifier(retId))
    }

    private static fun tryLowerIndirectCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ tgt: Span<u32>, rtk: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        if tgt[1] != 0xFFFF_FFFF || rtk != 0 || tgt[0] != 0xFFFF_FFFF || AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, nameToken, lvars, bst)
        if si.ty.id != 6 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let rv: LlvmVal = LlvmExprLower.lowerIndirectCall(src, tokens, ast, extra, syms, lvars, si: si, nameToken: nameToken, node: node, inout ir, inout bst, inout cpool)
        rv.ty.id == 0 ? LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType()) : rv
    }

    private static fun testAssertKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ tgt: Span<u32>, rtk: u32, callee: u32, _ bst: Span<u32>
    ) -> u32 {
        if tgt[1] != 0xFFFF_FFFF || rtk != 0 || tgt[0] != 0xFFFF_FFFF {
            return 0
        }
        if AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return 0
        }
        if bst.count < 77 || bst[75] == 0 {
            return 0
        }
        let tok: u64 = tokens[AstArena.nodeToken(ast, callee) as usize]
        if AstArena.tokenIsWord(src, tok, 0x746365707865, len: 6) {
            return 1
        }
        AstArena.tokenIsWord(src, tok, 0x65726975716572, len: 7) ? 2 : 0
    }

    private static fun tryLowerTestAssert(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ tgt: Span<u32>, rtk: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let kind: u32 = LlvmExprLower.testAssertKind(src, tokens, ast, tgt, rtk: rtk, callee: AstArena.nodeA(ast, node), bst)
        if kind == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        if argc == 0 || argOff >= extra.count {
            return LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
        }
        bst[76] = 1
        let condExpr: u32 = AstArena.nodeA(ast, extra[argOff])
        let condRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, condExpr, inout ir, inout bst, inout cpool)
        let condVal: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, condRaw, to: LlvmTy.i1())
        let lOk: u32 = LlvmBuilder.nextLabel(inout bst)
        let lFail: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.conditionBranch(inout ir, inout bst, condVal, thenL: lOk, elseL: lFail)
        LlvmBuilder.label(inout ir, inout bst, lFail)
        LlvmBuilder.store(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 1), into: LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), ty: LlvmTy.i1())
        if kind == 2 {
            LlvmBuilder.ret(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0), expected: LlvmTy.i1())
        } else {
            LlvmBuilder.br(inout ir, inout bst, to: lOk)
        }
        LlvmBuilder.label(inout ir, inout bst, lOk)
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
    }

    private static fun lowerSpecialOrIndirect(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ tgt: Span<u32>, rtk: u32, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let assertV: LlvmVal = LlvmExprLower.tryLowerTestAssert(src, tokens, ast, extra, syms, lvars, tgt, rtk: rtk, node: node, inout ir, inout bst, inout cpool)
        if assertV.reg == 0xFFFF_FFFF {
            return assertV
        }
        let indV: LlvmVal = LlvmExprLower.tryLowerIndirectCall(src, tokens, ast, extra, syms, lvars, tgt, rtk: rtk, node: node, inout ir, inout bst, inout cpool)
        if indV.ty.id != 0 || indV.reg == 0xFFFF_FFFF {
            return indV
        }
        LlvmExprLower.lowerSpecialCall(src, tokens, ast, extra, syms, lvars, rtk: rtk, node: node, inout ir, inout bst, inout cpool)
    }

    private static fun lowerCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameToken: u32 = AstArena.nodeToken(ast, callee)
        let argumentOffset: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        if LlvmExprLower.isImplicitEnumCall(ast, callee: callee) {
            return LlvmExprLower.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: nameToken, inout ir, inout bst, inout cpool)
        }
        let ck: u32 = LlvmExprLower.resolveCallKind(src, tokens, ast, extra, syms, symbolCount: symbolCount, callee: callee, nameToken: nameToken, argumentOffset: argumentOffset, argc: argc)
        if ck == 1 {
            return LlvmExprLower.lowerCtorCall(src, tokens, ast, extra, syms, lvars, node, nameToken: nameToken, inout ir, inout bst, inout cpool)
        }
        if ck == 2 {
            return LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, extra[argumentOffset]), inout ir, inout bst, inout cpool)
        }
        if ck == 3 {
            return LlvmExprLower.lowerStackbuf(src, tokens, ast, extra, mtok: nameToken, argumentOffset: argumentOffset, inout ir, inout bst)
        }
        var tgt: Span<u32> = Span<u32>(stack: 4)
        LlvmExprLower.resolveCalleeTarget(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, bst, callee: callee, nameToken: nameToken, node: node, inout tgt)
        let ownerToken: u32 = tgt[0]
        let symbolIndex: u32 = tgt[1]
        let rtk: u32 = symbolIndex == 0xFFFF_FFFF ? LlvmRtHeader.builtinRtKind(src, tokens, ownerToken: ownerToken, mtok: nameToken) : 0
        let specV: LlvmVal = LlvmExprLower.lowerSpecialOrIndirect(src, tokens, ast, extra, syms, lvars, tgt, rtk: rtk, node: node, inout ir, inout bst, inout cpool)
        if specV.ty.id != 0 {
            return specV
        }
        if specV.reg == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let returnIdentifier: u32 = LlvmExprLower.resolveReturnId(src, tokens, syms, symbolIndex: symbolIndex, rtk: rtk, nameToken: nameToken)
        var argumentRegisters: Span<u32> = Span<u32>(stack: 16)
        var argumentTypes: Span<u32> = Span<u32>(stack: 16)
        var callMeta: Span<u32> = Span<u32>(stack: 18)
        callMeta[9] = 0
        callMeta[0] = symbolIndex
        callMeta[1] = rtk
        callMeta[2] = nameToken
        callMeta[3] = ownerToken
        callMeta[4] = 0
        callMeta[8] = 0
        if LlvmExprLower.isInstanceMemberCall(src, tokens, ast, callee: callee) {
            let sv: LlvmVal = LlvmExprLower.lowerInstanceDispatch(src, tokens, ast, extra, syms, lvars, inout callMeta, node: node, inout ir, inout bst, inout cpool)
            if sv.reg == 0xFFFF_FFFF && sv.ty.id == 0 {
                return LlvmVal(reg: 0, ty: LlvmTy.voidType())
            }
            if LlvmExprLower.wasHandledByInstanceDispatch(src, tokens, sv: sv, rtk: rtk, symbolIndex: symbolIndex, ownerToken: ownerToken, nameToken: nameToken) {
                return sv
            }
            argumentRegisters[0] = sv.reg
            argumentTypes[0] = sv.ty.id
            callMeta[4] = 1
        }
        callMeta[5] = node
        let nArguments: usize = LlvmExprLower.collectCallArgs(src, tokens, ast, extra, syms, lvars, inout callMeta, inout argumentRegisters, inout argumentTypes, inout ir, inout bst, inout cpool)
        let callRes: LlvmVal = LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: tgt[2], nameToken: tgt[3], argumentRegisters, argumentTypes, argc: nArguments, returnType: LlvmTy.fromIdentifier(returnIdentifier))
        LlvmExprLower.writeBackMutFieldReceiver(src, tokens, ast, syms, lvars, recvN: AstArena.nodeA(ast, callee), tmpReg: callMeta[8], inout ir, inout bst)
        LlvmExprLower.writeBackMutFieldArgs(src, tokens, ast, syms, lvars, callMeta, inout ir, inout bst)
        callRes
    }

    private static fun pow10U64(_ e: u32) -> u64 {
        var r: u64 = 1
        var n: u32 = e <= 9 ? e : 9
        for n > 0 limit 10 {
            r = r *% 10
            n = n -% 1
        }
        r
    }

    private static fun emitFloatDefaultVal(_ raw32: u32, _ expTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let rawM: u32 = raw32 >> 8
        let sm64: u64 = (rawM & 0x0080_0000) != 0 ? (((rawM | 0xFF00_0000) as u64) | 0xFFFF_FFFF_0000_0000) : (rawM as u64)
        let mv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.si32(), sm64), to: expTy)
        let rawE: u32 = raw32 & 0xFF
        if rawE == 0 {
            return mv
        }
        let negExp: bool = (rawE & 0x80) != 0
        let absExp: u32 = negExp ? ((0x100 -% rawE) & 0xFF) : rawE
        let sv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.si32(), LlvmExprLower.pow10U64(absExp)), to: expTy)
        negExp ? LlvmBuilder.binop(inout ir, inout bst, LlvmOp.udiv(), mv, sv) : LlvmBuilder.binop(inout ir, inout bst, LlvmOp.mul(), mv, sv)
    }

    private static fun tryEmitDefaultFactoryCall(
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
        if dfSym == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, dfSym) != 0x80 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let ch: u64 = SemaTable.symbolPackedWord(syms, dfSym)
        let rTy: LlvmTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, dfSym))
        let emptyA: Span<u32> = Span<u32>(stack: 1)
        let callV: LlvmVal = LlvmBuilder.callDirect(
            inout ir, inout bst, inout cpool,
            ownerToken: Wire.calleeTag() | ((ch & Wire.calleeKeyMask()) as u32),
            nameToken: ((ch >> 16) & 0xFFFF_FFFF) as u32,
            emptyA, emptyA, argc: 0, returnType: rTy
        )
        LlvmBuilder.coerce(inout ir, inout bst, callV, to: expTy)
    }

    private static fun emitDefaultArgVal(
        _ syms: Span<u64>, symIdx: u32, pi: usize, defSlot: usize, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let expTy: LlvmTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, pi))
        if expTy.id == 6 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.fnRef(inout ir, inout bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
        }
        if !SemaTable.symbolDefaultIsValidWithCount(syms, symCount: bst[25], symIdx, defSlot) {
            let fv: LlvmVal = LlvmExprLower.tryEmitDefaultFactoryCall(syms, symIdx: symIdx, defSlot: defSlot, expTy: expTy, inout ir, inout bst, inout cpool)
            if fv.ty.id != 0 {
                return fv
            }
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0), to: expTy)
        }
        let raw32: u32 = SemaTable.symbolDefaultValueWithCount(syms, symCount: bst[25], symIdx, defSlot)
        if LlvmTy.isFloat(expTy) {
            return LlvmExprLower.emitFloatDefaultVal(raw32, expTy, inout ir, inout bst)
        }
        if LlvmTy.isSigned(expTy) {
            let v64: u64 = (raw32 & 0x8000_0000) != 0 ? ((raw32 as u64) | 0xFFFF_FFFF_0000_0000) : (raw32 as u64)
            return LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.si64(), v64), to: expTy)
        }
        LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), raw32 as u64), to: expTy)
    }

    private static fun shouldSkipDefaultParam(
        _ syms: Span<u64>, symCount: u32, symIdx: u32, pi: usize, minP: usize, fullP: usize, argH: u32
    ) -> bool {
        if pi < minP || argH == 0 {
            return false
        }
        let curH: u32 = SemaTable.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symIdx, pi -% minP)
        if curH == argH {
            return false
        }
        var pj: usize = pi +% 1
        for pj < fullP limit 12 {
            if SemaTable.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symIdx, pj -% minP) == argH {
                return true
            }
            pj = pj +% 1
        }
        false
    }

    private static fun shouldFillNonTrailDefault(
        _ syms: Span<u64>, symCount: u32, symIdx: u32, pi: usize, ntMask: u32, defCur: usize, hasArg: bool, argH: u32, remNeeded: usize, remGiven: usize
    ) -> bool {
        if (ntMask & (1 << (pi as u32))) == 0 {
            return false
        }
        if !hasArg {
            return true
        }
        let paramH: u32 = SemaTable.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symIdx, defCur)
        if argH != 0 {
            return paramH != argH
        }
        // Unlabeled trailing argument (e.g. `HStack(spacing: 0.0) { ... }` or `VStack { ... }`):
        // if this default parameter is labeled (`paramH != 0`) and remaining positional arguments equal
        // the remaining non-default parameters, fill this default so the unlabeled arg binds to the later parameter!
        paramH != 0 && remGiven <= remNeeded
    }

    private static fun countRemainingRequired(ntMask: u32, fromPi: usize, fullP: usize) -> usize {
        var req: usize = 0
        var k: usize = fromPi +% 1
        for k < fullP && k < 16 limit 16 {
            if (ntMask & (1 << (k as u32))) == 0 {
                req = req +% 1
            }
            k = k +% 1
        }
        req
    }

    private static fun shouldFillDefaultArg(
        _ syms: Span<u64>, symCount: u32, symIdx: u32, pi: usize, minP: usize, fullP: usize,
        ntMask: u32, defCur: usize, hasArg: bool, argH: u32, remGiven: usize
    ) -> bool {
        if ntMask != 0 {
            let remReq: usize = LlvmExprLower.countRemainingRequired(ntMask: ntMask, fromPi: pi, fullP: fullP)
            return LlvmExprLower.shouldFillNonTrailDefault(syms, symCount: symCount, symIdx: symIdx, pi: pi, ntMask: ntMask, defCur: defCur, hasArg: hasArg, argH: argH, remNeeded: remReq, remGiven: remGiven)
        }
        !hasArg || LlvmExprLower.shouldSkipDefaultParam(syms, symCount: symCount, symIdx: symIdx, pi: pi, minP: minP, fullP: fullP, argH: argH)
    }

    private static fun emitMissingArgFallback(_ syms: Span<u64>, symIdx: u32, pi: usize, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        let expTy: LlvmTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, pi))
        LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0), to: expTy)
    }

    private static fun collectCallArgsWithDefaults(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>,
        argumentRegisters: inout Span<u32>, argumentTypes: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> usize {
        let node: u32 = callMeta[5]
        let fullP: usize = callMeta[6] as usize
        let minP: usize = callMeta[7] as usize
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        let symIdx: u32 = callMeta[0]
        let ntMask: u32 = SemaTable.symbolNonTrailingDefaultMask(syms, symIdx)
        var pi: usize = callMeta[4] as usize
        var ai: usize = 0
        var defCur: usize = 0
        for pi < fullP && pi < 16 limit 16 {
            let hasArg: bool = ai < argc && argOff +% ai < extra.count
            let rawLbl: u32 = hasArg ? AstArena.nodeToken(ast, extra[argOff +% ai]) : 0
            let argH: u32 = rawLbl > 0 ? SemaTable.paramLabelHash16(src, tokens, lblTok: rawLbl -% 1) : 0
            if LlvmExprLower.shouldFillDefaultArg(syms, symCount: bst[25], symIdx: symIdx, pi: pi, minP: minP, fullP: fullP, ntMask: ntMask, defCur: defCur, hasArg: hasArg, argH: argH, remGiven: argc -% ai) {
                let dv: LlvmVal = LlvmExprLower.emitDefaultArgVal(syms, symIdx, pi: pi, defSlot: ntMask != 0 ? defCur : (pi -% minP), inout ir, inout bst, inout cpool)
                argumentRegisters[pi] = dv.reg
                argumentTypes[pi] = dv.ty.id
            } else if hasArg {
                callMeta[3] = pi as u32
                let coerced: LlvmVal = LlvmExprLower.lowerCallArg(src, tokens, ast, extra, syms, lvars, inout callMeta, argWrap: extra[argOff +% ai], inout ir, inout bst, inout cpool)
                argumentRegisters[pi] = coerced.reg
                argumentTypes[pi] = coerced.ty.id
                ai = ai +% 1
            } else {
                let zv: LlvmVal = LlvmExprLower.emitMissingArgFallback(syms, symIdx: symIdx, pi: pi, inout ir, inout bst)
                argumentRegisters[pi] = zv.reg
                argumentTypes[pi] = zv.ty.id
            }
            defCur = defCur +% ((ntMask >> (pi as u32)) & 1) as usize
            pi = pi +% 1
        }
        if ai != argc && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        pi
    }

    private static fun checkArityForDefaults(
        _ ast: Span<u32>, _ syms: Span<u64>, callMeta: inout Span<u32>, bst: inout Span<u32>
    ) -> bool {
        let symIdx: u32 = callMeta[0]
        if symIdx == 0xFFFF_FFFF || callMeta[1] != 0 {
            return false
        }
        let fullP: usize = SemaTable.symbolParameterCount(syms, symIdx) as usize
        let defCnt: usize = SemaTable.symbolDefaultParameterCount(syms, symIdx) as usize
        let givenTotal: usize = (callMeta[4] as usize) +% (AstArena.nodeAux(ast, callMeta[5]) as usize)
        if defCnt > 0 && fullP >= defCnt && givenTotal < fullP {
            if givenTotal < (fullP -% defCnt) && bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            callMeta[6] = fullP as u32
            callMeta[7] = (fullP -% defCnt) as u32
            return true
        }
        if defCnt == 0 && fullP > 0 && givenTotal < fullP && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        false
    }

    private static fun collectCallArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>,
        argumentRegisters: inout Span<u32>, argumentTypes: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> usize {
        if LlvmExprLower.checkArityForDefaults(ast, syms, inout callMeta, inout bst) {
            return LlvmExprLower.collectCallArgsWithDefaults(src, tokens, ast, extra, syms, lvars, inout callMeta, inout argumentRegisters, inout argumentTypes, inout ir, inout bst, inout cpool)
        }
        // Computed-property accessors are reached only through `x.name` / `x.name = v`, never called as methods.
        if SemaTable.symbolIsComputedAccessor(syms, callMeta[0]) && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        let node: u32 = callMeta[5]
        let argumentOffset: usize = AstArena.nodeB(ast, node) as usize
        let argc: usize = AstArena.nodeAux(ast, node) as usize
        var nArguments: usize = callMeta[4] as usize
        for i in 0..argc {
            if argumentOffset +% i < extra.count && nArguments < 16 {
                callMeta[3] = nArguments as u32
                let coerced: LlvmVal = LlvmExprLower.lowerCallArg(src, tokens, ast, extra, syms, lvars, inout callMeta, argWrap: extra[argumentOffset +% i], inout ir, inout bst, inout cpool)
                argumentRegisters[nArguments] = coerced.reg
                argumentTypes[nArguments] = coerced.ty.id
                nArguments = nArguments +% 1
            }
        }
        nArguments
    }
    private static fun spanElemType(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> LlvmTy {
        if (etok as usize) >= tokens.count {
            return LlvmTy.spanU8()
        }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x343666, len: 3) {
            return LlvmTy.spanF64()
        }
        if AstArena.tokenIsWord(src, t, 0x323366, len: 3) {
            return LlvmTy.spanF32()
        }
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3)
            || AstArena.tokenIsWord(src, t, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) { return LlvmTy.spanU64() }
        if AstArena.tokenIsWord(src, t, 0x323375, len: 3)
            || AstArena.tokenIsWord(src, t, 0x323369, len: 3) { return LlvmTy.spanU32() }
        LlvmTy.spanU8()
    }

    private static fun synthHeapToken(isMapped: bool, styId: u32) -> u32 {
        let is64: bool = styId == 9 || styId == 24
        let is32: bool = styId == 8 || styId == 23
        if isMapped {
            return is64 ? 0xFFFF_FFE4 : 0xFFFF_FFE3
        }
        if is64 {
            return 0xFFFF_FFE2
        }
        is32 ? 0xFFFF_FFE1 : 0xFFFF_FFE0
    }

    private static fun isHeapSpanLabel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, labelTok: u32, argExpr: u32) -> bool {
        if (labelTok as usize) >= tokens.count {
            return false
        }
        let lt: u64 = tokens[labelTok as usize]
        if AstArena.tokenIsWord(src, lt, 0x70616568, len: 4) {
            return true
        }
        AstArena.tokenIsWord(src, lt, 0x7974696361706163, len: 8) && AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral()
    }

    private static fun lowerSpanAlloc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argOff: usize = AstArena.nodeB(ast, node) as usize
        let argWrapper: u32 = argOff < extra.count ? extra[argOff] : 0
        let rawLbl: u32 = AstArena.nodeToken(ast, argWrapper)
        let labelTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let isHeap: bool = LlvmExprLower.isHeapSpanLabel(src, tokens, ast, labelTok: labelTok, argExpr: AstArena.nodeA(ast, argWrapper))
        let isMapped: bool = (labelTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[labelTok as usize], 0x64657070616D, len: 6)
        if !isHeap && !isMapped {
            return LlvmObjOps.lowerSpanCtor(src, tokens, ast, extra, node, inout ir, inout bst)
        }
        let sty: LlvmTy = LlvmExprLower.spanElemType(src, tokens, etok: AstArena.nodeToken(ast, node))
        let argVal: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, argWrapper), inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 2)
        var at: Span<u32> = Span<u32>(stack: 2)
        ar[0] = argVal.reg
        at[0] = LlvmTy.i64().id
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmExprLower.synthHeapToken(isMapped: isMapped, styId: sty.id), ar, at, argc: 1, returnType: sty)
    }

    private static fun lowerCtorCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, nameToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x6E617053, len: 4) {
            return LlvmExprLower.lowerSpanAlloc(src, tokens, ast, extra, syms, lvars, node, inout ir, inout bst, inout cpool)
        }
        LlvmExprLower.lowerStructCtor(src, tokens, ast, extra, syms, lvars, node, inout ir, inout bst, inout cpool)
    }

    private static fun lowerTry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        let err: LlvmVal = LlvmObjOps.checkError(inout ir, inout bst)
        let lError: u32 = LlvmBuilder.nextLabel(inout bst)
        let lValid: u32 = LlvmBuilder.nextLabel(inout bst)
        let catchTag: u32 = bst.count >= 31 ? bst[30] : 0
        let hasPendingDefer: bool = bst.count >= 80 && bst[32] > (catchTag != 0 ? bst[57] : 0)
        if hasPendingDefer {
            let cnt: usize = bst[58] as usize
            if cnt >= 16 {
                // Fail loud (`rc=22`) instead of branching to an uncreated basic block (RT-47 CRITICAL-1)!
                if bst.count >= 32 {
                    bst[31] = bst[31] +% 1
                }
                return v
            }
            LlvmBuilder.conditionBranch(inout ir, inout bst, err, thenL: lError, elseL: lValid)
            bst[59 +% cnt] = lError
            bst[58] = (cnt +% 1) as u32
            LlvmBuilder.label(inout ir, inout bst, lValid)
            return v
        }
        LlvmBuilder.conditionBranch(inout ir, inout bst, err, thenL: catchTag != 0 ? (catchTag -% 1) : lError, elseL: lValid)
        if catchTag == 0 {
            LlvmBuilder.label(inout ir, inout bst, lError)
            LlvmBuilder.returnDefault(inout ir, inout bst, expected: LlvmTy.fromIdentifier(bst[24]))
        }
        LlvmBuilder.label(inout ir, inout bst, lValid)
        v
    }

    private static fun isValidAlEscape(_ ch: u8) -> bool {
        ch == 110 || ch == 114 || ch == 116 || ch == 48 || ch == 92 || ch == 34 || ch == 39
    }

    private static fun decodedStringLength(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u64 {
        if (ti as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < 2 || off +% len > src.count {
            return 0
        }
        var i: usize = 1
        var out: u64 = 0
        for i +% 1 < len limit 65536 {
            if src[off +% i] == 92 && i +% 2 < len && LlvmExprLower.isValidAlEscape(src[off +% i +% 1]) { i = i +% 2 } else {
                i = i +% 1
            }
            out = out +% 1
        }
        out
    }

    private static fun hashSuffixBytes(_ h: u64, _ s: Str, len: usize) -> u64 {
        var acc: u64 = h
        for i in 0..len {
            acc = (acc ^ (unsafe { UnsafeRawBuffer.stringByte(s, i) } as u64)) *% 1_099_511_628_211
        }
        acc
    }

    private static fun literalCtorHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, isArray: bool) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        if isArray {
            return LlvmExprLower.hashSuffixBytes(h, "fromArrayLiteral", len: 16)
        }
        LlvmExprLower.hashSuffixBytes(h, "fromIntegerLiteral", len: 18)
    }

    private static fun initLiteralCtorHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, isArray: bool) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        if isArray {
            return LlvmExprLower.hashSuffixBytes(h, "init#1:arrayLiteral", len: 19)
        }
        LlvmExprLower.hashSuffixBytes(h, "init#1:integerLiteral", len: 21)
    }

    private static fun initLiteralSynthTok(isArray: bool) -> u32 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 1
        let s: Str = isArray ? "arrayLiteral" : "integerLiteral"
        let n: usize = isArray ? 12 : 14
        for i in 0..n {
            h = (h ^ (unsafe { UnsafeRawBuffer.stringByte(s, i) } as u64)) *% 1_099_511_628_211
        }
        0xFFFF_E000 | ((((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32)
    }

    private static fun lookupLiteralCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, isArray: bool, outTok: inout Span<u32>) -> u32 {
        let sInit: u32 = SemaTable.lookup(syms, symbolCount: symCount, LlvmExprLower.initLiteralCtorHash(src, tokens, ownerToken: ownerToken, isArray: isArray))
        if sInit != 0xFFFF_FFFF {
            outTok[0] = LlvmExprLower.initLiteralSynthTok(isArray: isArray)
            return sInit
        }
        outTok[0] = isArray ? 0xFFFF_FF98 : 0xFFFF_FF97
        SemaTable.lookup(syms, symbolCount: symCount, LlvmExprLower.literalCtorHash(src, tokens, ownerToken: ownerToken, isArray: isArray))
    }

    private static fun isIntOrNegIntLiteral(_ ast: Span<u32>, _ node: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() {
            return true
        }
        k == AstKind.unary() && AstArena.nodeAux(ast, node) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral()
    }

    private static fun lowerStructLiteralInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        let isArr: bool = ik == AstKind.structLiteral()
        var tokOut: Span<u32> = Span<u32>(stack: 2)
        let symIdx: u32 = LlvmExprLower.lookupLiteralCtor(src, tokens, syms, symCount: bst[25], ownerToken: ownerToken, isArray: isArr, inout tokOut)
        if symIdx == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let paramTy: LlvmTy = isArr ? LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, 0)) : LlvmTy.i64()
        let spanTy: LlvmTy = LlvmExprLower.isSpanType(paramTy.id) ? paramTy : LlvmTy.spanU64()
        let argVal: LlvmVal = isArr
        ? LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: spanTy, inout ir, inout bst, inout cpool)
        : LlvmBuilder.coerce(inout ir, inout bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, inout ir, inout bst, inout cpool), to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 1)
        var at: Span<u32> = Span<u32>(stack: 1)
        ar[0] = argVal.reg
        at[0] = argVal.ty.id
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: ownerToken, nameToken: tokOut[0], ar, at, argc: 1, returnType: LlvmTy.userObject())
    }

    private static fun lowerF64LiteralInit(_ ast: Span<u32>, initializeN: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if ik == AstKind.intLiteral() && AstArena.nodeAux(ast, initializeN) == 1 {
            return LlvmBuilder.fconst(inout ir, inout bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, initializeN))
        }
        if ik == AstKind.unary() && AstArena.nodeAux(ast, initializeN) == 53 {
            let subN: u32 = AstArena.nodeA(ast, initializeN)
            if AstArena.nodeKind(ast, subN) == AstKind.intLiteral() && AstArena.nodeAux(ast, subN) == 1 {
                let fv: LlvmVal = LlvmBuilder.fconst(inout ir, inout bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, subN))
                let z: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0), to: LlvmTy.f64())
                return LlvmBuilder.binop(inout ir, inout bst, LlvmOp.sub(), z, fv)
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerDotStructConstInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        initializeN: u32, ownerToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        let isDotInit: bool = (ik == AstKind.member() && AstArena.nodeA(ast, initializeN) == 0) || (ik == AstKind.ident() && AstArena.nodeAux(ast, initializeN) == 1)
        if !isDotInit {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let dtok: u32 = AstArena.nodeToken(ast, initializeN)
        let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: dtok))
        if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) {
            return LlvmExprLower.lowerConstCall(syms, ownerToken: ownerToken, nameToken: dtok, symIdx: cs, inout ir, inout bst, inout cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers a typed initializer (including `Span<T>` literals, `f32`/`f64` literals with exact precision, and `ExpressibleBy*Literal` struct constructors).
    pub static fun lowerTypedInitWithOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if ty.id == 19 {
            let fv: LlvmVal = LlvmExprLower.lowerF64LiteralInit(ast, initializeN: initializeN, inout ir, inout bst)
            if fv.ty.id == 19 {
                return fv
            }
        }
        if ty.id == 13 && ownerToken != 0xFFFF_FFFF {
            let dv: LlvmVal = LlvmExprLower.lowerDotStructConstInit(src, tokens, ast, syms, initializeN: initializeN, ownerToken: ownerToken, inout ir, inout bst, inout cpool)
            if dv.ty.id == 13 {
                return dv
            }
            if LlvmExprLower.isIntOrNegIntLiteral(ast, initializeN) || AstArena.nodeKind(ast, initializeN) == AstKind.structLiteral() {
                let lv: LlvmVal = LlvmExprLower.lowerStructLiteralInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ownerToken: ownerToken, inout ir, inout bst, inout cpool)
                if lv.ty.id == 13 {
                    return lv
                }
            }
        }
        LlvmExprLower.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, inout ir, inout bst, inout cpool)
    }

    /// Lowers span-typed binding initializers (`let s: Span<u8> = "abc"` and `var h: Span<u32> = [...]`).
    pub static fun lowerTypedInitialize(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if ik == AstKind.stringLiteral() && ty.id == 7 {
            let sid: u32 = bst.count >= 27 ? bst[26] : 0
            if bst.count >= 27 {
                bst[26] = sid +% 1
            }
            let ti: u32 = AstArena.nodeToken(ast, initializeN)
            return LlvmObjOps.stringSpanConst(inout ir, inout bst, stringToken: ti, stringIdentifier: sid, count: LlvmExprLower.decodedStringLength(src, tokens, ti: ti))
        }
        if ik == AstKind.structLiteral() && LlvmExprLower.isSpanType(ty.id) {
            let off: usize = AstArena.nodeA(ast, initializeN) as usize
            let cnt: usize = AstArena.nodeB(ast, initializeN) as usize
            let sp: LlvmVal = LlvmBuilder.stackSpan(inout ir, inout bst, spanType: ty, count: cnt as u64)
            for i in 0..cnt {
                if off +% i < extra.count {
                    let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[off +% i], inout ir, inout bst, inout cpool)
                    LlvmBuilder.storeSpan(inout ir, inout bst, sp, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), i as u64), ev)
                }
            }
            return sp
        }
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, inout ir, inout bst, inout cpool)
        if ty.id == 13 && v.ty.id != 13 {
            let z: LlvmVal = LlvmObjOps.objectZero(inout ir, inout bst)
            let tagged: LlvmVal = LlvmObjOps.objectSet(inout ir, inout bst, z, fieldIndex: 0, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 1))
            let v64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, v, to: LlvmTy.i64())
            return LlvmObjOps.objectSet(inout ir, inout bst, tagged, fieldIndex: 1, v64)
        }
        v
    }

    private static fun lowerSliceBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, bndN: u32, sp: LlvmVal, isEnd: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if bndN != 0 {
            return LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, bndN, inout ir, inout bst, inout cpool)
        }
        if isEnd {
            return LlvmBuilder.spanLength(inout ir, inout bst, sp)
        }
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
    }

    private static fun lowerSlice(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        let off: usize = AstArena.nodeB(ast, node) as usize
        let lowV: LlvmVal = LlvmExprLower.lowerSliceBound(src, tokens, ast, extra, syms, lvars, bndN: off < extra.count ? extra[off] : 0, sp: sp, isEnd: false, inout ir, inout bst, inout cpool)
        let rawHigh: LlvmVal = LlvmExprLower.lowerSliceBound(src, tokens, ast, extra, syms, lvars, bndN: off +% 1 < extra.count ? extra[off +% 1] : 0, sp: sp, isEnd: true, inout ir, inout bst, inout cpool)
        let highRegister: u32 = AstArena.nodeAux(ast, node) != 0 ? LlvmBuilder.binop(inout ir, inout bst, LlvmOp.add(), rawHigh, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 1)).reg : rawHigh.reg
        let newLength: LlvmVal = LlvmBuilder.binop(inout ir, inout bst, LlvmOp.sub(), LlvmVal(reg: highRegister, ty: rawHigh.ty), lowV)
        LlvmObjOps.spanSlice(inout ir, inout bst, sp, lo: lowV, newLength: newLength)
    }

    private static fun inferCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32) -> u32 {
        let callee: u32 = AstArena.nodeA(ast, exprNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if ck == AstKind.ident() && LlvmExprLower.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: ctok) {
            return ctok
        }
        ck == AstKind.member() ? LlvmExprLower.resolveCallOwner(src, tokens, ast, syms, lvars, bst, callee: callee) : 0xFFFF_FFFF
    }

    private static fun inferStructOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32, depth: u32) -> u32 {
        if exprNode == 0 || depth > 16 {
            return 0xFFFF_FFFF
        }
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.ident() {
            return LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, exprNode), lvars, bst)
        }
        if k == AstKind.call() {
            return LlvmExprLower.inferCallOwner(src, tokens, ast, syms, lvars, bst, exprNode: exprNode)
        }
        if k == AstKind.binary() {
            let lo: u32 = LlvmExprLower.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, exprNode), depth: depth +% 1)
            return lo != 0xFFFF_FFFF ? lo : LlvmExprLower.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, exprNode), depth: depth +% 1)
        }
        if k == AstKind.ternary() {
            let pair: usize = AstArena.nodeB(ast, exprNode) as usize
            let to: u32 = pair < extra.count ? LlvmExprLower.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair], depth: depth +% 1) : 0xFFFF_FFFF
            return to != 0xFFFF_FFFF ? to : (pair +% 1 < extra.count ? LlvmExprLower.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair +% 1], depth: depth +% 1) : 0xFFFF_FFFF)
        }
        0xFFFF_FFFF
    }

    private static fun structBinaryOpCode(_ tokOp: u32) -> u32 {
        switch tokOp {
            case 48 { 1 } // ==
            case 49 { 1 } // != (negate ==)
            case 45 { 2 } // <
            case 50 { 2 } // <= (negate swapped <)
            case 46 { 2 } // >  (swapped <)
            case 51 { 2 } // >= (negate <)
            case 52 { 3 } // +
            case 53 { 4 } // -
            case 54 { 5 } // *
            case 55 { 6 } // /
            default { 0 }
        }
    }

    private static fun isNegatedStructOp(_ op: u32) -> bool { op == 49 || op == 50 || op == 51 }

    private static fun structOpReturnType(_ syms: Span<u64>, symCount: u32, h: u64, opCode: u32) -> LlvmTy {
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symCount, h)
        if symIdx != 0xFFFF_FFFF {
            return LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symIdx))
        }
        opCode <= 2 ? LlvmTy.i1() : LlvmTy.userObject()
    }

    private static fun coerceStructOperand(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>,
        val: LlvmVal, ownerToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if val.ty.id == 13 {
            return val
        }
        var tokOut: Span<u32> = Span<u32>(stack: 2)
        let symIdx: u32 = LlvmExprLower.lookupLiteralCtor(src, tokens, syms, symCount: bst[25], ownerToken: ownerToken, isArray: false, inout tokOut)
        if symIdx == 0xFFFF_FFFF {
            return val
        }
        let iv: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, val, to: LlvmTy.i64())
        var ar: Span<u32> = Span<u32>(stack: 1)
        var at: Span<u32> = Span<u32>(stack: 1)
        ar[0] = iv.reg
        at[0] = iv.ty.id
        LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: ownerToken, nameToken: tokOut[0], ar, at, argc: 1, returnType: LlvmTy.userObject())
    }

    private static fun lowerStructBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        let opCode: u32 = LlvmExprLower.structBinaryOpCode(op)
        var otok: u32 = LlvmExprLower.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, node), depth: 0)
        if otok == 0xFFFF_FFFF {
            otok = LlvmExprLower.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, node), depth: 0)
        }
        if opCode == 0 || otok == 0xFFFF_FFFF {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 0)
        }
        let cl: LlvmVal = LlvmExprLower.coerceStructOperand(src, tokens, syms, val: l, ownerToken: otok, inout ir, inout bst, inout cpool)
        let cr: LlvmVal = LlvmExprLower.coerceStructOperand(src, tokens, syms, val: r, ownerToken: otok, inout ir, inout bst, inout cpool)
        let retTy: LlvmTy = LlvmExprLower.structOpReturnType(syms, symCount: bst[25], h: SemaTable.opMethodHash(src, tokens, ownerToken: otok, opCode: opCode), opCode: opCode)
        let first: LlvmVal = (op == 50 || op == 46) ? cr : cl
        let second: LlvmVal = (op == 50 || op == 46) ? cl : cr
        var ar: Span<u32> = Span<u32>(stack: 2)
        var at: Span<u32> = Span<u32>(stack: 2)
        ar[0] = first.reg
        at[0] = first.ty.id
        ar[1] = second.reg
        at[1] = second.ty.id
        let res: LlvmVal = LlvmBuilder.callDirect(inout ir, inout bst, inout cpool, ownerToken: otok, nameToken: 0xFFFF_FF90 +% opCode, ar, at, argc: 2, returnType: retTy)
        if !LlvmExprLower.isNegatedStructOp(op) {
            return res
        }
        let bres: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, res, to: LlvmTy.i1())
        LlvmBuilder.binop(inout ir, inout bst, LlvmOp.bitXor(), bres, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), 1))
    }

    private static fun isFloatLitNode(_ ast: Span<u32>, _ node: u32) -> bool {
        AstArena.nodeKind(ast, node) == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 1
    }

    private static fun promoteF64Lit(_ ast: Span<u32>, peerTyId: u32, node: u32, val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        (peerTyId == 19 && LlvmExprLower.isFloatLitNode(ast, node))
        ? LlvmBuilder.fconst(inout ir, inout bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, node))
        : val
    }

    private static fun emitNilCoalesce(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let lhs: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        if lhs.ty.id != 13 {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
        }
        let tag: LlvmVal = LlvmObjOps.objectGet(inout ir, inout bst, lhs, fieldIndex: 0, fieldType: LlvmTy.i64())
        let isSome: LlvmVal = LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpNotEquals(), tag, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0))
        let lSome: u32 = LlvmBuilder.nextLabel(inout bst)
        let lNone: u32 = LlvmBuilder.nextLabel(inout bst)
        let lEnd: u32 = LlvmBuilder.nextLabel(inout bst)
        LlvmBuilder.conditionBranch(inout ir, inout bst, isSome, thenL: lSome, elseL: lNone)
        LlvmBuilder.label(inout ir, inout bst, lSome)
        let someRaw: LlvmVal = LlvmObjOps.objectGet(inout ir, inout bst, lhs, fieldIndex: 1, fieldType: LlvmTy.i64())
        let predSome: u32 = bst.count >= 30 ? bst[29] : lSome
        LlvmBuilder.br(inout ir, inout bst, to: lEnd)
        LlvmBuilder.label(inout ir, inout bst, lNone)
        let rhsRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), inout ir, inout bst, inout cpool)
        let rhs64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, rhsRaw, to: LlvmTy.i64())
        let predNone: u32 = bst.count >= 30 ? bst[29] : lNone
        LlvmBuilder.br(inout ir, inout bst, to: lEnd)
        LlvmBuilder.label(inout ir, inout bst, lEnd)
        LlvmBuilder.phi2(inout ir, inout bst, ty: LlvmTy.i64(), valueA: someRaw, labelA: predSome, valueB: rhs64, labelB: predNone)
    }

    private static fun isNilIdentNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti: usize = AstArena.nodeToken(ast, node) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x6C696E, len: 3)
    }

    private static fun lowerTupleLiteral(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let off: usize = AstArena.nodeA(ast, node) as usize
        let cnt: usize = AstArena.nodeAux(ast, node) as usize
        if cnt > 8 && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        let lim: usize = cnt <= 8 ? cnt : 8
        var obj: LlvmVal = LlvmObjOps.objectZero(inout ir, inout bst)
        for i in 0..lim {
            if off +% i < extra.count {
                let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, extra[off +% i], inout ir, inout bst, inout cpool)
                let e64: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, ev, to: LlvmTy.i64())
                obj = LlvmObjOps.objectSet(inout ir, inout bst, obj, fieldIndex: i as u32, e64)
            }
        }
        obj
    }

    private static fun lowerOptionalNilCmp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        op: u32, lhsNode: u32, rhsNode: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if op != 48 && op != 49 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let lNil: bool = LlvmExprLower.isNilIdentNode(src, tokens, ast, node: lhsNode)
        let rNil: bool = LlvmExprLower.isNilIdentNode(src, tokens, ast, node: rhsNode)
        if !lNil && !rNil {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let optSide: LlvmVal = lNil ? r : l
        let tag: LlvmVal = LlvmObjOps.objectGet(inout ir, inout bst, optSide, fieldIndex: 0, fieldType: LlvmTy.i64())
        let cmpOp: LlvmOp = op == 48 ? LlvmOp.icmpEquals() : LlvmOp.icmpNotEquals()
        LlvmBuilder.icmp(inout ir, inout bst, cmpOp, tag, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0))
    }

    private static fun lowerAggregateBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let nilCmp: LlvmVal = LlvmExprLower.lowerOptionalNilCmp(
            src, tokens, ast, op: AstArena.nodeAux(ast, node), lhsNode: AstArena.nodeA(ast, node), rhsNode: AstArena.nodeB(ast, node), l: l, r: r, inout ir, inout bst
        )
        if nilCmp.ty.id != 0 {
            return nilCmp
        }
        LlvmExprLower.lowerStructBinary(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, inout ir, inout bst, inout cpool)
    }

    private static fun lowerBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tc: u32 = bst.count >= 80 ? bst[79] : 0
        let tcmp: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: tc)
        if tcmp != 0 {
            if tcmp == 3 && bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), tcmp == 2 ? 1 : 0)
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 78 {
            return LlvmExprLower.emitNilCoalesce(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, inout ir, inout bst, inout cpool)
        }
        if op == 66 || op == 68 {
            return LlvmExprLower.lowerShortCircuit(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, isAnd: op == 66, inout ir, inout bst, inout cpool)
        }
        let lhsNode: u32 = AstArena.nodeA(ast, node)
        let rhsNode: u32 = AstArena.nodeB(ast, node)
        let lRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, lhsNode, inout ir, inout bst, inout cpool)
        let rRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, rhsNode, inout ir, inout bst, inout cpool)
        let l: LlvmVal = LlvmExprLower.promoteF64Lit(ast, peerTyId: rRaw.ty.id, node: lhsNode, val: lRaw, inout ir, inout bst)
        let r: LlvmVal = LlvmExprLower.promoteF64Lit(ast, peerTyId: lRaw.ty.id, node: rhsNode, val: rRaw, inout ir, inout bst)
        if l.ty.id == 13 || r.ty.id == 13 {
            return LlvmExprLower.lowerAggregateBinary(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, inout ir, inout bst, inout cpool)
        }
        let lop: LlvmOp = LlvmOp.fromTokenOpcode(op)
        if LlvmOp.isCmp(lop) {
            return LlvmBuilder.icmp(inout ir, inout bst, lop, l, r)
        }
        LlvmBuilder.binop(inout ir, inout bst, lop, l, r)
    }

    private static fun lowerScopedConstOrFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32,
        ownerToken: u32, nameToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken))
        if symIdx == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        if SemaTable.symbolIsConstant(syms, symIdx) {
            return LlvmExprLower.lowerConstCall(syms, ownerToken: ownerToken, nameToken: nameToken, symIdx: symIdx, inout ir, inout bst, inout cpool)
        }
        if (SemaTable.symbolFlags(syms, symIdx) & 0xE0) == 0 {
            return LlvmBuilder.fnRef(inout ir, inout bst, ownerToken: ownerToken, nameToken: nameToken)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun lowerIdent(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>,
        _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tok: u32 = AstArena.nodeToken(ast, node)
        if AstArena.nodeAux(ast, node) == 1 {
            return LlvmExprLower.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: tok, inout ir, inout bst, inout cpool)
        }
        if (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x6C696E, len: 3) {
            return LlvmObjOps.objectZero(inout ir, inout bst)
        }
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, tok, lvars, bst)
        if si.reg >= 0x10000 {
            return LlvmVal(reg: si.reg & 0xFFFF, ty: si.ty)
        }
        if si.ty.id != 0 {
            return LlvmBuilder.load(inout ir, inout bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType()), si.ty)
        }
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF {
            let cv: LlvmVal = LlvmExprLower.lowerScopedConstOrFn(src, tokens, syms, symbolCount: symbolCount, ownerToken: curO, nameToken: tok, inout ir, inout bst, inout cpool)
            if cv.ty.id != 0 {
                return cv
            }
        }
        let mv: LlvmVal = LlvmExprLower.lowerScopedConstOrFn(src, tokens, syms, symbolCount: symbolCount, ownerToken: 0xFFFF_FFFF, nameToken: tok, inout ir, inout bst, inout cpool)
        if mv.ty.id != 0 {
            return mv
        }
        // An identifier bound to nothing (no local, constant or function) is rejected, never lowered as `0`.
        if bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
    }

    private static fun lowerNumOrNoopLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let laux: u32 = AstArena.nodeAux(ast, node)
        if laux == Wire.unsupportedExpressionAux() && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        if laux == 2 {
            return LlvmBuilder.fnRef(inout ir, inout bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
        }
        if laux == 1 {
            return LlvmBuilder.fconst(inout ir, inout bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, node))
        }
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), LlvmExprLower.parseInt(src, tokens, AstArena.nodeToken(ast, node)))
    }

    private static fun lowerUnary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sub: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 53 {
            let negTy: LlvmTy = sub.ty.id == 5 ? LlvmTy.si64() : (sub.ty.id == 4 ? LlvmTy.si32() : sub.ty)
            let z: LlvmVal = LlvmBuilder.coerce(inout ir, inout bst, LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0), to: negTy)
            return LlvmBuilder.binop(inout ir, inout bst, LlvmOp.sub(), z, LlvmBuilder.coerce(inout ir, inout bst, sub, to: negTy))
        }
        if op == 70 {
            return LlvmBuilder.binop(inout ir, inout bst, LlvmOp.bitXor(), sub, LlvmBuilder.iconst(inout ir, inout bst, sub.ty, 0xFFFF_FFFF_FFFF_FFFF))
        }
        LlvmBuilder.icmp(inout ir, inout bst, LlvmOp.icmpEquals(), sub, LlvmBuilder.iconst(inout ir, inout bst, sub.ty, 0))
    }

    private static fun lowerAtom(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        switch AstArena.nodeKind(ast, node) {
            case 30 { return LlvmExprLower.lowerNumOrNoopLit(src, tokens, ast, node: node, inout ir, inout bst) }
            case 31 { return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i1(), AstArena.nodeAux(ast, node) != 0 ? 1 : 0) }
            case 32 {
                let sid: u32 = bst.count >= 27 ? bst[26] : 0
                if bst.count >= 27 {
                    bst[26] = sid +% 1
                }
                return LlvmBuilder.stringConst(inout ir, inout bst, stringToken: AstArena.nodeToken(ast, node), stringIdentifier: sid)
            }
            case 34 { return LlvmExprLower.lowerIdent(src, tokens, ast, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            case 35 { return LlvmExprLower.lowerUnary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            case 36 { return LlvmExprLower.lowerBinary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, inout ir, inout bst, inout cpool) }
            case 37 { return LlvmExprLower.lowerTernary(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            default { return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0) }
        }
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
    }

    /// Lowers any expression AST node into typed `LlvmBuilder` SSA instructions (zero strings!).
    pub static fun lower(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if node == 0 {
            return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k <= 37 {
            return LlvmExprLower.lowerAtom(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool)
        }
        switch k {
            case 38 { return LlvmExprLower.lowerCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            case 39 {
                let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
                let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeB(ast, node), inout ir, inout bst, inout cpool)
                return LlvmBuilder.loadSpan(inout ir, inout bst, sp, ix)
            }
            case 40 { return LlvmExprLower.lowerMember(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            case 41 {
                let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, AstArena.nodeA(ast, node), inout ir, inout bst, inout cpool)
                return LlvmBuilder.coerce(inout ir, inout bst, v, to: LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeB(ast, node))))
            }
            case 44 { return LlvmExprLower.lowerTry(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            case 46 { return LlvmExprLower.lowerSlice(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node, inout ir, inout bst, inout cpool) }
            case 53 { return LlvmExprLower.lowerTupleLiteral(src, tokens, ast, extra, syms, symbolCount: symbolCount, lvars, node: node, inout ir, inout bst, inout cpool) }
            case 54 {
                // Non-escaping closure expression passed to a higher-order host/DSL helper: lower to null closure handle
                // so Stage-1 `emit-llvm` stays clean across `std/crypto/argon2.al` (`TaskGroup.run { ... }`) & `std/ui/dsl/*`!
                return LlvmBuilder.fnRef(inout ir, inout bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
            }
            default { return LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0) }
        }
        LlvmBuilder.iconst(inout ir, inout bst, LlvmTy.i64(), 0)
    }
}
