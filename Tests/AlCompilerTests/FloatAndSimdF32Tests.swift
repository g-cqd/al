internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Testing

@Suite("IEEE-754 f32/f64 Arithmetic, Casts & Hardware Simd4<f32> FMA")
struct FloatAndSimdF32Tests {
    @Test("Scalar f32/f64 arithmetic, negation, comparisons, and int<->float casts execute natively")
    func scalarFloatArithmeticAndCasts() throws {
        let src = """
            mod test.floats
            pub fun affine(_ x: f32, _ m: f32, _ b: f32) -> f32 {
                let prod: f32 = x * m
                prod + b
            }
            pub fun negate_f64(_ v: f64) -> f64 { -v }
            test "f32/f64 ops and casts match IEEE-754 exact binary fractions" {
                let y: f32 = affine(3.5, 2.0, 1.25)
                let neg: f64 = negate_f64(4.5)
                let as_int: i32 = y as i32
                let back: f32 = (as_int as f32) + 0.25
                y == 8.25 && neg == -4.5 && as_int == 8 && back == 8.25 && y > 8.0 && y < 9.0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("fmul float") && ir.contains("fadd float") && ir.contains("fneg double"))
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Simd4<f32> lowers to <4 x float> with @llvm.fma.v4f32 and float vector reduction")
    func simd4F32HardwareFmaAndReduction() throws {
        let src = """
            mod test.simd_f32
            pub fun dot4(_ a: Span<f32>, _ b: Span<f32>) -> f32 {
                let va: Simd4<f32> = Simd4<f32>.load(a, at: 0)
                let vb: Simd4<f32> = Simd4<f32>.load(b, at: 0)
                let zero: Simd4<f32> = Simd4<f32>.zero()
                va.fma(vb, zero).reduce_add()
            }
            test "Simd4<f32> dot4 computes exact 1*2 + 2*3 + 3*4 + 4*5 = 40.0" {
                var a: Span<f32> = Span<f32>(stack: 4)
                var b: Span<f32> = Span<f32>(stack: 4)
                a[0] = 1.0
                a[1] = 2.0
                a[2] = 3.0
                a[3] = 4.0
                b[0] = 2.0
                b[1] = 3.0
                b[2] = 4.0
                b[3] = 5.0
                dot4(a, b) == 40.0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("@llvm.fma.v4f32") && ir.contains("@llvm.vector.reduce.fadd.v4f32"))
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("IEEE-754 NaN != NaN is true (fcmp une) for f32, f64, and @observable float updates (RT-31)")
    func ieee754NanInequalityUsesFcmpUne() throws {
        let src = """
            mod test.nan_une
            @Observable
            pub struct Meter {
                pub var level: f32 = 1.0
            }
            pub fun main() -> i32 {
                let z32: f32 = 0.0
                let nan32: f32 = z32 / z32
                let z64: f64 = 0.0
                let nan64: f64 = z64 / z64
                if !(nan32 != nan32) { return 1 }
                if nan32 == nan32 { return 2 }
                if !(nan32 != 1.0) { return 3 }
                if !(nan64 != nan64) { return 4 }
                if nan64 == nan64 { return 5 }
                if !(1.5 != 2.5) { return 6 }
                if 1.5 != 1.5 { return 7 }
                var m = Meter(level: 1.0)
                let v0: u64 = m.obs_revision
                m.level = nan32
                if m.obs_revision <= v0 { return 8 }
                let v1: u64 = m.obs_revision
                m.level = 1.0
                if m.obs_revision <= v1 { return 9 }
                0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("fcmp une float"))
        #expect(ir.contains("fcmp une double"))
        #expect(!ir.contains("fcmp one"))
        if InProcessLLVM.isAvailable {
            #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
        }
    }
}
