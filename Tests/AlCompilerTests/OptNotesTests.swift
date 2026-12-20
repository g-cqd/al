internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Testing

@Suite("Compiler optimization-decline diagnostics --opt-notes (t253)")
struct OptNotesTests {
    @Test("Reports declined bounds elision, public assumes, atomic demotion, and DMP secret split")
    func reportsExpectedDeclineReasons() throws {
        let src = """
            safe mod probe.t253_notes
            pub fun add(_ a: u64, _ b: u64) -> u64 { a + b }
            pub fun ctWrite(_ k: secret u64, out: inout Span<secret u64>)
            spec {
                effects constant_time, no_alloc, no_recursion
                requires out.count >= 1
            } {
                out[0] = k
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let notes = LLVMEmitter.collectOptimizationDeclineNotes(
            checked,
            platform: .darwinArm64,
            wholeProgram: false,
            splitSecretsForDMP: false
        )
        #expect(notes.contains { $0.pass == "atomic_demotion" && $0.reason.contains("--whole-program") })
        #expect(notes.contains { $0.pass == "verified_assumes" && $0.reason.contains("below 'proven'") })
        #expect(notes.contains { $0.functionName == "add" && $0.pass == "bounds_and_overflow_elision" })
        #expect(notes.contains { $0.functionName == "ctWrite" && $0.pass == "splitting_secrets_dmp" })

        let json = LLVMEmitter.formatOptimizationNotesJSON(notes)
        #expect(json.contains("\"splitting_secrets_dmp\""))
        #expect(json.contains("\"atomic_demotion\""))

        // Enabling --whole-program and --split-secrets-dmp clears those two decline notes.
        let optNotes = LLVMEmitter.collectOptimizationDeclineNotes(
            checked,
            platform: .darwinArm64,
            wholeProgram: true,
            splitSecretsForDMP: true
        )
        #expect(!optNotes.contains { $0.pass == "atomic_demotion" })
        #expect(!optNotes.contains { $0.pass == "splitting_secrets_dmp" })
    }
}
