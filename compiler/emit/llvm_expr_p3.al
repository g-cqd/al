/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
proven mod compiler.emit.llvm_expr_p3

use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_synth_tok
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings).
pub struct LlvmExprP3 {
    pub static fun synthSimd16AesToken(_ src: Span<u8>, _ tok: u64) -> u32 {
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
        if AstArena.tokenIsLongWord(src, tok, 0x6B73616D65766F6D, 0x3436, len: 10) {
            return 0xFFFF_FFC7
        }
        if AstArena.tokenIsWord(src, tok, 0x6E696D, len: 3) {
            return 0xFFFF_FFC4
        }
        if AstArena.tokenIsWord(src, tok, 0x646E61, len: 3) {
            return 0xFFFF_FFC5
        }
        if AstArena.tokenIsWord(src, tok, 0x726F, len: 2) {
            return 0xFFFF_FFC6
        }
        AstArena.tokenMatches(src, tok, b"asSimd4") ? 0xFFFF_FFC8 : 0
    }

    pub static fun synthSimd16Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenMatches(src, tok, b"eqMask") {
            return 0xFFFF_FFE5
        }
        if AstArena.tokenMatches(src, tok, b"allZero") {
            return 0xFFFF_FFE7
        }
        if AstArena.tokenMatches(src, tok, b"anyNonzero") {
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
        LlvmExprP3.synthSimd16AesToken(src, tok)
    }

    private static fun isSimd4I32Arg(_ s: u32) -> bool { s == 0xFFFF_FFD3 || s == 0xFFFF_FFD4 || s == 0xFFFF_FF10 || s == 0xFFFF_FF1E || s == 0xFFFF_FF1F }
    private static fun isSimd4V16Arg(_ s: u32) -> bool { s == 0xFFFF_FF16 || s == 0xFFFF_FF17 || (s >= 0xFFFF_FE7A && s <= 0xFFFF_FE7C) }

    pub static fun simd4MethodArgType(synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if LlvmExprP3.isSimd4I32Arg(synthTok) { return LlvmTy.i32 }
        if LlvmExprP3.isSimd4V16Arg(synthTok) { return LlvmTy.simd16 }
        if synthTok == 0xFFFF_FFD9 { return argIdx == 0 ? rawTy : LlvmTy.i64 }
        (synthTok == 0xFFFF_FE6E && argIdx == 2) ? rawTy : LlvmTy.simd4
    }

    pub static fun simd4F32MethodArgType(synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if synthTok == 0xFFFF_FF25 {
            return LlvmTy.i32
        }
        if synthTok == 0xFFFF_FE77 || (synthTok >= 0xFFFF_FE7D && synthTok <= 0xFFFF_FE7F) {
            return LlvmTy.simd4
        }
        if synthTok == 0xFFFF_FF24 {
            return argIdx == 0 ? rawTy : LlvmTy.i64
        }
        LlvmTy.simd4F32
    }

    pub static fun synthSimd2ExtToken(_ src: Span<u8>, _ tok: u64) -> u32 {
        LlvmSynthTok.synthSimd2ExtToken(src, tok)
    }

