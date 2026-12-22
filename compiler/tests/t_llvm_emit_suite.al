/// Dedicated Pure Compiler Unit Test Suite for `llvm_obj`, `llvm_render_names`, `llvm_rt_hdr`, `llvm_bin` & `llvm_collections` (`proven`).
proven mod compiler.tests.t_llvm_emit_suite

use compiler.ast.parse_mod
use compiler.emit.llvm_bin
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_render_names
use compiler.emit.llvm_rt_hdr
use compiler.lexer.lexer
use compiler.sema.symbols

test "LlvmObjOps compoundOpcode, objectUndef/objectZero & LlvmRenderNames emit exact typed IR" {
    expect(LlvmObjOps.compoundOpcode(79).code == LlvmOp.add().code)
    expect(LlvmObjOps.compoundOpcode(92).code == LlvmOp.add().code)
    expect(LlvmObjOps.compoundOpcode(93).code == LlvmOp.sub().code)
    expect(LlvmObjOps.compoundOpcode(94).code == LlvmOp.mul().code)
    expect(LlvmObjOps.compoundOpcode(95).code == LlvmOp.shl().code)
    expect(LlvmObjOps.compoundOpcode(96).code == LlvmOp.lshr().code)

    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let z: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
    let u: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
    expect(z.ty.id == LlvmTy.userObject().id && u.ty.id == LlvmTy.userObject().id && bst[0] == 2)

    var out = Span<u8>(stack: 256)
    var cur = Span<u32>(stack: 2)
    LlvmRenderNames.putRegister(&out, &cur, 12)
    LlvmRenderNames.putS(" : ", &out, &cur)
    LlvmRenderNames.putType(&out, &cur, LlvmTy.i64())
    expect(cur[0] == 10 && out[0] == '%' && out[1] == 'v')

    var hdr = Span<u8>(stack: 8192)
    cur[0] = 0
    LlvmRtHeader.emit(&hdr, &cur)
    expect(cur[0] > 500)
    expect(LlvmCollections.arrayPrefixHash() != LlvmCollections.dictPrefixHash())
}

test "LlvmBinLower lowers a pure function module directly into binary IR words" {
    let src: Span<u8> = b"mod m\npub fun mix(_ a: u64, _ b: u64) -> u64 {\n    var x: u64 = a\n    x +%= b\n    x <<= 1\n    x\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    var syms = Span<u64>(stack: 256)
    var symSt = Span<u32>(stack: 4)
    SemaTable.preRegisterModuleTypes(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    var bin = Span<u64>(stack: 2048)
    var bcur = Span<u32>(stack: 16)
    let words: usize = LlvmBinEmit.emitModuleBinary(src, toks[0..tn], ast, extra, syms, symbolCount: sc, moduleRoot: root, &bin, &bcur)
    expect(st[3] == 0 && words > 10 && bcur[0] > 0)
}
