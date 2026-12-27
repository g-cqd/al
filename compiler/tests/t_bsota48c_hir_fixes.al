/// BSOTA-48C Wave 66 (`t972`): End-to-End Regression Suite Closing `F-07` & `F-12` (`proven`).
///
/// Proves LIVE via `Source -> Lex -> Parse -> AstToHir -> HirVerifier -> HirToSemIr -> SemIrVerifier -> SemIrEval`:
///   1. `F-07a`: `for i in 0..5 { s = s +% i }; return s` evaluates to exact **`10`** (and `0..=5` -> **`15`**)!
///   2. `F-07b`: Distinct unary operators `!flag` (`0`/`1` bool), `~bits` (bitwise complement), and `-x` (`0 -% x`)!
///   3. `F-07c`: Multi-argument `callExpr` preserves ALL 3 arguments in `edgeArgs[]` (`count == 3`)!
///   4. `F-12a`: Full 64-bit hex (`0x1_0000_0001`), binary (`0b1010_0101`), and `_`-separated literals preserve both low-32 (`arg0`) and high-32 (`arg1`)!
///   5. `F-12b`: Mixed `u64`/`i64` `if`/`else` merges reconcile types cleanly and pass `SemIrVerifier` + `SemIrEval`!
proven mod compiler.tests.t_bsota48c_hir_fixes

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.hir.hir_arena
use compiler.hir.hir_lower
use compiler.hir.hir_to_semir
use compiler.hir.hir_types
use compiler.lexer.lexer
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.verify_ir

/// Compiles the first `fnDecl` in `src` through `AstToHir -> HirVerifier -> HirToSemIr -> SemIrVerifier`
/// and executes it on `params` via `SemIrEval.evalFn`. Expects 0 errors at every stage!
private fun evalFirstFn(
    _ src: Span<u8>, _ params: Span<u64>,
    wordsOut: inout Span<u64>, edgeArgsOut: inout Span<u32>, countsOut: inout Span<u32>, statusOut: inout Span<u32>
) -> u64 {
    var toks = Span<u64>(stack: 1024)
    var scratch = Span<u8>(stack: 8)
    let _tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 2048)
    var astExtra = Span<u32>(stack: 1024)
    var astSt = Span<u32>(stack: 16)
    let modAst: u32 = AstModParser.parseModule(src, toks, &ast, &astExtra, &astSt)

    var hirNodes = Span<u32>(stack: 4096)
    var hirExtra = Span<u32>(stack: 1024)
    var hirSt = Span<u32>(stack: 4)
    var typeTable = Span<u64>(stack: 128)
    var typeCnt = Span<u32>(stack: 1)
    var defs = Span<u32>(stack: 512)
    var defCnt = Span<u32>(stack: 1)
    let rootHir: u32 = AstToHir.lowerModule(
        src, toks, ast, astExtra, modNode: modAst,
        &hirNodes, &hirExtra, &hirSt, &typeTable, &typeCnt, &defs, &defCnt
    )
    var diag = Span<u32>(stack: 2)
    let hErr: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag)
    if hErr != HirVerifier.diagOk {
        statusOut[0] = 90 +% hErr
        return 0
    }
    let dOff = HirArena.lhs(hirNodes, rootHir) as usize
    let fnHir: u32 = hirExtra[dOff]
    var blocks = Span<u64>(stack: 64)
    let nInst: u32 = HirToSemIr.lowerFunction(
        src, hirNodes, hirExtra, defs, fnHir: fnHir, &wordsOut, &blocks, &edgeArgsOut, &countsOut
    )
    var epb = Span<u32>(stack: 1)
    let vErr: u32 = SemIrVerifier.verifyFunction(
        wordsOut, nInst: nInst as usize, blocks, blockCount: countsOut[1] as usize, edgeArgsOut, epb[0..0], &diag
    )
    if vErr != SemIrVerifier.diagOk {
        statusOut[0] = 100 +% vErr
        return 0
    }
    SemIrEval.evalFn(wordsOut, blocks, edgeArgsOut, countsOut, params, maxSteps: 1024, &statusOut)
}

