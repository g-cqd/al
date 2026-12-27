/// Direct Unit & IR-Invariant Coverage Suite for `compiler/emit/` Support Emitters (`BSOTA-47 W62-D`, `t932`).
///
/// Directly imports & verifies 6 previously zero-direct-test `compiler/emit/` modules:
/// - `compiler.emit.c11_raii` (`C11Raii`)
/// - `compiler.emit.codable_synth_json` (`CodableSynthJson`, `CodableEmitCtx`)
/// - `compiler.emit.codable_synth_wire` (`CodableSynthWire`)
/// - `compiler.emit.llvm_obj_render` (`LlvmObjRender`)
/// - `compiler.emit.llvm_str_ops` (`LlvmStrOps`)
/// - `compiler.emit.llvm_text_opt` (`LlvmTextOpt`)
proven mod al.compiler.tests.t_emit_zero_gap_coverage

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.c11_raii
use compiler.emit.codable_synth_json
use compiler.emit.codable_synth_wire
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_text_opt
use compiler.lexer.lexer

private fun hasSubstr(_ buf: Span<u8>, len: usize, _ pat: Span<u8>) -> bool
spec { effects no_alloc, no_recursion; requires len <= buf.count } {
    if pat.count == 0 || len < pat.count { return false }
    let lim: usize = len -% pat.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..pat.count {
            if buf[i +% j] != pat[j] { ok = false
                break }
        }
        if ok { return true }
    }
    false
}

test "C11Raii tracks scopes, watermarks, defers, span frees & assignment opcodes cleanly" {
    var cur = Span<u32>(stack: 64)
    var out = Span<u8>(stack: 256)
    C11Raii.resetScope(&cur, retTypeNode: 0)
    expect(C11Raii.mark(cur) == 0 && !C11Raii.hasActive(cur, from: 0, to: 0))

    let src: Span<u8> = b"mod m\npub fun f() { var buf = Span<u8>(heap: 16) }\n"
    var toks = Span<u64>(heap: 64)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(heap: 256)
    var extra = Span<u32>(heap: 128)
    var st = Span<u32>(stack: 8)
    let _r: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0)

    // Record RAII span + defer + watermark push/pop
    C11Raii.record(nt: 7, &cur)
    expect(C11Raii.mark(cur) == 1 && C11Raii.hasActive(cur, from: 0, to: 1))
    let wm: u32 = C11Raii.pushWatermark(slot: 58, &cur)
    C11Raii.recordDefer(blk: 3, onErr: true, &cur)
    expect(C11Raii.mark(cur) == 2 && C11Raii.needsScopeExitCleanup(cur, raiiMark: 0, tailReturn: false, lastKind: 0))
    expect(!C11Raii.needsScopeExitCleanup(cur, raiiMark: 0, tailReturn: false, lastKind: AstKind.returnStatement))
    C11Raii.popWatermark(slot: 58, prev: wm, &cur)

    // Emit helpers: dealloc prefix, clear err flag, assign opcodes, error jump
    C11Raii.emitDeallocPrefix(isIdent: true, &out, &cur)
    C11Raii.emitDeallocPrefix(isIdent: false, &out, &cur)
    C11Raii.emitClearErrFlag(&out, &cur)
    C11Raii.emitAssignOpcode(47, &out, &cur)
    C11Raii.emitAssignOpcode(79, &out, &cur)
    C11Raii.emitAssignOpcode(95, &out, &cur)
    cur[30] = 4
    C11Raii.emitErrorJumpOrReturn(src, toks[0..tn], ast, inCatch: true, &out, &cur)
    let n = cur[0] as usize
    expect(hasSubstr(out, len: n, b"AL_FREE_SPAN(") && hasSubstr(out, len: n, b"HeapBuf__free("))
    expect(hasSubstr(out, len: n, b"_al_err_flag = 0;") && hasSubstr(out, len: n, b"goto _al_c4;"))
}

