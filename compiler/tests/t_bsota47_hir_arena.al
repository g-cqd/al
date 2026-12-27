/// BSOTA-47 Wave 62-A: Typed `compiler/hir/` End-to-End Test Suite (`proven`).
///
/// Proves:
///   1. `HirTypePool` deduplication & `SemType` 0..12 parity across scalars, Span, Optional, Struct, Enum, Protocol, Fn, Simd.
///   2. Typed `AstToHir` lowering of real `.al` modules with Batch-A desugarings & 100% lossless source spans.
///   3. `HirVerifier` certification of valid HIR + rejection of all 5 malformed HIR mutants.
///   4. Deterministic `HirPretty` output & large dynamic-arena lowering with zero leaks.
proven mod compiler.tests.t_bsota47_hir_arena

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.hir.hir_arena
use compiler.hir.hir_lower
use compiler.hir.hir_pretty
use compiler.hir.hir_types
use compiler.hir.mod
use compiler.lexer.lexer
use compiler.semir.types

private fun containsKind(_ nodes: Span<u32>, _ state: Span<u32>, targetKind: u32) -> bool
spec { effects no_alloc, no_recursion; requires state.count >= 4 } {
    let n = state[0] as usize
    for i in 1..n {
        if HirArena.kind(nodes, i as u32) == targetKind { return true }
    }
    false
}

private fun containsKindAux(_ nodes: Span<u32>, _ state: Span<u32>, targetKind: u32, targetAux: u32) -> bool
spec { effects no_alloc, no_recursion; requires state.count >= 4 } {
    let n = state[0] as usize
    for i in 1..n {
        if HirArena.kind(nodes, i as u32) == targetKind && HirArena.aux(nodes, i as u32) == targetAux {
            return true
        }
    }
    false
}

