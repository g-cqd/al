/// Wave 54 P0 Regression Suite (`t858`):
/// 1. BSOTA-33 P0: Ban `let x: i64/f64/usize = "str"` in `proven mod` with exact `E0101` at the string literal token;
/// 2. BSOTA-33 P0: Record exact `E0301` (`subKind = 301`) at the offending unbound identifier token (`unknownCall`);
/// 3. BSOTA-34 ATT-02: `@export("wit") pub fun witAdd` exports symbol `witAdd` (NOT literal `wit`), and comments/strings don't trigger `FfiExportSynth`;
/// 4. BSOTA-34 ATT-05: `@export("C") ... throws(E)` emits inline same-line error (0 added newlines, no past-EOF ghost) & `BindgenEmit` never emits `void checkedDiv(...)`!
mod compiler.tests.t_p0_types_and_export_fixes

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al1_driver
use compiler.emit.bindgen_emit
use compiler.emit.bindgen_lex
use compiler.emit.ffi_export_synth
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.ownership_stmts

fun checkOne(_ src: Span<u8>, repOut: inout Span<u32>, toksOut: inout Span<u64>) -> u32 {
    var scratch = Span<u8>(stack: 32)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 16)
    let tn: usize = lexTokenize(src, &toksOut, &scratch)
    let root: u32 = AstModParser.parseModule(src, toksOut[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 99 }
    var syms = Span<u64>(stack: 512)
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toksOut[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for i in 0..12 { repOut[i] = 0 }
    driverCheckModule(src, toksOut[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &repOut)
}

fun countLines(_ buf: Span<u8>, len: usize) -> usize {
    var n: usize = 0
    for i in 0..len { if buf[i] == '\n' { n +%= 1 } }
    n
}

suite "Wave 54 P0: Type-Safety Hole, E0301 Unbound Span, ATT-02 @export(wit), & ATT-05 throws" {
    test "BSOTA-33 P0: proven mod rejects let i64/f64/usize = string literal with exact E0101 at string token" {
        var rep = Span<u32>(stack: 12)
        var toks = Span<u64>(stack: 256)
        let badI64: Span<u8> = b"proven mod m1\npub fun f() -> i64 {\n    let x: i64 = \"wrong\"\n    x\n}\n"
        expect(checkOne(badI64, &rep, &toks) > 0 && rep[9] == 101 && tokenKind(toks[rep[8] as usize]) == 29)
        let badF64: Span<u8> = b"proven mod m2\npub fun g() -> f64 {\n    let y: f64 = \"nope\"\n    y\n}\n"
        expect(checkOne(badF64, &rep, &toks) > 0 && rep[9] == 101 && tokenKind(toks[rep[8] as usize]) == 29)
        let badUsize: Span<u8> = b"proven mod m3\npub fun h() -> usize {\n    let n: usize = \"abc\"\n    n\n}\n"
        expect(checkOne(badUsize, &rep, &toks) > 0 && rep[9] == 101 && tokenKind(toks[rep[8] as usize]) == 29)
        let okStr: Span<u8> = b"proven mod m4\npub fun ok() -> Str {\n    let s: Str = \"valid\"\n    s\n}\n"
        expect(checkOne(okStr, &rep, &toks) == 0)
    }

    test "BSOTA-33 P0: unbound identifier records exact E0301 (subKind=301) at offending identifier token" {
        var rep = Span<u32>(stack: 12)
        var toks = Span<u64>(stack: 256)
        let src: Span<u8> = b"proven mod m_ub\npub fun caller() -> i64 {\n    unknownCall()\n}\n"
        expect(checkOne(src, &rep, &toks) > 0 && rep[9] == 301)
        expect(AstArena.tokenMatches(src, toks[rep[8] as usize], b"unknownCall"))

        // Verify OwnershipStmts.checkFunctionWithRep directly pinpoints unbound non-call ident too!
        let src2: Span<u8> = b"proven mod m_ub2\npub fun f() -> i64 {\n    let a: i64 = missingVar +% 1\n    a\n}\n"
        var scratch = Span<u8>(stack: 32)
        var ast = Span<u32>(stack: 256)
        var extra = Span<u32>(stack: 256)
        var st = Span<u32>(stack: 16)
        let tn: usize = lexTokenize(src2, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(src2, toks[0..tn], &ast, &extra, &st)
        var syms = Span<u64>(stack: 256)
        var symSt = Span<u32>(stack: 4)
        let sc: u32 = SemaTable.indexModule(src2, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var rep2 = Span<u32>(stack: 12)
        let fnNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
        expect(OwnershipStmts.checkFunctionWithRep(src2, toks[0..tn], ast, extra, syms, symbolCount: sc, functionNode: fnNode, ownerToken: 0xFFFF_FFFF, &rep2) > 0)
        expect(rep2[9] == 301 && AstArena.tokenMatches(src2, toks[rep2[8] as usize], b"missingVar"))
    }

    test "BSOTA-34 ATT-02: @export(\"wit\") exports function name (not \"wit\") & skips comments/strings" {
        let src: Span<u8> = b"proven mod wit_demo\n// @export(\"ignored_comment\")\n@export(\"wit\")\npub fun witAdd(_ a: i32, _ b: i32) -> i32 { a +% b }\n@export(\"wit\")\npub fun witMul(_ a: f64, _ b: f64) -> f64 { a * b }\n"
        var expanded = Span<u8>(stack: 4096)
        let eLen: usize = FfiExportSynth.expandSource(src, &expanded)
        expect(eLen > 0 && !BindgenLex.containsBytes(expanded, len: eLen, b"pub fun wit("))
        expect(BindgenLex.containsBytes(expanded, len: eLen, b"pub fun witAdd(") && BindgenLex.containsBytes(expanded, len: eLen, b"pub fun witMul("))
        expect(BindgenLex.containsBytes(expanded, len: eLen, b"// @export(\"ignored_comment\")"))

        var cHdr = Span<u8>(stack: 4096)
        var cPos = Span<usize>(stack: 1)
        let bound: u32 = BindgenEmit.emitCHeader(src, &cHdr, &cPos)
        expect(bound == 2 && BindgenLex.containsBytes(cHdr, len: cPos[0], b"int32_t witAdd(") && BindgenLex.containsBytes(cHdr, len: cPos[0], b"double witMul("))
        expect(!BindgenLex.containsBytes(cHdr, len: cPos[0], b" wit("))

        let cmtOnly: Span<u8> = b"proven mod cmt_only\n// @export(\"nope\")\npub fun main() -> i32 {\n    let s: Str = \"@export(\\\"nope\\\")\"\n    0\n}\n"
        expect(!FfiExportSynth.containsExportAttr(cmtOnly, off: 0, len: cmtOnly.count))
    }

    test "BSOTA-34 ATT-05: @export(\"C\") throws emits inline same-line error (0 line drift) & bindgen never emits void" {
        let src: Span<u8> = b"proven mod err_demo\n@export(\"C\")\npub fun checkedDiv(_ a: i64, _ b: i64) throws(i32) -> i64 { a }\n"
        var expanded = Span<u8>(stack: 4096)
        let eLen: usize = FfiExportSynth.expandSource(src, &expanded)
        expect(eLen > 0 && BindgenLex.containsBytes(expanded, len: eLen, b"FFI-C8: @export(C) cannot declare throws"))
        expect(countLines(expanded, len: eLen) == countLines(src, len: src.count))

        var cHdr = Span<u8>(stack: 4096)
        var cPos = Span<usize>(stack: 1)
        let bound: u32 = BindgenEmit.emitCHeader(src, &cHdr, &cPos)
        expect(bound == 0 && !BindgenLex.containsBytes(cHdr, len: cPos[0], b"void checkedDiv("))
        expect(BindgenLex.containsBytes(cHdr, len: cPos[0], b"ERROR(FFI-C8)"))
    }
}
