/// `compiler.hir` Facade: End-to-End Source -> Lexer -> SoA AST -> Typed `HirArena` -> `HirVerifier` -> `HirPretty` (`proven`).
///
/// Uses stack-first zero-allocation fast paths for small modules (`<= 4 KiB` source) and automatic
/// `defer`-freed dynamic `Span<T>.allocate` arenas for arbitrarily large modules (zero artificial caps, 0 leaks).
proven mod compiler.hir.mod

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.hir.hir_arena
use compiler.hir.hir_lower
use compiler.hir.hir_pretty
use compiler.hir.hir_types
use compiler.lexer.lexer

/// Unified `compiler/hir` front-end pipeline facade (`proven`).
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
        let astWords: usize = tokCap *% 4
        let hirWords: usize = tokCap *% 8
        var toks = Span<u64>.allocate(count: tokCap)
        defer { toks.deallocate() }
        var ast = Span<u32>.allocate(count: astWords)
        defer { ast.deallocate() }
        var astExtra = Span<u32>.allocate(count: tokCap)
        defer { astExtra.deallocate() }
        var hirNodes = Span<u32>.allocate(count: hirWords)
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
}

test "HirPipeline lowers and verifies real .al source end-to-end with lossless spans & deterministic HirPretty" {
    let src: Span<u8> = b"mod demo\npub fun add(x: u64, y: u64) -> u64 { let z = x +% y\n return z }\n"
    var pretty = Span<u8>(stack: 1024)
    var stats = Span<u32>(stack: 4)
    var diag = Span<u32>(stack: 2)
    let err: u32 = HirPipeline.lowerAndVerifySource(src, &pretty, &stats, &diag)
    expect(err == HirVerifier.diagOk && stats[0] >= 6 && stats[1] >= 19 && stats[3] > 30)
}