test "CodableSynthJson & CodableSynthWire emit JSON, Protobuf, TOML & YAML codecs cleanly" {
    expect(CodableSynthJson.isSignedKind(2) && CodableSynthJson.isSignedKind(11) && !CodableSynthJson.isSignedKind(6))
    expect(CodableSynthJson.isUnsignedKind(6) && CodableSynthJson.isUnsignedKind(10) && !CodableSynthJson.isUnsignedKind(2))
    expect(CodableSynthJson.isFloatKind(12) && CodableSynthJson.isFloatKind(13) && !CodableSynthJson.isFloatKind(5))

    let src: Span<u8> = b"mod m\npub struct Item: Codable {\n    pub let id: i64\n    pub let score: f64\n}\n"
    var toks = Span<u64>(heap: 64)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(heap: 512)
    var extra = Span<u32>(heap: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0)
    let sNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
    let mOff = AstArena.nodeA(ast, sNode) as usize
    var fNodes = Span<u32>(stack: 4)
    var fKinds = Span<u32>(stack: 4)
    var fNums = Span<u32>(stack: 4)
    fNodes[0] = extra[mOff]
    fNodes[1] = extra[mOff +% 1]
    fKinds[0] = 5
    fKinds[1] = 13
    fNums[0] = 1
    fNums[1] = 2

    let sTok: u64 = toks[AstArena.nodeToken(ast, sNode) as usize]
    let ctxJson = CodableEmitCtx(structTok: sTok, fCount: 2, reqMask: 3, flags: 3)
    var out = Span<u8>(heap: 16_384)
    var pos = Span<usize>(stack: 1)
    CodableSynthJson.emitFastEncode(src, toks[0..tn], ast, fNodes, fKinds, ctx: CodableEmitCtx(structTok: sTok, fCount: 2, reqMask: 3, flags: 0), &out, &pos)
    CodableSynthJson.emitDecode(src, toks[0..tn], ast, fNodes, fKinds, ctx: ctxJson, &out, &pos)
    expect(hasSubstr(out, len: pos[0], b"encodeJsonBytes") && hasSubstr(out, len: pos[0], b"decodeJson"))

    pos[0] = 0
    let ctxWire = CodableEmitCtx(structTok: sTok, fCount: 2, reqMask: 3, flags: 7)
    CodableSynthWire.emitProtoEncode(src, toks[0..tn], ast, fNodes, fNums, fKinds, fCount: 2, &out, &pos)
    CodableSynthWire.emitProtoDecode(src, toks[0..tn], ast, fNodes, fNums, fKinds, ctx: CodableEmitCtx(structTok: sTok, fCount: 2, reqMask: 3, flags: 0), &out, &pos)
    CodableSynthWire.emitToml(src, toks[0..tn], ast, fNodes, fKinds, ctx: ctxWire, &out, &pos)
    CodableSynthWire.emitYaml(src, toks[0..tn], ast, fNodes, fKinds, ctx: ctxWire, &out, &pos)
    expect(hasSubstr(out, len: pos[0], b"encodeProto") && hasSubstr(out, len: pos[0], b"decodeProto"))
    expect(hasSubstr(out, len: pos[0], b"encodeToml") && hasSubstr(out, len: pos[0], b"decodeYaml"))
}