    pub static fun synthSimd2Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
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
        if AstArena.tokenMatches(src, tok, b"pmullHi") {
            return 0xFFFF_FFB5
        }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) {
            return 0xFFFF_FFB6
        }
        LlvmExprP3.synthSimd2ExtToken(src, tok)
    }

    pub static fun simd16ReturnType(_ synthTok: u32) -> LlvmTy {
        if synthTok == 0xFFFF_FFCE {
            return LlvmTy.voidType
        }
        if synthTok == 0xFFFF_FFC8 {
            return LlvmTy.simd4
        }
        if synthTok == 0xFFFF_FFC3 {
            return LlvmTy.i32
        }
        if synthTok == 0xFFFF_FFC7 {
            return LlvmTy.i64
        }
        (synthTok == 0xFFFF_FFE6 || synthTok == 0xFFFF_FFE7) ? LlvmTy.i1 : LlvmTy.simd16
    }

    pub static fun simd16MethodArgType(synthTok: u32, argIdx: usize) -> LlvmTy {
        if synthTok == 0xFFFF_FFCC || synthTok == 0xFFFF_FFCD {
            return LlvmTy.i8
        }
        if synthTok == 0xFFFF_FFCE {
            return argIdx == 0 ? LlvmTy.spanU8 : LlvmTy.i64
        }
        LlvmTy.simd16
    }

    pub static fun simd2MethodArgType(synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if synthTok == 0xFFFF_FFB0 {
            return LlvmTy.i32
        }
        if synthTok == 0xFFFF_FFA9 || synthTok == 0xFFFF_FFAA {
            return LlvmTy.simd4
        }
        if synthTok == 0xFFFF_FFAC || synthTok == 0xFFFF_FFAD {
            return LlvmTy.i64
        }
        if synthTok == 0xFFFF_FFA1 {
            return argIdx == 0 ? LlvmTy.simd2 : LlvmTy.i64
        }
        if synthTok == 0xFFFF_FFB6 {
            return argIdx == 0 ? rawTy : LlvmTy.i64
        }
        LlvmTy.simd2
    }

    pub static fun isDeallocateCall(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32) -> bool {
        LlvmExprP1.isSpanType(sv.ty.id) && (nameToken as usize) < tokens.count
            && AstArena.tokenIsLongWord(src, tokens[nameToken as usize], 0x61636F6C6C616564, 0x6574, len: 10)
    }

    pub static fun hasherWantType(_ id: u32) -> LlvmTy {
        switch id {
            case 7 { LlvmTy.spanU8 }
            case 1 { LlvmTy.i1 }
            case 2 { LlvmTy.i8 }
            case 14 { LlvmTy.si32 }
            case 4 { LlvmTy.i32 }
            case 15 { LlvmTy.si64 }
            default { LlvmTy.i64 }
        }
    }

    pub static fun hasherSynthForType(_ id: u32) -> u32 {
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

    pub static fun isAtomicOwner(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> bool {
        ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[ownerToken as usize], 0x63696D6F7441, len: 6)
    }

    pub static fun lowerSpanDeallocate(_ sv: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = sv.reg
        at[0] = sv.ty.id
        let _d: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF60, ar, at, argc: 1, returnType: LlvmTy.voidType)
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType)
    }

    pub static fun isHasherCombineCall(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32, argc: usize) -> bool {
        argc == 1
            && (nameToken as usize) < tokens.count
            && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x656E69626D6F63, len: 7)
            && (ownerToken as usize) < tokens.count
            && AstArena.tokenIsWord(src, tokens[ownerToken as usize], 0x726568736148, len: 6)
    }

    pub static fun isBranchHintCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, nameToken: u32, argc: usize) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.ident || argc != 1 || (nameToken as usize) >= tokens.count {
            return false
        }
        let ct: u64 = tokens[nameToken as usize]
        AstArena.tokenIsWord(src, ct, 0x796C656B696C, len: 6) || AstArena.tokenIsWord(src, ct, 0x796C656B696C6E75, len: 8)
    }

    pub static fun isStackbufCallee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.member {
            return false
        }
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        return (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x6675426B63617453, len: 8)
    }

    pub static fun isReflectCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callee: u32, argc: usize, argOff: usize) -> bool {
        LlvmRtHeader.isReflectCallee(src, tokens, ast, callee: callee) && argc >= 1 && argOff < extra.count
    }
    pub static fun resolveCallKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, callee: u32, nameToken: u32, argumentOffset: usize, argc: usize
    ) -> u32 {
        if AstArena.nodeKind(ast, callee) == AstKind.ident && (AstArena.nodeAux(ast, callee) == 2 || AstArena.nodeAux(ast, callee) == 3) {
            return 1
        }
        if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: nameToken) {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nameToken))
            if fs != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, fs) != 0x20 && SemaTable.symbolFlags(syms, fs) != 0x80 {
                return 0
            }
            return 1
        }
        if LlvmExprP3.isReflectCall(src, tokens, ast, extra, callee: callee, argc: argc, argOff: argumentOffset)
            || (LlvmExprP3.isBranchHintCall(src, tokens, ast, callee: callee, nameToken: nameToken, argc: argc) && argumentOffset < extra.count)
        {
            return 2
        }
        if LlvmExprP3.isStackbufCallee(src, tokens, ast, callee: callee) {
            return 3
        }
        0
    }

    pub static fun resolveNestedFieldChain(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, recvN: u32, _ bst: Span<u32>, info: inout Span<u32>
    ) -> bool {
        var chain = Span<u32>(stack: 32)
        var depth: usize = 0
        var cur: u32 = recvN
        while AstArena.nodeKind(ast, cur) == AstKind.member && depth < 32 limit 32 {
            chain[depth] = AstArena.nodeToken(ast, cur)
            depth +%= 1
            cur = AstArena.nodeA(ast, cur)
        }
        if depth == 0 || AstArena.nodeKind(ast, cur) != AstKind.ident {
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
        while step > 0 limit 32 {
            step -%= 1
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: chain[step]))
            if fs == 0xFFFF_FFFF {
                return false
            }
            totalOff +%= SemaTable.symbolParameterCount(syms, fs)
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

    /// Lowers `root.a.b...z = v` / `op=` up to 32 nested value-struct levels using `resolveNestedFieldChain`.
    pub static fun lowerNestedFieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        var info = Span<u32>(stack: 4)
        if !LlvmExprP3.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: lhs, bst, &info) { LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, lhs))
            return }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, info[0], lvars, bst)
        if si.ty.id != 6 && si.reg >= 0x10000 { LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, lhs))
            return }
        let ptr = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType)
        let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[3]))
        let curObj: LlvmVal = LlvmBuilder.load(&ir, &bst, ptr, LlvmTy.userObject)
        let dstTy: LlvmTy = (info[2] > 1 && !LlvmTy.isSpan(fty)) ? LlvmTy.userObject : fty
        let rhsV: LlvmVal = (dstTy.id != 13 || v.ty.id == 13) ? LlvmBuilder.coerce(&ir, &bst, v, to: dstTy) : v
        let nv: LlvmVal = ak == 47 ? rhsV : LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(&ir, &bst, curObj, fieldIndex: info[1], width: info[2], fieldType: fty), rhsV), to: dstTy)
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectSetRange(&ir, &bst, curObj, fieldIndex: info[1], width: info[2], nv), into: ptr, ty: LlvmTy.userObject)
    }

    /// Lowers `root.a.b = v` / `op=` on a stored field reached through nested value-struct fields: the field's word range
    /// is replaced inside the root object, then the root is stored back (fails closed when the chain can't be resolved).
    pub static fun writeBackMutFieldReceiver(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, recvN: u32, tmpReg: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if tmpReg == 0 || AstArena.nodeKind(ast, recvN) != AstKind.member {
            return
        }
        var info = Span<u32>(stack: 4)
        if !LlvmExprP3.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: recvN, bst, &info) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, recvN))
            return
        }
        let bslot: LlvmVal = LlvmExprP1.lvarFind(src, tokens, info[0], lvars, bst)
        if bslot.ty.id != 6 && bslot.reg >= 0x10000 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: info[0])
            return
        }
        let bptr = LlvmVal(reg: bslot.reg & 0xFFFF, ty: LlvmTy.pointerType)
        let updated: LlvmVal = LlvmBuilder.load(&ir, &bst, LlvmVal(reg: tmpReg, ty: LlvmTy.pointerType), LlvmTy.userObject)
        let curObj: LlvmVal = LlvmBuilder.load(&ir, &bst, bptr, LlvmTy.userObject)
        let nextObj: LlvmVal = LlvmObjOps.objectSetRange(&ir, &bst, curObj, fieldIndex: info[1], width: info[2], updated)
        LlvmBuilder.store(&ir, &bst, nextObj, into: bptr, ty: LlvmTy.userObject)
    }

    pub static fun testAssertKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ tgt: Span<u32>, rtk: u32, callee: u32, _ bst: Span<u32>
    ) -> u32 {
        if tgt[1] != 0xFFFF_FFFF || rtk != 0 || tgt[0] != 0xFFFF_FFFF {
            return 0
        }
        if AstArena.nodeKind(ast, callee) != AstKind.ident {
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

    private static fun spanSmallElemType(_ src: Span<u8>, _ t: u64) -> LlvmTy {
        if AstArena.tokenIsWord(src, t, 0x363175, len: 3) {
            return LlvmTy.spanU16
        }
        if AstArena.tokenIsWord(src, t, 0x363169, len: 3) {
            return LlvmTy.spanI16
        }
        if AstArena.tokenIsWord(src, t, 0x3869, len: 2) {
            return LlvmTy.spanI8
        }
        let off: usize = tokenOffset(t)
        (off < src.count && src[off] >= 65 && src[off] <= 90) ? LlvmTy.spanObj : LlvmTy.spanU8
    }

    pub static fun spanElemType(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> LlvmTy {
        if (etok as usize) >= tokens.count {
            return LlvmTy.spanU8
        }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x343666, len: 3) {
            return LlvmTy.spanF64
        }
        if AstArena.tokenIsWord(src, t, 0x323366, len: 3) {
            return LlvmTy.spanF32
        }
        if AstArena.tokenIsWord(src, t, 0x343669, len: 3) {
            return LlvmTy.spanI64
        }
        if AstArena.tokenIsWord(src, t, 0x323369, len: 3) {
            return LlvmTy.spanI32
        }
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3) || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) {
            return LlvmTy.spanU64
        }
        if AstArena.tokenIsWord(src, t, 0x323375, len: 3) {
            return LlvmTy.spanU32
        }
        LlvmExprP3.spanSmallElemType(src, t)
    }

    pub static fun synthHeapToken(isMapped: bool, styId: u32) -> u32 {
        if styId == 27 { return 0xFFFF_FFEF }
        let is64: bool = styId == 9 || styId == 24 || styId == 26
        let is32: bool = styId == 8 || styId == 23 || styId == 25
        isMapped ? (is64 ? 0xFFFF_FFE4 : 0xFFFF_FFE3) : (is64 ? 0xFFFF_FFE2 : (is32 ? 0xFFFF_FFE1 : 0xFFFF_FFE0))
    }

    pub static fun isSpanStaticAllocate(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, nameToken: u32, argc: usize) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.member || argc != 1 || (nameToken as usize) >= tokens.count {
            return false
        }
        if !AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x657461636F6C6C61, len: 8) {
            return false
        }
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x6E617053, len: 4)
    }

    pub static fun isSimd2StaticLoad(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, argc: usize, nameToken: u32) -> bool {
        rtk == 9 && argc == 2 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x64616F6C, len: 4)
    }

    pub static fun isConstantTimeWipe(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, nameToken: u32) -> bool {
        rtk == 5 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x65706977, len: 4)
    }

    pub static fun isConstantTimeSelect(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, nameToken: u32) -> bool {
        rtk == 5 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x7463656C6573, len: 6)
    }

    pub static fun isSimd4StaticLoad(_ src: Span<u8>, _ tokens: Span<u64>, rtk: u32, argc: usize, nameToken: u32) -> bool {
        rtk == 8 && argc == 2 && (nameToken as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x64616F6C, len: 4)
    }

    pub static fun rawBufElemCodeHi(_ src: Span<u8>, _ t: u64) -> u32 {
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
}

test "LlvmExprP3 SIMD method arg & return type decoders are consistent" {
    let rVoid: LlvmTy = LlvmExprP3.simd16ReturnType(0xFFFF_FFCE)
    let rI32: LlvmTy = LlvmExprP3.simd16ReturnType(0xFFFF_FFC3)
    let rBool: LlvmTy = LlvmExprP3.simd16ReturnType(0xFFFF_FFE6)
    let rVec: LlvmTy = LlvmExprP3.simd16ReturnType(0xFFFF_FF61)
    let a4: LlvmTy = LlvmExprP3.simd4MethodArgType(0xFFFF_FFD3, argIdx: 0, rawTy: LlvmTy.i32)
    let af: LlvmTy = LlvmExprP3.simd4F32MethodArgType(0xFFFF_FF25, argIdx: 0, rawTy: LlvmTy.f32)
    expect(rVoid.id == 0 && rI32.id == LlvmTy.i32.id && rBool.id == LlvmTy.i1.id && rVec.id == LlvmTy.simd16.id)
    expect(a4.id == LlvmTy.i32.id && af.id == LlvmTy.i32.id)
}