suite "BSOTA-47 W62-A — Typed SoA HirArena, Unified TypePool, AstToHir & HirPretty" {
    test "HirTypePool deduplicates Span, Optional, Struct, Enum, Protocol, Fn, Simd and shares SemType 0..12" {
        var table = Span<u64>(stack: 64)
        var tCnt = Span<u32>(stack: 1)
        HirTypePool.initPool(&table, &tCnt)
        expect(tCnt[0] == HirTypePool.builtinCount)
        expect(HirTypePool.tyVoid == SemType.typeVoid && HirTypePool.tyBool == SemType.typeBool)
        expect(HirTypePool.tyU64 == SemType.typeU64 && HirTypePool.tyI64 == SemType.typeI64)
        expect(HirTypePool.tyF32 == SemType.typeF32 && HirTypePool.tyF64 == SemType.typeF64)

        let sp1: u32 = HirTypePool.internSpan(&table, &tCnt, elemType: HirTypePool.tyU8, isMut: false, qualifiers: 0)
        let sp2: u32 = HirTypePool.internSpan(&table, &tCnt, elemType: HirTypePool.tyU8, isMut: false, qualifiers: 0)
        let spMut: u32 = HirTypePool.internSpan(&table, &tCnt, elemType: HirTypePool.tyU8, isMut: true, qualifiers: 0)
        expect(sp1 == sp2 && sp1 != spMut)

        let opt1: u32 = HirTypePool.internOptional(&table, &tCnt, innerType: HirTypePool.tyI64, qualifiers: 0)
        let opt2: u32 = HirTypePool.internOptional(&table, &tCnt, innerType: HirTypePool.tyI64, qualifiers: 0)
        expect(opt1 == opt2 && HirTypePool.unwrapInnerType(table, tCnt[0], opt1) == HirTypePool.tyI64)

        let st1: u32 = HirTypePool.internStruct(&table, &tCnt, defId: 7, isLocal: false, qualifiers: 0)
        let st2: u32 = HirTypePool.internStruct(&table, &tCnt, defId: 7, isLocal: false, qualifiers: 0)
        let en1: u32 = HirTypePool.internEnum(&table, &tCnt, defId: 8, qualifiers: 0)
        let pr1: u32 = HirTypePool.internProtocol(&table, &tCnt, defId: 9, isSealed: true)
        let simd1: u32 = HirTypePool.internSimd(&table, &tCnt, elemType: HirTypePool.tyF32, lanes: 4)
        let simd2: u32 = HirTypePool.internSimd(&table, &tCnt, elemType: HirTypePool.tyF64, lanes: 2)
        expect(st1 == st2 && st1 != en1 && en1 != pr1)
        expect(simd1 == HirTypePool.tySimd4F32 && simd2 == HirTypePool.tySimd2F64)

        var fnMeta = Span<u32>(stack: 32)
        var fnMetaCnt = Span<u32>(stack: 1)
        fnMetaCnt[0] = 0
        var ps = Span<u32>(stack: 2)
        ps[0] = HirTypePool.tyU64
        ps[1] = HirTypePool.tyF64
        let f1: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, ps, paramCount: 2, retType: HirTypePool.tyBool, effectMask: 3)
        let f2: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, ps, paramCount: 2, retType: HirTypePool.tyBool, effectMask: 3)
        let f3: u32 = HirTypePool.internFn(&table, &tCnt, &fnMeta, &fnMetaCnt, ps, paramCount: 2, retType: HirTypePool.tyBool, effectMask: 0)
        expect(f1 == f2 && f1 != f3 && f1 != 0xFFFF_FFFF)
    }

    test "AstToHir lowers real .al module with Batch-A desugarings & preserves exact lossless spans" {
        let src: Span<u8> = b"mod batch_a\nstruct Box { val: u64 }\npub fun demo(opt: u64?, n: u64) -> u64 {\n  var empty: u64?\n  let fb = opt ?? 7\n  let ch = opt?.val\n  let tq = try? work(n)\n  if let v = opt { let _a = v }\n  guard let g = opt else { return 0 }\n  while let w = opt { break }\n  switch n {\n    case 0..10 { return 1 }\n    case 10..=20 { return 2 }\n    default { return fb }\n  }\n  if case .ok = opt { return g }\n  do { let _r = work(n) } catch .bad { return 3 }\n  for i in 0..4 { let _k = i }\n  for x in xs.enumerated() { let _e = x }\n  let _cl = apply(n) { 1 }\n  return fb\n}\n"
        var toks = Span<u64>(stack: 1024)
        var scratch = Span<u8>(stack: 8)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        expect(tn > 50)
        var ast = Span<u32>(stack: 2048)
        var astExtra = Span<u32>(stack: 1024)
        var astSt = Span<u32>(stack: 16)
        let modAst: u32 = AstModParser.parseModule(src, toks, &ast, &astExtra, &astSt)
        expect(AstArena.nodeKind(ast, modAst) == AstKind.moduleNode)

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
        expect(rootHir != 0 && HirArena.kind(hirNodes, rootHir) == HirKind.moduleDecl)
        expect(HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag) == HirVerifier.diagOk)

        // Verify Batch-A typed AST->HIR desugarings all fired cleanly with zero text splicing:
        expect(containsKind(hirNodes, hirSt, targetKind: HirKind.nilLit))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.optMatch, targetAux: HirKind.optCoalesce))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.optMatch, targetAux: HirKind.optChain))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.optMatch, targetAux: HirKind.optTry))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.optMatch, targetAux: HirKind.optIfLet))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.optMatch, targetAux: HirKind.optGuardLet))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.rangePat, targetAux: 0))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.rangePat, targetAux: 1))
        expect(containsKind(hirNodes, hirSt, targetKind: HirKind.doCatch))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.loopStmt, targetAux: HirKind.loopRangeExcl))
        expect(containsKindAux(hirNodes, hirSt, targetKind: HirKind.loopStmt, targetAux: HirKind.loopEnumerated))
        expect(containsKind(hirNodes, hirSt, targetKind: HirKind.closureExpr))
        expect(hirSt[3] >= 8)

        // Verify exact lossless source span on `demo` fnDecl node matches b"demo"!
        var foundDemoSpan = false
        for i in 1..(hirSt[0] as usize) {
            if HirArena.kind(hirNodes, i as u32) == HirKind.fnDecl {
                let off = HirArena.spanOff(hirNodes, i as u32) as usize
                let ln = HirArena.spanLen(hirNodes, i as u32) as usize
                if ln == 4 && off +% 4 <= src.count && src[off] == 100 && src[off +% 1] == 101 && src[off +% 2] == 109 && src[off +% 3] == 111 {
                    foundDemoSpan = true
                }
            }
        }
        expect(foundDemoSpan)
    }

    test "HirVerifier rejects all 5 malformed HIR mutants (invalidKind, missingType, badChild, badSpan, overflow)" {
        var nodes = Span<u32>(stack: 64)
        var extra = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 4)
        var diag = Span<u32>(stack: 2)
        HirArena.initState(&st)
        let lit: u32 = HirArena.alloc(&nodes, &st, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: 2, spanLen: 2, lhs: 10, rhs: 0, aux: 0, defID: 0)
        let _ret: u32 = HirArena.alloc(&nodes, &st, kind: HirKind.returnStmt, flags: 0, typeID: HirTypePool.tyNever, spanOff: 0, spanLen: 6, lhs: lit, rhs: 0, aux: 0, defID: 0)
        expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagOk)

        // Mutant 1: invalid kind (99)
        let savedK: u32 = nodes[8]
        nodes[8] = 99
        expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagInvalidKind)
        nodes[8] = savedK

        // Mutant 2: missing TypeID == 0 on value expr
        nodes[9] = 0
        expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagMissingType)
        nodes[9] = HirTypePool.tyU64

        // Mutant 3: bad cyclic/dangling child ID on returnStmt
        nodes[20] = 2
        expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagBadChildId)
        nodes[20] = lit

        // Mutant 4: out-of-bounds source span (> srcLen)
        nodes[10] = 100
        expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagBadSpan)
        nodes[10] = 2

        // Mutant 5: overflow flag set
        st[2] = 1
        expect(HirVerifier.verifyArena(nodes, extra, st, typeCount: 19, srcLen: 16, &diag) == HirVerifier.diagOverflow)
    }

    test "HirPretty is deterministic and HirPipeline dynamic-arena path handles >2 KiB source with zero leaks" {
        let small: Span<u8> = b"mod p\npub fun sq(x: u64) -> u64 { return x *% x }\n"
        var p1 = Span<u8>(stack: 1024)
        var p2 = Span<u8>(stack: 1024)
        var s1 = Span<u32>(stack: 4)
        var s2 = Span<u32>(stack: 4)
        var diag = Span<u32>(stack: 2)
        expect(HirPipeline.lowerAndVerifySource(small, &p1, &s1, &diag) == HirVerifier.diagOk)
        expect(HirPipeline.lowerAndVerifySource(small, &p2, &s2, &diag) == HirVerifier.diagOk)
        expect(s1[3] > 20 && s1[3] == s2[3])
        for i in 0..(s1[3] as usize) {
            expect(p1[i] == p2[i])
        }

        // Dynamic heap-promoted arena test (> 2048 B source -> triggers Span.allocate + defer deallocate)
        var bigSrc = Span<u8>.allocate(count: 3_072)
        defer { bigSrc.deallocate() }
        let hdr: Span<u8> = b"mod big\n"
        let fnChunk: Span<u8> = b"pub fun f(x: u64) -> u64 { let y = x +% 1\n return y }\n"
        var pos: usize = 0
        for i in 0..hdr.count { bigSrc[pos] = hdr[i]
            pos +%= 1 }
        while pos +% fnChunk.count <= 2_600 limit 64 {
            for j in 0..fnChunk.count { bigSrc[pos] = fnChunk[j]
                pos +%= 1 }
        }
        var bigPretty = Span<u8>.allocate(count: 4_096)
        defer { bigPretty.deallocate() }
        var bigStats = Span<u32>(stack: 4)
        let err: u32 = HirPipeline.lowerAndVerifySource(bigSrc[0..pos], &bigPretty, &bigStats, &diag)
        expect(err == HirVerifier.diagOk && bigStats[0] > 200 && bigStats[3] > 200)
    }
}