test "LlvmObjRender, LlvmStrOps & LlvmTextOpt lower span types, SSO interp, typed ?? & CStr->Span cleanly" {
    let elemSrc: Span<u8> = b"u64 i64 u32 i32 u8 f32 f64"
    var eToks = Span<u64>(heap: 16)
    var scratch = Span<u8>(stack: 16)
    let etn: usize = lexTokenize(elemSrc, &eToks, &scratch)
    expect(etn >= 7)
    expect(LlvmObjRender.isSpan64Elem(elemSrc, eToks[0]) && LlvmObjRender.isSpan64Elem(elemSrc, eToks[1]))
    expect(LlvmObjRender.isSpan32Elem(elemSrc, eToks[2]) && LlvmObjRender.isSpan32Elem(elemSrc, eToks[3]))
    expect(LlvmObjRender.spanCtorTypeId(elemSrc, eToks[0..etn], etok: 0) == LlvmTy.spanU64.id)
    expect(LlvmObjRender.spanCtorTypeId(elemSrc, eToks[0..etn], etok: 2) == LlvmTy.spanU32.id)
    expect(LlvmObjRender.spanCtorTypeId(elemSrc, eToks[0..etn], etok: 4) == LlvmTy.spanU8.id)
    expect(LlvmObjRender.spanCtorTypeId(elemSrc, eToks[0..etn], etok: 5) == 23 && LlvmObjRender.spanCtorTypeId(elemSrc, eToks[0..etn], etok: 6) == 24)

    // LlvmStrOps predicates, compiler-builtin struct check, and SSO+heap interpolation emitter
    let sSrc: Span<u8> = b"Substring LlvmVal LlvmTy LlvmOp Other"
    var sToks = Span<u64>(heap: 16)
    let stn: usize = lexTokenize(sSrc, &sToks, &scratch)
    expect(stn >= 5 && LlvmStrOps.isSubstringToken(sSrc, sToks[0..stn], tok: 0))
    expect(!LlvmStrOps.isSubstringToken(sSrc, sToks[0..stn], tok: 4))
    expect(LlvmStrOps.isCompilerBuiltinStruct(sSrc, sToks[1]) == 2 && LlvmStrOps.isCompilerBuiltinStruct(sSrc, sToks[2]) == 10)
    expect(LlvmStrOps.isCompilerBuiltinStruct(sSrc, sToks[3]) == 11 && LlvmStrOps.isCompilerBuiltinStruct(sSrc, sToks[4]) == 0)
    expect(LlvmStrOps.stringLiteralInitSynthTok() != 0 && LlvmStrOps.stringLiteralInitHash(1) != 0)

    var ir = Span<u64>(heap: 512)
    var bst = Span<u32>(stack: 256)
    var cpool = Span<u32>(stack: 64)
    LlvmBuilder.initialize(&bst)
    let acc0: LlvmVal = LlvmStrOps.interpNew(&ir, &bst, &cpool)
    let objV: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
    let acc1: LlvmVal = LlvmStrOps.interpAppendVal(acc: acc0, v: objV, &ir, &bst, &cpool)
    expect(acc1.ty.id == LlvmTy.spanU8.id && bst[0] > 8)

    // LlvmTextOpt: typed nil-coalescing `??`, `CStr -> Span<u8>`, `String -> Span<u8>`, and `try?` optional wrapping
    var meta = Span<u32>(stack: 4)
    let optLhs: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
    let someW1: LlvmVal = LlvmTextOpt.beginNilCoalesceTyped(lhs: optLhs, &ir, &bst, &meta)
    let rhsI64: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 42)
    let coalRes: LlvmVal = LlvmTextOpt.endNilCoalesceTyped(someRaw: someW1, rhsRaw: rhsI64, meta, &ir, &bst)
    expect(coalRes.ty.id == LlvmTy.i64.id)

    let strPtr: LlvmVal = LlvmObjOps.stringSpanConst(&ir, &bst, stringToken: 0, stringIdentifier: 0, count: 5)
    let cSpan: LlvmVal = LlvmTextOpt.emitCStrToSpan(LlvmBuilder.spanPointer(&ir, &bst, strPtr), &ir, &bst)
    let sSpan: LlvmVal = LlvmTextOpt.emitStringObjToSpan(objV, &ir, &bst)
    let optTry: LlvmVal = LlvmTextOpt.emitTryOptional(rhsI64, &ir, &bst)
    expect(cSpan.ty.id == LlvmTy.spanU8.id && sSpan.ty.id == LlvmTy.spanU8.id && optTry.ty.id == LlvmTy.userObject.id)
}
