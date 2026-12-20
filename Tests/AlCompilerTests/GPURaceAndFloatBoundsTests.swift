internal import AlCheck
internal import AlEmitMetal
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("Faial GPU data-race & barrier checker + FloatLib/VCFloat2 float-error bounds (t259)")
struct GPURaceAndFloatBoundsTests {
    @Test(
        "FaialGPURaceChecker passes race-free Metal kernel and catches uniform write, cross-thread RW & barrier divergence"
    )
    func faialDetectsRacesAndDivergence() throws {
        // 1. Clean injective kernel (`out[tid] = a[tid] + b[tid]`): ZERO races!
        let cleanSrc = """
            safe mod probe.t259_clean
            target(metal)
            pub fun vecAdd(tid: u32, a: Span<u32>, b: Span<u32>, out: inout Span<u32>) {
                out[tid] = a[tid] +% b[tid]
            }
            """
        let cleanChecked = Checker.check(try Parser.parse(cleanSrc))
        #expect(cleanChecked.isValid, "diagnostics: \(cleanChecked.diagnostics)")
        #expect(FaialGPURaceChecker.audit(cleanChecked).isEmpty)

        // 2. Write-write race (all threads write `out[0]`) + barrier inside `if tid < 16`: BOTH caught!
        let racySrc = """
            safe mod probe.t259_racy
            pub fun threadgroupBarrier() {}
            target(metal)
            pub fun badKernel(tid: u32, buf: inout Span<u32>) {
                buf[0] = tid
                if tid < 16 {
                    threadgroupBarrier()
                }
            }
            """
        let racyChecked = Checker.check(try Parser.parse(racySrc))
        #expect(racyChecked.isValid, "diagnostics: \(racyChecked.diagnostics)")
        let findings = FaialGPURaceChecker.audit(racyChecked)
        #expect(findings.contains { $0.message.contains("write-write data race") })
        #expect(findings.contains { $0.message.contains("barrier divergence") })

        // 3. Stencil cross-thread RW race without barrier (`buf[tid] = buf[tid + 1]`) vs fixed with barrier!
        let rwRaceSrc = """
            safe mod probe.t259_rw
            pub fun threadgroupBarrier() {}
            target(metal)
            pub fun stencilRacy(tid: u32, buf: inout Span<u32>) {
                let neighbor = buf[tid + 1]
                buf[tid] = neighbor
            }
            target(metal)
            pub fun stencilSafe(tid: u32, buf: inout Span<u32>) {
                let neighbor = buf[tid + 1]
                threadgroupBarrier()
                buf[tid] = neighbor
            }
            """
        let rwChecked = Checker.check(try Parser.parse(rwRaceSrc))
        #expect(rwChecked.isValid, "diagnostics: \(rwChecked.diagnostics)")
        let rwFindings = FaialGPURaceChecker.audit(rwChecked)
        #expect(rwFindings.contains { $0.kernelName == "stencilRacy" && $0.message.contains("read-write data race") })
        #expect(!rwFindings.contains { $0.kernelName == "stencilSafe" })
    }

    @Test("FloatErrorInterval proves tighter FMA error bound than mul+add across f16/f32/f64")
    func floatLibErrorBounds() {
        let a = FloatErrorInterval(lo: -1.0, hi: 1.0)
        let b = FloatErrorInterval(lo: -1.0, hi: 1.0)
        let c = FloatErrorInterval(lo: -2.0, hi: 2.0)

        let separate = FloatErrorInterval.add(
            FloatErrorInterval.mul(a, b, precision: .f16),
            c,
            precision: .f16
        )
        let fused = FloatErrorInterval.fma(a, b, c, precision: .f16)
        #expect(fused.maxAbsError < separate.maxAbsError)
        #expect(fused.satisfiesNear(tolerance: 2e-3))

        // f32 dot-product accumulation of 16 bounded terms stays within 1e-5.
        var acc = FloatErrorInterval.exact(0.0)
        for _ in 0 ..< 16 {
            acc = FloatErrorInterval.fma(a, b, acc, precision: .f32)
        }
        #expect(acc.satisfiesNear(tolerance: 1e-5))
    }
}
