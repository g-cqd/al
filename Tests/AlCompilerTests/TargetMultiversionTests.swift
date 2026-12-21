internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("Dual-body verified target(scalar|neon|avx2) equivalence & CPUID dispatch (t255)")
struct TargetMultiversionTests {
    @Test("Verified scalar+neon+avx2 pair proves QF_BV bit-equivalence and emits runtime dispatch")
    func verifiesBitEquivalenceAndEmitsDispatch() throws {
        ProofCache.shared.clear()
        let src = """
            proven mod probe.t255_mv

            target(scalar)
            pub fun mix(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                (x ^ y) +% (x & y)
            }

            target(neon)
            pub fun mix(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                (y ^ x) +% (y & x)
            }

            target(avx2)
            pub fun mix(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                ((x | y) ^ (x & y)) +% (x & y)
            }
            target(avx512)
            pub fun mix(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                (x ^ y) +% (y & x)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let report = Verifier.verify(checked)
        #expect(report.allProven, "receipts: \(report.receipts)")
        #expect(
            report.receipts.contains { $0.functionName == "target_equiv(mix@neon, mix@scalar)" && $0.status == .proven }
        )
        #expect(
            report.receipts.contains { $0.functionName == "target_equiv(mix@avx2, mix@scalar)" && $0.status == .proven }
        )
        #expect(
            report.receipts.contains {
                $0.functionName == "target_equiv(mix@avx512, mix@scalar)" && $0.status == .proven
            }
        )

        // ARM64 dispatcher routes @mix -> @mix__target_neon directly.
        let armIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(armIR.contains("define i64 @mix("))
        #expect(armIR.contains("tail call i64 @mix__target_neon("))

        // x86-64 dispatcher emits runtime CPUID leaf 7 AVX-512F -> AVX2 -> scalar cascade!
        let x86IR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(x86IR.contains("define i64 @mix("))
        #expect(x86IR.contains("asm \"cpuid\""))
        #expect(x86IR.contains("and i32 %ebx, 65536"))
        #expect(x86IR.contains("tail call i64 @mix__target_avx512("))
        #expect(x86IR.contains("tail call i64 @mix__target_avx2("))
        #expect(x86IR.contains("tail call i64 @mix__target_scalar("))
    }

    @Test("Divergent SIMD specialization is caught as a QF_BV equivalence counterexample")
    func rejectsDivergentSimdSpecialization() throws {
        ProofCache.shared.clear()
        let badSrc = """
            proven mod probe.t255_bad

            target(scalar)
            pub fun mix(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                x ^ y
            }

            target(neon)
            pub fun mix(_ x: u64, _ y: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                (x ^ y) +% 1
            }
            """
        let checked = Checker.check(try Parser.parse(badSrc))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let report = Verifier.verify(checked)
        #expect(!report.allProven)
        let equivRec = try #require(report.receipts.first { $0.functionName == "target_equiv(mix@neon, mix@scalar)" })
        #expect(equivRec.status != .proven)
    }
}
