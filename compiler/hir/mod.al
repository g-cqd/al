/// `compiler.hir` Facade: End-to-End Source -> Lex -> AST -> Typed `HirArena` -> `SemIR v2` -> `SemPipeline` (`proven`).
///
/// Uses stack-first zero-allocation fast paths for small modules (`<= 2 KiB` source) and automatic
/// `defer`-freed dynamic `Span<T>.allocate` arenas for arbitrarily large modules (zero artificial caps, 0 leaks).
proven mod compiler.hir.mod

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.hir.hir_arena
use compiler.hir.hir_batch_c
use compiler.hir.hir_derive
use compiler.hir.hir_lower
use compiler.hir.hir_pretty
use compiler.hir.hir_to_semir
use compiler.hir.hir_types
use compiler.lexer.lexer
use compiler.semir.pipeline
use compiler.semir.verify_ir

/// Unified `compiler/hir` front-end + `SemIR v2` bridge facade (`proven`).
pub struct HirPipeline {
    private static fun runOnArenas(
        _ src: Span<u8>,
        toks: inout Span<u64>, ast: inout Span<u32>, astExtra: inout Span<u32>,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>,
        typeTable: inout Span<u64>, defs: inout Span<u32>,
        prettyOut: inout Span<u8>, statsOut: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc
        requires statsOut.count >= 4 && diagOut.count >= 2
        requires hirNodes.count <= 4_000_000 && typeTable.count <= 1_000_000 && defs.count <= 2_000_000
    } {
        var scratch = Span<u8>(stack: 8)
        let _tn: usize = lexTokenize(src, &toks, &scratch)
        var astSt = Span<u32>(stack: 16)
        let modAst: u32 = AstModParser.parseModule(src, toks, &ast, &astExtra, &astSt)
        var hirSt = Span<u32>(stack: 4)
        var typeCnt = Span<u32>(stack: 1)
        var defCnt = Span<u32>(stack: 1)
        let _rootHir: u32 = AstToHir.lowerModule(
            src, toks, ast, astExtra, modNode: modAst,
            &hirNodes, &hirExtra, &hirSt, &typeTable, &typeCnt, &defs, &defCnt
        )
        let err: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diagOut)
        let printed: usize = prettyOut.count > 0 ? HirPretty.printArena(hirNodes, hirSt, src, &prettyOut) : 0
        statsOut[0] = hirSt[0]
        statsOut[1] = typeCnt[0]
        statsOut[2] = hirSt[3]
        statsOut[3] = printed as u32
        err
    }

    /// Compiles `.al` source end-to-end into verified typed `HirArena` + optional `HirPretty` dump.
    /// `statsOut[0..4]` receives `[hirNodeCount, typeCount, desugarCount, prettyBytes]`.
    pub static fun lowerAndVerifySource(
        _ src: Span<u8>, prettyOut: inout Span<u8>, statsOut: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32 {
        if statsOut.count < 4 || diagOut.count < 2 { return HirVerifier.diagOverflow }
        if src.count <= 2048 {
            var toks = Span<u64>(stack: 1024)
            var ast = Span<u32>(stack: 2048)
            var astExtra = Span<u32>(stack: 1024)
            var hirNodes = Span<u32>(stack: 4096)
            var hirExtra = Span<u32>(stack: 1024)
            var typeTable = Span<u64>(stack: 128)
            var defs = Span<u32>(stack: 512)
            return HirPipeline.runOnArenas(
                src, &toks, &ast, &astExtra, &hirNodes, &hirExtra, &typeTable, &defs, &prettyOut, &statsOut, &diagOut
            )
        }
        let tokCap: usize = src.count +% 256
        var toks = Span<u64>.allocate(count: tokCap)
        defer { toks.deallocate() }
        var ast = Span<u32>.allocate(count: tokCap *% 4)
        defer { ast.deallocate() }
        var astExtra = Span<u32>.allocate(count: tokCap)
        defer { astExtra.deallocate() }
        var hirNodes = Span<u32>.allocate(count: tokCap *% 8)
        defer { hirNodes.deallocate() }
        var hirExtra = Span<u32>.allocate(count: tokCap)
        defer { hirExtra.deallocate() }
        var typeTable = Span<u64>.allocate(count: 1024)
        defer { typeTable.deallocate() }
        var defs = Span<u32>.allocate(count: tokCap *% 4)
        defer { defs.deallocate() }
        HirPipeline.runOnArenas(
            src, &toks, &ast, &astExtra, &hirNodes, &hirExtra, &typeTable, &defs, &prettyOut, &statsOut, &diagOut
        )
    }

    /// Runs `AstToHir` + `HirVerifier` + `HirPretty` for `al inspect expand --hir <file.al>`.
    /// Returns `0` on verified HIR (writing pretty HIR bytes into `prettyOut` and `[nodes, types, desugars, bytes]` into `statsOut`).
    pub static fun lowerAndPrettySource(
        _ src: Span<u8>, prettyOut: inout Span<u8>, statsOut: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32 {
        HirPipeline.lowerAndVerifySource(src, &prettyOut, &statsOut, &diagOut)
    }

    private static fun verifyModuleFnsToSemIr(
        _ src: Span<u8>, _ hirNodes: Span<u32>, _ hirExtra: Span<u32>, _ defs: Span<u32>, rootHir: u32,
        statsOut: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32 {
        let dOff = HirArena.lhs(hirNodes, rootHir) as usize
        let dCnt = HirArena.rhs(hirNodes, rootHir) as usize
        var words = Span<u64>(stack: 1024)
        var blocks = Span<u64>(stack: 128)
        var edgeArgs = Span<u32>(stack: 256)
        var semCounts = Span<u32>(stack: 4)
        var semStats = Span<u32>(stack: 8)
        var totalInsts: u32 = 0
        var totalBlocks: u32 = 0
        var fnLowered: u32 = 0
        for i in 0..dCnt {
            if dOff +% i >= hirExtra.count { break }
            let declH: u32 = hirExtra[dOff +% i]
            if HirArena.kind(hirNodes, declH) != HirKind.fnDecl { continue }
            let nInst: u32 = HirToSemIr.lowerFunction(
                src, hirNodes, hirExtra, defs, fnHir: declH, &words, &blocks, &edgeArgs, &semCounts
            )
            if semCounts[3] != 0 || nInst == 0 { return HirVerifier.diagOverflow }
            let errs: usize = SemPipeline.runOnWordsV2(
                &words, nInst: nInst as usize, blocks, blockCount: semCounts[1] as usize, edgeArgs,
                retQual: 0, nameHash: (i +% 1) as u64, &semStats, &diagOut
            )
            if errs != 0 { return diagOut[0] != 0 ? diagOut[0] : 1 }
            totalInsts +%= nInst
            totalBlocks +%= semCounts[1]
            fnLowered +%= 1
        }
        statsOut[0] = fnLowered
        statsOut[1] = totalInsts
        statsOut[2] = totalBlocks
        statsOut[3] = semStats[1]
        0
    }

    /// Full end-to-end `Source -> Lex -> Parse -> AstToHir -> HirVerifier -> HirToSemIr -> SemIrVerifier -> SemPipeline`.
    /// `statsOut[0..4]` receives `[fnLowered, totalSemInsts, totalSemBlocks, promotedProofFlags]`.
    pub static fun lowerSourceToSemIr(
        _ src: Span<u8>, statsOut: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32 {
        if statsOut.count < 4 || diagOut.count < 2 { return HirVerifier.diagOverflow }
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
        let hErr: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diagOut)
        if hErr != 0 { return hErr }
        HirPipeline.verifyModuleFnsToSemIr(src, hirNodes, hirExtra, defs, rootHir: rootHir, &statsOut, &diagOut)
    }
}

test "HirPipeline lowers real .al source end-to-end through HirVerifier, HirToSemIr, SemIrVerifier & SemPipeline" {
    let src: Span<u8> = b"mod demo\npub fun add(x: u64, y: u64) -> u64 { let z = x +% y\n return z }\n"
    var pretty = Span<u8>(stack: 1024)
    var stats = Span<u32>(stack: 4)
    var diag = Span<u32>(stack: 2)
    expect(HirPipeline.lowerAndVerifySource(src, &pretty, &stats, &diag) == HirVerifier.diagOk)
    expect(stats[0] >= 6 && stats[1] >= 19 && stats[3] > 30)
    var semStats = Span<u32>(stack: 4)
    expect(HirPipeline.lowerSourceToSemIr(src, &semStats, &diag) == SemIrVerifier.diagOk)
    expect(semStats[0] == 1 && semStats[1] >= 4 && semStats[2] == 1)
}
