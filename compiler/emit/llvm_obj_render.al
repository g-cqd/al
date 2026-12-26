/// Strongly-Typed General User Struct (`%al_obj`), Enum & Typed `throws` Builders/Renderers.
///
/// Extends `LlvmBuilder` and `LlvmRender` with zero-string-concatenation typed opcodes:
/// - `41` (`obj_zero`), `42` (`obj_set`), `43` (`obj_get`): universal `[8 x i64]` value-struct ops
/// - `44` (`err_op`): typed `throws`/`try`/`throw`/`do-catch` global error channel ops
proven mod compiler.emit.llvm_obj_render

use compiler.emit.llvm_obj

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_family1
use compiler.emit.c11_buf
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor
use compiler.sema.symbols

/// Typed builder & renderer helpers for general user structs (`%al_obj`) and typed `throws`.
pub struct LlvmObjRender {
    pub static fun putS(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 {
            return
        }
        var pos = cur[0] as usize
        let cap: usize = out.count
        var i: usize = 0
        for i < 256 limit 256 {
            let b: u8 = (s as *u8)[i]
            if b == 0 {
                break
            }
            if pos < cap {
                out[pos] = b
                pos +%= 1
            }
            i +%= 1
        }
        cur[0] = pos as u32
    }

    pub static fun putRegister(out: inout Span<u8>, cur: inout Span<u32>, _ r: u32) {
        if r >= 0xC000 {
            C11Buf.putU32(&out, &cur, r & 0x3FFF)
            return
        }
        if r >= 0x8000 {
            C11Buf.putW(&out, &cur, 0x7025, len: 2)
            C11Buf.putU32(&out, &cur, r & 0x3FFF)
            return
        }
        C11Buf.putW(&out, &cur, 0x7625, len: 2)
        C11Buf.putU32(&out, &cur, r)
    }

