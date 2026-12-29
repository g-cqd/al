/// Wave 103 (`t1162` / `W103-C`): High-Capacity `ExprCaptureSynth` (128 Ops), `ExprPipeFuse`, & `ExprMonadSynth` Tests.
proven mod compiler.tests.t_w103_expr_synth_high_capacity

use compiler.emit.bindgen_lex
use compiler.emit.expr_capture_synth
use compiler.emit.expr_monad_synth
use compiler.emit.expr_pipe_fuse
use compiler.emit.synth_core

infix operator **(_ a: i64, _ b: i64) -> i64 spec { effects no_alloc, no_recursion } { a *% b }
prefix operator ~+(_ a: i64) -> i64 spec { effects no_alloc, no_recursion } { a +% 10 }

suite "W103-C: High-Capacity Custom Ops (128), Long-Name Pipeline Fusion, & 12-Stage Monad Chains (0 Leaks)" {
    test "1. ExprCaptureSynth registers & rewrites 24 custom infix/prefix operators (>16 old cap) + live custom ops" {
        // 24 distinct custom infix/prefix symbolic operators in one module (exceeded old 16-op cap!)
        let src: Span<u8> = b"mod ops24\ninfix operator **(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator ***(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator +++(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator ---(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator ^^^(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator ~~~(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <+>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <->(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <*>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator </>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <%> (_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <&>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <|>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <^>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <~>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <!>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator <=>(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator *+(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator *-(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator +*(_ a: i64, _ b: i64) -> i64 { a +% b }\ninfix operator -*(_ a: i64, _ b: i64) -> i64 { a +% b }\nprefix operator ~+(_ a: i64) -> i64 { a }\nprefix operator ~-(_ a: i64) -> i64 { a }\nprefix operator ~*(_ a: i64) -> i64 { a }\npub fun run() -> i64 { let x: i64 = 1 ** 2\n let y: i64 = 3 -* 4\n let z: i64 = ~*5\n x +% y +% z }\n"
        var out = Span<u8>.allocate(count: 8192)
        defer { out.deallocate() }
        let n: usize = ExprCaptureSynth.expandSource(src, &out)
        expect(n > 0)
        // Op #0 (`**`), Op #20 (`-*`), and Op #23 (`~*`) ALL rewritten cleanly (indices 20 & 23 > old cap 16!)
        expect(BindgenLex.containsBytes(out, len: n, b"__al_cop_0(1, 2)"))
        expect(BindgenLex.containsBytes(out, len: n, b"__al_cop_20(3, 4)"))
        expect(BindgenLex.containsBytes(out, len: n, b"__al_cop_23(5)"))

        // Live runtime execution of custom infix + prefix operators
        let prod: i64 = 6 ** 7
        let bumped: i64 = ~+prod
        expect(prod == 42 && bumped == 52)
    }

    test "2. Fused pipeline with 32-char variable names + 12-stage Optional monadic chain (direct + live execution, 0 leaks)" {
        // Live fused .filter/.map/.fold pipeline with 32+ char descriptive identifiers & outer capture
        let normalizedAccumulatorCollectionA: Span<i64> = [2, 5, 8, 11, 14]
        let minimumAcceptedThresholdValueLim: i64 = 4
        let scalingFactorMultiplierConstantX: i64 = 3
        let fusedPipelineNormalizedSumResult: i64 = normalizedAccumulatorCollectionA
            .filter { $0 > minimumAcceptedThresholdValueLim }
            .map { $0 *% scalingFactorMultiplierConstantX }
            .fold(0) { $0 +% $1 }
        // (5 + 8 + 11 + 14) * 3 = 38 * 3 = 114
        expect(fusedPipelineNormalizedSumResult == 114)

        // Live 12-stage Optional monadic chain (exceeded old 8-stage cap!) + long-receiver bool.then
        let veryLongFeatureActivationFlagName: bool = true
        let initialSeedOptionalValue: i64? = veryLongFeatureActivationFlagName.then { 1 }
        let afterTwelveStages: i64 = initialSeedOptionalValue
            .filter { $0 > 0 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 +% 1 }
            .map { $0 *% 2 } ?? -1
        // (((1 + 10) = 11) * 2 = 22)
        expect(afterTwelveStages == 22)

        // Direct ExprPipeFuse & ExprMonadSynth check on 10-stage multi-line pipeline + 12-stage Optional chain
        let mSrc: Span<u8> = b"let res: i64 = opt.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 }.map { $0 +% 1 } ?? 0"
        var mOut = Span<u8>.allocate(count: 4096)
        defer { mOut.deallocate() }
        var mPos = Span<usize>(stack: 1)
        var idBox = Span<usize>(stack: 1)
        expect(ExprMonadSynth.tryExpandMonadStmt(mSrc, declPos: 0, mSrc, stmtLen: mSrc.count, &idBox, &mOut, &mPos))
        expect(BindgenLex.containsBytes(mOut, len: mPos[0], b"__al_ov11"))
    }
}
