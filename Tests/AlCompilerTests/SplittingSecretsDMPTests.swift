internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Testing

@Suite("Apple Silicon SplittingSecrets DMP-safe secret lowering (t252)")
struct SplittingSecretsDMPTests {
    @Test("splitSecretsForDMP lowers 64-bit secret Span stores/loads into split 32-bit halves passing DMP audit")
    func splits64BitSecretWordsOnDarwinArm64() throws {
        let src = """
            proven mod probe.t252_dmp
            pub fun roundTripSecret(_ k: secret u64, buf: inout Span<secret u64>) -> secret u64
            spec {
                effects constant_time, no_alloc, no_recursion
                requires buf.count >= 1
            } {
                let derived: secret u64 = k ^ 0x1122_3344_5566_7788
                buf[0] = derived
                return buf[0]
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        // Without SplittingSecrets, ConstantTimeIRAuditor flags the unmasked 64-bit secret store!
        let unsplitViols = ConstantTimeIRAuditor.audit(checked: checked, platform: .darwinArm64)
        #expect(unsplitViols.contains { $0.reason.contains("DMP (GoFetch)") })

        // With SplittingSecrets enabled on darwinArm64, the 64-bit store/load splits into 32-bit halves
        // and passes ConstantTimeIRAuditor with ZERO DMP violations!
        let splitIR = LLVMEmitter.emit(checked, platform: .darwinArm64, splitSecretsForDMP: true)
        #expect(splitIR.contains("store volatile i32 %dmp_lo"))
        #expect(splitIR.contains("store volatile i32 %dmp_hi"))
        #expect(splitIR.contains("%dmp_ldlo32"))
        #expect(splitIR.contains("%dmp_ldhi32"))
        #expect(splitIR.contains("%dmp_word"))
        #expect(!splitIR.contains("store i64 %op"))

        let splitViols = ConstantTimeIRAuditor.audit(llvmIR: splitIR, checked: checked, platform: .darwinArm64)
        #expect(splitViols.isEmpty, "unexpected violations under SplittingSecrets: \(splitViols)")
    }
}