    /// Renders opcodes `41..46` (`obj_zero`, `obj_set`, `obj_get`, `err_op`, `str_span`, `span_slice`) to textual LLVM IR.
    pub static fun renderObjectOrError(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        switch op.code {
            case 41 {
                LlvmObjRender.putS("  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(" = insertvalue ", &out, &cur)
                LlvmObjRender.putTypeQuick(&out, &cur, ty)
                LlvmObjRender.putS(aux != 0 ? " undef, i64 0, 0\n" : " zeroinitializer, i64 0, 0\n", &out, &cur)
            }
            case 42 {
                LlvmObjRender.putS("  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(" = insertvalue ", &out, &cur)
                LlvmObjRender.putTypeQuick(&out, &cur, ty)
                C11Buf.putB(&out, &cur, 32)
                LlvmObjRender.putRegister(&out, &cur, lhs)
                LlvmObjRender.putS(", i64 ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, rhs)
                LlvmObjRender.putS(", ", &out, &cur)
                C11Buf.putU32(&out, &cur, aux as u32)
                C11Buf.putB(&out, &cur, 10)
            }
            case 43 {
                LlvmObjRender.putS("  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(" = extractvalue ", &out, &cur)
                LlvmObjRender.putTypeQuick(&out, &cur, aux >= 45 && aux <= 48 ? LlvmTy.fromIdentifier(aux as u32) : LlvmTy.userObject)
                C11Buf.putB(&out, &cur, 32)
                LlvmObjRender.putRegister(&out, &cur, lhs)
                LlvmObjRender.putS(", ", &out, &cur)
                C11Buf.putU32(&out, &cur, rhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 44 { LlvmObjRender.renderErrorOpcode(ty: ty, dst: dst, lhs: lhs, aux: aux, &out, &cur) }
            case 45 {
                LlvmObjRender.putS("  %ss_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(" = insertvalue %al_span undef, ptr @.str.", &out, &cur)
                C11Buf.putU32(&out, &cur, rhs)
                LlvmObjRender.putS(", 0\n  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(" = insertvalue %al_span %ss_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(", i64 ", &out, &cur)
                C11Buf.putU32(&out, &cur, aux as u32)
                LlvmObjRender.putS(", 1\n", &out, &cur)
            }
            case 46 {
                LlvmObjRender.putS("  %slp_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(" = extractvalue %al_span ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, lhs)
                LlvmObjRender.putS(", 0\n  %slg_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(" = getelementptr inbounds ", &out, &cur)
                LlvmObjRender.putS(ty.id == 27 ? "%al_obj" : ((ty.id == 9 || ty.id == 26) ? "i64" : ((ty.id == 8 || ty.id == 25) ? "i32" : ((ty.id == 41 || ty.id == 42) ? "i16" : "i8"))), &out, &cur)
                LlvmObjRender.putS(", ptr %slp_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(", i64 ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, rhs)
                LlvmObjRender.putS("\n  %sls_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(" = insertvalue %al_span undef, ptr %slg_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(", 0\n  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(" = insertvalue %al_span %sls_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmObjRender.putS(", i64 ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, aux as u32)
                LlvmObjRender.putS(", 1\n", &out, &cur)
            }
            default {}
        }
    }

    /// Emits `declare <ret> @name(<param_tys>)\n` for `native fun` C-ABI externs (deduped via `cur[16..cur.count]`).
    pub static fun renderExternDeclaration(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, pOffset: usize, pCount: usize, returnType: LlvmTy, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let functionToken: u32 = AstArena.nodeToken(ast, functionNode)
        if cur.count > 16 && (functionToken as usize) < tokens.count {
            let h: u32 = (AstArena.tokenHash(src, tokens[functionToken as usize]) as u32) | 1
            for k in 16..cur.count {
                if cur[k] == h {
                    return
                }
                if cur[k] == 0 {
                    cur[k] = h
                    break
                }
            }
        }
        C11Buf.putW(&out, &cur, 0x206572616C636564, len: 8)
        LlvmObjRender.putTypeQuick(&out, &cur, returnType)
        C11Buf.putW(&out, &cur, 0x4020, len: 2)
        C11Buf.putToken(src, tokens, functionToken, &out, &cur)
        C11Buf.putB(&out, &cur, 40)
        for i in 0..pCount {
            if i > 0 {
                C11Buf.putW(&out, &cur, 0x202C, len: 2)
            }
            if pOffset +% i < extra.count {
                let rawTy: LlvmTy = LlvmObjOps.parameterLLVMType(src, tokens, ast, extra[pOffset +% i])
                LlvmObjRender.putTypeQuick(&out, &cur, LlvmTy.isSpan(rawTy) ? LlvmTy.pointerType : rawTy)
            }
        }
        C11Buf.putW(&out, &cur, 0x0A29, len: 2)
    }

    pub static fun putFunHeaderName(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, ownerToken: u32,
        functionNode: u32, pOffset: usize, pCount: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            C11Buf.putW(&out, &cur, 0x5F706F, len: 3)
            C11Buf.putB(&out, &cur, (48 +% opCode) as u8)
            return
        }
        if (fAux & 16) != 0 && pCount < 16 {
            let lblTok: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
            let st: u32 = SemaTable.initSynthToken(src, tokens, pCount: pCount as u32, firstLabelTok: lblTok)
            C11Buf.putW(&out, &cur, 0x5F74696E69, len: 5)
            if st >= 0xFFFF_E000 && st <= 0xFFFF_EFFF {
                C11Buf.putB(&out, &cur, 104)
                C11Buf.putU32(&out, &cur, st & 0x0FFF)
            } else {
                C11Buf.putU32(&out, &cur, pCount as u32)
            }
            return
        }
        let ovTag: u32 = SemaTable.methodOverloadTagForDecl(src, tokens, ast, extra, syms, symCount: symbolCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), &out, &cur)
        if ovTag != 0 {
            C11Buf.putW(&out, &cur, 0x766F5F, len: 3)
            for i in 0..3 {
                let nib: u32 = (ovTag >> ((8 -% (i *% 4)) as u32)) & 0xF
                C11Buf.putB(&out, &cur, (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8)
            }
        }
    }

    private static fun effectiveHeaderReturnType(_ bst: Span<u32>) -> LlvmTy {
        if bst.count >= 211 && bst[210] != 0 {
            return LlvmTy.regThrow
        }
        let id: u32 = (bst.count >= 215 && bst[214] >= 45 && bst[214] <= 48) ? bst[214] : bst[24]
        LlvmTy.fromIdentifier(id)
    }

    private static fun isExportTok(_ src: Span<u8>, _ tok: u64) -> bool {
        let off: usize = tokenOffset(tok)
        off +% 7 <= src.count && src[off] == 64 && src[off +% 1] == 101 && src[off +% 2] == 120 && src[off +% 6] == 116
    }

    private static fun isExportBefore(_ src: Span<u8>, _ tokens: Span<u64>, nameTok: usize) -> bool {
        let lo: usize = nameTok > 32 ? (nameTok -% 32) : 0
        var i: usize = nameTok
        for i > lo limit 32 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 || tk == 34 || tk == 40 || (tk >= 6 && tk <= 8) { return false }
            if LlvmObjRender.isExportTok(src, tokens[i]) { return true }
        }
        false
    }

    private static fun isInternalDef(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, functionNode: u32, ownerToken: u32) -> bool {
        if ownerToken != 0xFFFF_FFFF { return true }
        if (AstArena.nodeAux(ast, functionNode) & 1) != 0 { return false }
        let nameTok = AstArena.nodeToken(ast, functionNode) as usize
        if nameTok >= tokens.count || AstArena.tokenIsWord(src, tokens[nameTok], 0x6E69616D, len: 4) { return false }
        !LlvmObjRender.isExportBefore(src, tokens, nameTok: nameTok)
    }

    /// Emits `define [internal] <ret> @[Owner__]name(<params>) nounwind {\nentry:\n`.
    pub static fun renderFunctionHeader(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ bst: Span<u32>,
        functionNode: u32, ownerToken: u32, pOffset: usize, pCount: usize,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let returnType: LlvmTy = LlvmObjRender.effectiveHeaderReturnType(bst)
        let symbolCount: u32 = bst[25]
        C11Buf.putW(&out, &cur, 0x20656E69666564, len: 7)
        if LlvmObjRender.isInternalDef(src, tokens, ast, functionNode: functionNode, ownerToken: ownerToken) {
            C11Buf.putW(&out, &cur, 0x6C616E7265746E69, len: 8)
            C11Buf.putB(&out, &cur, 32)
        }
        if bst.count >= 216 && bst[215] > 0 && returnType.id == 5 {
            LlvmObjRender.putS("range(i64 0, ", &out, &cur)
            C11Buf.putU32(&out, &cur, bst[215])
            LlvmObjRender.putS(") ", &out, &cur)
        }
        LlvmObjRender.putTypeQuick(&out, &cur, returnType)
        C11Buf.putW(&out, &cur, 0x4020, len: 2)
        if ownerToken != 0xFFFF_FFFF {
            C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
            C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        }
        LlvmObjRender.putFunHeaderName(src, tokens, ast, extra, syms, symbolCount: symbolCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount, &out, &cur)
        C11Buf.putB(&out, &cur, 40)
        for i in 0..pCount {
            if i > 0 {
                C11Buf.putW(&out, &cur, 0x202C, len: 2)
            }
            if pOffset +% i < extra.count {
                let pty: LlvmTy = LlvmObjOps.parameterLLVMTypeWithSyms(
                    src, tokens, ast, syms, symbolCount: symbolCount, ownerToken: ownerToken, extra[pOffset +% i]
                )
                LlvmObjRender.putTypeQuick(&out, &cur, pty)
                C11Buf.putW(&out, &cur, 0x702520, len: 3)
                C11Buf.putU32(&out, &cur, i as u32)
            }
        }
        let memClass: u32 = bst.count >= 210 ? bst[209] : 0
        LlvmObjRender.putS(") nounwind", &out, &cur)
        if memClass == 1 {
            LlvmObjRender.putS(" willreturn nosync memory(none)", &out, &cur)
        } else if memClass == 2 {
            LlvmObjRender.putS(" willreturn nosync memory(read)", &out, &cur)
        }
        LlvmObjRender.putS(" #0 {\nentry:\n", &out, &cur)
    }

    pub static fun putTypeQuick(out: inout Span<u8>, cur: inout Span<u32>, _ ty: LlvmTy) {
        if ty.id >= 30 && ty.id <= 39 {
            C11Buf.putW(&out, &cur, 0x727470, len: 3)
            return
        }
        switch ty.id {
            case 0 { C11Buf.putW(&out, &cur, 0x64696F76, len: 4) }
            case 1 { C11Buf.putW(&out, &cur, 0x3169, len: 2) }
            case 2, 28 { C11Buf.putW(&out, &cur, 0x3869, len: 2) }
            case 3, 29 { C11Buf.putW(&out, &cur, 0x363169, len: 3) }
            case 4, 14 { C11Buf.putW(&out, &cur, 0x323369, len: 3) }
            case 5, 15 { C11Buf.putW(&out, &cur, 0x343669, len: 3) }
            case 6 { C11Buf.putW(&out, &cur, 0x727470, len: 3) }
            case 7, 8, 9, 23, 24, 25, 26, 27, 41, 42, 43 { C11Buf.putW(&out, &cur, 0x6E6170735F6C6125, len: 8) }
            case 10 { C11Buf.putW(&out, &cur, 0x79546D766C4C25, len: 7) }
            case 11 { C11Buf.putW(&out, &cur, 0x704F6D766C4C25, len: 7) }
            case 12 { C11Buf.putW(&out, &cur, 0x6C61566D766C4C25, len: 8) }
            case 13 { C11Buf.putW(&out, &cur, 0x6A626F5F6C6125, len: 7) }
            case 16, 17 { C11Buf.putW(&out, &cur, 0x38323169, len: 4) }
            case 18 { C11Buf.putW(&out, &cur, 0x74616F6C66, len: 5) }
            case 19 { C11Buf.putW(&out, &cur, 0x656C62756F64, len: 6) }
            case 20 { LlvmObjRender.putS("<16 x i8>", &out, &cur) }
            case 21 { LlvmObjRender.putS("<4 x i32>", &out, &cur) }
            case 22 { LlvmObjRender.putS("<2 x i64>", &out, &cur) }
            case 40 { LlvmObjRender.putS("<4 x float>", &out, &cur) }
            case 44 { LlvmObjRender.putS("%al_throw", &out, &cur) }
            case 45 { LlvmObjRender.putS("%al_reg1", &out, &cur) }
            case 46 { LlvmObjRender.putS("%al_reg2", &out, &cur) }
            case 47 { LlvmObjRender.putS("%al_reg3", &out, &cur) }
            case 48 { LlvmObjRender.putS("%al_reg4", &out, &cur) }
            case 50 { LlvmObjRender.putS("<2 x double>", &out, &cur) }
            case 51 { LlvmObjRender.putS("<8 x i16>", &out, &cur) }
            case 52 { LlvmObjRender.putS("<8 x float>", &out, &cur) }
            case 53 { LlvmObjRender.putS("<8 x i32>", &out, &cur) }
            default { C11Buf.putW(&out, &cur, 0x343669, len: 3) }
        }
    }

    pub static fun isSpan64Elem(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x343675, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x657A697375, len: 5)
    }

    pub static fun isSpan32Elem(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x323375, len: 3)
            || AstArena.tokenIsWord(src, tok, 0x323369, len: 3)
    }

    private static fun spanCtorSmallTypeId(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x363175, len: 3) {
            return 41
        }
        if AstArena.tokenIsWord(src, tok, 0x363169, len: 3) {
            return 42
        }
        if AstArena.tokenIsWord(src, tok, 0x3869, len: 2) {
            return 43
        }
        let off: usize = tokenOffset(tok)
        (off < src.count && src[off] >= 65 && src[off] <= 90) ? 27 : 7
    }

    pub static fun spanCtorTypeId(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count {
            return 7
        }
        let tok: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, tok, 0x323366, len: 3) {
            return 23
        }
        if AstArena.tokenIsWord(src, tok, 0x343666, len: 3) {
            return 24
        }
        if AstArena.tokenIsWord(src, tok, 0x323369, len: 3) {
            return 25
        }
        if AstArena.tokenIsWord(src, tok, 0x343669, len: 3) {
            return 26
        }
        if LlvmObjRender.isSpan64Elem(src, tok) {
            return 9
        }
        if LlvmObjRender.isSpan32Elem(src, tok) {
            return 8
        }
        LlvmObjRender.spanCtorSmallTypeId(src, tok)
    }

    /// Lowers `OutputRawSpan(stack: N)` (packed `[N x i8]`) and `OutputSpan<T>(stack: N)` (`[N x i64]`)
    /// to an uninitialized stack alloca wrapped safely inside `(dataPtr, totalCapacity: N, writtenCount: 0)` with ZERO `_bzero`.
    pub static fun tryLowerOutputSpanStack(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        nameToken: u32, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if (nameToken as usize) >= tokens.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let nt: u64 = tokens[nameToken as usize]
        let isRawBytes: bool = AstArena.tokenMatches(src, nt, b"OutputRawSpan")
        if !isRawBytes && !AstArena.tokenMatches(src, nt, b"OutputSpan") { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let argOff = AstArena.nodeB(ast, node) as usize
        if AstArena.nodeAux(ast, node) != 1 || argOff >= extra.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let aw: u32 = extra[argOff]
        let rawLbl: u32 = AstArena.nodeToken(ast, aw)
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        if (lblTok as usize) >= tokens.count || !AstArena.tokenMatches(src, tokens[lblTok as usize], b"stack") { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let argExpr: u32 = AstArena.nodeA(ast, aw)
        if AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonConstStackSpan(), tok: AstArena.nodeToken(ast, argExpr))
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        let sty = LlvmTy.fromIdentifier(isRawBytes ? 7 : 9)
        let rawCnt: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argExpr))
        let rawSp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: sty, count: rawCnt | 0x8000_0000_0000_0000)
        let ptrV: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, rawSp)
        let o0: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        let o1: LlvmVal = LlvmObjOps.objectSetRange(&ir, &bst, o0, fieldIndex: 0, width: 1, ptrV)
        let o2: LlvmVal = LlvmObjOps.objectSetRange(&ir, &bst, o1, fieldIndex: 1, width: 1, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, rawCnt))
        LlvmObjOps.objectSetRange(&ir, &bst, o2, fieldIndex: 2, width: 1, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
    }

    /// Lowers `Span<T>(capacity: N)` to a zero-initialized stack-backed `%al_span`.
    pub static fun lowerSpanCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let etok: u32 = AstArena.nodeToken(ast, node)
        let argumentOffset = AstArena.nodeB(ast, node) as usize
        let sty = LlvmTy.fromIdentifier(LlvmObjRender.spanCtorTypeId(src, tokens, etok: etok))
        let argumentE: u32 = argumentOffset < extra.count ? AstArena.nodeA(ast, extra[argumentOffset]) : 0
        if AstArena.nodeKind(ast, argumentE) != AstKind.intLiteral {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonConstStackSpan(), tok: AstArena.nodeToken(ast, argumentE))
            return LlvmBuilder.stackSpan(&ir, &bst, spanType: sty, count: 0)
        }
        LlvmBuilder.stackSpan(&ir, &bst, spanType: sty, count: LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argumentE)))
    }

    /// Lowers `let [a, b, ...rest] = sp` partial iterable decomposition into SSA element loads + zero-copy sub-span.
    pub static fun lowerDecompStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ sp: LlvmVal, _ node: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let aux: u32 = AstArena.nodeAux(ast, node)
        let pcnt = (aux & 0xFF) as usize
        let hasRest: bool = ((aux >> 8) & 1) != 0
        let isVar: bool = ((aux >> 9) & 1) != 0
        let off = AstArena.nodeB(ast, node) as usize
        if sp.ty.id == 13 {
            let lim: usize = pcnt < 8 ? pcnt : 8
            for i in 0..lim {
                if off +% i < extra.count {
                    let ev: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, sp, fieldIndex: i as u32, fieldType: LlvmTy.i64)
                    if isVar {
                        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
                        LlvmObjOps.lvarBindOwner(src, tokens, extra[off +% i], slot, LlvmTy.i64, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
                        LlvmBuilder.store(&ir, &bst, ev, into: slot, ty: LlvmTy.i64)
                    } else {
                        LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% i], ev, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
                    }
                }
            }
            return
        }
        for i in 0..pcnt {
            if off +% i < extra.count {
                let ev: LlvmVal = LlvmBuilder.loadSpan(&ir, &bst, sp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, i as u64))
                LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% i], ev, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
            }
        }
        if hasRest && off +% pcnt < extra.count {
            let lo: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, pcnt as u64)
            let nlen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, LlvmBuilder.spanLength(&ir, &bst, sp), lo)
            let sub: LlvmVal = LlvmObjOps.spanSlice(&ir, &bst, sp, lo: lo, newLength: nlen)
            LlvmObjOps.lvarBindSSAOwner(src, tokens, extra[off +% pcnt], sub, ownerToken: 0xFFFF_FFFF, &lvars, &bst)
        }
    }

    pub static fun renderErrorOpcode(ty: LlvmTy, dst: u32, lhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        let isObj: bool = ty.id == 13
        switch aux {
            case 0 {
                LlvmObjRender.putS(isObj ? "  store %al_obj " : "  store i64 ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, lhs)
                LlvmObjRender.putS(", ptr @__al_err_val\n  store i1 true, ptr @__al_err_flag\n", &out, &cur)
            }
            case 1 {
                LlvmObjRender.putS("  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(" = load i1, ptr @__al_err_flag\n", &out, &cur)
            }
            case 2 { LlvmObjRender.putS("  store i1 false, ptr @__al_err_flag\n", &out, &cur) }
            default {
                LlvmObjRender.putS("  ", &out, &cur)
                LlvmObjRender.putRegister(&out, &cur, dst)
                LlvmObjRender.putS(isObj ? " = load %al_obj, ptr @__al_err_val\n" : " = load i64, ptr @__al_err_val\n", &out, &cur)
            }
        }
    }
}

test "LlvmObjRender formats registers, types and objectZero/objectUndef IR cleanly" {
    var out = Span<u8>(stack: 128)
    var cur = Span<u32>(stack: 2)
    cur[0] = 0
    LlvmObjRender.putRegister(&out, &cur, 7)
    LlvmObjRender.putS(":", &out, &cur)
    LlvmObjRender.putTypeQuick(&out, &cur, LlvmTy.i64)
    expect(cur[0] == 7 && out[0] == 37 && out[1] == 118 && out[2] == 55 && out[4] == 105)
    cur[0] = 0
    LlvmObjRender.renderObjectOrError(LlvmOp.objectZero, LlvmTy.userObject, dst: 1, lhs: 0, rhs: 0, aux: 1, &out, &cur)
    expect(cur[0] > 20)
}
