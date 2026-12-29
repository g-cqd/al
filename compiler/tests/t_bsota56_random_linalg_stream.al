/// End-to-End Regression Suite — `BSOTA-56 W91-C` (`t1103`):
/// `TextOutputStreamable` & Ergonomics on `std/math/random.al` (`SplitMix64`, `FastRandom`) and
/// `std/math/linalg_solve.al` (`SolveReport`, `LinAlgSolve.residualReport`) (`0` leaks).
proven mod compiler.tests.t_bsota56_random_linalg_stream

use al.std.math.float64_math
use al.std.math.linalg_solve
use al.std.math.nd_span
use al.std.math.random
use al.std.text.string
use al.std.text.text_stream

test "t1103 #1: SplitMix64 & FastRandom ergonomic helpers + TextOutputStreamable parity (TextSpanSink & String, 0 leaks)" {
    var sm = SplitMix64(seed: 0x1234_ABCD)
    var smBuf = Span<u8>(stack: 64)
    var smSink = TextSpanSink(buffer: smBuf)
    expect(sm.write(to: &smSink))
    let smStr: String = sm.toString()
    expect(smSink.written == b"SplitMix64(state=0x1234abcd)" && smStr.utf8 == smSink.written)

    var trues: u32 = 0
    for _ in 0..64 {
        if sm.nextBool() { trues +%= 1 }
        let u: f64 = sm.nextUnitF64()
        expect(u >= 0.0 && u < 1.0)
        expect(sm.nextU64(inUpperBound: 17) < 17)
    }
    expect(trues > 10 && trues < 54 && sm.nextU64(inUpperBound: 1) == 0 && sm.nextU64(inUpperBound: 0) == 0)

    var rng = FastRandom(seed: 42)
    var rngBuf = Span<u8>(stack: 96)
    var rngSink = TextSpanSink(buffer: rngBuf)
    expect(rng.write(to: &rngSink))
    let rngStr: String = rng.toString()
    expect(rngSink.written.count > 20 && rngStr.utf8 == rngSink.written)
    let u2: f64 = rng.nextUnitF64()
    expect(u2 >= 0.0 && u2 < 1.0 && rng.nextU64(inUpperBound: 29) < 29 && rng.nextU64(inUpperBound: 0) == 0)
}

throws test "t1103 #2: LinAlgSolve SolveReport residual diagnostics + TextOutputStreamable parity (0 leaks)" {
    var aBuf: Span<f64> = [3.0, 2.0, -1.0, 2.0, -2.0, 4.0, -1.0, 0.5, -1.0]
    let rhs: Span<f64> = [1.0, -2.0, 0.0]
    var sol = Span<f64>(stack: 3)
    let a: NdSpan = try NdSpan.matrix(aBuf, rows: 3, cols: 3)
    try LinAlgSolve.solveLinearSystem(matrix: a, rhs: rhs, into: &sol)

    let rep: SolveReport = LinAlgSolve.residualReport(matrix: a, solution: sol, rhs: rhs)
    expect(rep.valid && rep.rows == 3 && rep.cols == 3 && rep.residualNorm < 1e-12 && rep.maxAbsResidual < 1e-12)

    var buf = Span<u8>(stack: 128)
    var sink = TextSpanSink(buffer: buf)
    expect(rep.write(to: &sink))
    let s: String = rep.toString()
    expect(sink.written == b"SolveReport(shape=3x3, residualL2=0.000000, residualMax=0.000000)")
    expect(s.utf8 == sink.written)

    // Non-exact perturbed solution produces exact non-zero residual report
    let approx: Span<f64> = [1.5, -2.0, -2.0]
    let rep2: SolveReport = LinAlgSolve.residualReport(matrix: a, solution: approx, rhs: rhs)
    expect(rep2.valid && Math64.abs(rep2.maxAbsResidual - 1.5) < 1e-12)

    // Shape mismatch returns fail-closed invalid report formatting cleanly
    let badShort: Span<f64> = [1.0, 2.0]
    let badRep: SolveReport = LinAlgSolve.residualReport(matrix: a, solution: badShort, rhs: rhs)
    expect(!badRep.valid && badRep.toString().utf8 == b"SolveReport(invalid)")
}