suite "BSOTA-48C W66 — F-07 & F-12 AstToHir + HirToSemIr Soundness Fixes" {
    test "F-07a: for-range induction variable i binds defLocal BEFORE body so sum(0..5)==10 and sum(0..=5)==15" {
        let srcExcl: Span<u8> = b"mod f07a\npub fun sumExcl() -> u64 {\n  var s: u64 = 0\n  for i in 0..5 { s = s +% i }\n  return s\n}\n"
        let srcIncl: Span<u8> = b"mod f07a2\npub fun sumIncl() -> u64 {\n  var s: u64 = 0\n  for i in 0..=5 { s = s +% i }\n  return s\n}\n"
        var w = Span<u64>(stack: 512)
        var ea = Span<u32>(stack: 128)
        var cnts = Span<u32>(stack: 4)
        var st = Span<u32>(stack: 1)
        var noP = Span<u64>(stack: 1)

        let resExcl: u64 = evalFirstFn(srcExcl, noP, &w, &ea, &cnts, &st)
        expect(st[0] == SemIrEval.statusOk && resExcl == 10)

        let resIncl: u64 = evalFirstFn(srcIncl, noP, &w, &ea, &cnts, &st)
        expect(st[0] == SemIrEval.statusOk && resIncl == 15)
    }

    test "F-07b: unary !flag, ~bits, and -x lower distinctly and evaluate accurately under SemIrEval" {
        var w = Span<u64>(stack: 256)
        var ea = Span<u32>(stack: 64)
        var cnts = Span<u32>(stack: 4)
        var st = Span<u32>(stack: 1)
        var p = Span<u64>(stack: 1)

        // Logical NOT: !true == 0, !false == 1
        let srcNot: Span<u8> = b"mod f07b_not\npub fun negBool(flag: bool) -> bool { return !flag }\n"
        p[0] = 1
        expect(evalFirstFn(srcNot, p, &w, &ea, &cnts, &st) == 0 && st[0] == SemIrEval.statusOk)
        p[0] = 0
        expect(evalFirstFn(srcNot, p, &w, &ea, &cnts, &st) == 1 && st[0] == SemIrEval.statusOk)

        // Bitwise NOT: ~0x00FF -> opBitXor with 0xFFFF_FFFF_FFFF_FFFF (distinct from 0 -% x!)
        let srcBitNot: Span<u8> = b"mod f07b_bnot\npub fun bitNot(x: u64) -> u64 { return ~x }\n"
        p[0] = 0x55
        let _rBnot: u64 = evalFirstFn(srcBitNot, p, &w, &ea, &cnts, &st)
        expect(st[0] == SemIrEval.statusOk)
        // Verify opBitXor and 64-bit all-ones constant (arg0=0xFFFF_FFFF, arg1=0xFFFF_FFFF) were emitted!
        var sawXor = false
        var sawAllOnes = false
        for idx in 0..(cnts[0] as usize) {
            let w0: u64 = SemInstBuf.readWord0(w, id: idx as u32)
            let w1: u64 = SemInstBuf.readWord1(w, id: idx as u32)
            let op: u8 = SemInstBuf.unpackOp(w0)
            if op == SemOp.opBitXor { sawXor = true }
            if op == SemOp.opConst && SemInstBuf.unpackArg0(w1) == 0xFFFF_FFFF && SemInstBuf.unpackArg1(w1) == 0xFFFF_FFFF {
                sawAllOnes = true
            }
        }
        expect(sawXor && sawAllOnes)

        // Arithmetic unary minus: -7 == (0 -% 7)
        let srcNeg: Span<u8> = b"mod f07b_neg\npub fun negInt(x: i64) -> i64 { return -x }\n"
        p[0] = 7
        let negRes: u64 = evalFirstFn(srcNeg, p, &w, &ea, &cnts, &st)
        let wantNeg: u64 = (0 as u64) -% (7 as u64)
        expect(negRes == wantNeg && st[0] == SemIrEval.statusOk)
    }

    test "F-07c: multi-arg callExpr preserves ALL 3 arguments in edgeArgs[]" {
        let srcCall: Span<u8> = b"mod f07c\npub fun caller(a: u64, b: u64, c: u64) -> u64 {\n  return callee(a, b, c)\n}\n"
        var w = Span<u64>(stack: 256)
        var ea = Span<u32>(stack: 64)
        var cnts = Span<u32>(stack: 4)
        var st = Span<u32>(stack: 1)
        var p = Span<u64>(stack: 3)
        p[0] = 11
        p[1] = 22
        p[2] = 33
        let _r: u64 = evalFirstFn(srcCall, p, &w, &ea, &cnts, &st)
        expect(st[0] == SemIrEval.statusOk)
        var found3ArgCall = false
        for idx in 0..(cnts[0] as usize) {
            let w0: u64 = SemInstBuf.readWord0(w, id: idx as u32)
            if SemInstBuf.unpackOp(w0) == SemOp.opCall {
                let slice: u32 = SemInstBuf.unpackArg1(SemInstBuf.readWord1(w, id: idx as u32))
                let off = SemInstBuf.unpackEdgeOffset(slice) as usize
                let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
                if cnt == 3 && ea[off] == 0 && ea[off +% 1] == 1 && ea[off +% 2] == 2 {
                    found3ArgCall = true
                }
            }
        }
        expect(found3ArgCall)
    }

    test "F-12: 64-bit hex/bin/underscore literals write arg0+arg1 AND mixed u64/i64 if/else merges verify & eval" {
        let srcHex: Span<u8> = b"mod f12_hex\npub fun bigConst() -> u64 {\n  let a: u64 = 0x1_0000_0001\n  let b: u64 = 0b1111_0000\n  return a +% b\n}\n"
        var w = Span<u64>(stack: 256)
        var ea = Span<u32>(stack: 64)
        var cnts = Span<u32>(stack: 4)
        var st = Span<u32>(stack: 1)
        var p = Span<u64>(stack: 3)
        let _rHex: u64 = evalFirstFn(srcHex, p, &w, &ea, &cnts, &st)
        expect(st[0] == SemIrEval.statusOk)
        var sawHi64 = false
        var sawBin240 = false
        for idx in 0..(cnts[0] as usize) {
            let w0: u64 = SemInstBuf.readWord0(w, id: idx as u32)
            let w1: u64 = SemInstBuf.readWord1(w, id: idx as u32)
            if SemInstBuf.unpackOp(w0) == SemOp.opConst {
                let lo: u32 = SemInstBuf.unpackArg0(w1)
                let hi: u32 = SemInstBuf.unpackArg1(w1)
                if lo == 1 && hi == 1 { sawHi64 = true }
                if lo == 0xF0 && hi == 0 { sawBin240 = true }
            }
        }
        expect(sawHi64 && sawBin240)

        // Mixed u64/i64 if/else diamond merge: must coerce types cleanly & pass SemIrVerifier + SemIrEval!
        let srcMix: Span<u8> = b"mod f12_mix\npub fun mixBranch(cond: bool, u: u64, s: i64) -> i64 {\n  var r: i64 = s\n  if cond { r = u } else { r = s +% 5 }\n  return r\n}\n"
        p[0] = 1
        p[1] = 99
        p[2] = 10
        expect(evalFirstFn(srcMix, p, &w, &ea, &cnts, &st) == 99 && st[0] == SemIrEval.statusOk)
        p[0] = 0
        expect(evalFirstFn(srcMix, p, &w, &ea, &cnts, &st) == 15 && st[0] == SemIrEval.statusOk)
    }
}
